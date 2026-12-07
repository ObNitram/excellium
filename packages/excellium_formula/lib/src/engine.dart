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
        _NonNumericColumn(:final name) || _PeriodPerRow(:final name) =>
          FormulaFailure(FormulaError(FormulaErrorCode.notNumeric, name)),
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

/// An Event column: only the functions that read events, and counting, accept
/// it.
final class _PeriodPerRow extends _Value {
  const _PeriodPerRow(this.periods, this.name);

  final List<FormulaPeriod?> periods;
  final String name;
}

final class _Evaluation {
  const _Evaluation(this._engine, this._source, this._scope);

  final ExcelliumFormulaEngine _engine;
  final String _source;
  final FormulaScope _scope;

  _Value value(Node node) => switch (node) {
    NumberNode(:final value, :final unit) => _SingleValue(value, unit),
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
    FormulaPeriods(:final periods, :final name) => _PeriodPerRow(periods, name),
    FormulaBroken(:final name, :final cyclic) => fail(
      cyclic ? FormulaErrorCode.cyclic : FormulaErrorCode.brokenColumn,
      name,
    ),
  };

  /// A number or a date, single or one per row.
  _Value _computable(_Value value) => switch (value) {
    _NamedResults() => fail(FormulaErrorCode.multipleNotCombinable),
    _NonNumericColumn(:final name) ||
    _PeriodPerRow(:final name) => fail(FormulaErrorCode.notNumeric, name),
    _SingleValue() || _ValuePerRow() => value,
  };

  _Value _numeric(_Value value) {
    final computable = _computable(value);
    if (_unitOf(computable) == FormulaUnit.date) {
      fail(FormulaErrorCode.datesNotComputable);
    }
    return computable;
  }

  _Value _date(FormulaFunction function, _Value value) {
    if (value is _NamedResults) fail(FormulaErrorCode.multipleNotCombinable);
    if ((value is _SingleValue || value is _ValuePerRow) &&
        _unitOf(value) == FormulaUnit.date) {
      return value;
    }
    fail(FormulaErrorCode.dateExpected, function.name);
  }

  _Value _arithmetic(TokenKind operator, _Value left, _Value right) {
    final a = _computable(left);
    final b = _computable(right);
    final unitOfLeft = _unitOf(a);
    final unitOfRight = _unitOf(b);
    if (unitOfLeft == FormulaUnit.date &&
        unitOfRight == FormulaUnit.date &&
        operator == TokenKind.minus) {
      return _rowByRow(
        [a, b],
        (days) => _hoursBetween(days[1], days[0]),
        FormulaUnit.duration,
      );
    }
    final (:unit, :scaleOfLeft, :scaleOfRight) = _arithmeticUnit(
      operator,
      unitOfLeft,
      unitOfRight,
    );
    double? apply(double? x, double? y) {
      if (x == null || y == null) return null;
      final left = x * scaleOfLeft;
      final right = y * scaleOfRight;
      return switch (operator) {
        TokenKind.plus => left + right,
        TokenKind.minus => left - right,
        TokenKind.times => left * right,
        _ => right == 0 ? null : left / right,
      };
    }

    return _rowByRow([a, b], (values) => apply(values[0], values[1]), unit);
  }

  /// A sum or a difference keeps the common unit (durations, percentages). A
  /// duration multiplied or divided by a number stays a duration; any other
  /// product or quotient gives a plain number. A date plus or minus a number
  /// of days, or a duration, is a date (the difference of two dates is handled
  /// before). The scales turn the hours of a duration into days.
  ({FormulaUnit unit, double scaleOfLeft, double scaleOfRight}) _arithmeticUnit(
    TokenKind operator,
    FormulaUnit left,
    FormulaUnit right,
  ) {
    final additive = operator == TokenKind.plus || operator == TokenKind.minus;
    if (left != FormulaUnit.date && right != FormulaUnit.date) {
      final scalesADuration = switch (operator) {
        TokenKind.times =>
          (left == FormulaUnit.duration && right == FormulaUnit.number) ||
              (left == FormulaUnit.number && right == FormulaUnit.duration),
        TokenKind.divide =>
          left == FormulaUnit.duration && right == FormulaUnit.number,
        _ => false,
      };
      return (
        unit: (additive && left == right)
            ? left
            : scalesADuration
            ? FormulaUnit.duration
            : FormulaUnit.number,
        scaleOfLeft: 1,
        scaleOfRight: 1,
      );
    }
    final dateOnTheLeft = left == FormulaUnit.date;
    final other = dateOnTheLeft ? right : left;
    final shiftsTheDate =
        other == FormulaUnit.number || other == FormulaUnit.duration;
    // A number of days minus a date means nothing.
    final allowedOperator =
        operator == TokenKind.plus ||
        (operator == TokenKind.minus && dateOnTheLeft);
    if (!shiftsTheDate || !allowedOperator) {
      fail(FormulaErrorCode.datesNotComputable);
    }
    final scaleOfOther = other == FormulaUnit.duration
        ? 1 / Duration.hoursPerDay
        : 1.0;
    return (
      unit: FormulaUnit.date,
      scaleOfLeft: dateOnTheLeft ? 1 : scaleOfOther,
      scaleOfRight: dateOnTheLeft ? scaleOfOther : 1,
    );
  }

