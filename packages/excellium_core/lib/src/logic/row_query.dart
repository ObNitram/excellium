import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/query.dart';
import '../model/row.dart';

typedef ReferenceLabel = String Function(RowId rowId);

typedef ComputedValue = double? Function(SheetRow row, ColumnDef column);

/// The original `position` of the rows is kept. As soon as a filter is active,
/// entirely empty rows are hidden. Empty cells of the sorted column come last,
/// whatever the sort direction.
///
/// A Formula column has no cells: [computed] provides its values, which are
/// sorted and filtered as numbers.
List<SheetRow> applyRowQuery(
  List<SheetRow> rows,
  List<ColumnDef> columns,
  RowQuery query, {
  ReferenceLabel? referenceLabel,
  ComputedValue? computed,
}) {
  CellValue? valueOf(SheetRow row, ColumnDef column) {
    if (column.type != ColumnType.formula) return row[column.id];
    final number = computed?.call(row, column);
    return number == null ? null : NumberValue(number);
  }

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
  for (final row in result) {
    final key = _sortKey(
      valueOf(row, sortColumn),
      sortColumn,
      row,
      referenceLabel,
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

    case CategoryAnyOf(:final categories):
      return value is CategoryValue &&
          value.categories.any(categories.contains);

    case BoolIs(value: final expected):
      final actual = value is BoolValue && value.value;
      return actual == expected;

    case ReferenceAnyOf(:final rowIds):
      return value is ReferenceValue && value.rowIds.any(rowIds.contains);
  }
}

Comparable<Object>? _sortKey(
  CellValue? value,
  ColumnDef column,
  SheetRow row,
  ReferenceLabel? referenceLabel,
) {
  // An unchecked box is a real value on a row that has data: it must not be
  // sent to the end with the empty cells.
  if (column.type == ColumnType.boolean) {
    if (row.isEmpty) return null;
    return _Key<num>((value is BoolValue && value.value) ? 1 : 0);
  }
  return switch (value) {
    null => null,
    TextValue(:final text) => _Key<String>(text.toLowerCase()),
    NumberValue(:final number) => _Key<num>(number),
    DateValue(:final date) => _Key<num>(date.millisecondsSinceEpoch),
    EventValue(:final start) => _Key<num>(start.millisecondsSinceEpoch),
    DurationValue(:final duration) => _Key<num>(duration.inMicroseconds),
    CategoryValue(:final categories) => _Key<String>(
      categories.join(', ').toLowerCase(),
    ),
    BoolValue(:final value) => _Key<num>(value ? 1 : 0),
    ReferenceValue(:final rowIds) => _Key<String>(
      rowIds
          .map((id) => referenceLabel?.call(id) ?? id.value)
          .join(', ')
          .toLowerCase(),
    ),
  };
}

/// Every key of a given column must have the same type.
final class _Key<T extends Comparable<Object>> implements Comparable<Object> {
  const _Key(this.value);

  final T value;

  @override
  int compareTo(Object other) => value.compareTo((other as _Key<T>).value);
}
