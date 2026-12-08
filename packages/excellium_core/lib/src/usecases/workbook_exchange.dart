import '../logic/categories.dart';
import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/query.dart';
import '../model/row.dart';
import '../model/view.dart';
import '../model/workbook_content.dart';
import '../ports/store.dart';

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

/// Only uses the repositories, so it works with any storage engine. The
/// workbook gets new identifiers: those cited by [content] (Reference cells,
/// search columns, sorts, filters, hidden columns…) are translated, and those
/// that refer to nothing are dropped. A value that does not fit the type of its
/// column is not carried over.
///
/// Must be called within a transaction.
Future<void> writeWorkbook(
  ExcelliumStore store,
  WorkbookContent content,
) async {
  for (final sheet in await store.sheets.getSheets()) {
    await store.sheets.deleteSheet(sheet.id);
  }

  // All sheets, columns and rows first: a reference may target a sheet placed
  // after its own.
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
    // A sheet always has at least one column.
    if (source.columns.isEmpty) await store.columns.addColumn(sheet.id);
    // The rows are written with their cells further down, once the columns
    // are complete; their identifiers are needed before, for references.
    for (final row in source.rows) {
      rowIds[row.id] = RowId(newId());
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
          quantityUnit: column.quantityUnit,
          style: column.style,
          // A file may hold categories that only its cells mention: they
          // become categories of the column like the others.
          options: withCategoriesOf(column.options, [
            for (final row in source.rows)
              if (row.cells[column.id] case final value?
                  when value.fits(column.type))
                value,
          ]),
          // Those of a Reference column are by row, whose ids change.
          pillColors: column.type == ColumnType.reference
              ? {
                  for (final MapEntry(:key, :value)
                      in column.pillColors.entries)
                    if (rowIds[RowId(key)] case final row?) row.value: value,
                }
              : column.pillColors,
          formula: column.formula,
          groupCalc: column.groupCalc,
          calcCells: column.calcCells,
          constraints: column.constraints,
        ),
      );
    }

    CellValue? translated(CellValue cell) => switch (cell) {
      ReferenceValue(:final rowIds) => switch (rows(rowIds).toList()) {
        [] => null,
        final ids => ReferenceValue(ids),
      },
      _ => cell,
    };
    final sheetId = sheetIds[source.sheet.id]!;
    await store.rows.addRows(sheetId, [
      for (final row in source.rows)
        SheetRow(
          id: rowIds[row.id]!,
          sheetId: sheetId,
          position: row.position,
          height: row.height
              ?.clamp(SheetRow.minHeight, SheetRow.maxHeight)
              .toDouble(),
          cells: {
            for (final MapEntry(key: columnId, value: cell)
                in row.cells.entries)
              if (columns[columnId] case final column?)
                if (translated(cell) case final value?
                    when value.fits(column.type))
                  column.id: value,
          },
          styles: {
            for (final MapEntry(key: columnId, value: style)
                in row.styles.entries)
              if (columns[columnId] case final column? when !style.isEmpty)
                column.id: style,
          },
        ),
    ]);

    // A damaged file may mark several views as the default: the first one
    // wins.
    final defaultView = source.views
        .where((view) => view.isDefault)
        .firstOrNull;
    for (final view in source.views) {
      final spec = view.spec;
      final created = await store.views.createView(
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
      if (identical(view, defaultView)) {
        await store.views.setDefaultView(sheetId, created.id);
      }
    }
  }
}
