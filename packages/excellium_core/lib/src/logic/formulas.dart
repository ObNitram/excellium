import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../ports/formula.dart';
import 'categories.dart';
import 'cell_input.dart';
import 'duration_text.dart';
import 'formula_paths.dart';
import 'references.dart';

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
/// The rest of the workbook, as the formulas of a sheet see it: every sheet,
/// and the columns and rows of those that its Reference columns reach, one way
/// or the other (`Responsable.Salaire`, `Tâches.Budget`).
final class LinkedSheets {
  const LinkedSheets({
    this.sheets = const [],
    this.columns = const {},
    this.rows = const {},
  });

  static const none = LinkedSheets();

  final List<Sheet> sheets;
  final Map<SheetId, List<ColumnDef>> columns;
  final Map<SheetId, List<SheetRow>> rows;

  /// [sheetId] and the sheets its formulas may read: those linked to it by a
  /// Reference column, one way or the other, then those linked to them, and
  /// so on. [columns] holds the columns of every sheet.
  static Set<SheetId> reachableFrom(
    SheetId sheetId,
    Map<SheetId, List<ColumnDef>> columns,
  ) {
    SheetId? targetOf(ColumnDef column) => column.type == ColumnType.reference
        ? column.reference?.targetSheetId
        : null;
    final reached = {sheetId};
    final toVisit = [sheetId];
    while (toVisit.isNotEmpty) {
      final current = toVisit.removeLast();
      final neighbours = {
        for (final column in columns[current] ?? const <ColumnDef>[])
          ?targetOf(column),
        for (final MapEntry(key: other, value: otherColumns) in columns.entries)
          if (otherColumns.any((column) => targetOf(column) == current)) other,
      };
      for (final next in neighbours) {
        if (reached.add(next)) toVisit.add(next);
      }
    }
    return reached;
  }
}

final class SheetFormulas {
  SheetFormulas({
    required this.engine,
    required this.columns,
    required List<SheetRow> rows,
    required this.now,
    this.onTimeOfDayRead,
    this.linkedSheets = LinkedSheets.none,
  }) : _nonEmptyRows = [
         for (final row in rows)
           if (!row.isEmpty) row,
       ],
       _sheets = {} {
    if (_sheetId case final sheetId?) _sheets[sheetId] = this;
  }

  /// Those of another sheet of [owner]'s workbook, computed with it.
  SheetFormulas._linked(SheetFormulas owner, SheetId sheetId)
    : engine = owner.engine,
      columns = owner.linkedSheets.columns[sheetId] ?? const [],
      _nonEmptyRows = [
        for (final row
            in owner.linkedSheets.rows[sheetId] ?? const <SheetRow>[])
          if (!row.isEmpty) row,
      ],
      now = owner.now,
      onTimeOfDayRead = owner.onTimeOfDayRead,
      linkedSheets = owner.linkedSheets,
      _sheets = owner._sheets;

  final FormulaEngine engine;
  final List<ColumnDef> columns;
  final List<SheetRow> _nonEmptyRows;

  /// What the formulas may read beyond this sheet; nothing by default.
  final LinkedSheets linkedSheets;

  /// The formulas of every sheet computed together, this one included: a
  /// Formula column of another sheet read through a link is computed once,
  /// and a loop across sheets is found like a loop within one.
  final Map<SheetId, SheetFormulas> _sheets;

  /// What `Aujourdhui()` and `Maintenant()` give, read once: every formula of
  /// the sheet sees the same moment.
  final DateTime now;

  /// Called whenever a formula reads the time of [now] (`Maintenant()`), so
  /// that the sheet can be computed again at the next minute.
  final void Function()? onTimeOfDayRead;

  final Map<ColumnId, FormulaColumnValues> _cache = {};
  final Set<ColumnId> _resolving = {};

  List<FormulaFunctionInfo> get functions => engine.functions;

  SheetId? get _sheetId => columns.firstOrNull?.sheetId;

  SheetFormulas _formulasOf(SheetId sheetId) =>
      _sheets[sheetId] ??= SheetFormulas._linked(this, sheetId);

  List<ColumnDef> _columnsOf(SheetId sheetId) =>
      sheetId == _sheetId ? columns : linkedSheets.columns[sheetId] ?? const [];

  /// The labels of the rows of [sheetId], as a Reference column shows them;
  /// `null` when that sheet is not known.
  Map<RowId, String>? _labelsOfTheRowsOf(SheetId? sheetId) =>
      sheetId == null ||
          (sheetId != _sheetId && !linkedSheets.columns.containsKey(sheetId))
      ? null
      : _formulasOf(sheetId)._labels;

  late final Map<RowId, String> _labels = {
    for (final row in _nonEmptyRows) row.id: rowLabel(row, columns),
  };

  late final Map<RowId, SheetRow> _rowById = {
    for (final row in _nonEmptyRows) row.id: row,
  };

  late final Map<RowId, int> _positionOf = {
    for (final (position, row) in _nonEmptyRows.indexed) row.id: position,
  };

  final Map<ColumnId, Map<RowId, List<SheetRow>>> _pointingThrough = {};

