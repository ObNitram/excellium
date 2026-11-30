import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/row.dart';

/// Ordered: first the categories defined on the column, then those found only
/// in cells, in order of appearance.
List<String> categoriesOf(ColumnDef column, Iterable<SheetRow> rows) {
  final result = <String>[];
  final seen = <String>{};
  void add(String category) {
    final trimmed = category.trim();
    if (trimmed.isNotEmpty && seen.add(trimmed)) result.add(trimmed);
  }

  column.options.forEach(add);
  for (final row in rows) {
    final value = row[column.id];
    if (value is CategoryValue) value.categories.forEach(add);
  }
  return result;
}

/// In a single-category column, picking another category replaces the previous
/// one, and picking the same one again empties the cell.
CellValue? toggleCategory(
  CellValue? current,
  String category, {
  required bool multiple,
}) {
  final existing = current is CategoryValue
      ? current.categories
      : const <String>[];
  if (!multiple) {
    return existing.length == 1 && existing.single == category
        ? null
        : CategoryValue.single(category);
  }
  final next = existing.contains(category)
      ? [
          for (final c in existing)
            if (c != category) c,
        ]
      : [...existing, category];
  return next.isEmpty ? null : CategoryValue(next);
}
