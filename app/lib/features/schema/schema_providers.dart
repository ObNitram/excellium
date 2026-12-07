import 'dart:ui';

import 'package:excellium_core/excellium_core.dart';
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
  final formulaResultUnits = <ColumnId, FormulaUnit>{};
  for (final sheet in sheets) {
    final columns = ref.watch(columnsProvider(sheet.id)).value;
    if (columns == null) return null;
    tables.add(SchemaTable(sheet, columns));
    for (final column in columns) {
      if (column.type != ColumnType.formula) continue;
      final unit = ref.watch(
        formulaResultUnitProvider((sheetId: sheet.id, columnId: column.id)),
      );
      if (unit != null) formulaResultUnits[column.id] = unit;
    }
  }
  return WorkbookSchema(tables, formulaResultUnits: formulaResultUnits);
});

/// Where the user put the tables, by their top left corner, in the coordinates
/// of the diagram. Empty as long as the automatic layout applies. Only kept
/// for the session.
final schemaTablePositionsProvider =
    NotifierProvider<SchemaTablePositions, Map<SheetId, Offset>>(
      SchemaTablePositions.new,
    );

class SchemaTablePositions extends Notifier<Map<SheetId, Offset>> {
  @override
  Map<SheetId, Offset> build() => const {};

  /// From then on every table stays where it is, the ones the user did not
  /// touch included: moving one table must not make the others jump.
  void keep(Map<SheetId, Offset> positions) =>
      state = Map.unmodifiable({...state, ...positions});

  void moveTo(SheetId sheetId, Offset position) => keep({sheetId: position});

  /// Back to the automatic layout.
  void reset() => state = const {};
}

enum SchemaZoomCommand { zoomIn, zoomOut, actualSize, fitToWindow }

/// [serial] tells two requests for the same command apart.
typedef SchemaZoomRequest = ({SchemaZoomCommand command, int serial});

/// Asks the diagram on screen to zoom. The menus and the keyboard shortcuts go
/// through this signal: the diagram alone knows what it shows.
final schemaZoomRequestProvider =
    NotifierProvider<SchemaZoomRequests, SchemaZoomRequest?>(
      SchemaZoomRequests.new,
    );

class SchemaZoomRequests extends Notifier<SchemaZoomRequest?> {
  int _serial = 0;

  @override
  SchemaZoomRequest? build() => null;

  void request(SchemaZoomCommand command) =>
      state = (command: command, serial: ++_serial);
}
