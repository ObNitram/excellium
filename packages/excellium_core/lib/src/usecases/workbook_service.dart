import '../logic/categories.dart';
import '../logic/cell_input.dart';
import '../logic/constraints.dart';
import '../logic/formula_paths.dart';
import '../logic/formulas.dart';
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
  /// [clock] is what `Aujourdhui()` reads in those conditions.
  WorkbookService(
    ExcelliumStore store, {
    UndoHistory? history,
    this._formulaEngine,
    DateTime Function()? clock,
  }) : _store = store,
       history = history ?? UndoHistory(store),
       _clock = clock ?? DateTime.now;

  final ExcelliumStore _store;
  final UndoHistory history;
  final FormulaEngine? _formulaEngine;
  final DateTime Function() _clock;

  /// An action that calls another one is recorded only once.
  int _nestedChangeDepth = 0;

  /// Keeps the state of the workbook in the history, then runs [action].
  /// [mergeKey] merges as-you-type input; [changed] tells, from the result,
  /// whether anything changed.
  Future<T> _change<T>(
    Future<T> Function() action, {
    Object? mergeKey,
    bool Function(T result)? changed,
  }) async {
    if (_nestedChangeDepth > 0) return action();
    _nestedChangeDepth++;
    var recorded = false;
    try {
      recorded = await history.record(mergeKey: mergeKey);
      final result = await action();
      if (recorded && changed != null && !changed(result)) {
        history.discardLast();
      }
      return result;
    } catch (_) {
      if (recorded) history.discardLast();
      rethrow;
    } finally {
      _nestedChangeDepth--;
    }
  }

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

  /// A category is always one of those of its column: [values] that bring new
  /// ones add them to it, in the order they come. To be called in the
  /// transaction that writes the values.
  Future<void> _addCategoriesOf(
    ColumnDef column,
    Iterable<CellValue?> values,
  ) async {
    // The copy of the caller is enough to tell that there is nothing to add,
    // which is the usual case: a column is not written for nothing.
    final known = column.options;
    if (withCategoriesOf(known, values).length == known.length) return;
    await _updateColumn(
      column,
      (current) =>
          current.copyWith(options: withCategoriesOf(current.options, values)),
    );
  }

  Future<T> _withoutRecordingInHistory<T>(Future<T> Function() action) async {
    _nestedChangeDepth++;
    try {
      return await action();
    } finally {
      _nestedChangeDepth--;
    }
  }

  /// Returns `false` if there is nothing to undo.
  Future<bool> undo() => history.undo();

  /// Returns `false` if there is nothing to redo.
  Future<bool> redo() => history.redo();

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
  }) => _change(() async {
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
  });

  Future<SheetRow> addRow(SheetId sheetId) =>
      _change(() => _store.rows.addRow(sheetId));

  Future<ColumnDef> addColumn(SheetId sheetId) =>
      _change(() => _store.columns.addColumn(sheetId));

  Future<void> deleteView(ViewId id) =>
      _change(() => _store.views.deleteView(id));

  /// The view [sheetId] opens on; `null` for the full view. The history is
  /// left untouched if that view already is the default.
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId) => _change<bool>(
    () => _store.transaction(() async {
      final views = await _store.views.getViews(sheetId);
      final current = views.where((view) => view.isDefault).firstOrNull;
      if (current?.id == viewId) return false;
      await _store.views.setDefaultView(sheetId, viewId);
      return true;
    }),
    changed: (changed) => changed,
  );

  /// An empty name is rejected. In that case, or if the name is unchanged, the
  /// history is left untouched.
  /// Returns `false`, without changing anything, if [name] is empty, is the
  /// name of the sheet already, or is that of another sheet, whatever its
  /// capitals: two tabs, or two linked sheets, would read the same.
  Future<bool> renameSheet(Sheet sheet, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == sheet.name) return false;
    final taken = (await _store.sheets.getSheets()).any(
      (other) =>
          other.id != sheet.id &&
          other.name.toLowerCase() == trimmed.toLowerCase(),
    );
    if (taken) return false;
    await _change(
      () => _store.transaction(() async {
        await _rewriteFormulasOfTheWorkbook(
          renamedSheet: sheet,
          newName: trimmed,
        );
        await _store.sheets.renameSheet(sheet.id, trimmed);
      }),
    );
    return true;
  }

  /// Reference columns of other sheets that targeted it lose their linked sheet
  /// and their values. Returns `false`, without changing anything, if it is the
  /// last sheet: a workbook always has at least one.
  Future<bool> deleteSheet(SheetId id) => _change(() async {
    return _store.transaction(() async {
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
    });
  }, changed: (done) => done);

  /// See [deleteColumns]. Returns `false`, without changing anything, if it is
  /// the last column of the sheet.
  Future<bool> deleteColumn(ColumnDef column) => deleteColumns([column]);

  /// Undone in one step. The saved views of their sheets and the searches of
  /// the Reference columns that cited them are updated.
  ///
  /// Returns `false`, without changing anything, if that would leave a sheet
  /// without columns, or if none of them exists any more.
  Future<bool> deleteColumns(Iterable<ColumnDef> columns) => _change(() async {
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
  }, changed: (done) => done);

  /// See [deleteRows].
  Future<void> deleteRow(SheetRow row) => deleteRows([row]);

  /// Undone in one step. Also removes the rows from the Reference cells that
  /// targeted them.
  Future<void> deleteRows(Iterable<SheetRow> rows) => _change(() async {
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
  });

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
  ) => _change(() async {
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
      for (final MapEntry(key: columnId, :value) in values.entries) {
        await _addCategoriesOf(columns[columnId]!, [value]);
        await _store.rows.setCell(target.id, columnId, value);
      }
      return target.copyWith(cells: {...target.cells, ...values});
    });
  });

  /// Adds a category without assigning it to any cell: a new kanban step, for
  /// example. Returns `false` if the name is empty or already defined.
  Future<bool> addCategory(ColumnDef column, String name) => _change(() async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || column.options.contains(trimmed)) return false;
    await _updateColumn(
      column,
      (current) => current.options.contains(trimmed)
          ? current
          : current.copyWith(options: [...current.options, trimmed]),
    );
    return true;
  }, changed: (done) => done);

  /// Removes [category] from those of [column] and from the cells that hold
  /// it: a cell of a single-category column becomes empty, a cell of a
  /// multiple-category one loses it. The saved views that filtered on it no
  /// longer do. Returns `false` if [column] has no such category.
  Future<bool> deleteCategory(ColumnDef column, String category) =>
      _change(() async {
        final name = category.trim();
        return _store.transaction(() async {
          var wasACategory = false;
          await _updateColumn(column, (current) {
            wasACategory = current.options.contains(name);
            return current.copyWith(
              options: [
                for (final other in current.options)
                  if (other != name) other,
              ],
              pillColors: {...current.pillColors}..remove(name),
            );
          });
          if (!wasACategory) return false;

          for (final row in await _store.rows.getRows(column.sheetId)) {
            final value = row[column.id];
            if (value is! CategoryValue || !value.categories.contains(name)) {
              continue;
            }
            final remaining = [
              for (final other in value.categories)
                if (other != name) other,
            ];
            await _store.rows.setCell(
              row.id,
              column.id,
              remaining.isEmpty ? null : CategoryValue(remaining),
            );
          }
          for (final view in await _store.views.getViews(column.sheetId)) {
            final cleaned = view.spec.withoutCategory(column.id, name);
            if (cleaned != view.spec) {
              await _store.views.updateView(view.copyWith(spec: cleaned));
            }
          }
          return true;
        });
      }, changed: (done) => done);

  /// Gives [newName] to [category] in [column]: in its list, where it keeps its
  /// place, in the cells that hold it and in the filters of the saved views.
  /// Returns `false` if [column] has no such category, or if [newName] is empty
  /// or already that of another category.
  Future<bool> renameCategory(
    ColumnDef column,
    String category,
    String newName,
  ) => _change(() async {
    final oldName = category.trim();
    final name = newName.trim();
    if (name.isEmpty || name == oldName) return false;
    return _store.transaction(() async {
      var renamed = false;
      await _updateColumn(column, (current) {
        if (!current.options.contains(oldName) ||
            current.options.contains(name)) {
          return current;
        }
        renamed = true;
        return current.copyWith(
          options: [
            for (final other in current.options)
              other == oldName ? name : other,
          ],
          pillColors: {
            for (final MapEntry(:key, :value) in current.pillColors.entries)
              key == oldName ? name : key: value,
          },
        );
      });
      if (!renamed) return false;

      for (final row in await _store.rows.getRows(column.sheetId)) {
        final value = row[column.id];
        if (value is! CategoryValue || !value.categories.contains(oldName)) {
          continue;
        }
        await _store.rows.setCell(
          row.id,
          column.id,
          CategoryValue([
            for (final other in value.categories)
              other == oldName ? name : other,
          ]),
        );
      }
      for (final view in await _store.views.getViews(column.sheetId)) {
        final updated = view.spec.withRenamedCategory(column.id, oldName, name);
        if (updated != view.spec) {
          await _store.views.updateView(view.copyWith(spec: updated));
        }
      }
      return true;
    });
  }, changed: (done) => done);

  Future<void> moveSheet(int from, int to) => _change(() async {
    final sheets = await _store.sheets.getSheets();
    final ids = _reorderedOrNullIfUnchanged(
      [for (final sheet in sheets) sheet.id],
      from,
      to,
    );
    if (ids != null) await _store.sheets.reorderSheets(ids);
  });

  Future<void> moveColumn(SheetId sheetId, int from, int to) =>
      _change(() async {
        final columns = await _store.columns.getColumns(sheetId);
        final ids = _reorderedOrNullIfUnchanged(
          [for (final column in columns) column.id],
          from,
          to,
        );
        if (ids != null) await _store.columns.reorderColumns(sheetId, ids);
      });

  /// An empty name restores the letter. If the name is unchanged, the history
  /// is left untouched.
  /// The formulas, group calcs, calc cells and conditions of the constraints
  /// of the workbook that cite the column take its new name, through a link too
  /// (`Responsable.Salaire`).
  Future<void> renameColumn(ColumnDef column, String name) async {
    final trimmed = name.trim();
    if (trimmed == column.name) return;
    await _change(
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
    await _change(() => _store.rows.setRowHeight(row.id, clamped));
  }

  /// Cells that had an individual setting for these properties lose it: the
  /// setting of the column applies everywhere.
  Future<void> styleColumn(ColumnDef column, CellStyle patch) =>
      _change(() async {
        return _store.transaction(() async {
          await _updateColumn(
            column,
            (current) => current.copyWith(style: current.style.merge(patch)),
          );
          final rows = await _store.rows.getRows(column.sheetId);
          for (final row in rows) {
            final own = row.styles[column.id];
            if (own == null) continue;
            final cleaned = own.without(patch);
            if (cleaned != own) {
              await _store.rows.setCellStyle(row.id, column.id, cleaned);
            }
          }
        });
      });

  Future<void> styleCell(SheetRow row, ColumnDef column, CellStyle patch) =>
      _change(
        () => _store.rows.setCellStyle(
          row.id,
          column.id,
          (row.styles[column.id] ?? CellStyle.none).merge(patch),
        ),
      );

  /// Also adds the category to those of the column if it is new.
  Future<void> toggleCellCategory(
    SheetRow row,
    ColumnDef column,
    String category,
  ) => _change(() async {
    final name = category.trim();
    if (name.isEmpty) return Future.value();
    return _store.transaction(() async {
      final value = toggleCategory(
        row[column.id],
        name,
        multiple: column.type == ColumnType.multiCategory,
      );
      await _refuseIfConstraintBroken(column, row, value);
      await _addCategoriesOf(column, [CategoryValue.single(name)]);
      await _store.rows.setCell(row.id, column.id, value);
    });
  });

  /// Also the order of the kanban steps. [ordered] holds every category of
  /// the column.
  Future<void> reorderCategories(ColumnDef column, List<String> ordered) =>
      _change(
        () => _updateColumn(
          column,
          (current) => current.copyWith(options: ordered),
        ),
      );

  /// Gives [color], in 32-bit ARGB, to the pills of [key] in [column]: a
  /// category of a Category column, or the id of a row of the linked sheet in
  /// a Reference column. `null` gives them back the default color.
  Future<void> setPillColor(ColumnDef column, String key, int? color) =>
      _change(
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
    () => _updateColumn(
      column,
      (current) => current.copyWith(constraints: update(current.constraints)),
    ),
  );

  Future<void> configureReference(ColumnDef column, ReferenceConfig config) =>
      _change(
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
    () =>
        _updateColumn(column, (current) => current.copyWith(formula: formula)),
    mergeKey: ('formula', column.id),
  );

  Future<void> setGroupCalc(ColumnDef column, String content) => _change(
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
      _change(() async {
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
      });

  /// [changeColumnType] for each of [columns], undone in one step.
  ///
  /// With [quantityUnit], the columns become Quantity columns in that unit
  /// rather than in that of [unitOnBecomingQuantity], and those that already
  /// are get it as by [setQuantityUnit].
  Future<void> changeColumnsType(
    Iterable<ColumnDef> columns,
    ColumnType type, {
    QuantityUnit? quantityUnit,
  }) {
    assert(quantityUnit == null || type == ColumnType.quantity);
    return _change(
      () => _store.transaction(() async {
        // Converting a column only writes its own cells: the rows read once
        // stay valid for the other columns of the sheet.
        final rowsBySheet = <SheetId, List<SheetRow>>{};
        for (final column in columns) {
          if (column.type == type) {
            if (quantityUnit != null) {
              await setQuantityUnit(column, quantityUnit);
            }
            continue;
          }
          final rows = rowsBySheet[column.sheetId] ??= await _store.rows
              .getRows(column.sheetId);
          await _convertColumn(column, type, rows, quantityUnit: quantityUnit);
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
      () => _store.transaction(
        () async => _convertColumn(
          column,
          type,
          await _store.rows.getRows(column.sheetId),
        ),
      ),
    );
  }

  /// [rows] are the rows of the sheet of [column], as they are stored.
  Future<void> _convertColumn(
    ColumnDef column,
    ColumnType type,
    List<SheetRow> rows, {
    QuantityUnit? quantityUnit,
  }) async {
    final stored = await _storedColumn(column);
    final sourceUnit = stored.type == ColumnType.quantity
        ? stored.quantityUnit
        : null;
    final targetUnit = type == ColumnType.quantity
        ? quantityUnit ??
              unitOnBecomingQuantity(stored, [
                for (final row in rows) row[column.id],
              ])
        : null;
    await _updateColumn(
      column,
      (current) => current.copyWith(
        type: type,
        reference: type == ColumnType.reference
            ? (current.reference ?? const ReferenceConfig())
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
    final converted = <CellValue?>[];
    for (final row in rows) {
      final before = row[column.id];
      if (before == null) continue;
      final after = convertCellValue(
        before,
        type,
        sourceUnit: sourceUnit,
        targetUnit: targetUnit,
      );
      converted.add(after);
      if (after != before) {
        await _store.rows.setCell(row.id, column.id, after);
      }
    }
    await _addCategoriesOf(column, converted);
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
        changed: (previous) => previous != unit,
      );

  /// [setQuantityUnit] for each of [columns], undone in one step. Returns the
  /// unit each column had.
  Future<Map<ColumnId, QuantityUnit?>> setColumnsQuantityUnit(
    Iterable<ColumnDef> columns,
    QuantityUnit unit,
  ) => _change(
    () => _store.transaction(
      () async => {
        for (final column in columns)
          column.id: await setQuantityUnit(column, unit),
      },
    ),
    changed: (previousUnits) =>
        previousUnits.values.any((previous) => previous != unit),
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
  ) async {
    final stored = await _storedColumn(column);
    final result = parseCellInput(
      stored.type,
      input,
      quantityUnit: stored.quantityUnit,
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
  }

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
      () => _store.transaction(() async {
        var filled = row;
        for (final MapEntry(key: column, :value) in changed.entries) {
          filled = filled.withCell(column.id, value);
        }
        for (final column in changed.keys) {
          await _refuseIfConstraintBroken(column, filled, filled[column.id]);
        }
        for (final MapEntry(key: column, :value) in changed.entries) {
          await _addCategoriesOf(column, [value]);
          await _store.rows.setCell(row.id, column.id, value);
        }
      }),
    );
  }

  Future<void> _setCellAndItsCategories(
    SheetRow row,
    ColumnDef column,
    CellValue? value,
  ) => _change(
    () => _store.transaction(() async {
      await _refuseIfConstraintBroken(column, row, value);
      await _addCategoriesOf(column, [value]);
      await _store.rows.setCell(row.id, column.id, value);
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
}
