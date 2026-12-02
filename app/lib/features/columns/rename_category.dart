import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/providers.dart';
import '../views/view_providers.dart';

/// Gives [newName] to [category] in [column], from the edit bar or from a step
/// of the kanban, and also in the filter of the current view and in the folded
/// groups. A name that is empty or already that of another category is
/// refused: the category keeps its own.
Future<void> renameCategory(
  BuildContext context,
  ColumnDef column,
  String category,
  String newName,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final name = newName.trim();
  final renamed = await container
      .read(workbookServiceProvider)
      .renameCategory(column, category, name);
  if (!renamed) return;
  container
      .read(viewSpecProvider(column.sheetId).notifier)
      .renameCategory(column.id, category, name);
  container
      .read(collapsedGroupsProvider.notifier)
      .renameCategory(column, category, name);
}
