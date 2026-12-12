import 'package:excellium_core/excellium_core.dart';
import 'package:meta/meta.dart';

/// One write to the store, as it travels between the copies of a shared
/// workbook. The host gives the writes their order; every copy applies them in
/// that order, so that all the copies end up identical.
///
/// A write that creates something carries the identifier its author's store
/// gave it: a sheet, a column, a row or a view has the same identifier in every
/// copy. That is why the creations travel as their `insert…` counterparts.
@immutable
sealed class StoreOperation {
  const StoreOperation();

  Future<void> applyTo(ExcelliumStore store);

  Map<String, Object?> toJson();

  /// Throws a [FormatException] for an operation this version does not know:
  /// applying the others without it would make the copies differ.
  static StoreOperation fromJson(Object? source) {
    if (source is! Map<String, Object?>) {
      throw FormatException('Opération illisible', source);
    }
    final json = _OperationJson(source);
    return switch (json.string('op')) {
      'insertSheet' => InsertSheet(
        Sheet(
          id: SheetId(json.string('id')),
          name: json.string('name'),
          position: json.integer('position'),
        ),
      ),
      'renameSheet' => RenameSheet(
        SheetId(json.string('id')),
        json.string('name'),
      ),
      'reorderSheets' => ReorderSheets([
        for (final id in json.strings('ids')) SheetId(id),
      ]),
      'deleteSheet' => DeleteSheet(SheetId(json.string('id'))),
      'insertColumn' => InsertColumn(
        json.column(),
        cells: {
          for (final MapEntry(:key, :value) in json.map('cells').entries)
            RowId(key): ?decodeCellValueJson(value),
        },
        styles: {
          for (final MapEntry(:key, :value) in json.map('styles').entries)
            RowId(key): decodeCellStyleJson(value),
        },
      ),
      'updateColumn' => UpdateColumn(json.column()),
      'reorderColumns' => ReorderColumns(SheetId(json.string('sheet')), [
        for (final id in json.strings('ids')) ColumnId(id),
      ]),
      'deleteColumn' => DeleteColumn(ColumnId(json.string('id'))),
      'addRows' => AddRows(SheetId(json.string('sheet')), json.rows()),
      'insertRows' => InsertRows(json.rows()),
      'setCell' => SetCell(
        RowId(json.string('row')),
        ColumnId(json.string('column')),
        decodeCellValueJson(source['value']),
      ),
      'setCellsOfColumn' => SetCellsOfColumn(ColumnId(json.string('column')), {
        for (final MapEntry(:key, :value) in json.map('values').entries)
          RowId(key): decodeCellValueJson(value),
      }),
      'setCellStyle' => SetCellStyle(
        RowId(json.string('row')),
        ColumnId(json.string('column')),
        source['style'] == null ? null : decodeCellStyleJson(source['style']),
      ),
      'setRowHeight' => SetRowHeight(
        RowId(json.string('row')),
        json.optionalNumber('height'),
      ),
      'moveRowsTo' => MoveRowsTo(SheetId(json.string('sheet')), {
        for (final MapEntry(:key, :value) in json.map('positions').entries)
          if (value is int) RowId(key): value,
      }),
      'deleteRows' => DeleteRows([
        for (final id in json.strings('ids')) RowId(id),
      ]),
      'insertView' => InsertView(json.view()),
      'updateView' => UpdateView(json.view()),
      'setDefaultView' => SetDefaultView(
        SheetId(json.string('sheet')),
        source['view'] is String ? ViewId(source['view']! as String) : null,
      ),
      'deleteView' => DeleteView(ViewId(json.string('id'))),
      final unknown => throw FormatException('Opération inconnue', unknown),
    };
  }
}

final class InsertSheet extends StoreOperation {
  const InsertSheet(this.sheet);

  final Sheet sheet;

  @override
  Future<void> applyTo(ExcelliumStore store) => store.sheets.insertSheet(sheet);

  @override
  Map<String, Object?> toJson() => {
    'op': 'insertSheet',
    'id': sheet.id.value,
    'name': sheet.name,
    'position': sheet.position,
  };
}

final class RenameSheet extends StoreOperation {
  const RenameSheet(this.sheetId, this.name);

  final SheetId sheetId;
  final String name;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.sheets.renameSheet(sheetId, name);

  @override
  Map<String, Object?> toJson() => {
    'op': 'renameSheet',
    'id': sheetId.value,
    'name': name,
  };
}

final class ReorderSheets extends StoreOperation {
  const ReorderSheets(this.orderedIds);

  final List<SheetId> orderedIds;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.sheets.reorderSheets(orderedIds);

  @override
  Map<String, Object?> toJson() => {
    'op': 'reorderSheets',
    'ids': [for (final id in orderedIds) id.value],
  };
}

final class DeleteSheet extends StoreOperation {
  const DeleteSheet(this.sheetId);

  final SheetId sheetId;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.sheets.deleteSheet(sheetId);

  @override
  Map<String, Object?> toJson() => {'op': 'deleteSheet', 'id': sheetId.value};
}

