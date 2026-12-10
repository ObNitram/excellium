import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/providers.dart';

/// Gives [newName] to the category [categoryId] of [column], from the edit bar
/// or from a step of the kanban. A name that is empty or already that of
/// another category is refused: the category keeps its own.
Future<void> renameCategory(
  BuildContext context,
  ColumnDef column,
  String categoryId,
  String newName,
) => ProviderScope.containerOf(
  context,
  listen: false,
).read(workbookServiceProvider).renameCategory(column, categoryId, newName);
