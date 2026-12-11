import 'dart:math' as math;

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/row.dart';
import 'cell_input.dart';
import 'clipboard_table.dart';
import 'fill.dart';
import 'references.dart';

/// A cell a paste brings.
sealed class PastedCell {
  const PastedCell();
}

/// Read from the clipboard as another application wrote it: a text to read as
/// an input, in the column where it lands.
final class PastedText extends PastedCell {
  const PastedText(this.cell);

  final ClipboardCell cell;
}

/// Copied in this application: its exact value, with the column it comes
/// from, which tells how to convert it (the unit of a quantity, the sheet of
/// a reference).
final class PastedValue extends PastedCell {
  const PastedValue(this.value, {required this.from, required this.shownText});

  final CellValue? value;
  final ColumnDef from;

  /// As its cell showed it: what lands where [value] makes no sense, like the
  /// labels of a reference in a Text column.
  final String shownText;
}

/// What a paste writes, and what it leaves out.
typedef Paste = ({
  /// In the rows the grid shows.
  List<RowWrite> writes,

  /// The values of the rows to add at the end of the sheet: the table goes
  /// past the last row shown.
  List<Map<ColumnDef, CellValue>> addedRows,

  /// The size of the pasted rectangle, among the rows and columns shown.
  int shownRowCount,
  int shownColumnCount,

  /// The cells whose value makes no sense in the column where it lands: they
  /// are left as they are.
  int unreadCellCount,

  /// The columns of the table that would land past the last column shown.
  int columnsLeftOutCount,
});

/// What pasting [table] writes, as in a spreadsheet, from the first of [rows]
/// and the first of [columns]: the rows and the columns the grid shows from
/// the top left cell of the selection on, in display order.
///
/// The table is pasted once, whatever the selection, unless the selection of
/// [selectedRowCount] × [selectedColumnCount] cells holds it a whole number of
/// times: it then fills the selection, as a single cell does.
///
/// Each cell lands as [pastedValueIn] says. The cells of Formula columns are
/// computed: nothing is written there. The cells that already hold their new
/// value are left out.
Paste pastedCells({
  required List<List<PastedCell>> table,
  required List<SheetRow> rows,
  required List<ColumnDef> columns,
  int selectedRowCount = 1,
  int selectedColumnCount = 1,
  RowPositionsOf? rowPositionsOf,
}) {
  final tableRowCount = table.length;
  final tableColumnCount = table.fold(
    0,
    (widest, row) => math.max(widest, row.length),
  );
  if (tableRowCount == 0 ||
      tableColumnCount == 0 ||
      rows.isEmpty ||
      columns.isEmpty) {
    return (
      writes: const [],
      addedRows: const [],
      shownRowCount: 0,
      shownColumnCount: 0,
      unreadCellCount: 0,
      columnsLeftOutCount: 0,
    );
  }
  final fillsSelection =
      selectedRowCount % tableRowCount == 0 &&
      selectedColumnCount % tableColumnCount == 0;
  final pastedRowCount = fillsSelection ? selectedRowCount : tableRowCount;
  final pastedColumnCount = fillsSelection
      ? selectedColumnCount
      : tableColumnCount;
  final reachedColumns = columns.take(pastedColumnCount).toList();

  var unreadCellCount = 0;
  Map<ColumnDef, CellValue?> valuesOfPastedRow(int pastedRowIndex) {
    final tableRow = table[pastedRowIndex % tableRowCount];
    final values = <ColumnDef, CellValue?>{};
    for (final (index, column) in reachedColumns.indexed) {
      if (column.type == ColumnType.formula) continue;
      final tableColumnIndex = index % tableColumnCount;
      final landed = pastedValueIn(
        // A row shorter than the table ends with empty cells.
        tableColumnIndex < tableRow.length
            ? tableRow[tableColumnIndex]
            : const PastedText(ClipboardCell.empty),
        column,
        rowPositionsOf: rowPositionsOf,
      );
      if (landed == null) {
        unreadCellCount++;
      } else {
        values[column] = landed.value;
      }
    }
    return values;
  }

  final writes = <RowWrite>[];
  final addedRows = <Map<ColumnDef, CellValue>>[];
  for (var index = 0; index < pastedRowCount; index++) {
    final values = valuesOfPastedRow(index);
    if (index < rows.length) {
      final row = rows[index];
      values.removeWhere((column, value) => value == row[column.id]);
      if (values.isNotEmpty) writes.add((row: row, values: values));
    } else {
      addedRows.add({
        for (final MapEntry(key: column, :value) in values.entries)
          column: ?value,
      });
    }
  }
  // Empty rows in the middle of the table keep the next ones in their place;
  // at its end, they would add nothing.
  while (addedRows.isNotEmpty && addedRows.last.isEmpty) {
    addedRows.removeLast();
  }
  return (
    writes: writes,
    addedRows: addedRows,
    shownRowCount: math.min(pastedRowCount, rows.length),
    shownColumnCount: reachedColumns.length,
    unreadCellCount: unreadCellCount,
    columnsLeftOutCount: pastedColumnCount - reachedColumns.length,
  );
}

