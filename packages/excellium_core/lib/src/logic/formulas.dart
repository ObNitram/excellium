import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../ports/formula.dart';
import 'cell_input.dart';
import 'duration_text.dart';

/// Ignores accents, case and surrounding spaces: `Échéance` and `echeance`
/// refer to the same column.
String normalizeFormulaName(String name) {
  final buffer = StringBuffer();
  for (final rune in name.trim().toLowerCase().runes) {
    buffer.write(_plain[rune] ?? String.fromCharCode(rune));
  }
  return buffer.toString();
}

final Map<int, String> _plain = {
  for (final entry in const {
    'a': 'àâäáãå',
    'c': 'ç',
    'e': 'éèêë',
    'i': 'îïíì',
    'n': 'ñ',
    'o': 'ôöóòõ',
    'u': 'ùûüú',
    'y': 'ÿý',
    'oe': 'œ',
    'ae': 'æ',
  }.entries)
    for (final rune in entry.value.runes) rune: entry.key,
};

final class FormulaColumnValues {
  const FormulaColumnValues({
    this.unit = FormulaUnit.number,
    this.values = const {},
    this.texts = const {},
    this.error,
  });

  final FormulaUnit unit;

  /// A row without a result is absent. Empty when [unit] is
  /// [FormulaUnit.text]: the results are then in [texts].
  final Map<RowId, double> values;

  /// The results of a formula that gives text; a row without text is absent.
  final Map<RowId, String> texts;

  /// When set, the formula is rejected and no row has a value.
  final FormulaError? error;

  bool get hasError => error != null;

  /// The rows that show a result, a number or a text.
  int get resultCount => values.length + texts.length;

  /// What the cell of [row] shows, as a cell of the type of the result;
  /// `null` when the formula gives nothing there, or is in error.
  ({CellValue value, ColumnType type})? cellAt(RowId row) {
    if (hasError) return null;
    if (unit != FormulaUnit.text) return formulaAsCell(values[row], unit);
    final text = texts[row];
    return text == null
        ? null
        : (value: TextValue(text), type: ColumnType.text);
  }
}

/// A calc cell holds free text, or a calculation starting with this prefix.
const String calcPrefix = '=';

sealed class CalcCell {
  const CalcCell();
}

final class CalcBlank extends CalcCell {
  const CalcBlank();
}

/// For example the label "Total".
final class CalcText extends CalcCell {
  const CalcText(this.text);

  final String text;
}

/// [outcome] is never a [FormulaEmpty].
final class CalcResult extends CalcCell {
  const CalcResult(this.outcome);

  final FormulaOutcome outcome;
}

/// Bridges the model (columns, rows, cells) and the formula engine, which only
/// knows series of numbers. Calculations only cover non-empty rows; an entirely
/// empty row has no result.
final class SheetFormulas {
  SheetFormulas({
    required this.engine,
    required this.columns,
    required List<SheetRow> rows,
    required this.now,
    this.onTimeOfDayRead,
  }) : _nonEmptyRows = [
         for (final row in rows)
           if (!row.isEmpty) row,
       ];

  final FormulaEngine engine;
  final List<ColumnDef> columns;
  final List<SheetRow> _nonEmptyRows;

  /// What `Aujourdhui()` and `Maintenant()` give, read once: every formula of
  /// the sheet sees the same moment.
  final DateTime now;

  /// Called whenever a formula reads the time of [now] (`Maintenant()`), so
  /// that the sheet can be computed again at the next minute.
  final void Function()? onTimeOfDayRead;

  final Map<ColumnId, FormulaColumnValues> _cache = {};
  final Set<ColumnId> _resolving = {};

  List<FormulaFunctionInfo> get functions => engine.functions;

  FormulaColumnValues column(ColumnId columnId) {
    final cached = _cache[columnId];
    if (cached != null) return cached;
    ColumnDef? column;
    for (final candidate in columns) {
      if (candidate.id == columnId) column = candidate;
    }
    if (column == null || column.type != ColumnType.formula) {
      return const FormulaColumnValues();
    }
    // A formula may cite another Formula column: they are resolved on demand,
    // and a loop is an error.
    if (!_resolving.add(columnId)) {
      return const FormulaColumnValues(
        error: FormulaError(FormulaErrorCode.cyclic),
      );
    }
    final result = evaluateForEachRow(column.formula);
    _resolving.remove(columnId);
    _cache[columnId] = result;
    return result;
  }

