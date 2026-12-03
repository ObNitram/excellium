import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/french_lists.dart';
import '../../shared/providers.dart';
import '../grid/grid_providers.dart';
import '../views/view_providers.dart';

/// Asks for confirmation, and also removes [columns] from the current view.
/// Undone in one step. [columns] all belong to the same sheet.
Future<void> deleteColumns(
  BuildContext context,
  List<ColumnDef> columns,
) async {
  if (columns.isEmpty) return;
  // The menu that starts the deletion closes right away: the provider container
  // is kept rather than the ref of the menu, which will no longer be usable
  // after the confirmation.
  final container = ProviderScope.containerOf(context, listen: false);
  final service = container.read(workbookServiceProvider);
  final sheetId = columns.first.sheetId;
  final rows = container.read(rowsProvider(sheetId)).value ?? const [];
  final filled = rows.fold(
    0,
    (count, row) =>
        count + columns.where((column) => row[column.id] != null).length,
  );

  final whatIsLost = switch (columns) {
    [_] => switch (filled) {
      0 => 'Elle ne contient aucune valeur.',
      1 => 'La valeur qu\'elle contient sera supprimée.',
      _ => 'Les $filled valeurs qu\'elle contient seront supprimées.',
    },
    _ => switch (filled) {
      0 => 'Elles ne contiennent aucune valeur.',
      1 => 'La valeur qu\'elles contiennent sera supprimée.',
      _ => 'Les $filled valeurs qu\'elles contiennent seront supprimées.',
    },
  };
  final columnNames = enumerateInFrench([
    for (final column in columns) '« ${column.label} »',
  ]);
  final confirmed = await confirmDelete(
    context,
    title: switch (columns) {
      [final column] => 'Supprimer la colonne « ${column.label} » ?',
      _ => 'Supprimer les ${columns.length} colonnes ?',
    },
    message: switch (columns) {
      [_] => '$whatIsLost Ctrl+Z annule la suppression.',
      _ => 'Colonnes $columnNames. $whatIsLost Ctrl+Z annule la suppression.',
    },
  );
  if (!confirmed) return;
  if (!await service.deleteColumns(columns)) return;
  final view = container.read(viewSpecProvider(sheetId).notifier);
  final deletedIds = {for (final column in columns) column.id};
  for (final id in deletedIds) {
    view.forgetColumn(id);
  }
  final selectionHoldsADeletedColumn = switch (container.read(
    selectionProvider,
  )) {
    SelectionInColumn(:final columnId) => deletedIds.contains(columnId),
    final selection? => selection.wholeColumnIds.any(deletedIds.contains),
    null => false,
  };
  if (selectionHoldsADeletedColumn) {
    container.read(selectionProvider.notifier).clear();
  }
}
