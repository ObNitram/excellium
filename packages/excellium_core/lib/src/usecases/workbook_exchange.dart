import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/query.dart';
import '../model/row.dart';
import '../model/view.dart';
import '../model/workbook_content.dart';
import '../ports/store.dart';

/// Lit tout le classeur de [store].
Future<WorkbookContent> readWorkbook(ExcelliumStore store) =>
    store.transaction(() async {
      return WorkbookContent([
        for (final sheet in await store.sheets.getSheets())
          SheetContent(
            sheet: sheet,
            columns: await store.columns.getColumns(sheet.id),
            rows: await store.rows.getRows(sheet.id),
            views: await store.views.getViews(sheet.id),
          ),
      ]);
    });

/// Remplace tout le classeur de [store] par [content].
///
/// N'utilise que les dépôts : cela vaut donc pour tout moteur de stockage.
/// Le classeur reçoit de nouveaux identifiants ; ceux que cite [content]
/// (cellules Référence, colonnes de recherche, tris, filtres, colonnes
/// masquées…) sont traduits, et ceux qui ne désignent rien sont retirés.
/// Une valeur qui ne convient pas au type de sa colonne n'est pas reprise.
///
/// À appeler dans une transaction.
Future<void> writeWorkbook(
  ExcelliumStore store,
  WorkbookContent content,
) async {
  for (final sheet in await store.sheets.getSheets()) {
    await store.sheets.deleteSheet(sheet.id);
  }

  // D'abord toutes les feuilles, colonnes et lignes : une référence peut
  // viser une feuille placée après la sienne.
  final sheetIds = <SheetId, SheetId>{};
  final columnIds = <ColumnId, ColumnId>{};
  final rowIds = <RowId, RowId>{};
  final columns = <ColumnId, ColumnDef>{};
  for (final (index, source) in content.sheets.indexed) {
    final name = source.sheet.name.trim();
    final sheet = await store.sheets.createSheet(
      name: name.isEmpty ? 'Feuille ${index + 1}' : name,
    );
    sheetIds[source.sheet.id] = sheet.id;
    for (final column in source.columns) {
      final created = await store.columns.addColumn(
        sheet.id,
        name: column.name,
        type: column.type,
      );
      columnIds[column.id] = created.id;
      columns[column.id] = created;
    }
    // Une feuille a toujours au moins une colonne.
    if (source.columns.isEmpty) await store.columns.addColumn(sheet.id);
    for (final row in source.rows) {
      rowIds[row.id] = (await store.rows.addRow(sheet.id)).id;
    }
  }

  Iterable<RowId> rows(Iterable<RowId> ids) => [
    for (final id in ids) ?rowIds[id],
  ];

  for (final source in content.sheets) {
    for (final column in source.columns) {
      final created = columns[column.id]!;
      final reference = column.reference;
      await store.columns.updateColumn(
        ColumnDef(
          id: created.id,
          sheetId: created.sheetId,
          position: created.position,
          name: column.name,
          type: column.type,
          width: column.width
              .clamp(ColumnDef.minWidth, ColumnDef.maxWidth)
              .toDouble(),
          reference: column.type != ColumnType.reference
              ? null
              : ReferenceConfig(
                  targetSheetId: sheetIds[reference?.targetSheetId],
                  cardinality: reference?.cardinality ?? Cardinality.one,
                  searchColumnIds: [
                    for (final id in reference?.searchColumnIds ?? const [])
                      ?columnIds[id],
                  ],
                ),
          style: column.style,
          options: column.options,
          formula: column.formula,
          groupCalc: column.groupCalc,
          calcCells: column.calcCells,
        ),
      );
    }

    for (final row in source.rows) {
      final rowId = rowIds[row.id]!;
      if (row.height case final height?) {
        await store.rows.setRowHeight(
          rowId,
          height.clamp(SheetRow.minHeight, SheetRow.maxHeight).toDouble(),
        );
      }
      for (final MapEntry(key: columnId, value: cell) in row.cells.entries) {
        final column = columns[columnId];
        if (column == null) continue;
        final value = switch (cell) {
          ReferenceValue(:final rowIds) => switch (rows(rowIds).toList()) {
            [] => null,
            final ids => ReferenceValue(ids),
          },
          _ => cell,
        };
        if (value == null || !value.fits(column.type)) continue;
        await store.rows.setCell(rowId, column.id, value);
      }
      for (final MapEntry(key: columnId, value: style) in row.styles.entries) {
        final column = columns[columnId];
        if (column == null || style.isEmpty) continue;
        await store.rows.setCellStyle(rowId, column.id, style);
      }
    }

    final sheetId = sheetIds[source.sheet.id]!;
    for (final view in source.views) {
      final spec = view.spec;
      await store.views.createView(
        sheetId,
        name: view.name,
        spec: ViewSpec(
          layout: ViewLayout(
            spec.layout.kind,
            columnIds[spec.layout.keyColumnId],
          ),
          query: RowQuery(
            sort: switch (spec.query.sort) {
              final sort? when columnIds[sort.columnId] != null => SortSpec(
                columnIds[sort.columnId]!,
                ascending: sort.ascending,
              ),
              _ => null,
            },
            filters: {
              for (final entry in spec.query.filters.entries)
                ?columnIds[entry.key]: switch (entry.value) {
                  ReferenceAnyOf(:final rowIds) => ReferenceAnyOf(rows(rowIds)),
                  final other => other,
                },
            },
          ),
          hiddenColumnIds: [
            for (final id in spec.hiddenColumnIds) ?columnIds[id],
          ],
          groupBy: columnIds[spec.groupBy],
        ),
      );
    }
  }
}