  /// [source] computed like the formula of a Formula column: one value per
  /// non-empty row.
  FormulaColumnValues evaluateForEachRow(String source) {
    final outcome = engine.evaluate(source, _Scope(this, _nonEmptyRows));
    return switch (outcome) {
      FormulaEmpty() => const FormulaColumnValues(),
      FormulaFailure(:final error) => FormulaColumnValues(error: error),
      FormulaColumn(:final values, :final unit) => FormulaColumnValues(
        unit: unit,
        values: {
          for (final (index, row) in _nonEmptyRows.indexed)
            row.id: ?values[index],
        },
      ),
      // A single value applies to every row: `Somme(Budget)`.
      FormulaScalar(:final value, :final unit) => FormulaColumnValues(
        unit: unit,
        values: value == null
            ? const {}
            : {for (final row in _nonEmptyRows) row.id: value},
      ),
      FormulaTextColumn(:final texts) => FormulaColumnValues(
        unit: FormulaUnit.text,
        texts: {
          for (final (index, row) in _nonEmptyRows.indexed)
            row.id: ?texts[index],
        },
      ),
      FormulaTextScalar(:final text) => FormulaColumnValues(
        unit: FormulaUnit.text,
        texts: text == null
            ? const {}
            : {for (final row in _nonEmptyRows) row.id: text},
      ),
    };
  }

  /// `null` unless [column] is a Formula column that can be computed, and
  /// gives a number.
  double? valueAt(ColumnDef column, SheetRow row) =>
      column.type == ColumnType.formula
      ? this.column(column.id).values[row.id]
      : null;

  /// The value the cell of [row] shows in [column]: the one entered, or the
  /// result of a Formula column as a cell of the type of the result
  /// (`DurationValue`, `TextValue`…). Sorting and filtering read it.
  CellValue? cellAt(ColumnDef column, SheetRow row) =>
      column.type == ColumnType.formula
      ? this.column(column.id).cellAt(row.id)?.value
      : row[column.id];

  /// Column functions (`Somme`…) only see [rows], which default to the whole
  /// sheet.
  FormulaOutcome evaluate(String source, {Iterable<SheetRow>? rows}) {
    final scoped = rows == null
        ? _nonEmptyRows
        : [
            for (final row in rows)
              if (!row.isEmpty) row,
          ];
    return engine.evaluate(source, _Scope(this, scoped));
  }

  CalcCell calcCell(String content, {Iterable<SheetRow>? rows}) {
    final text = content.trim();
    if (text.isEmpty) return const CalcBlank();
    if (!text.startsWith(calcPrefix)) return CalcText(text);
    final outcome = evaluate(text.substring(calcPrefix.length), rows: rows);
    return CalcResult(
      outcome is FormulaEmpty
          ? const FormulaFailure(FormulaError(FormulaErrorCode.incomplete))
          : outcome,
    );
  }

  FormulaOperand? _operand(String name, List<SheetRow> rows) {
    final key = normalizeFormulaName(name);
    ColumnDef? column;
    for (final candidate in columns) {
      if (candidate.name.trim().isNotEmpty &&
          normalizeFormulaName(candidate.name) == key) {
        column = candidate;
        break;
      }
    }
    if (column == null) {
      for (final candidate in columns) {
        if (normalizeFormulaName(candidate.letter) == key) {
          column = candidate;
          break;
        }
      }
    }
    if (column == null) return null;
    final id = column.id;

    switch (column.type) {
      case ColumnType.number:
      case ColumnType.percent:
      case ColumnType.quantity:
        return FormulaSeries(
          [
            for (final row in rows)
              switch (row[id]) {
                NumberValue(:final number) => number,
                _ => null,
              },
          ],
          unit: column.type == ColumnType.percent
              ? FormulaUnit.percent
              : FormulaUnit.number,
          name: column.label,
        );

      case ColumnType.duration:
        return FormulaSeries(
          [
            for (final row in rows)
              switch (row[id]) {
                DurationValue(:final duration) =>
                  duration.inMicroseconds / Duration.microsecondsPerHour,
                _ => null,
              },
          ],
          unit: FormulaUnit.duration,
          name: column.label,
        );

      case ColumnType.date:
        return FormulaSeries(
          [
            for (final row in rows)
              switch (row[id]) {
                DateValue(:final date) => _inDays(date),
                _ => null,
              },
          ],
          unit: FormulaUnit.date,
          name: column.label,
        );

      case ColumnType.event:
        return FormulaPeriods([
          for (final row in rows)
            switch (row[id]) {
              EventValue(:final start, :final end, :final hasTime) =>
                FormulaPeriod(
                  start: _inDays(start),
                  end: _inDays(end),
                  allDay: !hasTime,
                ),
              _ => null,
            },
        ], name: column.label);

      case ColumnType.boolean:
        final checked = [
          for (final row in rows)
            switch (row[id]) {
              BoolValue(:final value) => value,
              _ => false,
            },
        ];
        return FormulaSeries(
          [for (final value in checked) value ? 1.0 : 0.0],
          unit: FormulaUnit.boolean,
          filled: checked,
          name: column.label,
        );

      case ColumnType.text:
      case ColumnType.singleCategory:
        return FormulaTexts([
          for (final row in rows)
            switch (row[id]) {
              TextValue(:final text) when text.isNotEmpty => text,
              CategoryValue(:final categories) when categories.isNotEmpty =>
                categories.first,
              _ => null,
            },
        ], name: column.label);

      case ColumnType.multiCategory:
      case ColumnType.reference:
        return FormulaLabels([
          for (final row in rows) row[id] != null,
        ], name: column.label);

      case ColumnType.formula:
        final computed = this.column(id);
        if (computed.hasError) {
          return FormulaBroken(
            name: column.label,
            cyclic: computed.error!.code == FormulaErrorCode.cyclic,
          );
        }
        if (computed.unit == FormulaUnit.text) {
          return FormulaTexts([
            for (final row in rows) computed.texts[row.id],
          ], name: column.label);
        }
        final values = [for (final row in rows) computed.values[row.id]];
        return FormulaSeries(
          values,
          unit: computed.unit,
          // As a Boolean column, a true result counts, a false one does not.
          filled: computed.unit == FormulaUnit.boolean
              ? [for (final value in values) value != null && value != 0]
              : null,
          name: column.label,
        );
    }
  }
}

