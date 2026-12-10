import 'package:meta/meta.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';

bool canGroupBy(ColumnType type) =>
    type == ColumnType.singleCategory ||
    type == ColumnType.multiCategory ||
    type == ColumnType.reference;

@immutable
final class RowGroup {
  const RowGroup({this.categoryId, this.reference, required this.rows});

  /// Only set for a Category column: see [Category.id].
  final String? categoryId;

  /// Only set for a Reference column.
  final RowId? reference;

  /// In view order.
  final List<SheetRow> rows;

  bool get hasNoValue => categoryId == null && reference == null;

  /// What the grouping column gives a color by (see [ColumnDef.pillColors]);
  /// `null` for the group without a value.
  String? get pillKey => categoryId ?? reference?.value;

  /// Unique only within the grouping column.
  String get key => categoryId != null
      ? 'c:$categoryId'
      : reference != null
      ? 'r:${reference!.value}'
      : '';

  CellValue? valueFor(ColumnDef column) {
    if (categoryId case final id?) return CategoryValue.single(id);
    if (reference case final id?) return ReferenceValue([id]);
    return null;
  }
}

/// - [shown]: the rows of the view, already filtered and sorted; entirely empty
///   rows are ignored.
/// - [all]: every row of the sheet, used to find the rows a Reference column
///   cites.
/// - [referenceOrder]: the row order of the linked sheet, which sets the group
///   order of a Reference column.
/// - [hideEmpty]: meant for when a filter is active.
///
/// A row with several values (multiple categories, n–n relation) appears in
/// each of its groups. Rows without a value form a last group, and so do those
/// that only hold what a deleted category left. Groups follow the category
/// order of the column, or the row order of the linked sheet.
List<RowGroup> groupRows({
  required ColumnDef column,
  required List<SheetRow> shown,
  required List<SheetRow> all,
  List<RowId> referenceOrder = const [],
  bool hideEmpty = false,
}) {
  if (!canGroupBy(column.type)) return const [];
  final rows = [
    for (final row in shown)
      if (!row.isEmpty) row,
  ];
  final groups = <RowGroup>[];
  final List<SheetRow> none;

  if (column.type == ColumnType.reference) {
    // In order of appearance.
    final found = <RowId>{};
    for (final row in all) {
      if (row[column.id] case ReferenceValue(:final rowIds)) {
        found.addAll(rowIds);
      }
    }
    final rank = {for (final (index, id) in referenceOrder.indexed) id: index};
    // References to rows that no longer exist stay at the end, in their order
    // of appearance.
    final ordered = [
      ...found.where(rank.containsKey).toList()
        ..sort((a, b) => rank[a]!.compareTo(rank[b]!)),
      ...found.where((id) => !rank.containsKey(id)),
    ];
    final rowsById = _rowsByKey(rows, column, ordered, (value) {
      return value is ReferenceValue ? value.rowIds : const <RowId>[];
    });
    for (final id in ordered) {
      final members = rowsById[id]!;
      if (members.isEmpty && hideEmpty) continue;
      groups.add(RowGroup(reference: id, rows: members));
    }
    none = [
      for (final row in rows)
        if (row[column.id] == null) row,
    ];
  } else {
    final categoryIds = [for (final category in column.categories) category.id];
    final rowsByCategory = _rowsByKey(rows, column, categoryIds, (value) {
      return value is CategoryValue ? value.categoryIds : const <String>[];
    });
    for (final id in categoryIds) {
      final members = rowsByCategory[id]!;
      if (members.isEmpty && hideEmpty) continue;
      groups.add(RowGroup(categoryId: id, rows: members));
    }
    none = [
      for (final row in rows)
        if (switch (row[column.id]) {
          CategoryValue(categoryIds: final held) => !held.any(
            rowsByCategory.containsKey,
          ),
          _ => true,
        })
          row,
    ];
  }

  if (none.isNotEmpty) groups.add(RowGroup(rows: none));
  return groups;
}

/// The rows of each key, in the order of [rows], in a single pass: a row
/// whose cell cites a key twice is listed once. Keys outside [keys] are
/// ignored.
Map<K, List<SheetRow>> _rowsByKey<K>(
  List<SheetRow> rows,
  ColumnDef column,
  Iterable<K> keys,
  Iterable<K> Function(CellValue? value) keysOf,
) {
  final rowsByKey = {for (final key in keys) key: <SheetRow>[]};
  for (final row in rows) {
    for (final key in keysOf(row[column.id])) {
      final members = rowsByKey[key];
      if (members != null &&
          (members.isEmpty || !identical(members.last, row))) {
        members.add(row);
      }
    }
  }
  return rowsByKey;
}

/// The value of [column] once its row leaves the group [from] for [to]: the
/// category or the linked row of [from] is replaced with that of [to], in its
/// place; the other ones of a multiple category or of an n–n relation stay.
/// Leaving the group without value adds that of [to]; joining it removes that
/// of [from].
CellValue? valueInGroup(
  CellValue? value,
  ColumnDef column, {
  required RowGroup from,
  required RowGroup to,
}) {
  if (from.key == to.key) return value;
  switch (column.type) {
    case ColumnType.singleCategory:
      return to.valueFor(column);
    case ColumnType.multiCategory:
      final categoryIds = _replaced(
        value is CategoryValue ? value.categoryIds : const <String>[],
        from.categoryId,
        to.categoryId,
      );
      return categoryIds.isEmpty ? null : CategoryValue(categoryIds);
    case ColumnType.reference:
      if (column.reference?.cardinality != Cardinality.many) {
        return to.valueFor(column);
      }
      final rowIds = _replaced(
        value is ReferenceValue ? value.rowIds : const <RowId>[],
        from.reference,
        to.reference,
      );
      return rowIds.isEmpty ? null : ReferenceValue(rowIds);
    default:
      return value;
  }
}

List<T> _replaced<T>(List<T> values, T? left, T? joined) {
  final result = [...values];
  final index = left == null ? -1 : result.indexOf(left);
  if (joined == null || result.contains(joined)) {
    if (index >= 0) result.removeAt(index);
  } else if (index >= 0) {
    result[index] = joined;
  } else {
    result.add(joined);
  }
  return result;
}
