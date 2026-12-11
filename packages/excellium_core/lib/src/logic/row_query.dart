import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/query.dart';
import '../model/row.dart';
import 'categories.dart';
import 'references.dart';

typedef ReferenceLabel = String Function(RowId rowId);

/// The value a Formula column shows on a row, as a cell of the type of its
/// result (see `SheetFormulas.cellAt`).
typedef ComputedValue = CellValue? Function(SheetRow row, ColumnDef column);

/// The original `position` of the rows is kept. As soon as a filter is active,
/// entirely empty rows are hidden. Empty cells of the sorted column come last,
/// whatever the sort direction.
///
/// A Formula column has no cells: [computed] provides its values, which are
/// sorted and filtered as those of a column of the type of its result.
///
/// A Reference column is sorted on the labels [referenceLabel] gives its rows,
/// in the order of their sheet, which [referencedRowPositions] gives.
List<SheetRow> applyRowQuery(
  List<SheetRow> rows,
  List<ColumnDef> columns,
  RowQuery query, {
  ReferenceLabel? referenceLabel,
  Map<RowId, int> referencedRowPositions = const {},
  ComputedValue? computed,
}) {
  CellValue? valueOf(SheetRow row, ColumnDef column) =>
      column.type == ColumnType.formula
      ? computed?.call(row, column)
      : row[column.id];

  final byId = {for (final column in columns) column.id: column};
  final filters = [
    for (final entry in query.activeFilters.entries)
      if (byId[entry.key] case final column?) (column, entry.value),
  ];

  var result = rows.sortedBy<num>((row) => row.position);

  if (filters.isNotEmpty) {
    result = [
      for (final row in result)
        if (!row.isEmpty &&
            filters.every((f) => _matches(valueOf(row, f.$1), f.$1, f.$2)))
          row,
    ];
  }

  final sort = query.sort;
  final sortColumn = sort == null ? null : byId[sort.columnId];
  if (sort == null || sortColumn == null) return result;

  final withKey = <(SheetRow, Comparable<Object>)>[];
  final withoutKey = <SheetRow>[];
  final categoriesById = sortColumn.categoriesById;
  for (final row in result) {
    final key = _sortKey(
      valueOf(row, sortColumn),
      sortColumn,
      row,
      referenceLabel,
      referencedRowPositions,
      categoriesById,
    );
    if (key == null) {
      withoutKey.add(row);
    } else {
      withKey.add((row, key));
    }
  }
  final direction = sort.ascending ? 1 : -1;
  withKey.sort((a, b) {
    final byKey = a.$2.compareTo(b.$2) * direction;
    return byKey != 0 ? byKey : a.$1.position.compareTo(b.$1.position);
  });
  return [for (final entry in withKey) entry.$1, ...withoutKey];
}

bool _matches(CellValue? value, ColumnDef column, FilterSpec filter) {
  switch (filter) {
    case TextContains(:final query):
      return value is TextValue &&
          value.text.toLowerCase().contains(query.trim().toLowerCase());

    case NumberRange(:final min, :final max):
      if (value is! NumberValue) return false;
      return (min == null || value.number >= min) &&
          (max == null || value.number <= max);

    case DateRange(:final from, :final to):
      // An event is kept if it overlaps the range, even partly.
      final (firstDay, lastDay) = switch (value) {
        DateValue() => (value, value),
        EventValue(:final firstDay, :final lastDay) => (firstDay, lastDay),
        _ => (null, null),
      };
      if (firstDay == null || lastDay == null) return false;
      return (from == null || !lastDay.date.isBefore(from.date)) &&
          (to == null || !firstDay.date.isAfter(to.date));

    case DurationRange(:final min, :final max):
      if (value is! DurationValue) return false;
      return (min == null || value.duration >= min) &&
          (max == null || value.duration <= max);

    case CategoryAnyOf(:final categoryIds):
      return value is CategoryValue &&
          value.categoryIds.any(categoryIds.contains);

    case BoolIs(value: final expected):
      final actual = value is BoolValue && value.value;
      return actual == expected;

    case ReferenceAnyOf(:final rowIds):
      return value is ReferenceValue && value.rowIds.any(rowIds.contains);
  }
}

/// Every key of a given column has the same type: a lowercased text or a
/// number.
Comparable<Object>? _sortKey(
  CellValue? value,
  ColumnDef column,
  SheetRow row,
  ReferenceLabel? referenceLabel,
  Map<RowId, int> referencedRowPositions,
  Map<String, Category> categoriesById,
) {
  // An unchecked box is a real value on a row that has data: it must not be
  // sent to the end with the empty cells.
  if (column.type == ColumnType.boolean) {
    if (row.isEmpty) return null;
    return (value is BoolValue && value.value) ? 1 : 0;
  }
  return switch (value) {
    null => null,
    TextValue(:final text) => text.toLowerCase(),
    NumberValue(:final number) => number,
    DateValue(:final date) => date.millisecondsSinceEpoch,
    EventValue(:final start) => start.millisecondsSinceEpoch,
    DurationValue(:final duration) => duration.inMicroseconds,
    // Only what a deleted category left: like an empty cell.
    CategoryValue() => switch (categoryNamesAmong(categoriesById, value)) {
      [] => null,
      final names => names.join(', ').toLowerCase(),
    },
    BoolValue(:final value) => value ? 1 : 0,
    ReferenceValue(:final rowIds) =>
      rowIdsInSheetOrder(rowIds, referencedRowPositions)
          .map((id) => referenceLabel?.call(id) ?? id.value)
          .join(', ')
          .toLowerCase(),
  };
}
