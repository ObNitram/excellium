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
  const RowGroup({this.category, this.reference, required this.rows});

  /// Only set for a Category column.
  final String? category;

  /// Only set for a Reference column.
  final RowId? reference;

  /// In view order.
  final List<SheetRow> rows;

  bool get hasNoValue => category == null && reference == null;

  /// Unique only within the grouping column.
  String get key => category != null
      ? 'c:$category'
      : reference != null
      ? 'r:${reference!.value}'
      : '';

  CellValue? valueFor(ColumnDef column) {
    if (category case final name?) {
      return column.type == ColumnType.multiCategory
          ? CategoryValue([name])
          : CategoryValue.single(name);
    }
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
/// each of its groups. Rows without a value form a last group. Groups follow
/// the category order of the column, or the row order of the linked sheet.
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

  if (column.type == ColumnType.reference) {
    final found = <RowId>[];
    for (final row in all) {
      if (row[column.id] case ReferenceValue(:final rowIds)) {
        for (final id in rowIds) {
          if (!found.contains(id)) found.add(id);
        }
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
    for (final id in ordered) {
      final members = [
        for (final row in rows)
          if (row[column.id] case ReferenceValue(:final rowIds)
              when rowIds.contains(id))
            row,
      ];
      if (members.isEmpty && hideEmpty) continue;
      groups.add(RowGroup(reference: id, rows: members));
    }
  } else {
    for (final category in column.options) {
      final members = [
        for (final row in rows)
          if (row[column.id] case CategoryValue(:final categories)
              when categories.contains(category))
            row,
      ];
      if (members.isEmpty && hideEmpty) continue;
      groups.add(RowGroup(category: category, rows: members));
    }
  }

  final none = [
    for (final row in rows)
      if (row[column.id] == null) row,
  ];
  if (none.isNotEmpty) groups.add(RowGroup(rows: none));
  return groups;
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
      final categories = _replaced(
        value is CategoryValue ? value.categories : const <String>[],
        from.category,
        to.category,
      );
      return categories.isEmpty ? null : CategoryValue(categories);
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
