import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../views/view_providers.dart';

/// Asks for confirmation, announcing what the rows that hold [category]
/// become, and also takes the category out of the filter of the current view.
Future<void> deleteCategory(
  BuildContext context,
  ColumnDef column,
  Category category,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final service = container.read(workbookServiceProvider);
  // Read from the store rather than from the rows on screen: a filter may hide
  // rows that hold the category.
  final rows = await container.read(storeProvider).rows.getRows(column.sheetId);
  final holderCount = rows
      .where(
        (row) => switch (row[column.id]) {
          CategoryValue(:final categoryIds) => categoryIds.contains(
            category.id,
          ),
          _ => false,
        },
      )
      .length;
  if (!context.mounted) return;

  final holdsSeveralPerCell = column.type == ColumnType.multiCategory;
  final whatBecomesOfTheRows = switch (holderCount) {
    0 => 'Aucune ligne ne la porte.',
    1 =>
      holdsSeveralPerCell
          ? 'Elle sera retirée de la ligne qui la porte.'
          : 'La ligne qui la porte n\'aura plus de catégorie.',
    _ =>
      holdsSeveralPerCell
          ? 'Elle sera retirée des $holderCount lignes qui la portent.'
          : 'Les $holderCount lignes qui la portent n\'auront plus de '
                'catégorie.',
  };
  final confirmed = await confirmDelete(
    context,
    title: 'Supprimer la catégorie « ${category.name} » ?',
    message: '$whatBecomesOfTheRows Ctrl+Z annule la suppression.',
  );
  if (!confirmed) return;
  if (await service.deleteCategory(column, category.id)) {
    container
        .read(viewSpecProvider(column.sheetId).notifier)
        .forgetCategory(column.id, category.id);
  }
}
