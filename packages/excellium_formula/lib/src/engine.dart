import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';
import 'standard_functions.dart';
import 'syntax.dart';

/// Language: numbers (decimal comma), percentages (`20 %`), durations, texts in
/// quotes, column names (in brackets if they contain spaces), `+ - × / ^`,
/// comparisons, parentheses and functions. The functions are those of [functions]: passing others to the
/// constructor is enough to extend the language.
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
        _NonNumericColumn(:final name) ||
        _PeriodPerRow(:final name) ||
        _TextPerRow(
          :final name,
        ) => FormulaFailure(FormulaError(FormulaErrorCode.notNumeric, name)),
        _SingleText(:final written) => FormulaFailure(
          FormulaError(FormulaErrorCode.textNotComputable, written),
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
  const _NonNumericColumn(this.name, this.filled);

  final String name;
  final List<bool> filled;
}

/// A Text or Category column: only compared, tested or counted.
final class _TextPerRow extends _Value {
  const _TextPerRow(this.texts, this.name);

  /// `null` when the cell is empty.
  final List<String?> texts;
  final String name;
}

/// A text written in the formula: only compared.
final class _SingleText extends _Value {
  const _SingleText(this.text, this.written);

  /// `null` for `""`, which equals an empty cell.
  final String? text;

  /// With its quotes, as in the formula.
  final String written;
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
    TextNode(:final text, :final start, :final end) => _SingleText(
      text.isEmpty ? null : text,
      _source.substring(start, end),
    ),
    NameNode(:final name) => _column(name),
    NegateNode(:final operand) => _negate(value(operand)),
    BinaryNode(:final operator, :final left, :final right)
        when comparisonOperators.contains(operator) =>
      _compare(operator, value(left), value(right)),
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
    FormulaTexts(:final texts, :final name) => _TextPerRow(texts, name),
    FormulaLabels(:final name, :final filled) => _NonNumericColumn(
      name,
      filled,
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
    _PeriodPerRow(:final name) ||
    _TextPerRow(:final name) => fail(FormulaErrorCode.notNumeric, name),
    _SingleText(:final written) => fail(
      FormulaErrorCode.textNotComputable,
      written,
    ),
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
    final unitOfLeft = _numberIfBoolean(_unitOf(a));
    final unitOfRight = _numberIfBoolean(_unitOf(b));
    if (unitOfLeft == FormulaUnit.date &&
        unitOfRight == FormulaUnit.date &&
        operator == TokenKind.minus) {
      return _rowByRow(
        [a, b],
        (days) => _hoursBetween(days[1], days[0]),
        FormulaUnit.duration,
      );
    }
    final (:unit, :divisorOfLeft, :divisorOfRight) = _arithmeticUnit(
      operator,
      unitOfLeft,
      unitOfRight,
    );
    double? apply(double x, double y) {
      final left = x / divisorOfLeft;
      final right = y / divisorOfRight;
      return switch (operator) {
        TokenKind.plus => left + right,
        TokenKind.minus => left - right,
        TokenKind.times => left * right,
        TokenKind.power => withFifteenSignificantDigits(
          math.pow(left, right).toDouble(),
        ),
        _ => right == 0 ? null : left / right,
      };
    }

    // A negative number raised to a fractional power, or an overflow, gives
    // nothing to show, like a division by zero.
    return _rowByRow(
      [a, b],
      (values) => _finiteOrNull(apply(values[0], values[1])),
      unit,
    );
  }

  /// Keeps the unit: `-2h` is a duration, `-5 %` a percentage.
  _Value _negate(_Value operand) {
    final computable = _computable(operand);
    final unit = _numberIfBoolean(_unitOf(computable));
    if (unit == FormulaUnit.date) fail(FormulaErrorCode.datesNotComputable);
    return _rowByRow([computable], (values) => -values.single, unit);
  }