final class InsertColumn extends StoreOperation {
  const InsertColumn(
    this.column, {
    this.cells = const {},
    this.styles = const {},
  });

  final ColumnDef column;
  final Map<RowId, CellValue> cells;
  final Map<RowId, CellStyle> styles;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.columns.insertColumn(column, cells: cells, styles: styles);

  @override
  Map<String, Object?> toJson() => {
    'op': 'insertColumn',
    ..._columnJson(column),
    if (cells.isNotEmpty)
      'cells': {
        for (final MapEntry(:key, :value) in cells.entries)
          key.value: encodeCellValueJson(value),
      },
    if (styles.isNotEmpty)
      'styles': {
        for (final MapEntry(:key, :value) in styles.entries)
          key.value: encodeCellStyleJson(value),
      },
  };
}

final class UpdateColumn extends StoreOperation {
  const UpdateColumn(this.column);

  final ColumnDef column;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.columns.updateColumn(column);

  @override
  Map<String, Object?> toJson() => {
    'op': 'updateColumn',
    ..._columnJson(column),
  };
}

final class ReorderColumns extends StoreOperation {
  const ReorderColumns(this.sheetId, this.orderedIds);

  final SheetId sheetId;
  final List<ColumnId> orderedIds;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.columns.reorderColumns(sheetId, orderedIds);

  @override
  Map<String, Object?> toJson() => {
    'op': 'reorderColumns',
    'sheet': sheetId.value,
    'ids': [for (final id in orderedIds) id.value],
  };
}

final class DeleteColumn extends StoreOperation {
  const DeleteColumn(this.columnId);

  final ColumnId columnId;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.columns.deleteColumn(columnId);

  @override
  Map<String, Object?> toJson() => {'op': 'deleteColumn', 'id': columnId.value};
}

/// Also the form of a single new row: [RowRepository.addRow] places it last,
/// as this does.
final class AddRows extends StoreOperation {
  const AddRows(this.sheetId, this.rows);

  final SheetId sheetId;
  final List<SheetRow> rows;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.rows.addRows(sheetId, rows);

  @override
  Map<String, Object?> toJson() => {
    'op': 'addRows',
    'sheet': sheetId.value,
    'rows': [for (final row in rows) _rowJson(row)],
  };
}

final class InsertRows extends StoreOperation {
  const InsertRows(this.rows);

  final List<SheetRow> rows;

  @override
  Future<void> applyTo(ExcelliumStore store) => store.rows.insertRows(rows);

  @override
  Map<String, Object?> toJson() => {
    'op': 'insertRows',
    'rows': [for (final row in rows) _rowJson(row)],
  };
}

final class SetCell extends StoreOperation {
  const SetCell(this.rowId, this.columnId, this.value);

  final RowId rowId;
  final ColumnId columnId;
  final CellValue? value;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.rows.setCell(rowId, columnId, value);

  @override
  Map<String, Object?> toJson() => {
    'op': 'setCell',
    'row': rowId.value,
    'column': columnId.value,
    'value': value == null ? null : encodeCellValueJson(value!),
  };
}

final class SetCellsOfColumn extends StoreOperation {
  const SetCellsOfColumn(this.columnId, this.values);

  final ColumnId columnId;
  final Map<RowId, CellValue?> values;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.rows.setCellsOfColumn(columnId, values);

  @override
  Map<String, Object?> toJson() => {
    'op': 'setCellsOfColumn',
    'column': columnId.value,
    'values': {
      for (final MapEntry(:key, :value) in values.entries)
        key.value: value == null ? null : encodeCellValueJson(value),
    },
  };
}

final class SetCellStyle extends StoreOperation {
  const SetCellStyle(this.rowId, this.columnId, this.style);

  final RowId rowId;
  final ColumnId columnId;
  final CellStyle? style;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.rows.setCellStyle(rowId, columnId, style);

  @override
  Map<String, Object?> toJson() => {
    'op': 'setCellStyle',
    'row': rowId.value,
    'column': columnId.value,
    'style': style == null ? null : encodeCellStyleJson(style!),
  };
}

final class SetRowHeight extends StoreOperation {
  const SetRowHeight(this.rowId, this.height);

  final RowId rowId;
  final double? height;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.rows.setRowHeight(rowId, height);

  @override
  Map<String, Object?> toJson() => {
    'op': 'setRowHeight',
    'row': rowId.value,
    'height': height,
  };
}

final class MoveRowsTo extends StoreOperation {
  const MoveRowsTo(this.sheetId, this.positions);

  final SheetId sheetId;
  final Map<RowId, int> positions;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.rows.moveRowsTo(sheetId, positions);

  @override
  Map<String, Object?> toJson() => {
    'op': 'moveRowsTo',
    'sheet': sheetId.value,
    'positions': {
      for (final MapEntry(:key, :value) in positions.entries) key.value: value,
    },
  };
}

/// Also the form of a single deleted row.
final class DeleteRows extends StoreOperation {
  const DeleteRows(this.rowIds);

