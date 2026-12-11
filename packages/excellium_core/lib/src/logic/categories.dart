import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';

extension CategoriesOfACell on ColumnDef {
  /// The categories [value] holds among those of this column, in the order of
  /// the column. The identifier a deleted category left in the cell is passed
  /// over.
  List<Category> categoriesOf(CellValue? value) =>
      _heldInColumnOrder(categoriesById, value);

  /// The names of [categoriesOf], then of the categories [value] names without
  /// this column defining them yet.
  List<String> categoryNamesOf(CellValue? value) =>
      categoryNamesAmong(categoriesById, value);
}

/// [CategoriesOfACell.categoryNamesOf] for the cells of a whole column:
/// [categoriesById] is [ColumnDef.categoriesById], built once, in the order of
/// the column.
List<String> categoryNamesAmong(
  Map<String, Category> categoriesById,
  CellValue? value,
) => value is! CategoryValue
    ? const []
    : [
        for (final category in _heldInColumnOrder(categoriesById, value))
          category.name,
        ...value.namesOfNewCategories,
      ];

/// [categoriesById] lists the categories of the column in its order.
List<Category> _heldInColumnOrder(
  Map<String, Category> categoriesById,
  CellValue? value,
) => switch (value) {
  CategoryValue(categoryIds: [final id]) => [?categoriesById[id]],
  CategoryValue(:final categoryIds) when categoryIds.length > 1 => [
    for (final category in categoriesById.values)
      if (categoryIds.contains(category.id)) category,
  ],
  _ => const [],
};

/// Holds the categories of [names] that [categories] define, and names the
/// others as new ones. `null` without any name.
CategoryValue? categoryValueNaming(
  Iterable<String> names,
  List<Category> categories,
) {
  final idsByName = {
    for (final category in categories) category.name: category.id,
  };
  final ids = <String>{};
  final newNames = <String>{};
  for (final name in names) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) continue;
    final id = idsByName[trimmed];
    id == null ? newNames.add(trimmed) : ids.add(id);
  }
  return ids.isEmpty && newNames.isEmpty
      ? null
      : CategoryValue(ids, namesOfNewCategories: newNames);
}

/// [value] once its column defines the categories it names: it holds them by
/// the identifier [idsByName] gives them, with those it already held. `null`
/// when it is left with none.
CellValue? withNewCategoriesHeldByIdentifier(
  CellValue? value,
  Map<String, String> idsByName,
) {
  if (value is! CategoryValue || value.namesOfNewCategories.isEmpty) {
    return value;
  }
  final ids = {
    ...value.categoryIds,
    for (final name in value.namesOfNewCategories) ?idsByName[name.trim()],
  };
  return ids.isEmpty ? null : CategoryValue(ids);
}

/// [categories] followed by one for each identifier that only [values] hold,
/// named after it, in the order they come: a file written by hand, or before
/// categories had an identifier, may cite categories its column does not list.
List<Category> withCategoriesOnlyValuesHold(
  List<Category> categories,
  Iterable<CellValue?> values,
) {
  final result = [...categories];
  final known = {for (final category in categories) category.id};
  for (final value in values) {
    if (value is! CategoryValue) continue;
    for (final id in value.categoryIds) {
      if (id.trim().isNotEmpty && known.add(id)) {
        result.add(Category.identifiedByItsName(id));
      }
    }
  }
  return result;
}

/// [current] with the category named [name] picked, or no longer if it was.
/// In a single-category column, picking another category replaces the previous
/// one. A category [categories] do not define is named as a new one. What a
/// deleted category left in [current] goes away.
CellValue? toggleCategory(
  CellValue? current,
  String name, {
  required List<Category> categories,
  required bool multiple,
}) {
  final id = categories
      .firstWhereOrNull((category) => category.name == name)
      ?.id;
  final definedIds = {for (final category in categories) category.id};
  final ids = [
    if (current is CategoryValue)
      for (final held in current.categoryIds)
        if (definedIds.contains(held)) held,
  ];
  final newNames = [
    if (current is CategoryValue) ...current.namesOfNewCategories,
  ];
  final wasPicked = id == null ? newNames.contains(name) : ids.contains(id);
  if (!multiple) {
    if (wasPicked) return null;
    return id == null
        ? CategoryValue.ofNewCategories([name])
        : CategoryValue.single(id);
  }
  if (id == null) {
    wasPicked ? newNames.remove(name) : newNames.add(name);
  } else {
    wasPicked ? ids.remove(id) : ids.add(id);
  }
  return ids.isEmpty && newNames.isEmpty
      ? null
      : CategoryValue(ids, namesOfNewCategories: newNames);
}