  /// A sum or a difference keeps the common unit (durations, percentages). A
  /// duration multiplied or divided by a number stays a duration; any other
  /// product, quotient or power gives a plain number. A date plus or minus a
  /// number of days, or a duration, is a date (the difference of two dates is
  /// handled before). The divisors turn the hours of a duration into days, and
  /// the points of a percentage that does not stay one into its fraction:
  /// `Prix × 20 %` is `Prix × 0,2`, and `1 + TVA` is 1,2 for 20 %, as in Excel.
  ({FormulaUnit unit, double divisorOfLeft, double divisorOfRight})
  _arithmeticUnit(TokenKind operator, FormulaUnit left, FormulaUnit right) {
    final additive = operator == TokenKind.plus || operator == TokenKind.minus;
    if (left != FormulaUnit.date && right != FormulaUnit.date) {
      if (additive && left == right) {
        return (unit: left, divisorOfLeft: 1, divisorOfRight: 1);
      }
      final leftAsNumber = _numberIfPercent(left);
      final rightAsNumber = _numberIfPercent(right);
      final scalesADuration = switch (operator) {
        TokenKind.times =>
          (leftAsNumber == FormulaUnit.duration &&
                  rightAsNumber == FormulaUnit.number) ||
              (leftAsNumber == FormulaUnit.number &&
                  rightAsNumber == FormulaUnit.duration),
        TokenKind.divide =>
          leftAsNumber == FormulaUnit.duration &&
              rightAsNumber == FormulaUnit.number,
        _ => false,
      };
      return (
        unit: scalesADuration ? FormulaUnit.duration : FormulaUnit.number,
        divisorOfLeft: _pointsPerWholeOf(left),
        divisorOfRight: _pointsPerWholeOf(right),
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
    final divisorOfOther = other == FormulaUnit.duration
        ? Duration.hoursPerDay.toDouble()
        : 1.0;
    return (
      unit: FormulaUnit.date,
      divisorOfLeft: dateOnTheLeft ? 1 : divisorOfOther,
      divisorOfRight: dateOnTheLeft ? divisorOfOther : 1,
    );
  }

  FormulaUnit _numberIfPercent(FormulaUnit unit) =>
      unit == FormulaUnit.percent ? FormulaUnit.number : unit;

  /// 100 for a percentage, which then counts as its fraction; 1 otherwise.
  double _pointsPerWholeOf(FormulaUnit unit) =>
      unit == FormulaUnit.percent ? 100 : 1;

  /// [value] as a plain number when it is a percentage: 0,2 for 20 %.
  _Value _fractionIfPercent(_Value value) =>
      _unitOf(value) == FormulaUnit.percent
      ? _rowByRow([value], (values) => values.single / 100, FormulaUnit.number)
      : value;

  /// True or false on every row, never empty: an empty value only equals
  /// another empty value, and is neither below nor above anything. Texts are
  /// compared without regard to case, numbers to 15 significant digits.
  _Value _compare(TokenKind operator, _Value left, _Value right) {
    if (left is _TextPerRow ||
        left is _SingleText ||
        right is _TextPerRow ||
        right is _SingleText) {
      final leftTexts = _texts(left);
      final rightTexts = _texts(right);
      return _truthPerRow([left, right], (row) {
        final a = _textAt(leftTexts, row);
        final b = _textAt(rightTexts, row);
        if (a == null || b == null) {
          return _comparedWithEmpty(operator, bothEmpty: a == b);
        }
        return _holds(operator, a.toLowerCase().compareTo(b.toLowerCase()));
      });
    }
    final a = _computable(left);
    final b = _computable(right);
    _checkComparable(_unitOf(a), _unitOf(b));
    return _truthPerRow([a, b], (row) {
      final x = _numberAt(a, row);
      final y = _numberAt(b, row);
      if (x == null || y == null) {
        return _comparedWithEmpty(operator, bothEmpty: x == y);
      }
      final roundedX = withFifteenSignificantDigits(x);
      final roundedY = withFifteenSignificantDigits(y);
      return _holds(
        operator,
        roundedX == roundedY ? 0 : (roundedX < roundedY ? -1 : 1),
      );
    });
  }

  /// A text compares only with a text.
  _Value _texts(_Value value) => switch (value) {
    _TextPerRow() || _SingleText() => value,
    _NamedResults() => fail(FormulaErrorCode.multipleNotCombinable),
    _ => fail(FormulaErrorCode.notComparable),
  };

  /// A number written alone compares with a duration, a percentage or a
  /// checkbox, in its unit; a date only with a date.
  void _checkComparable(FormulaUnit left, FormulaUnit right) {
    final a = _numberIfBoolean(left);
    final b = _numberIfBoolean(right);
    final comparable =
        a == b ||
        (a == FormulaUnit.number && b != FormulaUnit.date) ||
        (b == FormulaUnit.number && a != FormulaUnit.date);
    if (!comparable) fail(FormulaErrorCode.notComparable);
  }

  bool _comparedWithEmpty(TokenKind operator, {required bool bothEmpty}) =>
      switch (operator) {
        TokenKind.equal => bothEmpty,
        TokenKind.notEqual => !bothEmpty,
        _ => false,
      };

  /// [order] is negative, zero or positive, as `compareTo` gives it.
  bool _holds(TokenKind operator, int order) => switch (operator) {
    TokenKind.equal => order == 0,
    TokenKind.notEqual => order != 0,
    TokenKind.less => order < 0,
    TokenKind.lessOrEqual => order <= 0,
    TokenKind.greater => order > 0,
    _ => order >= 0,
  };

  /// 1 or 0 on each row, single when every operand is.
  _Value _truthPerRow(List<_Value> operands, bool Function(int row) holds) {
    final rowCount = _rowCountOf(operands);
    if (rowCount == null) {
      return _SingleValue(holds(0) ? 1 : 0, FormulaUnit.boolean);
    }
    return _ValuePerRow([
      for (var row = 0; row < rowCount; row++) holds(row) ? 1 : 0,
    ], FormulaUnit.boolean);
  }

  /// The number of rows of the first operand that has one value per row;
  /// `null` when each is a single value.
  int? _rowCountOf(List<_Value> operands) {
    for (final operand in operands) {
      switch (operand) {
        case _ValuePerRow(:final values):
          return values.length;
        case _TextPerRow(:final texts):
          return texts.length;
        case _PeriodPerRow(:final periods):
          return periods.length;
        case _NonNumericColumn(:final filled):
          return filled.length;
        case _SingleValue() || _SingleText() || _NamedResults():
          break;
      }
    }
    return null;
  }

  double? _numberAt(_Value value, int row) => switch (value) {
    _ValuePerRow(:final values) => values[row],
    _SingleValue(:final value) => value,
    _ => null,
  };

  String? _textAt(_Value value, int row) => switch (value) {
    _TextPerRow(:final texts) => texts[row],
    _SingleText(:final text) => text,
    _ => null,
  };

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

  /// Like [_rowByRow], but [compute] also receives the empty values, as
  /// `null`.
  _Value _rowByRowWithEmpty(
    List<_Value> operands,
    double? Function(List<double?> values) compute,
    FormulaUnit unit,
  ) {
    final rowCount = _rowCountOf(operands);
    if (rowCount == null) {
      return _SingleValue(
        compute([for (final operand in operands) _numberAt(operand, 0)]),
        unit,
      );
    }
    return _ValuePerRow([
      for (var row = 0; row < rowCount; row++)
        compute([for (final operand in operands) _numberAt(operand, row)]),
    ], unit);
  }

  FormulaUnit _unitOf(_Value value) => switch (value) {
    _SingleValue(:final unit) || _ValuePerRow(:final unit) => unit,
    _ => FormulaUnit.number,
  };

  /// In a calculation, a checkbox counts as 1 or 0: `Validé + Validé` is a
  /// number, not a checkbox.
  FormulaUnit _numberIfBoolean(FormulaUnit unit) =>
      unit == FormulaUnit.boolean ? FormulaUnit.number : unit;

  _Value _call(CallNode node) {
    final function = _engine._byName[normalizeFormulaName(node.function)];
    return switch (function) {
      null => fail(FormulaErrorCode.unknownFunction, node.function),
      ColumnFunction() => _columnCall(function, node),
      ConditionalColumnFunction() => _conditionalColumnCall(function, node),
      RowFunction() => _rowCall(function, node),
      LogicalFunction() => _logicalCall(function, node),
      PeriodFunction() => _periodCall(function, node),
      ValueFunction() => _valueCall(function, node),
    };
  }

  /// A column function gives one result per argument, unless it takes
  /// parameters after its column.
  _Value _columnCall(ColumnFunction function, CallNode node) {
    if (function.parametersAfterColumn.isNotEmpty) {
      return _columnCallWithParameters(function, node);
    }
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

  /// `Grande.Valeur(Prix; 2)`: a single column, then parameters, each written
  /// in the formula or taken from a column, row by row. A percentage counts
  /// as its fraction: `Centile(Prix; 90 %)`.
  _Value _columnCallWithParameters(ColumnFunction function, CallNode node) {
    final parametersAfterColumn = function.parametersAfterColumn;
    final parameterCount = node.arguments.length - 1;
    final requiredCount = parametersAfterColumn
        .where((parameter) => !parameter.optional)
        .length;
    if (parameterCount < requiredCount ||
        parameterCount > parametersAfterColumn.length) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    final (:input, :unit) = _columnInput(function, value(node.arguments.first));
    final parameters = [
      for (final (index, argument) in node.arguments.skip(1).indexed)
        _fractionIfPercent(
          _argument(function, parametersAfterColumn[index], argument),
        ),
    ];
    // A parameter taken from a column often repeats its values: each set of
    // them is computed once.
    final resultsByParameters = <String, double?>{};
    return _rowByRow(
      parameters,
      (values) => resultsByParameters.putIfAbsent(
        values.join(';'),
        () => _computeFinite(function, input.withParameters(values)),
      ),
      unit,
    );
  }

  _SingleValue _reduce(ColumnFunction function, _Value value) {
    final (:input, :unit) = _columnInput(function, value);
    return _SingleValue(_computeFinite(function, input), unit);
  }

  /// What [function] reduces of [value], and the unit of its result.
  ({ColumnInput input, FormulaUnit unit}) _columnInput(
    ColumnFunction function,
    _Value value,
  ) {
    switch (value) {
      case _NamedResults():
        fail(FormulaErrorCode.multipleNotCombinable);
      case _SingleText(:final written):
        fail(FormulaErrorCode.textNotComputable, written);
      case _NonNumericColumn(:final name, filled: final filledCells):
        return _countedOnly(
          function,
          name,
          cellCount: filledCells.length,
          filledCount: filledCells.where((isFilled) => isFilled).length,
        );
      case _TextPerRow(:final name, :final texts):
        return _countedOnly(
          function,
          name,
          cellCount: texts.length,
          filledCount: texts.nonNulls.length,
        );
      case _PeriodPerRow(:final name, :final periods):
        return _countedOnly(
          function,
          name,
          cellCount: periods.length,
          filledCount: periods.nonNulls.length,
        );
      case _SingleValue(value: final single, :final unit):
        return _numbersInput(function, [single], unit);
      case _ValuePerRow(:final values, :final unit, :final filled):
        return _numbersInput(function, values, unit, filled: filled);
    }
  }

  /// A column that is neither numbers nor dates: only counted.
  ({ColumnInput input, FormulaUnit unit}) _countedOnly(
    ColumnFunction function,
    String name, {
    required int cellCount,
    required int filledCount,
  }) {
    if (function.needsNumbers) fail(FormulaErrorCode.notNumeric, name);
    return (
      input: ColumnInput(
        numbers: const [],
        cellCount: cellCount,
        filledCount: filledCount,
      ),
      unit: function.unitFor(FormulaUnit.number),
    );
  }

  /// A percentage that becomes a plain number counts as its fraction:
  /// `Produit(Taux)`.
  ({ColumnInput input, FormulaUnit unit}) _numbersInput(
    ColumnFunction function,
    List<double?> values,
    FormulaUnit unit, {
    List<bool>? filled,
  }) {
    _checkDates(function, unit);
    final resultUnit = function.unitFor(_numberIfBoolean(unit));
    final divisor = resultUnit == FormulaUnit.percent
        ? 1
        : _pointsPerWholeOf(unit);
    final numbers = [for (final number in values.nonNulls) number / divisor];
    return (
      input: ColumnInput(
        numbers: numbers,
        cellCount: values.length,
        filledCount: filled == null
            ? numbers.length
            : filled.where((isFilled) => isFilled).length,
      ),
      unit: resultUnit,
    );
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
    final unit = function.unitFor(_numberIfBoolean(_unitOf(operands.first)));
    // A percentage that stays one keeps its points, with the parameters
    // written alone: `Plafond(Avancement; 5)` rounds up to 5 %. One that
    // becomes a plain number counts as its fraction: `Puissance(Taux; 2)`.
    return _rowByRow(
      [
        for (final operand in operands)
          unit == FormulaUnit.percent ? operand : _fractionIfPercent(operand),
      ],
      (values) =>
          _finiteOrNull(function.compute(values.first, values.sublist(1))),
      unit,
    );
  }

  /// Applies [function] to the rows that meet every condition.
  _Value _conditionalColumnCall(
    ConditionalColumnFunction function,
    CallNode node,
  ) {
    final valueCount = function.countsRows ? 0 : 1;
    if (node.arguments.length <= valueCount) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    final conditions = [
      for (final argument in node.arguments.skip(valueCount))
        _condition(function, value(argument)),
    ];
    final keptRows = [
      for (var row = 0; row < _scope.rowCount; row++)
        if (conditions.every((condition) => _numberAt(condition, row) == 1))
          row,
    ];
    if (function.countsRows) return _SingleValue(keptRows.length.toDouble());
    return _reduce(
      function.reduction,
      _onlyRows(value(node.arguments.first), keptRows),
    );
  }

  /// [value] on [rows] only; a single value is repeated on each of them.
  _Value _onlyRows(_Value value, List<int> rows) => switch (value) {
    _NamedResults() => fail(FormulaErrorCode.multipleNotCombinable),
    _SingleText() => value,
    _SingleValue(value: final single, :final unit) => _ValuePerRow([
      for (final _ in rows) single,
    ], unit),
    _ValuePerRow(:final values, :final unit, :final filled) => _ValuePerRow(
      [for (final row in rows) values[row]],
      unit,
      filled: filled == null ? null : [for (final row in rows) filled[row]],
    ),
    _TextPerRow(:final texts, :final name) => _TextPerRow([
      for (final row in rows) texts[row],
    ], name),
    _PeriodPerRow(:final periods, :final name) => _PeriodPerRow([
      for (final row in rows) periods[row],
    ], name),
    _NonNumericColumn(:final filled, :final name) => _NonNumericColumn(name, [
      for (final row in rows) filled[row],
    ]),
  };

  /// Each argument is read according to its parameter; the values it chooses
  /// among (`Si`) must be of the same nature.
  _Value _logicalCall(LogicalFunction function, CallNode node) {
    final signature = function.signature;
    final argumentCount = node.arguments.length;
    final requiredCount = signature
        .where((parameter) => !parameter.optional)
        .length;
    final repeats = signature.isNotEmpty && signature.last.repeatable;
    final groupSize = function.repeatedParameterCount;
    final countIsValid = repeats
        ? argumentCount >= requiredCount &&
              (argumentCount - signature.length) % groupSize == 0
        : argumentCount >= requiredCount && argumentCount <= signature.length;
    if (!countIsValid) fail(FormulaErrorCode.wrongArgumentCount, function.name);

    FormulaParameterInfo parameterAt(int index) => index < signature.length
        ? signature[index]
        : signature[signature.length -
              groupSize +
              (index - signature.length) % groupSize];
    final operands = <_Value>[];
    final unitsOfValues = <FormulaUnit>[];
    for (final (index, argument) in node.arguments.indexed) {
      final parameter = parameterAt(index);
      final operand = switch (parameter.type) {
        FormulaParameterType.condition => _condition(function, value(argument)),
        FormulaParameterType.anyType => _filledPerRow(value(argument)),
        _ => _argument(function, parameter, argument),
      };
      if (parameter.type == FormulaParameterType.numericOrDate) {
        unitsOfValues.add(_unitOf(operand));
      }
      operands.add(operand);
    }
    return _rowByRowWithEmpty(
      operands,
      (values) => _finiteOrNull(function.compute(values)),
      function.unit ?? _commonUnit(function, unitsOfValues),
    );
  }

  /// 1 or 0 on each row: a number counts as true when it is not zero, an
  /// empty value as false.
  _Value _condition(FormulaFunction function, _Value value) {
    if (value is _NamedResults) fail(FormulaErrorCode.multipleNotCombinable);
    if ((value is! _SingleValue && value is! _ValuePerRow) ||
        _unitOf(value) == FormulaUnit.date) {
      fail(FormulaErrorCode.conditionExpected, function.name);
    }
    return _rowByRowWithEmpty(
      [value],
      (values) => (values.single ?? 0) != 0 ? 1 : 0,
      FormulaUnit.boolean,
    );
  }

  /// 1 where [value] is filled, `null` where it is empty: what `Estvide` reads,
  /// whatever the type of the column.
  _Value _filledPerRow(_Value value) {
    double? filled(bool isFilled) => isFilled ? 1 : null;
    return switch (value) {
      _NamedResults() => fail(FormulaErrorCode.multipleNotCombinable),
      _SingleValue(value: final single) => _SingleValue(filled(single != null)),
      _SingleText(:final text) => _SingleValue(filled(text != null)),
      _ValuePerRow(:final values) => _ValuePerRow([
        for (final single in values) filled(single != null),
      ], FormulaUnit.number),
      _TextPerRow(:final texts) => _ValuePerRow([
        for (final text in texts) filled(text != null),
      ], FormulaUnit.number),
      _PeriodPerRow(:final periods) => _ValuePerRow([
        for (final period in periods) filled(period != null),
      ], FormulaUnit.number),
      _NonNumericColumn(filled: final filledCells) => _ValuePerRow([
        for (final isFilled in filledCells) filled(isFilled),
      ], FormulaUnit.number),
    };
  }

  /// The unit shared by [units]: a number written alone takes the unit of the
  /// others (`Si(Validé; Durée; 0)` gives a duration), unless they are dates.
  FormulaUnit _commonUnit(FormulaFunction function, List<FormulaUnit> units) {
    final distinct = units.toSet();
    if (distinct.length == 1) return distinct.single;
    final withoutBooleans = {for (final unit in units) _numberIfBoolean(unit)};
    if (withoutBooleans.length == 1) return withoutBooleans.single;
    final others = withoutBooleans.difference({FormulaUnit.number});
    if (withoutBooleans.contains(FormulaUnit.number) &&
        others.length == 1 &&
        others.single != FormulaUnit.date) {
      return others.single;
    }
    fail(FormulaErrorCode.mixedResults, function.name);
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
    final now = function.readsTheTimeOfDay
        ? _scope.nowWithTheTimeOfDay
        : _scope.now;
    return _SingleValue(_finiteOrNull(function.compute(now)), function.unit);
  }

  /// The exact name of the column when the argument is one, otherwise the text
  /// as written.
  String _label(Node argument) {
    if (argument is NameNode) {
      final column = _scope.column(argument.name);
      if (column is FormulaSeries && column.name.isNotEmpty) return column.name;
      if (column is FormulaLabels) return column.name;
      if (column is FormulaTexts) return column.name;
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
