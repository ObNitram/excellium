import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';
import 'standard_functions.dart';
import 'syntax.dart';

/// Language: numbers (decimal comma), column names (in brackets if they contain
/// spaces), `+ - × /`, parentheses and functions. The functions are those of
/// [functions]: passing others to the constructor is enough to extend the
/// language.
final class ExcelliumFormulaEngine implements FormulaEngine {
  ExcelliumFormulaEngine({List<FormulaFunction> functions = standardFunctions})
    : _functions = List.unmodifiable(functions),
      _byName = {
        for (final function in functions)
          for (final name in [function.name, ...function.aliases])
            normalizeFormulaName(name): function,
      };

  final List<FormulaFunction> _functions;
  final Map<String, FormulaFunction> _byName;

  @override
  List<FormulaFunctionInfo> get functions => [
    for (final function in _functions) function.info,
  ];

  @override
  String renameColumn(
    String source, {
    required String from,
    required String to,
  }) {
    final List<Token> tokens;
    try {
      tokens = tokenize(source);
    } on FormulaException {
      return source;
    }
    final renamed = normalizeFormulaName(from);
    final result = StringBuffer();
    var copiedUpTo = 0;
    for (final (index, token) in tokens.indexed) {
      final callsAFunction =
          index + 1 < tokens.length && tokens[index + 1].kind == TokenKind.open;
      if (token.kind != TokenKind.name ||
          callsAFunction ||
          normalizeFormulaName(token.text) != renamed) {
        continue;
      }
      result
        ..write(source.substring(copiedUpTo, token.start))
        ..write(writtenName(to));
      copiedUpTo = token.end;
    }
    return (result..write(source.substring(copiedUpTo))).toString();
  }

  @override
  FormulaOutcome evaluate(String source, FormulaScope scope) {
    if (source.trim().isEmpty) return const FormulaEmpty();
    try {
      final tree = Parser(source, tokenize(source)).parse();
      return switch (_Evaluation(this, source, scope).value(tree)) {
        _SingleValue(:final value, :final unit) => FormulaScalar(value, unit),
        _ValuePerRow(:final values, :final unit) => FormulaColumn(values, unit),
        _NamedResults(:final parts) => FormulaMultiple(parts),
        _NonNumericColumn(:final name) => FormulaFailure(
          FormulaError(FormulaErrorCode.notNumeric, name),
        ),
      };
    } on FormulaException catch (exception) {
      return FormulaFailure(exception.error);
    }
  }
}

sealed class _Value {
  const _Value();
}

/// [value] is `null` when there is nothing to show (division by zero…).
final class _SingleValue extends _Value {
  const _SingleValue(this.value, [this.unit = FormulaUnit.number]);

  final double? value;
  final FormulaUnit unit;
}

final class _ValuePerRow extends _Value {
  const _ValuePerRow(this.values, this.unit, {this.filled});

  final List<double?> values;
  final FormulaUnit unit;
  final List<bool>? filled;
}

final class _NonNumericColumn extends _Value {
  const _NonNumericColumn(this.name, this.filledCount);

  final String name;
  final int filledCount;
}

final class _NamedResults extends _Value {
  const _NamedResults(this.parts);

  final List<FormulaPart> parts;
}

final class _Evaluation {
  const _Evaluation(this._engine, this._source, this._scope);

  final ExcelliumFormulaEngine _engine;
  final String _source;
  final FormulaScope _scope;

  _Value value(Node node) => switch (node) {
    NumberNode(:final value) => _SingleValue(value),
    NameNode(:final name) => _column(name),
    NegateNode(:final operand) => _arithmetic(
      TokenKind.minus,
      const _SingleValue(0),
      value(operand),
    ),
    BinaryNode(:final operator, :final left, :final right) => _arithmetic(
      operator,
      value(left),
      value(right),
    ),
    CallNode() => _call(node),
  };

  _Value _column(String name) => switch (_scope.column(name)) {
    null => fail(FormulaErrorCode.unknownColumn, name),
    FormulaSeries(:final values, :final unit, :final filled) => _ValuePerRow(
      values,
      unit,
      filled: filled,
    ),
    FormulaLabels(:final name, :final filledCount) => _NonNumericColumn(
      name,
      filledCount,
    ),
    FormulaBroken(:final name, :final cyclic) => fail(
      cyclic ? FormulaErrorCode.cyclic : FormulaErrorCode.brokenColumn,
      name,
    ),
  };

  _Value _numeric(_Value value) {
    switch (value) {
      case _NamedResults():
        fail(FormulaErrorCode.multipleNotCombinable);
      case _NonNumericColumn(:final name):
        fail(FormulaErrorCode.notNumeric, name);
      case _SingleValue(:final unit) || _ValuePerRow(:final unit):
        if (unit == FormulaUnit.date) fail(FormulaErrorCode.datesNotComputable);
        return value;
    }
  }

