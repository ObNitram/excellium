import 'package:collection/collection.dart';

import '../logic/categories.dart';
import '../logic/cell_input.dart';
import '../logic/constraints.dart';
import '../logic/fill.dart';
import '../logic/formula_paths.dart';
import '../logic/formulas.dart';
import '../logic/paste.dart';
import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/column_constraints.dart';
import '../model/ids.dart';
import '../model/quantity_unit.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../model/style.dart';
import '../model/view.dart';
import '../model/workbook_content.dart';
import '../ports/formula.dart';
import '../ports/store.dart';
import 'undo_history.dart';
import 'workbook_exchange.dart';

/// The rules that chain several storage operations. The interface never calls
/// the repositories directly for these actions.
final class WorkbookService {
  /// Without [formulaEngine], renaming a column leaves the formulas that cite
  /// it as they are, and the conditions of the constraints refuse nothing.
  /// [clock] is what `Aujourdhui()` reads in those conditions. [history], when
  /// given, must record [store].
  WorkbookService(
    ExcelliumStore store, {
    UndoHistory? history,
    this._formulaEngine,
    DateTime Function()? clock,
  }) : history = history ?? UndoHistory(store),
       _clock = clock ?? DateTime.now;

  final UndoHistory history;
  final FormulaEngine? _formulaEngine;
  final DateTime Function() _clock;

  /// Every write goes through it, for [history] to record it.
  ExcelliumStore get _store => history.recordingStore;

  /// While positive, changes are not recorded in the history.
  int _unrecordedDepth = 0;

  /// Runs [action] as one entry of the history, named [label]. An action that
  /// calls another one makes a single entry, under its own label. A change
  /// that writes nothing does not enter the history. [mergeKey] merges
  /// as-you-type input.
  Future<T> _change<T>(
    String label,
    Future<T> Function() action, {
    Object? mergeKey,
  }) {
    if (_unrecordedDepth > 0) return action();
    return history.change(label, action, mergeKey: mergeKey);
  }

  /// For an action that reads the store before it knows what it changes: the
  /// entry begins at once, so that an undo asked meanwhile waits for it, and
  /// takes the name of the first change made inside.
  Future<T> _changeNamedInside<T>(Future<T> Function() action) {
    if (_unrecordedDepth > 0) return action();
    return history.change(null, action);
  }

  static String _cellLabel(ColumnDef column, SheetRow row) =>
      '« ${column.label} », ligne ${row.position + 1}';

  /// [change] receives the column as it is stored, not the caller's copy
  /// [column].
  ///
  /// That copy may predate a change still in progress: a click on "Bold" that
  /// first saves the name being typed, for example. Since a column is written
  /// as a whole, starting from the copy would erase that change. Has no effect
  /// if the column no longer exists.
  Future<void> _updateColumn(
    ColumnDef column,
    ColumnDef Function(ColumnDef current) change,
  ) => _store.transaction(() async {
    for (final current in await _store.columns.getColumns(column.sheetId)) {
      if (current.id != column.id) continue;
      await _store.columns.updateColumn(change(current));
    }
  });

  /// Defines in [column] the categories that [values] name for the first time
  /// (see [CategoryValue.namesOfNewCategories]), in the order they come, and
  /// returns their identifiers by name: [withNewCategoriesHeldByIdentifier]
  /// then gives the values to store. To be called in the transaction that
  /// writes the values.
  Future<Map<String, String>> _defineNewCategoriesOf(
    ColumnDef column,
    Iterable<CellValue?> values,
  ) async {
    final names = {
      for (final value in values)
        if (value is CategoryValue)
          for (final name in value.namesOfNewCategories)
            if (name.trim().isNotEmpty) name.trim(),
    };
    final idsByName = <String, String>{};
    // The usual case: a column is not written for nothing.
    if (names.isEmpty) return idsByName;
    await _updateColumn(column, (current) {
      idsByName.addAll({
        for (final category in current.categories) category.name: category.id,
      });
      // The column as it is stored may already define one of them: the copy
      // of the caller was behind.
      final added = [
        for (final name in names)
          if (!idsByName.containsKey(name)) Category.withNewId(name),
      ];
      idsByName.addAll({
        for (final category in added) category.name: category.id,
      });
      return current.copyWith(categories: [...current.categories, ...added]);
    });
    return idsByName;
  }

  Future<T> _withoutRecordingInHistory<T>(Future<T> Function() action) async {
    _unrecordedDepth++;
    try {
      return await action();
    } finally {
      _unrecordedDepth--;
    }
  }

  /// Returns `false` if there is nothing to undo.
  Future<bool> undo() => history.undo();

  /// Returns `false` if there is nothing to redo.
  Future<bool> redo() => history.redo();

  /// Undoes [entry] alone, as a new entry of the history: see
  /// [UndoHistory.revert]. What that breaks in the rules of the workbook is
  /// then put right, in the same entry.
  Future<void> revert(HistoryEntry entry) =>
      history.revert(entry, repair: _repairAfterRevert);

  /// Either every change of [changes] is saved, or none.
  Future<T> atomically<T>(Future<T> Function() changes) =>
      _store.transaction(changes);

  /// Undoing an entry alone writes back what it had changed over the changes
  /// made since, which may break the rules of the workbook. This puts them
  /// right: a value that does not fit the type of its column is converted, or
  /// erased; a Reference column loses its link to a sheet that no longer
  /// exists, and its cells the rows that are not in its linked sheet; views and
  /// searches stop citing columns that no longer exist.
  Future<void> _repairAfterRevert() async {
    final sheets = await _store.sheets.getSheets();
    final columnsBySheet = {
      for (final sheet in sheets)
        sheet.id: await _store.columns.getColumns(sheet.id),
    };
    final columnIdsBySheet = {
      for (final MapEntry(key: sheetId, value: columns)
          in columnsBySheet.entries)
        sheetId: {for (final column in columns) column.id},
    };
    final rowsBySheet = {
      for (final sheet in sheets) sheet.id: await _store.rows.getRows(sheet.id),
    };
    final rowIdsBySheet = {
      for (final MapEntry(key: sheetId, value: rows) in rowsBySheet.entries)
        sheetId: {for (final row in rows) row.id},
    };
    for (final sheet in sheets) {
      for (final column in columnsBySheet[sheet.id]!) {
        final reference = column.reference;
        if (reference != null) {
          final targetExists = columnIdsBySheet.containsKey(
            reference.targetSheetId,
          );
          final searchColumnIds = [
            for (final id in reference.searchColumnIds)
              if (columnIdsBySheet[reference.targetSheetId]?.contains(id) ??
                  false)
                id,
          ];
          if (!targetExists && reference.targetSheetId != null ||
              searchColumnIds.length != reference.searchColumnIds.length) {
            await _updateColumn(
              column,
              (current) => current.copyWith(
                reference: targetExists
                    ? reference.copyWith(searchColumnIds: searchColumnIds)
                    : ReferenceConfig(cardinality: reference.cardinality),
              ),
            );
          }
        }
        final fittingByRow = <RowId, CellValue?>{};
        for (final row in rowsBySheet[sheet.id]!) {
          final value = row[column.id];
          if (value == null) continue;
          final fitting = switch (value) {
            ReferenceValue(:final rowIds)
                when column.type == ColumnType.reference =>
              switch ([
                for (final id in rowIds)
                  if (rowIdsBySheet[reference?.targetSheetId]?.contains(id) ??
                      false)
                    id,
              ]) {
                [] => null,
                final kept when kept.length == rowIds.length => value,
                final kept => ReferenceValue(kept),
              },
            _ => convertCellValue(
              value,
              column.type,
              targetUnit: column.quantityUnit,
              sourceCategories: column.categories,
            ),
          };
          if (fitting != value) fittingByRow[row.id] = fitting;
        }
        final idsOfNewCategories = await _defineNewCategoriesOf(
          column,
          fittingByRow.values,
        );
        for (final MapEntry(key: rowId, value: fitting)
            in fittingByRow.entries) {
          await _store.rows.setCell(
            rowId,
            column.id,
            withNewCategoriesHeldByIdentifier(fitting, idsOfNewCategories),
          );
        }
      }
      final columnIds = columnIdsBySheet[sheet.id]!;
      for (final view in await _store.views.getViews(sheet.id)) {
        final spec = view.spec;
        final citedColumnIds = {
          ?spec.layout.keyColumnId,
          ?spec.query.sort?.columnId,
          ...spec.query.filters.keys,
          ...spec.hiddenColumnIds,
          ?spec.groupBy,
        };
        final cleaned = citedColumnIds
            .where((id) => !columnIds.contains(id))
            .fold(spec, (spec, id) => spec.withoutColumn(id));
        if (cleaned != spec) {
          await _store.views.updateView(view.copyWith(spec: cleaned));
        }
      }
    }
  }