  /// [compute] applied to the values of [operands] row by row, with a single
  /// value repeated on every row; `null` on a row where one of them is empty.
  /// A single value when all of [operands] are.
  _Value _rowByRow(
    List<_Value> operands,
    double? Function(List<double> values) compute,
    FormulaUnit unit,
  ) {
    double? computeAt(int row) {
      final values = <double>[];
      for (final operand in operands) {
        final value = operand is _ValuePerRow
            ? operand.values[row]
            : (operand as _SingleValue).value;
        if (value == null) return null;
        values.add(value);
      }
      return compute(values);
    }

    final rowCount = operands
        .whereType<_ValuePerRow>()
        .firstOrNull
        ?.values
        .length;
    if (rowCount == null) return _SingleValue(computeAt(0), unit);
    return _ValuePerRow([
      for (var row = 0; row < rowCount; row++) computeAt(row),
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
      PeriodFunction() => _periodCall(function, node),
      ValueFunction() => _valueCall(function, node),
    };
  }

  /// A column function gives one result per argument.
  _Value _columnCall(ColumnFunction function, CallNode node) {
    if (node.arguments.isEmpty) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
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

      case _PeriodPerRow(:final name, :final periods):
        if (function.needsNumbers) fail(FormulaErrorCode.notNumeric, name);
        return _SingleValue(
          _computeFinite(
            function,
            ColumnInput(
              numbers: const [],
              filledCount: periods.nonNulls.length,
            ),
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

  /// A row function applies to each value of its first argument, with the
  /// values of its parameters on the same row.
  _Value _rowCall(RowFunction function, CallNode node) {
    final parameterCount = node.arguments.length - 1;
    if (parameterCount < function.minParameters ||
        parameterCount > function.maxParameters) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    final operands = [
      for (final (index, parameter) in function.signature.indexed)
        if (index < node.arguments.length)
          _argument(function, parameter, node.arguments[index]),
    ];
    return _rowByRow(
      operands,
      (values) =>
          _finiteOrNull(function.compute(values.first, values.sublist(1))),
      function.unitFor(_unitOf(operands.first)),
    );
  }

  _Value _argument(
    FormulaFunction function,
    FormulaParameterInfo parameter,
    Node argument,
  ) => switch (parameter.type) {
    FormulaParameterType.date => _date(function, value(argument)),
    FormulaParameterType.numericOrDate => _computable(value(argument)),
    _ => _numeric(value(argument)),
  };

  _Value _periodCall(PeriodFunction function, CallNode node) {
    if (node.arguments.length != 1) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    final events = value(node.arguments.single);
    if (events is! _PeriodPerRow) {
      if (events is _NamedResults) {
        fail(FormulaErrorCode.multipleNotCombinable);
      }
      fail(FormulaErrorCode.eventExpected, function.name);
    }
    return _ValuePerRow([
      for (final period in events.periods)
        period == null ? null : _finiteOrNull(function.compute(period)),
    ], function.unit);
  }

  _Value _valueCall(ValueFunction function, CallNode node) {
    if (node.arguments.isNotEmpty) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    return _SingleValue(
      _finiteOrNull(function.compute(_scope.now)),
      function.unit,
    );
  }

  /// The exact name of the column when the argument is one, otherwise the text
  /// as written.
  String _label(Node argument) {
    if (argument is NameNode) {
      final column = _scope.column(argument.name);
      if (column is FormulaSeries && column.name.isNotEmpty) return column.name;
      if (column is FormulaLabels) return column.name;
      if (column is FormulaPeriods) return column.name;
    }
    return _source.substring(argument.start, argument.end).trim();
  }
}

double? _finiteOrNull(double? value) =>
    value != null && value.isFinite ? value : null;

/// From [start] to [end], dates of the engine, counted to the millisecond: a
/// day is not a round number of them in binary, and 1 h 45 would otherwise
/// give 1.7500000000291 hours.
double _hoursBetween(double start, double end) =>
    ((end - start) * Duration.millisecondsPerDay).round() /
    Duration.millisecondsPerHour;
