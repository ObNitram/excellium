import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';

/// Supprime [sheet] après confirmation. Le message annonce ce qui sera perdu,
/// y compris dans les autres feuilles.
Future<void> deleteSheet(
  BuildContext context,
  WidgetRef ref,
  Sheet sheet,
) async {
  final store = ref.read(storeProvider);
  final service = ref.read(workbookServiceProvider);

  // Colonnes Référence des autres feuilles qui visent celle-ci.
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