  /// Meant to be written to a file (see `encodeWorkbookFile`).
  Future<WorkbookContent> exportWorkbook() => readWorkbook(_store);

  /// The replacement is atomic and undone in one step. Identifiers are renewed,
  /// and whatever is inconsistent in [content] is left out (a value that does
  /// not fit its column, a reference to a missing row). [content] must have at
  /// least one sheet.
  Future<void> replaceWorkbook(WorkbookContent content) {
    if (content.sheets.isEmpty) {
      throw ArgumentError.value(content, 'content', 'aucune feuille');
    }
    return _change(
      'Remplacement du classeur',
      () => _store.transaction(() => writeWorkbook(_store, content)),
    );
  }

  static const int defaultColumnCount = 6;
  static const int defaultRowCount = 20;

  Future<void> ensureDefaultSheet() async {
    final sheets = await _store.sheets.getSheets();
    // The initial workbook cannot be undone.
    if (sheets.isEmpty) await _withoutRecordingInHistory(createSheet);
  }

  /// The sheet gets Text columns and empty rows. Without [name], it is called
  /// "Feuille N", N being the first free number.
  Future<Sheet> createSheet({
    String? name,
    int columnCount = defaultColumnCount,
    int rowCount = defaultRowCount,
  }) => _change(
    name?.trim().isNotEmpty == true
        ? 'Ajout de la feuille « ${name!.trim()} »'
        : 'Ajout d\'une feuille',
    () async {
      return _store.transaction(() async {
        final existing = await _store.sheets.getSheets();
        final sheet = await _store.sheets.createSheet(
          name: name?.trim().isNotEmpty == true
              ? name!.trim()
              : _nextSheetName(existing),
        );
        for (var i = 0; i < columnCount; i++) {
          await _store.columns.addColumn(sheet.id);
        }
        for (var i = 0; i < rowCount; i++) {
          await _store.rows.addRow(sheet.id);
        }
        return sheet;
      });
    },
  );

  Future<SheetRow> addRow(SheetId sheetId) =>
      _change('Ajout d\'une ligne', () => _store.rows.addRow(sheetId));

  Future<ColumnDef> addColumn(SheetId sheetId) =>
      _change('Ajout d\'une colonne', () => _store.columns.addColumn(sheetId));

  Future<void> deleteView(ViewId id) => _changeNamedInside(() async {
    final view = await _store.views.getView(id);
    await _change(
      view == null
          ? 'Suppression d\'une vue'
          : 'Suppression de la vue « ${view.name} »',
      () => _store.views.deleteView(id),
    );
  });