final class _Scope implements FormulaScope {
  const _Scope(this._owner, this._nonEmptyRows);

  final SheetFormulas _owner;
  final List<SheetRow> _nonEmptyRows;

  @override
  FormulaOperand? column(String name) => _owner._operand(name, _nonEmptyRows);

  @override
  DateTime get now => _owner.now;

  @override
  DateTime get nowWithTheTimeOfDay {
    _owner.onTimeOfDayRead?.call();
    return _owner.now;
  }

  @override
  int get rowCount => _nonEmptyRows.length;
}

/// [moment] is a UTC wall-clock time, as the cells store it.
double _inDays(DateTime moment) =>
    moment.millisecondsSinceEpoch / Duration.millisecondsPerDay;

/// The column type that holds such values: a formula result is displayed and
/// styled as in a column of this type.
ColumnType columnTypeOfFormulaResult(FormulaUnit unit) => switch (unit) {
  FormulaUnit.number => ColumnType.number,
  FormulaUnit.percent => ColumnType.percent,
  FormulaUnit.duration => ColumnType.duration,
  FormulaUnit.date => ColumnType.date,
  FormulaUnit.boolean => ColumnType.boolean,
  FormulaUnit.text => ColumnType.text,
};

/// Lets a formula result be displayed with the same rules as entered cells.
/// Numbers are rounded to two decimals, durations to the second; a boolean is
/// a checkbox. A date with a time (`Maintenant()`, the start of a meeting) is
/// shown to the minute as an event that ends when it starts, the cell value
/// that holds a single moment.
({CellValue value, ColumnType type})? formulaAsCell(
  double? value,
  FormulaUnit unit,
) {
  if (value == null || !value.isFinite) return null;
  switch (unit) {
    case FormulaUnit.number:
    case FormulaUnit.percent:
      final rounded = (value * 100).roundToDouble() / 100;
      return (
        value: NumberValue(rounded == 0 ? 0 : rounded),
        type: unit == FormulaUnit.percent
            ? ColumnType.percent
            : ColumnType.number,
      );
    case FormulaUnit.duration:
      return (
        value: DurationValue(
          Duration(seconds: (value * Duration.secondsPerHour).round()),
        ),
        type: ColumnType.duration,
      );
    case FormulaUnit.date:
      final minutesSinceEpoch = (value * Duration.minutesPerDay).round();
      final moment = DateTime.fromMillisecondsSinceEpoch(
        minutesSinceEpoch * Duration.millisecondsPerMinute,
        isUtc: true,
      );
      if (minutesSinceEpoch % Duration.minutesPerDay != 0) {
        return (
          value: EventValue.timed(moment, moment),
          type: ColumnType.event,
        );
      }
      return (value: DateValue.fromDateTime(moment), type: ColumnType.date);
    case FormulaUnit.boolean:
      return (value: BoolValue(value != 0), type: ColumnType.boolean);
    // A text is not a number: see [FormulaColumnValues.cellAt].
    case FormulaUnit.text:
      return null;
  }
}

/// [value] written as its cell displays it, without the style of the column,
/// when it enters a text (`"Échéance : " & Échéance`): `1200,5`, `60 %`,
/// `04/12/2026`, `07/12/2026 18:42`, `6 h 30 min`, `Vrai`. Numbers have no
/// thousands separator, as in Excel, so that `Cnum` reads them back.
String? formulaValueAsText(double? value, FormulaUnit unit) =>
    switch (formulaAsCell(value, unit)?.value) {
      null => null,
      NumberValue(:final number) when unit == FormulaUnit.percent =>
        '${formatNumber(number)} %',
      DurationValue(:final duration) => durationText(duration),
      BoolValue(:final value) => value ? 'Vrai' : 'Faux',
      final cell => cellInputText(cell),
    };

/// [period] written as its Event cell displays it: `04/12/2026 – 06/12/2026`,
/// `08/12/2026 09:00 – 11:00`.
String formulaPeriodAsText(FormulaPeriod period) {
  DateTime moment(double days) => DateTime.fromMillisecondsSinceEpoch(
    (days * Duration.millisecondsPerDay).round(),
    isUtc: true,
  );
  final event = period.allDay
      ? EventValue.allDay(
          DateValue.fromDateTime(moment(period.start)),
          DateValue.fromDateTime(moment(period.end)),
        )
      : EventValue.timed(moment(period.start), moment(period.end));
  return cellInputText(event);
}
