import 'dart:math' as math;

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/row.dart';
import 'cell_input.dart';
import 'references.dart';

/// The values written in a row, as the service takes them.
typedef RowWrite = ({SheetRow row, Map<ColumnDef, CellValue?> values});

/// What the fill handle writes, as in a spreadsheet, when it stretches the
/// cells of [rows] × [columns] over [newRows], in the same columns, or over
/// [newColumns], in the same rows. All are in display order, and the new ones
/// lie after the selection, or before it when [before].
///
/// Each column, or each row, goes on with its values: see [filledValue]. Across
/// columns, a value is converted to the type of the column it lands in, and
/// left out when it makes no sense there; a series only runs across columns of
/// the same type. The cells of Formula columns are computed: they are neither
/// carried over nor written. The cells that already hold their new value are
/// left out. [rowPositionsOf] is as for [valueCarriedOver].
List<RowWrite> filledCells({
  required List<SheetRow> rows,
  required List<ColumnDef> columns,
  List<SheetRow> newRows = const [],
  List<ColumnDef> newColumns = const [],
  bool before = false,
  RowPositionsOf? rowPositionsOf,
}) {
  if (rows.isEmpty || columns.isEmpty) return const [];
  int offsetOf(int index, int newCount, int sourceCount) =>
      before ? index - newCount : sourceCount + index;
  final writes = <RowWrite>[];
  for (final (index, row) in newRows.indexed) {
    final offset = offsetOf(index, newRows.length, rows.length);
    final values = <ColumnDef, CellValue?>{
      for (final column in columns)
        if (column.type != ColumnType.formula)
          column: filledValue([
            for (final source in rows) source[column.id],
          ], offset),
    };
    values.removeWhere((column, value) => value == row[column.id]);
    if (values.isNotEmpty) writes.add((row: row, values: values));
  }
  if (newColumns.isEmpty) return writes;
  final first = columns.first;
  final sameTypes = columns.every(
    (column) =>
        column.type == first.type && column.quantityUnit == first.quantityUnit,
  );
  for (final row in rows) {
    final source = [for (final column in columns) row[column.id]];
    final values = <ColumnDef, CellValue?>{};
    for (final (index, target) in newColumns.indexed) {
      final offset = offsetOf(index, newColumns.length, columns.length);
      final from = columns[offset % columns.length];
      if (target.type == ColumnType.formula ||
          from.type == ColumnType.formula) {
        continue;
      }
      final value = sameTypes
          ? filledValue(source, offset)
          : source[offset % columns.length];
      if (valueCarriedOver(
            value,
            from: from,
            to: target,
            rowPositionsOf: rowPositionsOf,
          )
          case (:final value)) {
        if (value != row[target.id]) values[target] = value;
      }
    }
    if (values.isNotEmpty) writes.add((row: row, values: values));
  }
  return writes;
}

/// The value the fill handle gives to the cell [offset] places from the first
/// of [source] along the fill, negative before it. [source] are the values of
/// the selection along the fill, in display order.
///
/// They are repeated, unless they make a series, which goes on: numbers,
/// dates or durations with a constant step (1, 2 then 3, 4…), or a single
/// date, which goes on day by day.
CellValue? filledValue(List<CellValue?> source, int offset) {
  final series = _seriesOf(source);
  return series != null ? series(offset) : source[offset % source.length];
}

CellValue Function(int offset)? _seriesOf(List<CellValue?> source) {
  if (source case [DateValue(:final date)]) {
    return (offset) => DateValue.fromDateTime(date.add(Duration(days: offset)));
  }
  if (source.length < 2) return null;
  if (source.every((value) => value is NumberValue)) {
    final numbers = [
      for (final value in source) (value! as NumberValue).number,
    ];
    final step = numbers[1] - numbers[0];
    if (!_hasConstantStep(numbers, step)) return null;
    final decimals = math.min(numbers.map(_decimalsOf).reduce(math.max), 20);
    return (offset) =>
        NumberValue(_roundedTo(numbers.first + step * offset, decimals));
  }
  if (source.every((value) => value is DateValue)) {
    final days = [
      for (final value in source)
        (value! as DateValue).date.millisecondsSinceEpoch ~/
            Duration.millisecondsPerDay,
    ];
    final step = days[1] - days[0];
    if (!_hasConstantStep(days, step)) return null;
    final first = (source.first! as DateValue).date;
    return (offset) =>
        DateValue.fromDateTime(first.add(Duration(days: step * offset)));
  }
  if (source.every((value) => value is DurationValue)) {
    final micros = [
      for (final value in source)
        (value! as DurationValue).duration.inMicroseconds,
    ];
    final step = micros[1] - micros[0];
    if (!_hasConstantStep(micros, step)) return null;
    return (offset) =>
        DurationValue(Duration(microseconds: micros.first + step * offset));
  }
  return null;
}

bool _hasConstantStep(List<num> values, num step) {
  for (final (index, value) in values.indexed) {
    final expected = values.first + step * index;
    final tolerance = 1e-9 * math.max(1, value.abs());
    if ((value - expected).abs() > tolerance) return false;
  }
  return true;
}

/// Without it, a step of 0.1 would give 0.30000000000000004.
int _decimalsOf(double number) {
  // formatNumber writes the French decimal comma.
  final text = formatNumber(number);
  final decimalComma = text.indexOf(',');
  return decimalComma < 0 ? 0 : text.length - decimalComma - 1;
}

double _roundedTo(double number, int decimals) => number.abs() >= 1e21
    ? number
    : double.parse(number.toStringAsFixed(decimals));

/// [value], from a cell of [from], as it lands in a cell of [to]: `null` when
/// it makes no sense there. An empty cell carries over as empty.
///
/// A 1–n cell keeps the row the value shows first, in the order
/// [rowPositionsOf] gives.
({CellValue? value})? valueCarriedOver(
  CellValue? value, {
  required ColumnDef from,
  required ColumnDef to,
  RowPositionsOf? rowPositionsOf,
}) {
  if (value == null) return (value: null);
  if (to.type == ColumnType.reference || value is ReferenceValue) {
    // Rows of another sheet mean nothing there.
    if (value is! ReferenceValue ||
        to.type != ColumnType.reference ||
        to.reference?.targetSheetId != from.reference?.targetSheetId) {
      return null;
    }
    return to.reference?.cardinality == Cardinality.many
        ? (value: value)
        : (
            value: shownInOneToManyCell(
              value,
              to.reference?.targetSheetId,
              rowPositionsOf,
            ),
          );
  }
  // A number of a Quantity column is in its unit: 3 km land as 3000 m.
  if (value is NumberValue &&
      from.type == ColumnType.quantity &&
      to.type == ColumnType.quantity &&
      from.quantityUnit != to.quantityUnit) {
    final unit = from.quantityUnit;
    if (unit == null) return (value: value);
    final input = parseCellInput(
      to.type,
      '${formatNumber(value.number)} ${unit.symbol}',
      quantityUnit: to.quantityUnit,
    );
    return switch (input) {
      CellInputOk(:final value) => (value: value),
      CellInputRejected() => null,
    };
  }
  final converted = convertCellValue(
    value,
    to.type,
    sourceUnit: from.type == ColumnType.quantity ? from.quantityUnit : null,
    targetUnit: to.quantityUnit,
    sourceCategories: from.categories,
    targetCategories: to.categories,
  );
  return converted == null ? null : (value: converted);
}
