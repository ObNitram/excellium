import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';
import 'cell_input.dart';

/// The content of the first column, or "Ligne N" when it is empty.
String rowLabel(SheetRow row, List<ColumnDef> columns) {
  final first = columns.isEmpty ? null : columns.first;
  final text = first == null ? '' : plainText(row[first.id], first);
  return text.isEmpty ? 'Ligne ${row.position + 1}' : text;
}

/// [rowIds] in the order of the rows of their sheet: [positionOf] gives the
/// position of each of them. Those deleted since come last.
List<RowId> rowIdsInSheetOrder(
  Iterable<RowId> rowIds,
  Map<RowId, int> positionOf,
) => rowIds.sortedBy<num>((id) => positionOf[id] ?? double.infinity);

/// The position of each row of the sheet [sheetId] (see [rowIdsInSheetOrder]).
typedef RowPositionsOf = Map<RowId, int> Function(SheetId sheetId);

/// [value] as a 1–n cell of a column pointing to [targetSheetId] holds it: the
/// row such a cell shows, the first in the order of its sheet.
ReferenceValue shownInOneToManyCell(
  ReferenceValue value,
  SheetId? targetSheetId,
  RowPositionsOf? rowPositionsOf,
) => value.rowIds.length < 2
    ? value
    : ReferenceValue(
        rowIdsInSheetOrder(
          value.rowIds,
          targetSheetId == null
              ? const {}
              : rowPositionsOf?.call(targetSheetId) ?? const {},
        ).take(1),
      );

/// [value] is a cell of [column], which names the categories it holds. A
/// reference has no text of its own: its label lives in the linked sheet.
String plainText(CellValue? value, ColumnDef column) => switch (value) {
  null => '',
  ReferenceValue() => '',
  BoolValue(:final value) => value ? 'Vrai' : 'Faux',
  _ => cellInputText(value, categories: column.categories),
};

/// When [searchColumnIds] is empty or names no existing column, the search uses
/// the first column. A row with no content in the searched columns is never
/// offered.
List<SheetRow> searchRows(
  List<SheetRow> rows,
  List<ColumnDef> columns, {
  required List<ColumnId> searchColumnIds,
  required String query,
  int limit = 8,
}) {
  final known = {for (final column in columns) column.id: column};
  var searched = [for (final id in searchColumnIds) ?known[id]];
  if (searched.isEmpty && columns.isNotEmpty) searched = [columns.first];

  final needle = query.trim().toLowerCase();
  final result = <SheetRow>[];
  for (final row in rows) {
    final texts = [
      for (final column in searched) plainText(row[column.id], column),
    ];
    if (texts.every((text) => text.isEmpty)) continue;
    if (needle.isNotEmpty &&
        !texts.any((text) => text.toLowerCase().contains(needle))) {
      continue;
    }
    result.add(row);
    if (result.length >= limit) break;
  }
  return result;
}

/// In 1–n, picking the row the cell shows, the first of [current] in the order
/// [referencedRowPositions] gives, empties it.
CellValue? toggleReference(
  CellValue? current,
  RowId rowId, {
  required Cardinality cardinality,
  Map<RowId, int> referencedRowPositions = const {},
}) {
  final existing = current is ReferenceValue ? current.rowIds : const <RowId>[];
  if (cardinality == Cardinality.one) {
    final shown = rowIdsInSheetOrder(
      existing,
      referencedRowPositions,
    ).firstOrNull;
    return shown == rowId ? null : ReferenceValue([rowId]);
  }
  final next = existing.contains(rowId)
      ? [
          for (final id in existing)
            if (id != rowId) id,
        ]
      : [...existing, rowId];
  return next.isEmpty ? null : ReferenceValue(next);
}