  _Value _arithmetic(TokenKind operator, _Value left, _Value right) {
    final a = _numeric(left);
    final b = _numeric(right);
    double? apply(double? x, double? y) {
      if (x == null || y == null) return null;
      return switch (operator) {
        TokenKind.plus => x + y,
        TokenKind.minus => x - y,
        TokenKind.times => x * y,
        _ => y == 0 ? null : x / y,
      };
    }

    final unitA = _unitOf(a);
    final unitB = _unitOf(b);
    // A sum or a difference keeps the common unit (durations, percentages); a
    // product or a quotient gives a plain number.
    final additive = operator == TokenKind.plus || operator == TokenKind.minus;
    final unit = additive && unitA == unitB ? unitA : FormulaUnit.number;

    if (a is _SingleValue && b is _SingleValue) {
      return _SingleValue(apply(a.value, b.value), unit);
    }
    final length = a is _ValuePerRow
        ? a.values.length
        : (b as _ValuePerRow).values.length;
    return _ValuePerRow([
      for (var i = 0; i < length; i++)
        apply(
          a is _ValuePerRow ? a.values[i] : (a as _SingleValue).value,
          b is _ValuePerRow ? b.values[i] : (b as _SingleValue).value,
        ),
    ], unit);
  }

  FormulaUnit _unitOf(_Value value) => switch (value) {
    _SingleValue(:final unit) || _ValuePerRow(:final unit) => unit,
    _ => FormulaUnit.number,
  };

  _Value _call(CallNode node) {
    final function = _engine._byName[normalizeFormulaName(node.function)];
    return switch (function) {
      null => fail(FormulaErrorCode.unknownFunction, node.function),
      ColumnFunction() => _columnCall(function, node),
      RowFunction() => _rowCall(function, node),
    };
  }

  /// A column function gives one result per argument.
  _Value _columnCall(ColumnFunction function, CallNode node) {
    final parts = <FormulaPart>[];
    for (final argument in node.arguments) {
      final result = _reduce(function, value(argument));
      parts.add(FormulaPart(_label(argument), result.value, result.unit));
    }
    return parts.length == 1
        ? _SingleValue(parts.single.value, parts.single.unit)
        : _NamedResults(parts);
  }

  _SingleValue _reduce(ColumnFunction function, _Value value) {
    switch (value) {
      case _NamedResults():
        fail(FormulaErrorCode.multipleNotCombinable);

      case _NonNumericColumn(:final name, :final filledCount):
        if (function.needsNumbers) fail(FormulaErrorCode.notNumeric, name);
        return _SingleValue(
          _computeFinite(
            function,
            ColumnInput(numbers: const [], filledCount: filledCount),
          ),
          function.unitFor(FormulaUnit.number),
        );

      case _SingleValue(value: final number, :final unit):
        _checkDates(function, unit);
        final numbers = [?number];
        return _SingleValue(
          _computeFinite(
            function,
            ColumnInput(numbers: numbers, filledCount: numbers.length),
          ),
          function.unitFor(unit),
        );

      case _ValuePerRow(:final values, :final unit, :final filled):
        _checkDates(function, unit);
        final numbers = values.nonNulls.toList();
        return _SingleValue(
          _computeFinite(
            function,
            ColumnInput(
              numbers: numbers,
              filledCount: filled == null
                  ? numbers.length
                  : filled.where((f) => f).length,
            ),
          ),
          function.unitFor(unit),
        );
    }
  }

  /// An overflow gives nothing to show, like a division by zero.
  double? _computeFinite(ColumnFunction function, ColumnInput input) =>
      _finiteOrNull(function.compute(input));

  void _checkDates(ColumnFunction function, FormulaUnit unit) {
    if (unit == FormulaUnit.date &&
        function.needsNumbers &&
        !function.acceptsDates) {
      fail(FormulaErrorCode.datesNotComputable);
    }
  }

  /// A row function applies to each value of the first argument; the following
  /// arguments are plain numbers.
  _Value _rowCall(RowFunction function, CallNode node) {
    final extra = node.arguments.length - 1;
    if (extra < function.minParameters || extra > function.maxParameters) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    final subject = _numeric(value(node.arguments.first));
    final parameters = <double>[];
    for (final argument in node.arguments.skip(1)) {
      final parameter = value(argument);
      if (parameter is! _SingleValue || parameter.value == null) {
        fail(FormulaErrorCode.numberExpected, function.name);
      }
      parameters.add(parameter.value!);
    }
    double? apply(double? x) =>
        x == null ? null : _finiteOrNull(function.compute(x, parameters));

    return switch (subject) {
      _SingleValue(:final value, :final unit) => _SingleValue(
        apply(value),
        function.unitFor(unit),
      ),
      _ValuePerRow(:final values, :final unit) => _ValuePerRow([
        for (final value in values) apply(value),
      ], function.unitFor(unit)),
      _ => subject,
    };
  }

  /// The exact name of the column when the argument is one, otherwise the text
  /// as written.
  String _label(Node argument) {
    if (argument is NameNode) {
      final column = _scope.column(argument.name);
      if (column is FormulaSeries && column.name.isNotEmpty) return column.name;
      if (column is FormulaLabels) return column.name;
    }
    return _source.substring(argument.start, argument.end).trim();
  }
}

double? _finiteOrNull(double? value) =>
    value != null && value.isFinite ? value : null;