  /// The rows of this sheet linked from [rows] by their [reference] column, in
  /// the order of this sheet.
  List<SheetRow> _rowsLinkedFrom(List<SheetRow> rows, ColumnDef reference) {
    final linked = _distinct([
      for (final row in rows)
        if (row[reference.id] case ReferenceValue(:final rowIds))
          for (final rowId in rowIds) ?_rowById[rowId],
    ]);
    return linked.length < 2
        ? linked
        : linked.sortedBy<num>((row) => _positionOf[row.id]!);
  }

  /// For each row of the sheet [via] points to, the rows of this sheet that
  /// point to it, in their order.
  Map<RowId, List<SheetRow>> _rowsPointingThrough(ColumnDef via) =>
      _pointingThrough.putIfAbsent(via.id, () {
        final pointing = <RowId, List<SheetRow>>{};
        for (final row in _nonEmptyRows) {
          if (row[via.id] case ReferenceValue(:final rowIds)) {
            for (final rowId in rowIds) {
              (pointing[rowId] ??= []).add(row);
            }
          }
        }
        return pointing;
      });

  /// The columns a formula of this sheet may write after [path] and a dot
  /// (see [columnsAfterFormulaPath]).
  List<ColumnDef>? columnsAfterPath(List<String> path) {
    final sheetId = _sheetId;
    if (sheetId == null) return null;
    return columnsAfterFormulaPath(
      path,
      from: sheetId,
      sheets: linkedSheets.sheets,
      columnsOf: _columnsOf,
    );
  }

  /// [path] read from [rows] of this sheet (see `FormulaScope.linked`).
  FormulaOperand? _linked(List<String> path, List<SheetRow> rows) {
    final sheetId = _sheetId;
    if (sheetId == null) return null;
    final (:steps, :error) = resolveFormulaPath(
      path,
      from: sheetId,
      sheets: linkedSheets.sheets,
      columnsOf: _columnsOf,
    );
    if (error != null) {
      return error.code == FormulaErrorCode.unknownColumn
          ? null
          : FormulaUnresolved(error);
    }
    var reachedSheet = this;
    var reached = [
      for (final row in rows) [row],
    ];
    var atMostOne = true;
    ColumnDef? valuesColumn;
    for (final (index, step) in steps.indexed) {
      switch (step) {
        case FormulaColumnStep(:final column) when index == steps.length - 1:
          valuesColumn = column;
        case FormulaColumnStep(:final column):
          final target = _formulasOf(column.reference!.targetSheetId!);
          reached = [
            for (final from in reached) target._rowsLinkedFrom(from, column),
          ];
          atMostOne =
              atMostOne && column.reference!.cardinality == Cardinality.one;
          reachedSheet = target;
        case FormulaLinkingSheetStep(:final sheet, :final via):
          final source = _formulasOf(sheet.id);
          final pointing = source._rowsPointingThrough(via);
          reached = [
            for (final from in reached)
              _distinct([for (final row in from) ...?pointing[row.id]]),
          ];
          atMostOne = false;
          reachedSheet = source;
      }
    }
    final name = path.join('.');
    final linkedRows = reachedSheet._nonEmptyRows;
    final positionOf = reachedSheet._positionOf;
    return FormulaLinks(
      [
        for (final rowsOfOne in reached)
          [for (final row in rowsOfOne) positionOf[row.id]!],
      ],
      valuesColumn == null
          ? FormulaTexts([
              for (final row in linkedRows) reachedSheet._labels[row.id],
            ], name: name)
          : reachedSheet._columnOperand(valuesColumn, linkedRows),
      atMostOne: atMostOne,
      name: name,
    );
  }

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
    final column = columnCitedAs(name, columns);
    return column == null ? null : _columnOperand(column, rows);
  }

  FormulaOperand _columnOperand(ColumnDef column, List<SheetRow> rows) {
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
        final categoriesById = column.categoriesById;
        return FormulaTexts([
          for (final row in rows)
            switch (row[id]) {
              TextValue(:final text) when text.isNotEmpty => text,
              final CategoryValue value => categoryNamesAmong(
                categoriesById,
                value,
              ).firstOrNull,
              _ => null,
            },
        ], name: column.label);

      case ColumnType.multiCategory:
        final categoriesById = column.categoriesById;
        final names = [
          for (final row in rows) categoryNamesAmong(categoriesById, row[id]),
        ];
        return FormulaLabels(
          [for (final held in names) held.isNotEmpty],
          name: column.label,
          elements: names,
        );

      case ColumnType.reference:
        final target = column.reference?.targetSheetId;
        final labels = _labelsOfTheRowsOf(target);
        final positionOf = labels == null
            ? const <RowId, int>{}
            : _formulasOf(target!)._positionOf;
        return FormulaLabels(
          [for (final row in rows) row[id] != null],
          name: column.label,
          elements: labels == null
              ? null
              : [
                  for (final row in rows)
                    switch (row[id]) {
                      ReferenceValue(:final rowIds) => [
                        for (final rowId in rowIdsInSheetOrder(
                          rowIds,
                          positionOf,
                        ))
                          ?labels[rowId],
                      ],
                      _ => const <String>[],
                    },
                ],
        );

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
  FormulaOperand? linked(List<String> path) =>
      _owner._linked(path, _nonEmptyRows);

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

/// [rows] without repetition, in their order.
List<SheetRow> _distinct(List<SheetRow> rows) {
  if (rows.length < 2) return rows;
  final seen = <RowId>{};
  return [
    for (final row in rows)
      if (seen.add(row.id)) row,
  ];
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
