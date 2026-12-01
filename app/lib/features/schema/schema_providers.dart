import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../grid/grid_providers.dart';
import '../workbook/workbook_providers.dart';
import 'schema_model.dart';

/// Whether the diagram of the workbook is shown in place of the sheets. Only
/// kept for the session.
final schemaDiagramOpenProvider = NotifierProvider<SchemaDiagramOpen, bool>(
  SchemaDiagramOpen.new,
);

class SchemaDiagramOpen extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state ? close() : open();

  void open() {
    // The menus act on the selection: nothing must stay selected in a sheet
    // that is no longer on screen.
    ref.read(selectionProvider.notifier).clear();
    state = true;
  }

  void close() => state = false;
}

/// `null` until the columns of every sheet are loaded. Follows the workbook:
/// the diagram redraws itself when a sheet or a column changes.
final workbookSchemaProvider = Provider<WorkbookSchema?>((ref) {
  final sheets = ref.watch(sheetsProvider).value;
  if (sheets == null) return null;
  final tables = <SchemaTable>[];
  for (final sheet in sheets) {
    final columns = ref.watch(columnsProvider(sheet.id)).value;
    if (columns == null) return null;
    tables.add(SchemaTable(sheet, columns));
  }
  return WorkbookSchema(tables);
});
