import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import 'workbook_providers.dart';

/// The new sheet becomes the one on screen. While the diagram of the workbook
/// is shown, the diagram stays: the sheet shows up there as a new table.
Future<void> addSheet(WidgetRef ref) async {
  final created = await ref.read(workbookServiceProvider).createSheet();
  ref.read(chosenSheetIdProvider.notifier).choose(created.id);
}

/// Asks for confirmation. The message announces what will be lost, including in
/// the other sheets.
Future<void> deleteSheet(
  BuildContext context,
  WidgetRef ref,
  Sheet sheet,
) async {
  final store = ref.read(storeProvider);
  final service = ref.read(workbookServiceProvider);

  // Reference columns of other sheets that target this one.
  final linked = <String>[];
  for (final other in await store.sheets.getSheets()) {
    if (other.id == sheet.id) continue;
    for (final column in await store.columns.getColumns(other.id)) {
      if (column.reference?.targetSheetId == sheet.id) {
        linked.add('« ${column.label} » (${other.name})');
      }
    }
  }
  if (!context.mounted) return;

  final message = StringBuffer(
    'Ses colonnes, ses lignes et ses vues enregistrées seront supprimées. '
    'Ctrl+Z annule la suppression.',
  );
  if (linked.isNotEmpty) {
    message.write(
      '\n\n${linked.length > 1 ? 'Les colonnes' : 'La colonne'} '
      '${linked.join(', ')} '
      '${linked.length > 1 ? 'y font référence : elles seront vidées' : 'y fait référence : elle sera vidée'}.',
    );
  }
  final confirmed = await confirmDelete(
    context,
    title: 'Supprimer la feuille « ${sheet.name} » ?',
    message: message.toString(),
  );
  if (confirmed) await service.deleteSheet(sheet.id);
}
