import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';
import 'standard_functions.dart';
import 'syntax.dart';

/// Language: numbers (decimal comma), percentages (`20 %`), durations, texts in
/// quotes, column names (in brackets if they contain spaces), `+ - × / ^`, `&`,
/// comparisons, parentheses and functions. The functions are those of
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

  /// Only the first name of a path is a column of the sheet: `Salaire` in
  /// `Responsable.Salaire` belongs to the linked sheet, and keeps its name.
  @override
  String renameColumn(
    String source, {
    required String from,
    required String to,
  }) {
    final renamed = normalizeFormulaName(from);
    return renamePaths(
      source,
      (path) => normalizeFormulaName(path.first) == renamed
          ? [to, ...path.skip(1)]
          : null,
    );
  }

  @override
  String renamePaths(
    String source,
    List<String>? Function(List<String> path) rename,
  ) {
    final List<Token> tokens;
    try {
      tokens = tokenize(source);
    } on FormulaException {
      return source;
    }
    bool isAt(int index, TokenKind kind) =>
        index < tokens.length && tokens[index].kind == kind;
    final result = StringBuffer();
    var copiedUpTo = 0;
    var index = 0;
    while (index < tokens.length) {
      if (!isAt(index, TokenKind.name)) {
        index++;
        continue;
      }
      final names = [tokens[index]];
      index++;
      while (isAt(index, TokenKind.dot) && isAt(index + 1, TokenKind.name)) {
        names.add(tokens[index + 1]);
        index += 2;
      }
      if (isAt(index, TokenKind.open)) continue;
      final path = [for (final name in names) name.text];
      final newNames = rename(path);
      if (newNames == null) continue;
      for (final (position, name) in names.indexed) {
        if (newNames[position] == path[position]) continue;
        result
          ..write(source.substring(copiedUpTo, name.start))
          ..write(writtenName(newNames[position]));
        copiedUpTo = name.end;
      }
    }
    return (result..write(source.substring(copiedUpTo))).toString();
  }

  @override
  FormulaOutcome evaluate(String source, FormulaScope scope) {
    if (source.trim().isEmpty) return const FormulaEmpty();
    try {
      final tree = Parser(source, tokenize(source)).parse();
      return switch (_Evaluation(this, source, scope).result(tree)) {
        _SingleValue(:final value, :final unit) => FormulaScalar(value, unit),
        _ValuePerRow(:final values, :final unit) => FormulaColumn(values, unit),
        _TextPerRow(:final texts) => FormulaTextColumn([
          for (final text in texts) _nonEmpty(text),
        ]),
        _SingleText(:final text) => FormulaTextScalar(_nonEmpty(text)),
        _NonNumericColumn(:final name) || _PeriodPerRow(:final name) =>
          FormulaFailure(FormulaError(FormulaErrorCode.notNumeric, name)),
        _ListPerRow(:final name) => FormulaFailure(
          FormulaError(FormulaErrorCode.listNeedsSummary, name),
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
  const _NonNumericColumn(this.name, this.filled, {this.elements});

  final String name;
  final List<bool> filled;

  /// As `FormulaLabels.elements`: when they are known, the cells enter a text
  /// as they are displayed, `Design, Urgent`.
  final List<List<String>>? elements;
}

/// Several values on each row: those of its [linkedRows] in [target], a
/// column of the linked sheet (`Projets.Budget`). The functions that summarize
/// a column summarize each list; it enters a text as its values separated by
/// commas; nothing else computes it.
final class _ListPerRow extends _Value {
  const _ListPerRow(this.target, this.linkedRows, this.name);

  final _Value target;
  final List<List<int>> linkedRows;

  /// The path, as written.
  final String name;
}

/// The texts of a Text or Category column ([fromColumn]), or of a calculation
/// that gives text: compared, put together, read by the text functions,
/// tested or counted.
final class _TextPerRow extends _Value {
  const _TextPerRow(this.texts, this.name, {required this.fromColumn});

  /// `null` when the cell is empty, never an empty text.
  final List<String?> texts;

  /// The name of the column, or the calculation as written in the formula.
  final String name;
  final bool fromColumn;
}

/// A text written in the formula, or a single text computed from it.
final class _SingleText extends _Value {
  const _SingleText(this.text, this.written);

  /// `null` for `""`, which equals an empty cell.
  final String? text;

  /// As in the formula, with its quotes when it is written there.
  final String written;
}

/// An argument of a text function, and its value on a row (see
/// `TextFunction.compute`). A row where a [requiredOnTheRow] one is `null`
/// has no result.
typedef _TextArgument = ({
  _Value operand,
  Object? Function(int row) at,
  bool requiredOnTheRow,
});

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
    TextNode(:final text) => _SingleText(_nonEmpty(text), _written(node)),
    NameNode(:final name) => _column(name),
    PathNode(:final names) => switch (_scope.linked(names)) {
      null => fail(FormulaErrorCode.unknownColumn, names.first),
      final operand => _fromOperand(operand),
    },
    NegateNode(:final operand) => _negate(value(operand)),
    BinaryNode(operator: TokenKind.ampersand) => _concatenate(node),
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

  /// The value of the formula [tree]: a list, or a column of categories or
  /// references, is shown as it is displayed.
  _Value result(Node tree) => switch (value(tree)) {
    final _ListPerRow list => _asText(list, tree),
    final _NonNumericColumn labels when labels.elements != null => _asText(
      labels,
      tree,
    ),
    final other => other,
  };

  /// The formula as written, from [node]: names a calculation in an error.
  String _written(Node node) => _source.substring(node.start, node.end);

  /// `Vrai` and `Faux` written alone, as in Excel, when no column has their
  /// name; otherwise a sheet whose rows point to this one (`Tâches`).
  _Value _column(String name) {
    if (_scope.column(name) case final operand?) return _fromOperand(operand);
    switch (normalizeFormulaName(name)) {
      case 'vrai' || 'true':
        return const _SingleValue(1, FormulaUnit.boolean);
      case 'faux' || 'false':
        return const _SingleValue(0, FormulaUnit.boolean);
    }
    if (_scope.linked([name]) case final operand?) return _fromOperand(operand);
    fail(FormulaErrorCode.unknownColumn, name);
  }

  _Value _fromOperand(FormulaOperand operand) => switch (operand) {
    FormulaSeries(:final values, :final unit, :final filled) => _ValuePerRow(
      values,
      unit,
      filled: filled,
    ),
    FormulaTexts(:final texts, :final name) => _TextPerRow(
      [for (final text in texts) _nonEmpty(text)],
      name,
      fromColumn: true,
    ),
    FormulaLabels(:final name, :final filled, :final elements) =>
      _NonNumericColumn(name, filled, elements: elements),
    FormulaPeriods(:final periods, :final name) => _PeriodPerRow(periods, name),
    FormulaBroken(:final name, :final cyclic) => fail(
      cyclic ? FormulaErrorCode.cyclic : FormulaErrorCode.brokenColumn,
      name,
    ),
    FormulaUnresolved(:final error) => throw FormulaException(error),
    FormulaLinks(
      :final linkedRows,
      :final values,
      :final atMostOne,
      :final name,
    )
        when atMostOne =>
      _onlyRows(_fromOperand(values), [
        for (final rows in linkedRows) rows.firstOrNull,
      ], name: name),
    FormulaLinks(:final linkedRows, :final values, :final name) => _ListPerRow(
      _fromOperand(values),
      linkedRows,
      name,
    ),
  };

  /// A number or a date, single or one per row.
  _Value _computable(_Value value) => switch (value) {
    _ListPerRow(:final name) => fail(FormulaErrorCode.listNeedsSummary, name),
    _NonNumericColumn(:final name) ||
    _PeriodPerRow(:final name) ||
    _TextPerRow(
      :final name,
      fromColumn: true,
    ) => fail(FormulaErrorCode.notNumeric, name),
    _TextPerRow(name: final written) || _SingleText(:final written) => fail(
      FormulaErrorCode.textNotComputable,
      written,
    ),
    _SingleValue() || _ValuePerRow() => value,
  };

  /// [value] as texts, any other value written as displayed: `1200,5`,
  /// `60 %`, `04/12/2026`, `6 h 30 min`, `Vrai`. [node] is where it is
  /// written.
  _Value _asText(_Value value, Node node) =>
      _asWrittenText(value, _written(node));

  /// As [_asText], with [written] naming the texts of a calculation. The
  /// categories of a cell, or its linked rows, are separated by commas.
  _Value _asWrittenText(_Value value, String written) => switch (value) {
    _TextPerRow() || _SingleText() => value,
    _SingleValue(value: final single, :final unit) => _SingleText(
      formulaValueAsText(single, unit),
      written,
    ),
    _ValuePerRow(:final values, :final unit) => _TextPerRow(
      [for (final single in values) formulaValueAsText(single, unit)],
      written,
      fromColumn: false,
    ),
    _PeriodPerRow(:final periods) => _TextPerRow(
      [
        for (final period in periods)
          period == null ? null : formulaPeriodAsText(period),
      ],
      written,
      fromColumn: false,
    ),
    _NonNumericColumn(:final name, :final elements?) => _TextPerRow(
      [for (final cell in elements) _nonEmpty(cell.join(', '))],
      name,
      fromColumn: true,
    ),
    _NonNumericColumn(:final name) => fail(FormulaErrorCode.notText, name),
    final _ListPerRow list => _listAsText(list),
  };

  _TextPerRow _listAsText(_ListPerRow list) {
    final texts = _asWrittenText(list.target, list.name);
    return _TextPerRow(
      [
        for (final rows in list.linkedRows)
          _nonEmpty(_listedTexts(texts, rows).join(', ')),
      ],
      list.name,
      fromColumn: false,
    );
  }

  /// The non-empty texts of [texts] on [rows].
  List<String> _listedTexts(_Value texts, List<int> rows) => [
    for (final row in rows) ?_textAt(texts, row),
  ];

  /// A text, or a column whose cells enter a text as they are displayed.
  bool _readsAsText(_Value value) => switch (value) {
    _TextPerRow() || _SingleText() || _ListPerRow() => true,
    _NonNumericColumn(:final elements) => elements != null,
    _ => false,
  };

  /// `Prénom & " " & Nom`: an empty value counts as an empty text.
  _Value _concatenate(BinaryNode node) {
    final left = _asText(value(node.left), node.left);
    final right = _asText(value(node.right), node.right);
    return _perRow(
      [left, right],
      (row) => '${_textAt(left, row) ?? ''}${_textAt(right, row) ?? ''}',
      FormulaUnit.text,
      _written(node),
    );
  }

  /// [computeAt] on each row, a single value when no operand has one value
  /// per row. It returns a `String` when [unit] is [FormulaUnit.text], a
  /// `double` otherwise, `null` when there is nothing to show; [name] names a
  /// text result in an error.
  _Value _perRow(
    List<_Value> operands,
    Object? Function(int row) computeAt,
    FormulaUnit unit,
    String name,
  ) {
    final rowCount = _rowCountOf(operands);
    if (unit == FormulaUnit.text) {
      String? textAt(int row) => _nonEmpty(computeAt(row) as String?);
      return rowCount == null
          ? _SingleText(textAt(0), name)
          : _TextPerRow(
              [for (var row = 0; row < rowCount; row++) textAt(row)],
              name,
              fromColumn: false,
            );
    }
    double? numberAt(int row) => _finiteOrNull(computeAt(row) as double?);
    return rowCount == null
        ? _SingleValue(numberAt(0), unit)
        : _ValuePerRow([
            for (var row = 0; row < rowCount; row++) numberAt(row),
          ], unit);
  }

  _Value _numeric(_Value value) {
    final computable = _computable(value);
    if (_unitOf(computable) == FormulaUnit.date) {
      fail(FormulaErrorCode.datesNotComputable);
    }
    return computable;
  }

  _Value _date(FormulaFunction function, _Value value) {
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
    if (_readsAsText(left) || _readsAsText(right)) {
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

  /// A text compares only with a text; a list must first be summarized.
  _Value _texts(_Value value) => switch (value) {
    _ListPerRow(:final name) => fail(FormulaErrorCode.listNeedsSummary, name),
    _NonNumericColumn(elements: _?) => _asWrittenText(value, ''),
    _TextPerRow() || _SingleText() => value,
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
        case _ListPerRow(:final linkedRows):
          return linkedRows.length;
        case _SingleValue() || _SingleText():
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
      TextColumnFunction() => _textColumnCall(function, node),
      RowFunction() => _rowCall(function, node),
      LogicalFunction() => _logicalCall(function, node),
      TextFunction() => _textCall(function, node),
      PeriodFunction() => _periodCall(function, node),
      ValueFunction() => _valueCall(function, node),
    };
  }

  void _checkArgumentCount(FormulaFunction function, int argumentCount) {
    final signature = function.signature;
    final requiredCount = signature
        .where((parameter) => !parameter.optional)
        .length;
    final repeats = signature.isNotEmpty && signature.last.repeatable;
    if (argumentCount < requiredCount ||
        (!repeats && argumentCount > signature.length)) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
  }

  /// Reads [argument] as [parameter] asks (see `TextFunction.compute`).
  _TextArgument _textArgument(
    FormulaFunction function,
    FormulaParameterInfo parameter,
    Node argument,
  ) {
    switch (parameter.type) {
      case FormulaParameterType.text:
        final operand = _asText(value(argument), argument);
        return (
          operand: operand,
          at: (row) => _textAt(operand, row) ?? '',
          requiredOnTheRow: false,
        );
      case FormulaParameterType.anyType:
        final operand = value(argument);
        return (
          operand: operand,
          at: (row) => _anyAt(operand, row),
          requiredOnTheRow: false,
        );
      case FormulaParameterType.condition:
        final operand = _condition(function, value(argument));
        return (
          operand: operand,
          at: (row) => _numberAt(operand, row),
          requiredOnTheRow: false,
        );
      case FormulaParameterType.numeric:
      case FormulaParameterType.integer:
      case FormulaParameterType.date:
      case FormulaParameterType.numericOrDate:
      case FormulaParameterType.event:
        final operand = parameter.type == FormulaParameterType.date
            ? _date(function, value(argument))
            : _fractionIfPercent(_argument(function, parameter, argument));
        return (
          operand: operand,
          at: (row) => _numberAt(operand, row),
          requiredOnTheRow: true,
        );
    }
  }

  /// The value a `TextFunction` receives for [parameter] of type
  /// [FormulaParameterType.anyType]. The categories of a cell, or the values
  /// of its linked rows, are a `List`.
  Object? _anyAt(_Value value, int row) {
    FormulaNumber? number(double? single, FormulaUnit unit) =>
        single == null ? null : FormulaNumber(single, unit);
    return switch (value) {
      _TextPerRow(:final texts) => texts[row],
      _SingleText(:final text) => text,
      _ValuePerRow(:final values, :final unit) => number(values[row], unit),
      _SingleValue(value: final single, :final unit) => number(single, unit),
      _PeriodPerRow(:final periods) => periods[row] == null ? null : true,
      _NonNumericColumn(:final elements?) => elements[row],
      _NonNumericColumn(:final filled) => filled[row] ? true : null,
      _ListPerRow(:final target, :final linkedRows) => [
        for (final linkedRow in linkedRows[row]) _anyAt(target, linkedRow),
      ],
    };
  }

  /// The values of [arguments] on [row]; `null` when a required one is empty.
  List<Object?>? _textArgumentsAt(List<_TextArgument> arguments, int row) {
    final values = <Object?>[];
    for (final argument in arguments) {
      final value = argument.at(row);
      if (value == null && argument.requiredOnTheRow) return null;
      values.add(value);
    }
    return values;
  }

  /// A regular expression that cannot be read rejects the formula.
  Object? _computeText(FormulaFunction function, Object? Function() compute) {
    try {
      return compute();
    } on FormatException {
      fail(FormulaErrorCode.invalidPattern, function.name);
    }
  }

  _Value _textCall(TextFunction function, CallNode node) {
    _checkArgumentCount(function, node.arguments.length);
    final signature = function.signature;
    final arguments = [
      for (final (index, argument) in node.arguments.indexed)
        _textArgument(
          function,
          index < signature.length ? signature[index] : signature.last,
          argument,
        ),
    ];
    return _perRow(
      [for (final argument in arguments) argument.operand],
      (row) => switch (_textArgumentsAt(arguments, row)) {
        null => null,
        final values => _computeText(function, () => function.compute(values)),
      },
      function.unit,
      _written(node),
    );
  }

  /// The parameters come first, then the columns, whose cells are all read
  /// together as texts.
  _Value _textColumnCall(TextColumnFunction function, CallNode node) {
    _checkArgumentCount(function, node.arguments.length);
    final parameterCount = function.parametersBeforeColumns.length;
    final parameters = [
      for (final (index, argument)
          in node.arguments.take(parameterCount).indexed)
        _textArgument(
          function,
          function.parametersBeforeColumns[index],
          argument,
        ),
    ];
    final columns = [
      for (final argument in node.arguments.skip(parameterCount))
        switch (value(argument)) {
          _ListPerRow(:final target, :final linkedRows, :final name) =>
            _ListPerRow(_asWrittenText(target, name), linkedRows, name),
          final other => _asText(other, argument),
        },
    ];
    if (columns.any((column) => column is _ListPerRow)) {
      return _textColumnCallPerRow(function, node, parameters, columns);
    }
    final texts = <String>[];
    for (final column in columns) {
      switch (column) {
        case _TextPerRow(texts: final cells):
          texts.addAll([for (final cell in cells) cell ?? '']);
        case final single:
          texts.add(_textAt(single, 0) ?? '');
      }
    }
    // A parameter taken from a column often repeats its values: each set of
    // them is computed once.
    final resultsByParameters = <String, Object?>{};
    return _perRow(
      [for (final parameter in parameters) parameter.operand],
      (row) => switch (_textArgumentsAt(parameters, row)) {
        null => null,
        final values => resultsByParameters.putIfAbsent(
          values.join('\u0000'),
          () => _computeText(function, () => function.compute(texts, values)),
        ),
      },
      function.unit,
      _written(node),
    );
  }

  /// Given a list of linked values, a text column function reads, on each
  /// row, that row's list, with the text of the other columns on that row:
  /// `Joindre.Texte(", "; Vrai; Projets.Nom)`.
  _Value _textColumnCallPerRow(
    TextColumnFunction function,
    CallNode node,
    List<_TextArgument> parameters,
    List<_Value> columns,
  ) {
    List<String> textsOn(int row) => [
      for (final column in columns)
        ...switch (column) {
          _ListPerRow(:final target, :final linkedRows) => [
            for (final linkedRow in linkedRows[row])
              _textAt(target, linkedRow) ?? '',
          ],
          _TextPerRow(:final texts) => [texts[row] ?? ''],
          _ => [_textAt(column, 0) ?? ''],
        },
    ];
    return _perRow(
      [for (final parameter in parameters) parameter.operand, ...columns],
      (row) => switch (_textArgumentsAt(parameters, row)) {
        null => null,
        final values => _computeText(
          function,
          () => function.compute(textsOn(row), values),
        ),
      },
      function.unit,
      _written(node),
    );
  }

  /// As in Excel, a column function given several arguments reduces all their
  /// values together: `Max(Devis; Facture)` is the largest of both columns.
  /// Given a list of linked values, it reduces, on each row, that row's list
  /// with the values of the other arguments on that row:
  /// `Somme(Projets.Budget)`.
  _Value _columnCall(ColumnFunction function, CallNode node) {
    if (function.parametersAfterColumn.isNotEmpty) {
      return _columnCallWithParameters(function, node);
    }
    if (node.arguments.isEmpty) {
      fail(FormulaErrorCode.wrongArgumentCount, function.name);
    }
    final arguments = [for (final argument in node.arguments) value(argument)];
    final rowCount = arguments
        .whereType<_ListPerRow>()
        .firstOrNull
        ?.linkedRows
        .length;
    if (rowCount == null) return _reduceTogether(function, arguments);
    // Reducing no value at all checks the arguments, and gives the unit,
    // even when there is no row.
    final unit = _reduceTogether(function, [
      for (final argument in arguments) _valuesOnRow(argument, null),
    ]).unit;
    return _ValuePerRow([
      for (var row = 0; row < rowCount; row++)
        _reduceTogether(function, [
          for (final argument in arguments) _valuesOnRow(argument, row),
        ]).value,
    ], unit);
  }

  /// What a summary of [row] reads of [value]: the list of that row, or its
  /// value on it; a single value as it is. No row reads nothing.
  _Value _valuesOnRow(_Value value, int? row) => switch (value) {
    _ListPerRow(:final target, :final linkedRows) => _onlyRows(
      target,
      row == null ? const [] : linkedRows[row],
    ),
    _SingleValue() || _SingleText() => value,
    _ => _onlyRows(value, row == null ? const [] : [row]),
  };

  _SingleValue _reduceTogether(ColumnFunction function, List<_Value> values) {
    final inputs = [for (final value in values) _columnInput(function, value)];
    final units = {for (final (input: _, :unit) in inputs) unit};
    if (units.length > 1) fail(FormulaErrorCode.mixedNatures, function.name);
    final combined = ColumnInput(
      numbers: [for (final (:input, unit: _) in inputs) ...input.numbers],
      cellCount: inputs.fold(0, (count, part) => count + part.input.cellCount),
      filledCount: inputs.fold(
        0,
        (count, part) => count + part.input.filledCount,
      ),
    );
    return _SingleValue(_computeFinite(function, combined), units.single);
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
    final column = value(node.arguments.first);
    final (:input, :unit) = _columnInput(
      function,
      column is _ListPerRow ? _valuesOnRow(column, null) : column,
    );
    final parameters = [
      for (final (index, argument) in node.arguments.skip(1).indexed)
        _fractionIfPercent(
          _argument(function, parametersAfterColumn[index], argument),
        ),
    ];
    if (column is _ListPerRow) {
      double? computeOn(int row) {
        final values = <double>[];
        for (final parameter in parameters) {
          final value = _numberAt(parameter, row);
          if (value == null) return null;
          values.add(value);
        }
        final (:input, unit: _) = _columnInput(
          function,
          _valuesOnRow(column, row),
        );
        return _computeFinite(function, input.withParameters(values));
      }

      return _ValuePerRow([
        for (var row = 0; row < column.linkedRows.length; row++) computeOn(row),
      ], unit);
    }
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
      case _ListPerRow(:final name):
        fail(FormulaErrorCode.listNeedsSummary, name);
      case _SingleText(:final written):
        fail(FormulaErrorCode.textNotComputable, written);
      case _NonNumericColumn(:final name, filled: final filledCells):
        return _countedOnly(
          function,
          name,
          cellCount: filledCells.length,
          filledCount: filledCells.where((isFilled) => isFilled).length,
        );
      case _TextPerRow(name: final written, fromColumn: false)
          when function.needsNumbers:
        fail(FormulaErrorCode.textNotComputable, written);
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

  /// [value] on [rows] only, `null` standing for an empty value; a single
  /// value is repeated on each of them. [name] renames a column.
  _Value _onlyRows(_Value value, List<int?> rows, {String? name}) {
    List<T?> on<T extends Object>(List<T?> values) => [
      for (final row in rows) row == null ? null : values[row],
    ];
    return switch (value) {
      _SingleText() => value,
      _SingleValue(value: final single, :final unit) => _ValuePerRow([
        for (final _ in rows) single,
      ], unit),
      _ValuePerRow(:final values, :final unit, :final filled) => _ValuePerRow(
        on(values),
        unit,
        filled: filled == null
            ? null
            : [for (final isFilled in on(filled)) isFilled ?? false],
      ),
      _TextPerRow(:final texts, name: final columnName, :final fromColumn) =>
        _TextPerRow(on(texts), name ?? columnName, fromColumn: fromColumn),
      _PeriodPerRow(:final periods, name: final columnName) => _PeriodPerRow(
        on(periods),
        name ?? columnName,
      ),
      _NonNumericColumn(
        :final filled,
        name: final columnName,
        :final elements,
      ) =>
        _NonNumericColumn(
          name ?? columnName,
          [for (final isFilled in on(filled)) isFilled ?? false],
          elements: elements == null
              ? null
              : [for (final cell in on(elements)) cell ?? const []],
        ),
      _ListPerRow(:final target, :final linkedRows, name: final path) =>
        _ListPerRow(target, [
          for (final rowsOfOne in on(linkedRows)) rowsOfOne ?? const [],
        ], name ?? path),
    };
  }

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
    // The values a function without unit chooses among are read once all
    // are known: if one of them is a text, all of them are.
    final operands = <_Value?>[];
    final chosenAmong = <int, _Value>{};
    for (final (index, argument) in node.arguments.indexed) {
      final parameter = parameterAt(index);
      if (function.unit == null &&
          parameter.type == FormulaParameterType.numericOrDate) {
        chosenAmong[index] = value(argument);
        operands.add(null);
        continue;
      }
      operands.add(switch (parameter.type) {
        FormulaParameterType.condition => _condition(function, value(argument)),
        FormulaParameterType.anyType => _filledPerRow(value(argument)),
        _ => _argument(function, parameter, argument),
      });
    }
    if (chosenAmong.values.any(_readsAsText)) {
      return _chooseAmongTexts(function, node, operands, chosenAmong);
    }
    final unitsOfValues = <FormulaUnit>[];
    for (final MapEntry(key: index, value: chosen) in chosenAmong.entries) {
      final computable = _computable(chosen);
      unitsOfValues.add(_unitOf(computable));
      operands[index] = computable;
    }
    return _rowByRowWithEmpty(
      [for (final operand in operands) operand!],
      (values) => _finiteOrNull(function.compute(values)),
      function.unit ?? _commonUnit(function, unitsOfValues),
    );
  }

  /// Texts are not numbers: [function] receives, for each text it chooses
  /// among, the index of its argument, and the one it returns is read back as
  /// the text of that argument. A number among them is written as displayed:
  /// `Si(Validé; "Oui"; 0)` gives `Oui` or `0`.
  _Value _chooseAmongTexts(
    LogicalFunction function,
    CallNode node,
    List<_Value?> operands,
    Map<int, _Value> chosenAmong,
  ) {
    final texts = {
      for (final MapEntry(key: index, value: chosen) in chosenAmong.entries)
        index: _asText(chosen, node.arguments[index]),
    };
    for (final MapEntry(key: index, value: text) in texts.entries) {
      double? indexWhereFilled(String? single) =>
          single == null ? null : index.toDouble();
      operands[index] = switch (text) {
        _TextPerRow(texts: final cells) => _ValuePerRow([
          for (final cell in cells) indexWhereFilled(cell),
        ], FormulaUnit.number),
        _ => _SingleValue(indexWhereFilled(_textAt(text, 0))),
      };
    }
    final chosen = _rowByRowWithEmpty(
      [for (final operand in operands) operand!],
      function.compute,
      FormulaUnit.number,
    );
    String? textAt(double? index, int row) =>
        index == null ? null : _textAt(texts[index.round()]!, row);
    return switch (chosen) {
      _ValuePerRow(:final values) => _TextPerRow(
        [for (final (row, index) in values.indexed) textAt(index, row)],
        _written(node),
        fromColumn: false,
      ),
      _ => _SingleText(textAt(_numberAt(chosen, 0), 0), _written(node)),
    };
  }

  /// 1 or 0 on each row: a number counts as true when it is not zero, an
  /// empty value as false.
  _Value _condition(FormulaFunction function, _Value value) {
    if (value case _ListPerRow(:final name)) {
      fail(FormulaErrorCode.listNeedsSummary, name);
    }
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
  /// whatever the type of the column. A list is filled when one of its values
  /// is.
  _Value _filledPerRow(_Value value) {
    double? filled(bool isFilled) => isFilled ? 1 : null;
    return switch (value) {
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
      _ListPerRow(:final target, :final linkedRows) => switch (_filledPerRow(
        target,
      )) {
        final filledTargets => _ValuePerRow([
          for (final rows in linkedRows)
            filled(rows.any((row) => _numberAt(filledTargets, row) != null)),
        ], FormulaUnit.number),
      },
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
    fail(FormulaErrorCode.mixedNatures, function.name);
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
}

double? _finiteOrNull(double? value) =>
    value != null && value.isFinite ? value : null;

/// An empty text counts as nothing: it equals an empty cell.
String? _nonEmpty(String? text) => text == null || text.isEmpty ? null : text;

/// From [start] to [end], dates of the engine, counted to the millisecond: a
/// day is not a round number of them in binary, and 1 h 45 would otherwise
/// give 1.7500000000291 hours.
double _hoursBetween(double start, double end) =>
    ((end - start) * Duration.millisecondsPerDay).round() /
    Duration.millisecondsPerHour;
