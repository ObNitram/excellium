import '../model/cell_value.dart';

/// [categories] followed by those of [values] that are not among them yet, in
/// the order they come.
///
/// A category is always one of those of its column
/// ([ColumnDef.options]): this is the list a column must hold once it is given
/// these values.
List<String> withCategoriesOf(
  List<String> categories,
  Iterable<CellValue?> values,
) {
  final result = <String>[];
  final seen = <String>{};
  void add(String category) {
    final trimmed = category.trim();
    if (trimmed.isNotEmpty && seen.add(trimmed)) result.add(trimmed);
  }

  categories.forEach(add);
  for (final value in values) {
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