  final List<RowId> rowIds;

  @override
  Future<void> applyTo(ExcelliumStore store) => store.rows.deleteRows(rowIds);

  @override
  Map<String, Object?> toJson() => {
    'op': 'deleteRows',
    'ids': [for (final id in rowIds) id.value],
  };
}

/// Also the form of a created view, which is not the default one either.
final class InsertView extends StoreOperation {
  const InsertView(this.view);

  final SavedView view;

  @override
  Future<void> applyTo(ExcelliumStore store) => store.views.insertView(view);

  @override
  Map<String, Object?> toJson() => {'op': 'insertView', ..._viewJson(view)};
}

final class UpdateView extends StoreOperation {
  const UpdateView(this.view);

  final SavedView view;

  @override
  Future<void> applyTo(ExcelliumStore store) => store.views.updateView(view);

  @override
  Map<String, Object?> toJson() => {'op': 'updateView', ..._viewJson(view)};
}

final class SetDefaultView extends StoreOperation {
  const SetDefaultView(this.sheetId, this.viewId);

  final SheetId sheetId;
  final ViewId? viewId;

  @override
  Future<void> applyTo(ExcelliumStore store) =>
      store.views.setDefaultView(sheetId, viewId);

  @override
  Map<String, Object?> toJson() => {
    'op': 'setDefaultView',
    'sheet': sheetId.value,
    'view': viewId?.value,
  };
}

final class DeleteView extends StoreOperation {
  const DeleteView(this.viewId);

  final ViewId viewId;

  @override
  Future<void> applyTo(ExcelliumStore store) => store.views.deleteView(viewId);

  @override
  Map<String, Object?> toJson() => {'op': 'deleteView', 'id': viewId.value};
}

Map<String, Object?> _columnJson(ColumnDef column) => {
  'sheet': column.sheetId.value,
  'position': column.position,
  'column': encodeColumnJson(column),
};

Map<String, Object?> _rowJson(SheetRow row) => {
  'id': row.id.value,
  'sheet': row.sheetId.value,
  'position': row.position,
  'height': ?row.height,
  if (row.cells.isNotEmpty)
    'cells': {
      for (final MapEntry(:key, :value) in row.cells.entries)
        key.value: encodeCellValueJson(value),
    },
  if (row.styles.isNotEmpty)
    'styles': {
      for (final MapEntry(:key, :value) in row.styles.entries)
        key.value: encodeCellStyleJson(value),
    },
};

Map<String, Object?> _viewJson(SavedView view) => {
  'id': view.id.value,
  'sheet': view.sheetId.value,
  'name': view.name,
  'position': view.position,
  'spec': encodeViewSpecJson(view.spec),
};

/// Reads the fields of an operation, and throws a [FormatException] for a
/// field that is missing or of another type.
extension type _OperationJson(Map<String, Object?> source) {
  String string(String key) => switch (source[key]) {
    final String value => value,
    final other => throw FormatException('« $key » attendu en texte', other),
  };

  int integer(String key) => switch (source[key]) {
    final int value => value,
    final other => throw FormatException('« $key » attendu en entier', other),
  };

  double? optionalNumber(String key) => switch (source[key]) {
    null => null,
    final num value => value.toDouble(),
    final other => throw FormatException('« $key » attendu en nombre', other),
  };

  List<String> strings(String key) => switch (source[key]) {
    final List<Object?> values => [
      for (final value in values)
        value is String
            ? value
            : throw FormatException('« $key » attendu en textes', value),
    ],
    final other => throw FormatException('« $key » attendu en liste', other),
  };

  Map<String, Object?> map(String key) => switch (source[key]) {
    null => const {},
    final Map<String, Object?> value => value,
    final other => throw FormatException('« $key » attendu en objet', other),
  };

  ColumnDef column() =>
      decodeColumnJson(
        source['column'],
        sheetId: SheetId(string('sheet')),
        position: integer('position'),
      ) ??
      (throw FormatException('Colonne illisible', source['column']));

  List<SheetRow> rows() => switch (source['rows']) {
    final List<Object?> rows => [
      for (final row in rows)
        if (row is Map<String, Object?>)
          _OperationJson(row)._row()
        else
          throw FormatException('Ligne illisible', row),
    ],
    final other => throw FormatException('« rows » attendu en liste', other),
  };

  SheetRow _row() => SheetRow(
    id: RowId(string('id')),
    sheetId: SheetId(string('sheet')),
    position: integer('position'),
    height: optionalNumber('height'),
    cells: {
      for (final MapEntry(:key, :value) in map('cells').entries)
        ColumnId(key): ?decodeCellValueJson(value),
    },
    styles: {
      for (final MapEntry(:key, :value) in map('styles').entries)
        ColumnId(key): decodeCellStyleJson(value),
    },
  );

  SavedView view() => SavedView(
    id: ViewId(string('id')),
    sheetId: SheetId(string('sheet')),
    name: string('name'),
    position: integer('position'),
    spec: decodeViewSpecJson(source['spec']),
  );
}