/// [cell] as it lands in a cell of [column]: `null` when it makes no sense
/// there. An empty cell lands as empty.
///
/// A [PastedValue] is converted as the fill handle does (see
/// [valueCarriedOver], which [rowPositionsOf] is for), or else read as the
/// text its cell showed. A [PastedText] is read like an input typed in the
/// column (see [parseCellInput]), except in a Number or Percent column when the
/// clipboard gives the number behind the text: `1,234.50` then reads right
/// whatever the language of the spreadsheet it comes from.
({CellValue? value})? pastedValueIn(
  PastedCell cell,
  ColumnDef column, {
  RowPositionsOf? rowPositionsOf,
}) => switch (cell) {
  PastedValue(:final value, :final from, :final shownText) =>
    valueCarriedOver(
          value,
          from: from,
          to: column,
          rowPositionsOf: rowPositionsOf,
        ) ??
        _readIn(ClipboardCell(shownText), column),
  PastedText(:final cell) => _readIn(cell, column),
};

({CellValue? value})? _readIn(ClipboardCell cell, ColumnDef column) {
  final text = cell.text.trim();
  if (text.isEmpty) return (value: null);
  final isNumeric =
      column.type == ColumnType.number || column.type == ColumnType.percent;
  if (cell.number case final number? when isNumeric) {
    // A spreadsheet keeps 50 % as 0.5, a Percent column as 50.
    final inPoints = column.type == ColumnType.percent && text.contains('%');
    return (
      value: NumberValue(inPoints ? _withoutBinaryNoise(number * 100) : number),
    );
  }
  final input = parseCellInput(
    column.type,
    isNumeric ? _withoutCurrencyNorThousands(text) : text,
    quantityUnit: column.quantityUnit,
    categories: column.categories,
  );
  return switch (input) {
    CellInputOk(:final value) => (value: value),
    CellInputRejected() => null,
  };
}

/// 0.07 × 100 gives 7.000000000000001.
double _withoutBinaryNoise(double number) =>
    double.parse(number.toStringAsPrecision(15));

/// `1 234,50 €` and `$1,234.50` as the input of a number reads them. When a
/// number has both a comma and a point, the last one starts its decimals, and
/// the other one separates its thousands.
String _withoutCurrencyNorThousands(String text) {
  final number = text.replaceAll(_currencySymbol, '').trim();
  final lastComma = number.lastIndexOf(',');
  final lastPoint = number.lastIndexOf('.');
  if (lastComma < 0 || lastPoint < 0) return number;
  return number.replaceAll(lastComma < lastPoint ? ',' : '.', '');
}

final _currencySymbol = RegExp(r'[€$£¥]');