  /// The view [sheetId] opens on; `null` for the full view. The history is
  /// left untouched if that view already is the default.
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId) =>
      _changeNamedInside(() async {
        final view = viewId == null ? null : await _store.views.getView(viewId);
        await _change(
          view == null
              ? 'Vue complète par défaut'
              : 'Vue par défaut : « ${view.name} »',
          () => _store.transaction(() async {
            final views = await _store.views.getViews(sheetId);
            final current = views.where((view) => view.isDefault).firstOrNull;
            if (current?.id == viewId) return;
            await _store.views.setDefaultView(sheetId, viewId);
          }),
        );
      });

  /// An empty name is rejected. In that case, or if the name is unchanged, the
  /// history is left untouched.
  /// Returns `false`, without changing anything, if [name] is empty, is the
  /// name of the sheet already, or is that of another sheet, whatever its
  /// capitals: two tabs, or two linked sheets, would read the same.
  Future<bool> renameSheet(Sheet sheet, String name) =>
      _changeNamedInside(() async {
        final trimmed = name.trim();
        if (trimmed.isEmpty || trimmed == sheet.name) return false;
        final taken = (await _store.sheets.getSheets()).any(
          (other) =>
              other.id != sheet.id &&
              other.name.toLowerCase() == trimmed.toLowerCase(),
        );
        if (taken) return false;
        await _change(
          'Renommage de la feuille « ${sheet.name} » en « $trimmed »',
          () => _store.transaction(() async {
            await _rewriteFormulasOfTheWorkbook(
              renamedSheet: sheet,
              newName: trimmed,
            );
            await _store.sheets.renameSheet(sheet.id, trimmed);
          }),
        );
        return true;
      });

  /// Reference columns of other sheets that targeted it lose their linked sheet
  /// and their values. Returns `false`, without changing anything, if it is the
  /// last sheet: a workbook always has at least one.
  Future<bool> deleteSheet(SheetId id) => _changeNamedInside(() async {
    final name = (await _store.sheets.getSheets())
        .where((sheet) => sheet.id == id)
        .firstOrNull
        ?.name;
    return _change(
      name == null
          ? 'Suppression d\'une feuille'
          : 'Suppression de la feuille « $name »',
      () => _store.transaction(() async {
        final sheets = await _store.sheets.getSheets();
        if (sheets.length <= 1 || !sheets.any((sheet) => sheet.id == id)) {
          return false;
        }
        for (final other in sheets) {
          if (other.id == id) continue;
          final columns = await _store.columns.getColumns(other.id);
          final linked = [
            for (final column in columns)
              if (column.reference?.targetSheetId == id) column,
          ];
          if (linked.isEmpty) continue;
          final rows = await _store.rows.getRows(other.id);
          for (final column in linked) {
            await _store.columns.updateColumn(
              column.copyWith(
                reference: ReferenceConfig(
                  cardinality: column.reference!.cardinality,
                ),
              ),
            );
            for (final row in rows) {
              if (row[column.id] != null) {
                await _store.rows.setCell(row.id, column.id, null);
              }
            }
          }
        }
        await _store.sheets.deleteSheet(id);
        return true;
      }),
    );
  });

  /// See [deleteColumns]. Returns `false`, without changing anything, if it is
  /// the last column of the sheet.
  Future<bool> deleteColumn(ColumnDef column) => deleteColumns([column]);

  /// Undone in one step. The saved views of their sheets and the searches of
  /// the Reference columns that cited them are updated.
  ///
  /// Returns `false`, without changing anything, if that would leave a sheet
  /// without columns, or if none of them exists any more.
  Future<bool> deleteColumns(Iterable<ColumnDef> columns) => _change(
    switch (columns.toList()) {
      [final column] => 'Suppression de la colonne « ${column.label} »',
      final several => 'Suppression de ${several.length} colonnes',
    },
    () async {
      final requestedIds = {for (final column in columns) column.id};
      final sheetIds = {for (final column in columns) column.sheetId};
      return _store.transaction(() async {
        final deletedIds = <ColumnId>{};
        for (final sheetId in sheetIds) {
          final columnsOfSheet = await _store.columns.getColumns(sheetId);
          final deletedOfSheet = [
            for (final column in columnsOfSheet)
              if (requestedIds.contains(column.id)) column.id,
          ];
          if (deletedOfSheet.length == columnsOfSheet.length) return false;
          deletedIds.addAll(deletedOfSheet);
        }
        if (deletedIds.isEmpty) return false;
        for (final sheet in await _store.sheets.getSheets()) {
          for (final other in await _store.columns.getColumns(sheet.id)) {
            final reference = other.reference;
            if (deletedIds.contains(other.id) ||
                reference == null ||
                !reference.searchColumnIds.any(deletedIds.contains)) {
              continue;
            }
            await _store.columns.updateColumn(
              other.copyWith(
                reference: reference.copyWith(
                  searchColumnIds: [
                    for (final id in reference.searchColumnIds)
                      if (!deletedIds.contains(id)) id,
                  ],
                ),
              ),
            );
          }
        }
        for (final sheetId in sheetIds) {
          for (final view in await _store.views.getViews(sheetId)) {
            final cleaned = deletedIds.fold(
              view.spec,
              (spec, id) => spec.withoutColumn(id),
            );
            if (cleaned != view.spec) {
              await _store.views.updateView(view.copyWith(spec: cleaned));
            }
          }
        }
        for (final id in deletedIds) {
          await _store.columns.deleteColumn(id);
        }
        return true;
      });
    },
  );

  /// See [deleteRows].
  Future<void> deleteRow(SheetRow row) => deleteRows([row]);

  /// Undone in one step. Also removes the rows from the Reference cells that
  /// targeted them.
  Future<void> deleteRows(Iterable<SheetRow> rows) => _change(
    switch (rows.toList()) {
      [final row] => 'Suppression de la ligne ${row.position + 1}',
      final several => 'Suppression de ${several.length} lignes',
    },
    () async {
      final deletedIds = {for (final row in rows) row.id};
      final sheetIdsOfDeleted = {for (final row in rows) row.sheetId};
      return _store.transaction(() async {
        for (final sheet in await _store.sheets.getSheets()) {
          final linked = [
            for (final column in await _store.columns.getColumns(sheet.id))
              if (sheetIdsOfDeleted.contains(column.reference?.targetSheetId))
                column,
          ];
          if (linked.isEmpty) continue;
          for (final other in await _store.rows.getRows(sheet.id)) {
            if (deletedIds.contains(other.id)) continue;
            for (final column in linked) {
              final value = other[column.id];
              if (value is! ReferenceValue ||
                  !value.rowIds.any(deletedIds.contains)) {
                continue;
              }
              final rest = [
                for (final id in value.rowIds)
                  if (!deletedIds.contains(id)) id,
              ];
              await _store.rows.setCell(
                other.id,
                column.id,
                rest.isEmpty ? null : ReferenceValue(rest),
              );
            }
          }
        }
        await _store.rows.deleteRows(deletedIds);
      });
    },
  );

  /// The first entirely empty row of the sheet is reused; otherwise a row is
  /// added at the end.
  ///
  /// Meant for layouts that create an already filled row, such as a kanban
  /// card.
  ///
  /// Throws a [ConstraintRefusalException], without adding anything, if a
  /// value breaks an error-level constraint of its column.
  Future<SheetRow> addRowWith(
    SheetId sheetId,
    Map<ColumnId, CellValue> values,
  ) => _change('Ajout d\'une ligne', () async {
    return _store.transaction(() async {
      final columns = {
        for (final column in await _store.columns.getColumns(sheetId))
          column.id: column,
      };
      for (final MapEntry(key: columnId, :value) in values.entries) {
        final column = columns[columnId];
        if (column == null || !value.fits(column.type)) {
          throw ArgumentError.value(
            value,
            'values',
            'incompatible avec la colonne ${columnId.value}',
          );
        }
      }
      final rows = await _store.rows.getRows(sheetId);
      SheetRow? target;
      for (final row in rows) {
        if (row.isEmpty) {
          target = row;
          break;
        }
      }
      final filled =
          (target ??
                  SheetRow(
                    id: const RowId('row to add'),
                    sheetId: sheetId,
                    position: rows.length,
                  ))
              .copyWith(cells: values);
      // Like a cell typed in an empty row: the columns left empty are not
      // refused, they are pointed out.
      for (final MapEntry(key: columnId, :value) in values.entries) {
        final column = columns[columnId]!;
        _refuseBrokenConstraint(
          column,
          filled,
          value,
          sheetRows: rows,
          sheetColumns: columns.values.toList(),
          linkedSheets: column.constraints.refusesByCondition
              ? await linkedSheetsOf(sheetId)
              : LinkedSheets.none,
        );
      }
      target ??= await _store.rows.addRow(sheetId);
      final stored = <ColumnId, CellValue>{};
      for (final MapEntry(key: columnId, :value) in values.entries) {
        final defined = withNewCategoriesHeldByIdentifier(
          value,
          await _defineNewCategoriesOf(columns[columnId]!, [value]),
        );
        await _store.rows.setCell(target.id, columnId, defined);
        if (defined != null) stored[columnId] = defined;
      }
      return target.copyWith(cells: {...target.cells, ...stored});
    });
  });

  /// Adds a category without assigning it to any cell: a new kanban step, for
  /// example. Returns `false` if the name is empty or already defined.
  Future<bool> addCategory(ColumnDef column, String name) => _change(
    'Ajout de la catégorie « ${name.trim()} » à « ${column.label} »',
    () async {
      final trimmed = name.trim();
      if (trimmed.isEmpty || column.categoryNamed(trimmed) != null) {
        return false;
      }
      await _updateColumn(
        column,
        (current) => current.categoryNamed(trimmed) != null
            ? current
            : current.copyWith(
                categories: [
                  ...current.categories,
                  Category.withNewId(trimmed),
                ],
              ),
      );
      return true;
    },
  );

  /// Removes the category [categoryId] from those of [column], and with it
  /// the color of its pills. The saved views that filtered on it no longer do.
  /// The cells that held it are not written: they keep an identifier that
  /// counts for nothing, and find the category again if the deletion is
  /// undone. Returns `false` if [column] has no such category.
  Future<bool> deleteCategory(ColumnDef column, String categoryId) => _change(
    'Suppression de la catégorie '
    '« ${column.categoryOfId(categoryId)?.name ?? ''} » de « ${column.label} »',
    () => _store.transaction(() async {
      var wasACategory = false;
      await _updateColumn(column, (current) {
        wasACategory = current.categoryOfId(categoryId) != null;
        return current.copyWith(
          categories: [
            for (final other in current.categories)
              if (other.id != categoryId) other,
          ],
          pillColors: {...current.pillColors}..remove(categoryId),
        );
      });
      if (!wasACategory) return false;

      for (final view in await _store.views.getViews(column.sheetId)) {
        final cleaned = view.spec.withoutCategory(column.id, categoryId);
        if (cleaned != view.spec) {
          await _store.views.updateView(view.copyWith(spec: cleaned));
        }
      }
      return true;
    }),
  );

  /// Gives [newName] to the category [categoryId] of [column], which keeps its
  /// place. Only the column is written: cells, filters and pill colors know
  /// the category by its identifier. Returns `false` if [column] has no such
  /// category, or if [newName] is empty or already that of a category.
  Future<bool> renameCategory(
    ColumnDef column,
    String categoryId,
    String newName,
  ) => _change('Renommage de la catégorie '
      '« ${column.categoryOfId(categoryId)?.name ?? ''} » en '
      '« ${newName.trim()} »', () async {
    final name = newName.trim();
    if (name.isEmpty) return false;
    var renamed = false;
    await _updateColumn(column, (current) {
      if (current.categoryOfId(categoryId) == null ||
          current.categoryNamed(name) != null) {
        return current;
      }
      renamed = true;
      return current.copyWith(
        categories: [
          for (final other in current.categories)
            other.id == categoryId
                ? Category(id: categoryId, name: name)
                : other,
        ],
      );
    });
    return renamed;
  });

  Future<void> moveSheet(int from, int to) =>
      _change('Déplacement d\'une feuille', () async {
        final sheets = await _store.sheets.getSheets();
        final ids = _reorderedOrNullIfUnchanged(
          [for (final sheet in sheets) sheet.id],
          from,
          to,
        );
        if (ids != null) await _store.sheets.reorderSheets(ids);
      });

  Future<void> moveColumn(SheetId sheetId, int from, int to) =>
      _change('Déplacement d\'une colonne', () async {
        final columns = await _store.columns.getColumns(sheetId);
        final ids = _reorderedOrNullIfUnchanged(
          [for (final column in columns) column.id],
          from,
          to,
        );
        if (ids != null) await _store.columns.reorderColumns(sheetId, ids);
      });

  /// As [moveRows], for the columns of a sheet, those a view hides
  /// included.
  Future<void> moveColumns(
    SheetId sheetId,
    Set<ColumnId> moved, {
    required ColumnId grabbed,
    required ColumnId target,
  }) => _change(
    moved.length == 1
        ? 'Déplacement d\'une colonne'
        : 'Déplacement de ${moved.length} colonnes',
    () async {
      final reordered = _gatheredAtTargetOrNullIfUnchanged(
        [
          for (final column in await _store.columns.getColumns(sheetId))
            column.id,
        ],
        moved,
        grabbed: grabbed,
        target: target,
      );
      if (reordered != null) {
        await _store.columns.reorderColumns(sheetId, reordered);
      }
    },
  );

  /// [moved] takes the place of [target] among all the rows of their sheet,
  /// those a view hides included, as a column does: dropped on its neighbour, a
  /// row swaps with it.
  Future<void> moveRow(SheetId sheetId, RowId moved, RowId target) =>
      moveRows(sheetId, {moved}, grabbed: moved, target: target);

  /// [moved], gathered in the order of the sheet, take the place of [target]
  /// among all the rows of their sheet, those a view hides included: after it
  /// when [grabbed], the one of them that is dragged, comes before it, before
  /// it otherwise. Nothing moves when [target] is one of them.
  Future<void> moveRows(
    SheetId sheetId,
    Set<RowId> moved, {
    required RowId grabbed,
    required RowId target,
  }) => _change(
    moved.length == 1
        ? 'Déplacement d\'une ligne'
        : 'Déplacement de ${moved.length} lignes',
    () async {
      final positions = await _positionsOfRowsGatheredAtTargetOrNullIfUnchanged(
        sheetId,
        moved,
        grabbed: grabbed,
        target: target,
      );
      if (positions != null) await _store.rows.moveRowsTo(sheetId, positions);
    },
  );

  /// Reads only [moved] and [target], not the order of the whole sheet, which
  /// takes long in a large one.
  Future<Map<RowId, int>?> _positionsOfRowsGatheredAtTargetOrNullIfUnchanged(
    SheetId sheetId,
    Set<RowId> moved, {
    required RowId grabbed,
    required RowId target,
  }) async {
    if (!moved.contains(grabbed) || moved.contains(target)) return null;
    final previousPositions = {
      for (final row in await _store.rows.getRowsById({...moved, target}))
        if (row.sheetId == sheetId) row.id: row.position,
    };
    final targetPosition = previousPositions.remove(target);
    final grabbedPosition = previousPositions[grabbed];
    if (targetPosition == null || grabbedPosition == null) return null;
    final movedBeforeTarget = previousPositions.values
        .where((position) => position < targetPosition)
        .length;
    final firstPosition =
        targetPosition -
        movedBeforeTarget +
        (grabbedPosition < targetPosition ? 1 : 0);
    final movedInOrder = previousPositions.keys.sortedBy<num>(
      (id) => previousPositions[id]!,
    );
    final positions = {
      for (final (index, id) in movedInOrder.indexed) id: firstPosition + index,
    };
    return positions.keys.every((id) => positions[id] == previousPositions[id])
        ? null
        : positions;
  }

  /// An empty name restores the letter. If the name is unchanged, the history
  /// is left untouched.
  /// The formulas, group calcs, calc cells and conditions of the constraints
  /// of the workbook that cite the column take its new name, through a link too
  /// (`Responsable.Salaire`).
  Future<void> renameColumn(ColumnDef column, String name) async {
    final trimmed = name.trim();
    if (trimmed == column.name) return;
    await _change(
      trimmed.isEmpty
          ? 'Suppression du nom de la colonne « ${column.label} »'
          : 'Renommage de la colonne « ${column.label} » en « $trimmed »',
      () => _store.transaction(() async {
        // Without a name, the column is cited by its letter, which stays;
        // a column whose name is cleared is then cited by its letter.
        if (column.name.trim().isNotEmpty) {
          await _rewriteFormulasOfTheWorkbook(
            renamedColumn: column,
            newName: trimmed.isEmpty ? column.letter : trimmed,
          );
        }
        await _updateColumn(
          column,
          (current) => current.copyWith(name: trimmed),
        );
      }),
    );
  }

  /// Writes [newName] in every formula, group calc, calc cell and condition of
  /// a constraint that cites [renamedColumn] or [renamedSheet], read with the
  /// names before the change.
  Future<void> _rewriteFormulasOfTheWorkbook({
    ColumnDef? renamedColumn,
    Sheet? renamedSheet,
    required String newName,
  }) async {
    final engine = _formulaEngine;
    if (engine == null) return;
    final sheets = await _store.sheets.getSheets();
    final columns = {
      for (final sheet in sheets)
        sheet.id: await _store.columns.getColumns(sheet.id),
    };
    for (final sheet in sheets) {
      String renamed(String formula) => formulaWithNewName(
        engine,
        formula,
        from: sheet.id,
        sheets: sheets,
        columnsOf: (sheetId) => columns[sheetId] ?? const [],
        renamedColumn: renamedColumn,
        renamedSheet: renamedSheet,
        newName: newName,
      );
      String renamedCalc(String content) {
        final prefix = content.indexOf(calcPrefix);
        if (prefix < 0 || content.substring(0, prefix).trim().isNotEmpty) {
          return content;
        }
        return content.substring(0, prefix + calcPrefix.length) +
            renamed(content.substring(prefix + calcPrefix.length));
      }

      for (final column in columns[sheet.id]!) {
        final updated = column.copyWith(
          formula: renamed(column.formula),
          constraints: column.constraints.withFormulasRewritten(renamed),
          groupCalc: renamedCalc(column.groupCalc),
          calcCells: {
            for (final MapEntry(:key, :value) in column.calcCells.entries)
              key: renamedCalc(value),
          },
        );
        if (updated != column) await _store.columns.updateColumn(updated);
      }
    }
  }

  Future<void> resizeColumn(ColumnDef column, double width) async {
    final clamped = width
        .clamp(ColumnDef.minWidth, ColumnDef.maxWidth)
        .toDouble();
    if (clamped == column.width) return;
    await _change(
      'Largeur de la colonne « ${column.label} »',
      () =>
          _updateColumn(column, (current) => current.copyWith(width: clamped)),
    );
  }

  /// `null` restores the default height.
  Future<void> resizeRow(SheetRow row, double? height) async {
    final clamped = height
        ?.clamp(SheetRow.minHeight, SheetRow.maxHeight)
        .toDouble();
    if (clamped == row.height) return;
    await _change(
      'Hauteur de la ligne ${row.position + 1}',
      () => _store.rows.setRowHeight(row.id, clamped),
    );
  }

  /// Cells that had an individual setting for these properties lose it: the
  /// setting of the column applies everywhere.
  Future<void> styleColumn(ColumnDef column, CellStyle patch) =>
      _change('Mise en forme de la colonne « ${column.label} »', () async {
        return _store.transaction(() async {
          await _updateColumn(
            column,
            (current) => current.copyWith(style: current.style.merge(patch)),
          );
          final ownStyles = await _store.rows.getCellStylesOfColumn(column.id);
          for (final MapEntry(key: rowId, value: own) in ownStyles.entries) {
            final cleaned = own.without(patch);
            if (cleaned != own) {
              await _store.rows.setCellStyle(rowId, column.id, cleaned);
            }
          }
        });
      });

  Future<void> styleCell(SheetRow row, ColumnDef column, CellStyle patch) =>
      _change(
        'Mise en forme de ${_cellLabel(column, row)}',
        () => _store.rows.setCellStyle(
          row.id,
          column.id,
          (row.styles[column.id] ?? CellStyle.none).merge(patch),
        ),
      );

  /// Picks in the cell the category of [column] named [categoryName], or
  /// takes it out if the cell held it (see [toggleCategory]). A name that
  /// [column] does not define yet becomes one of its categories.
  Future<void> toggleCellCategory(
    SheetRow row,
    ColumnDef column,
    String categoryName,
  ) => _change('Saisie dans ${_cellLabel(column, row)}', () async {
    final name = categoryName.trim();
    if (name.isEmpty) return Future.value();
    return _store.transaction(() async {
      final value = toggleCategory(
        row[column.id],
        name,
        categories: column.categories,
        multiple: column.type == ColumnType.multiCategory,
      );
      await _refuseIfConstraintBroken(column, row, value);
      await _store.rows.setCell(
        row.id,
        column.id,
        withNewCategoriesHeldByIdentifier(
          value,
          await _defineNewCategoriesOf(column, [value]),
        ),
      );
    });
  });

  /// Also the order of the kanban steps. [orderedCategoryIds] holds every
  /// category of the column: one it leaves out goes after them.
  Future<void> reorderCategories(
    ColumnDef column,
    List<String> orderedCategoryIds,
  ) => _change(
    'Ordre des catégories de « ${column.label} »',
    () => _updateColumn(column, (current) {
      final categoriesById = current.categoriesById;
      return current.copyWith(
        categories: [
          for (final id in orderedCategoryIds) ?categoriesById.remove(id),
          ...categoriesById.values,
        ],
      );
    }),
  );

  /// Gives [color], in 32-bit ARGB, to the pills of [key] in [column]: the
  /// identifier of a category of a Category column, or the id of a row of the
  /// linked sheet in a Reference column. `null` gives them back the default
  /// color.
  Future<void> setPillColor(ColumnDef column, String key, int? color) =>
      _change(
        'Couleur d\'une pastille de « ${column.label} »',
        () => _updateColumn(
          column,
          (current) => current.copyWith(
            pillColors: {
              for (final MapEntry(key: other, :value)
                  in current.pillColors.entries)
                if (other != key) other: value,
              key: ?color,
            },
          ),
        ),
      );

  /// The values already in the column stay, even those that break an
  /// error-level constraint: they are pointed out, and only the next entries
  /// are refused.
  Future<void> setColumnConstraints(
    ColumnDef column,
    ColumnConstraints constraints,
  ) => updateColumnConstraints(column, (_) => constraints);

  /// Like [setColumnConstraints], with [update] applied to the constraints as
  /// they are stored: changes made one after the other, before the screen
  /// shows the first one, all add up instead of replacing each other.
  Future<void> updateColumnConstraints(
    ColumnDef column,
    ColumnConstraints Function(ColumnConstraints stored) update,
  ) => _change(
    'Contraintes de la colonne « ${column.label} »',
    () => _updateColumn(
      column,
      (current) => current.copyWith(constraints: update(current.constraints)),
    ),
  );

  Future<void> configureReference(ColumnDef column, ReferenceConfig config) =>
      _change(
        'Liaison de la colonne « ${column.label} »',
        () => _updateColumn(
          column,
          (current) => current.copyWith(reference: config),
        ),
      );

  /// Undone in one step. [change] receives the configuration each column has
  /// as it is stored, so that changing the relation of several columns keeps
  /// the sheet each one is linked to.
  Future<void> configureColumnsReference(
    Iterable<ColumnDef> columns,
    ReferenceConfig Function(ReferenceConfig current) change,
  ) => _change(
    switch (columns.toList()) {
      [final column] => 'Liaison de la colonne « ${column.label} »',
      final several => 'Liaison de ${several.length} colonnes',
    },
    () => _store.transaction(() async {
      for (final column in columns) {
        await _updateColumn(
          column,
          (current) => current.copyWith(
            reference: change(current.reference ?? const ReferenceConfig()),
          ),
        );
      }
    }),
  );

  Future<void> setFormula(ColumnDef column, String formula) => _change(
    'Formule de la colonne « ${column.label} »',
    () =>
        _updateColumn(column, (current) => current.copyWith(formula: formula)),
    mergeKey: ('formula', column.id),
  );

  Future<void> setGroupCalc(ColumnDef column, String content) => _change(
    'Calcul de groupe de la colonne « ${column.label} »',
    () => _updateColumn(
      column,
      (current) => current.copyWith(groupCalc: content),
    ),
    mergeKey: ('group', column.id),
  );

  /// [index] is a zero-based line number. An empty content removes the calc
  /// cell.
  Future<void> setCalcCell(ColumnDef column, int index, String content) =>
      _change(
        'Case de calcul de la colonne « ${column.label} »',
        () => _updateColumn(column, (current) {
          final cells = Map<int, String>.of(current.calcCells);
          if (content.trim().isEmpty) {
            cells.remove(index);
          } else {
            cells[index] = content;
          }
          return current.copyWith(calcCells: cells);
        }),
        mergeKey: ('calc', column.id, index),
      );

  /// Without [name], the view is called "Vue N".
  Future<SavedView> saveView(SheetId sheetId, ViewSpec spec, {String? name}) =>
      _change(
        name?.trim().isNotEmpty == true
            ? 'Enregistrement de la vue « ${name!.trim()} »'
            : 'Enregistrement d\'une vue',
        () async {
          return _store.transaction(() async {
            final existing = await _store.views.getViews(sheetId);
            final names = {for (final view in existing) view.name};
            var label = name?.trim() ?? '';
            if (label.isEmpty) {
              var n = existing.length + 1;
              while (names.contains('Vue $n')) {
                n++;
              }
              label = 'Vue $n';
            }
            return _store.views.createView(
              sheetId,
              name: label,
              spec: spec.normalized,
            );
          });
        },
      );

  /// [changeColumnType] for each of [columns], undone in one step.
  ///
  /// With [quantityUnit], the columns become Quantity columns in that unit
  /// rather than in that of [unitOnBecomingQuantity], and those that already
  /// are get it as by [setQuantityUnit].
  ///
  /// With [reference], the columns become Reference columns linked as it says,
  /// and those that already are get it as by [configureColumnsReference].
  Future<void> changeColumnsType(
    Iterable<ColumnDef> columns,
    ColumnType type, {
    QuantityUnit? quantityUnit,
    ReferenceConfig? reference,
  }) {
    assert(quantityUnit == null || type == ColumnType.quantity);
    assert(reference == null || type == ColumnType.reference);
    return _change(
      switch (columns.toList()) {
        [final column] => 'Type de la colonne « ${column.label} »',
        final several => 'Type de ${several.length} colonnes',
      },
      () => _store.transaction(() async {
        for (final column in columns) {
          if (column.type == type) {
            if (quantityUnit != null) {
              await setQuantityUnit(column, quantityUnit);
            }
            if (reference != null) {
              await _updateColumn(
                column,
                (current) => current.copyWith(reference: reference),
              );
            }
            continue;
          }
          await _convertColumn(
            column,
            type,
            quantityUnit: quantityUnit,
            reference: reference,
          );
        }
      }),
    );
  }

  /// A value that makes no sense in the new type is erased. The whole operation
  /// is atomic: a column never holds values of another type. The values that
  /// become categories make up the categories of the column, in the order of
  /// the rows. A column that becomes a Quantity column takes the unit of
  /// [unitOnBecomingQuantity]; one that stops being one keeps its unit, for the
  /// next time.
  Future<void> changeColumnType(ColumnDef column, ColumnType type) async {
    if (column.type == type) return;
    await _change(
      'Type de la colonne « ${column.label} »',
      () => _store.transaction(() => _convertColumn(column, type)),
    );
  }

  Future<void> _convertColumn(
    ColumnDef column,
    ColumnType type, {
    QuantityUnit? quantityUnit,
    ReferenceConfig? reference,
  }) async {
    final stored = await _storedColumn(column);
    final cells = await _store.rows.getCellsOfColumn(column.id);
    // In the order of the sheet: the first value written with a unit gives
    // the unit of the column, and new categories are added as they come.
    final valuesBefore = [
      for (final rowId in await _store.rows.getRowIds(column.sheetId))
        if (cells[rowId] case final value?) (rowId: rowId, value: value),
    ];
    final sourceUnit = stored.type == ColumnType.quantity
        ? stored.quantityUnit
        : null;
    final targetUnit = type == ColumnType.quantity
        ? quantityUnit ??
              unitOnBecomingQuantity(stored, [
                for (final (rowId: _, :value) in valuesBefore) value,
              ])
        : null;
    await _updateColumn(
      column,
      (current) => current.copyWith(
        type: type,
        reference: type == ColumnType.reference
            ? (reference ?? current.reference ?? const ReferenceConfig())
            : null,
        clearReference: type != ColumnType.reference,
        quantityUnit: targetUnit,
      ),
    );
    for (final view in await _store.views.getViews(column.sheetId)) {
      final cleaned = view.spec.withFilterFitting(column.id, type);
      if (cleaned != view.spec) {
        await _store.views.updateView(view.copyWith(spec: cleaned));
      }
    }
    final changed = <RowId, CellValue?>{};
    for (final (:rowId, value: before) in valuesBefore) {
      final after = convertCellValue(
        before,
        type,
        sourceUnit: sourceUnit,
        targetUnit: targetUnit,
        sourceCategories: stored.categories,
      );
      if (after != before) changed[rowId] = after;
    }
    if (changed.isEmpty) return;
    final idsOfNewCategories = await _defineNewCategoriesOf(
      column,
      changed.values,
    );
    await _store.rows.setCellsOfColumn(column.id, {
      for (final MapEntry(key: rowId, value: after) in changed.entries)
        rowId: withNewCategoriesHeldByIdentifier(after, idsOfNewCategories),
    });
  }

  /// Gives [unit] to a Quantity column. When the previous unit converts to it,
  /// the values are converted (3 km become 3000 m), and so are the filters of
  /// the saved views; otherwise (another dimension, bags and pieces) the
  /// numbers stay as they are. Returns the unit the column had.
  ///
  /// The numbers written in the conditions of the column are not converted:
  /// `Distance <= 3` keeps its 3, which then counts in the new unit.
  Future<QuantityUnit?> setQuantityUnit(ColumnDef column, QuantityUnit unit) =>
      _change(
        'Unité de la colonne « ${column.label} »',
        () => _store.transaction(() async {
          final previous = (await _storedColumn(column)).quantityUnit;
          if (previous == unit) return previous;
          final convertsValues = previous != null && previous.convertsTo(unit);
          await _updateColumn(
            column,
            (current) => current.copyWith(quantityUnit: unit),
          );
          if (!convertsValues) return previous;
          for (final row in await _store.rows.getRows(column.sheetId)) {
            if (row[column.id] case NumberValue(:final number)) {
              await _store.rows.setCell(
                row.id,
                column.id,
                NumberValue(previous.convert(number, unit)),
              );
            }
          }
          for (final view in await _store.views.getViews(column.sheetId)) {
            final converted = view.spec.withQuantityFilterConverted(
              column.id,
              previous,
              unit,
            );
            if (converted != view.spec) {
              await _store.views.updateView(view.copyWith(spec: converted));
            }
          }
          return previous;
        }),
      );

  /// [setQuantityUnit] for each of [columns], undone in one step. Returns the
  /// unit each column had.
  Future<Map<ColumnId, QuantityUnit?>> setColumnsQuantityUnit(
    Iterable<ColumnDef> columns,
    QuantityUnit unit,
  ) => _change(
    switch (columns.toList()) {
      [final column] => 'Unité de la colonne « ${column.label} »',
      final several => 'Unité de ${several.length} colonnes',
    },
    () => _store.transaction(
      () async => {
        for (final column in columns)
          column.id: await setQuantityUnit(column, unit),
      },
    ),
  );

  /// The column as it is stored; [column] if it no longer exists.
  Future<ColumnDef> _storedColumn(ColumnDef column) async {
    for (final current in await _store.columns.getColumns(column.sheetId)) {
      if (current.id == column.id) return current;
    }
    return column;
  }

  /// Returns why the input is refused, if it is; the cell is then unchanged.
  Future<CellEntryRefusal?> enterText(
    SheetRow row,
    ColumnDef column,
    String input,
  ) => _changeNamedInside(() async {
    final stored = await _storedColumn(column);
    final result = parseCellInput(
      stored.type,
      input,
      quantityUnit: stored.quantityUnit,
      categories: stored.categories,
    );
    switch (result) {
      case CellInputRejected(:final error):
        return UnreadableCellInput(error);
      case CellInputOk(:final value):
        // Confirming without changing anything is not a change: nothing to
        // undo.
        if (value == row[column.id]) return null;
        try {
          await _setCellAndItsCategories(row, stored, value);
        } on ConstraintRefusalException catch (refusal) {
          return RefusedByConstraint(refusal.violation);
        }
        return null;
    }
  });

  /// For values that are not typed in (checkbox, date picker…).
  ///
  /// Throws a [ConstraintRefusalException], without writing anything, if
  /// [value] breaks an error-level constraint of [column].
  Future<void> setValue(
    SheetRow row,
    ColumnDef column,
    CellValue? value,
  ) async {
    if (value != null && !value.fits(column.type)) {
      throw ArgumentError.value(
        value,
        'value',
        'incompatible avec une colonne ${column.type.name}',
      );
    }
    if (value == row[column.id]) return;
    await _setCellAndItsCategories(row, column, value);
  }

  /// Like [setValue] for several cells of [row], undone in one step. Values
  /// that do not change are left out. If one of them breaks an error-level
  /// constraint, none is written.
  Future<void> setValues(SheetRow row, Map<ColumnDef, CellValue?> values) {
    for (final MapEntry(key: column, :value) in values.entries) {
      if (value != null && !value.fits(column.type)) {
        throw ArgumentError.value(
          value,
          'values',
          'incompatible avec une colonne ${column.type.name}',
        );
      }
    }
    final changed = {
      for (final MapEntry(key: column, :value) in values.entries)
        if (value != row[column.id]) column: value,
    };
    if (changed.isEmpty) return Future.value();
    return _change(
      'Saisie dans la ligne ${row.position + 1}',
      () => _store.transaction(() async {
        var filled = row;
        for (final MapEntry(key: column, :value) in changed.entries) {
          filled = filled.withCell(column.id, value);
        }
        for (final column in changed.keys) {
          await _refuseIfConstraintBroken(column, filled, filled[column.id]);
        }
        for (final MapEntry(key: column, :value) in changed.entries) {
          await _store.rows.setCell(
            row.id,
            column.id,
            withNewCategoriesHeldByIdentifier(
              value,
              await _defineNewCategoriesOf(column, [value]),
            ),
          );
        }
      }),
    );
  }

  /// Empties the cells of [rows] in [columns], undone in one step. The cells
  /// already empty are left out, and so are those of Formula columns, which
  /// are computed. If emptying one of them breaks an error-level constraint,
  /// none is emptied: throws a [ConstraintRefusalException].
  Future<void> clearCells(
    Iterable<SheetRow> rows,
    Iterable<ColumnDef> columns,
  ) {
    final writes = [
      for (final row in rows)
        (
          row: row,
          values: <ColumnDef, CellValue?>{
            for (final column in columns)
              if (column.type != ColumnType.formula && row[column.id] != null)
                column: null,
          },
        ),
    ];
    return _writeCells(
      writes,
      oneCell: (column, row) => 'Effacement de ${_cellLabel(column, row)}',
      severalCells: (count) => 'Effacement de $count cellules',
    );
  }

  /// Writes what the fill handle gives (see [filledCells]), undone in one
  /// step. If a value breaks an error-level constraint of its column, nothing
  /// is written: throws a [ConstraintRefusalException].
  Future<void> fillCells(List<RowWrite> writes) => _writeCells(
    writes,
    oneCell: (column, row) => 'Recopie dans ${_cellLabel(column, row)}',
    severalCells: (count) => 'Recopie dans $count cellules',
  );

  /// Writes what a paste gives (see [pastedCells]), undone in one step:
  /// [writes] in their rows, and the values of each of [addedRows] in a row
  /// added at the end of [sheetId]. If a value breaks an error-level
  /// constraint of its column, nothing is written, and no row is added: throws
  /// a [ConstraintRefusalException].
  Future<void> pasteCells(
    SheetId sheetId,
    List<RowWrite> writes, {
    List<Map<ColumnDef, CellValue>> addedRows = const [],
  }) => _writeCells(
    writes,
    rowsAddedTo: sheetId,
    addedRows: addedRows,
    oneCell: (column, row) => 'Collage dans ${_cellLabel(column, row)}',
    severalCells: (count) => 'Collage dans $count cellules',
  );

  /// Each of [addedRows] holds the values of a row to add at the end of
  /// [rowsAddedTo].
  ///
  /// The entry of the history is named [oneCell] or [severalCells], after the
  /// number of cells written. Nothing written, no entry.
  Future<void> _writeCells(
    List<RowWrite> writes, {
    SheetId? rowsAddedTo,
    List<Map<ColumnDef, CellValue>> addedRows = const [],
    required String Function(ColumnDef column, SheetRow row) oneCell,
    required String Function(int count) severalCells,
  }) {
    final written = [
      for (final write in writes)
        if (write.values.isNotEmpty) write,
    ];
    final allValues = <Map<ColumnDef, CellValue?>>[
      for (final (row: _, :values) in written) values,
      ...addedRows,
    ];
    for (final values in allValues) {
      for (final MapEntry(key: column, :value) in values.entries) {
        if (value != null && !value.fits(column.type)) {
          throw ArgumentError.value(
            value,
            'writes',
            'incompatible avec une colonne ${column.type.name}',
          );
        }
      }
    }
    final count = allValues.fold(0, (count, values) => count + values.length);
    if (count == 0 && addedRows.isEmpty) return Future.value();
    return _change(
      switch (written) {
        [(:final row, :final values)]
            when values.length == 1 && addedRows.isEmpty =>
          oneCell(values.keys.single, row),
        _ => severalCells(count),
      },
      () => _store.transaction(() async {
        for (final (:row, :values) in written) {
          final filled = values.entries.fold(
            row,
            (filled, cell) => filled.withCell(cell.key.id, cell.value),
          );
          for (final MapEntry(key: column, :value) in values.entries) {
            await _refuseIfConstraintBroken(column, filled, value);
          }
        }
        final valuesByColumn = <ColumnId, (ColumnDef, List<CellValue?>)>{};
        for (final values in allValues) {
          for (final MapEntry(key: column, :value) in values.entries) {
            (valuesByColumn[column.id] ??= (column, [])).$2.add(value);
          }
        }
        final idsOfNewCategories = {
          for (final MapEntry(key: columnId, value: (column, values))
              in valuesByColumn.entries)
            columnId: await _defineNewCategoriesOf(column, values),
        };
        Future<void> setCell(
          SheetRow row,
          ColumnDef column,
          CellValue? value,
        ) => _store.rows.setCell(
          row.id,
          column.id,
          withNewCategoriesHeldByIdentifier(
            value,
            idsOfNewCategories[column.id]!,
          ),
        );

        for (final (:row, :values) in written) {
          for (final MapEntry(key: column, :value) in values.entries) {
            await setCell(row, column, value);
          }
        }
        for (final values in addedRows) {
          final added = await _store.rows.addRow(rowsAddedTo!);
          final filled = added.copyWith(
            cells: {
              for (final MapEntry(key: column, :value) in values.entries)
                column.id: value,
            },
          );
          // After the rows before it are written: two pasted rows may not
          // hold the same value of a column without duplicates.
          for (final MapEntry(key: column, :value) in values.entries) {
            await _refuseIfConstraintBroken(column, filled, value);
          }
          for (final MapEntry(key: column, :value) in values.entries) {
            await setCell(added, column, value);
          }
        }
      }),
    );
  }

  Future<void> _setCellAndItsCategories(
    SheetRow row,
    ColumnDef column,
    CellValue? value,
  ) => _change(
    '${value == null ? 'Effacement de' : 'Saisie dans'} '
    '${_cellLabel(column, row)}',
    () => _store.transaction(() async {
      await _refuseIfConstraintBroken(column, row, value);
      await _store.rows.setCell(
        row.id,
        column.id,
        withNewCategoriesHeldByIdentifier(
          value,
          await _defineNewCategoriesOf(column, [value]),
        ),
      );
    }),
  );

  /// Throws a [ConstraintRefusalException] if [value] breaks, in [row], an
  /// error-level constraint of [column] as it is stored.
  Future<void> _refuseIfConstraintBroken(
    ColumnDef column,
    SheetRow row,
    CellValue? value,
  ) async {
    // The copy of the caller is enough to tell that the column refuses
    // nothing, which is the usual case.
    if (!column.constraints.refusesAnything) return;
    final sheetColumns = await _store.columns.getColumns(column.sheetId);
    final stored = sheetColumns.firstWhere(
      (other) => other.id == column.id,
      orElse: () => column,
    );
    _refuseBrokenConstraint(
      stored,
      row,
      value,
      sheetRows: stored.constraints.needsSheetRowsToRefuse
          ? await _store.rows.getRows(stored.sheetId)
          : const [],
      sheetColumns: sheetColumns,
      linkedSheets: stored.constraints.refusesByCondition
          ? await linkedSheetsOf(stored.sheetId)
          : LinkedSheets.none,
    );
  }

  /// What the formulas of [sheetId] read of the other sheets, through its
  /// Reference columns or those that point to it: give it to `SheetFormulas`.
  Future<LinkedSheets> linkedSheetsOf(SheetId sheetId) async {
    final sheets = await _store.sheets.getSheets();
    final columns = {
      for (final sheet in sheets)
        sheet.id: await _store.columns.getColumns(sheet.id),
    };
    return LinkedSheets(
      sheets: sheets,
      columns: columns,
      rows: {
        for (final linked in LinkedSheets.reachableFrom(sheetId, columns))
          if (linked != sheetId) linked: await _store.rows.getRows(linked),
      },
    );
  }

  /// [sheetRows] are needed only to refuse duplicates, or a value against a
  /// condition; [sheetColumns] and [linkedSheets] only for the latter.
  void _refuseBrokenConstraint(
    ColumnDef column,
    SheetRow row,
    CellValue? value, {
    required List<SheetRow> sheetRows,
    required List<ColumnDef> sheetColumns,
    LinkedSheets linkedSheets = LinkedSheets.none,
  }) {
    final engine = _formulaEngine;
    final violation = constraintRefusingValue(
      column,
      row,
      value,
      sheetRows: sheetRows,
      formulasOver: engine == null
          ? null
          : (rows) => SheetFormulas(
              engine: engine,
              columns: sheetColumns,
              rows: rows,
              now: _clock(),
              linkedSheets: linkedSheets,
            ),
    );
    if (violation != null) {
      throw ConstraintRefusalException(
        row.withCell(column.id, value),
        violation,
      );
    }
  }

  static String _nextSheetName(List<Sheet> existing) {
    final names = {for (final sheet in existing) sheet.name};
    var n = existing.length + 1;
    while (names.contains('Feuille $n')) {
      n++;
    }
    return 'Feuille $n';
  }

  static List<T>? _reorderedOrNullIfUnchanged<T>(
    List<T> items,
    int from,
    int to,
  ) {
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= items.length ||
        to >= items.length) {
      return null;
    }
    final result = List<T>.of(items);
    result.insert(to, result.removeAt(from));
    return result;
  }

  /// [moved], in the order of [items], placed together where [target] is:
  /// after it when [grabbed] comes before it, before it otherwise.
  static List<T>? _gatheredAtTargetOrNullIfUnchanged<T>(
    List<T> items,
    Set<T> moved, {
    required T grabbed,
    required T target,
  }) {
    final grabbedIndex = items.indexOf(grabbed);
    final targetIndex = items.indexOf(target);
    if (grabbedIndex < 0 ||
        targetIndex < 0 ||
        !moved.contains(grabbed) ||
        moved.contains(target)) {
      return null;
    }
    final result = [
      for (final item in items)
        if (!moved.contains(item)) item,
    ];
    final targetIndexAmongTheOthers = result.indexOf(target);
    result.insertAll(
      grabbedIndex < targetIndex
          ? targetIndexAmongTheOthers + 1
          : targetIndexAmongTheOthers,
      [
        for (final item in items)
          if (moved.contains(item)) item,
      ],
    );
    return ListEquality<T>().equals(result, items) ? null : result;
  }
}
