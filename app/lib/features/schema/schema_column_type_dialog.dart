import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../columns/column_menu.dart';
import '../grid/grid_providers.dart';

/// The choice of types of the grid, for a column of the diagram. A dialog
/// rather than a panel next to the column: a panel would follow the zoom of
/// the diagram, and shrink or grow with it.
Future<void> showColumnTypeDialog(BuildContext context, ColumnDef column) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          _ColumnTypeDialog(sheetId: column.sheetId, columnId: column.id),
    );

class _ColumnTypeDialog extends ConsumerWidget {
  const _ColumnTypeDialog({required this.sheetId, required this.columnId});

  final SheetId sheetId;
  final ColumnId columnId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The column as it is now: the dialog stays open once the linked sheet of
    // a Reference is picked, which the list then has to show.
    ColumnDef? column;
    for (final candidate
        in ref.watch(columnsProvider(sheetId)).value ?? const <ColumnDef>[]) {
      if (candidate.id == columnId) column = candidate;
    }
    final selection = ref.read(selectionProvider.notifier);
    void close() => Navigator.of(context).pop();

    return AlertDialog(
      title: Text(
        column == null
            ? 'Type de la colonne'
            : 'Type de la colonne « ${column.label} »',
      ),
      contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      content: SizedBox(
        width: 300,
        child: column == null
            ? const Text('Cette colonne n\'existe plus.')
            : SingleChildScrollView(
                child: ColumnTypeList(
                  columns: [column],
                  close: close,
                  // The list selects a column that becomes a formula, for the
                  // edit bar to take its formula: there is no edit bar here,
                  // and nothing must stay selected in a sheet that is not on
                  // screen.
                  after: selection.clear,
                ),
              ),
      ),
      actions: [TextButton(onPressed: close, child: const Text('Fermer'))],
    );
  }
}
