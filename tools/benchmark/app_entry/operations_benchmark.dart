// Entry point of the measured application: `tools/benchmark` copies this
// folder into `app/tool/benchmark/` of each version it measures, and builds
// the application from it in profile mode. It is not part of the application.
//
// It imports the workbook of `app/tool/large_workbook.dart` at the requested
// size, shows it in the real application, then runs the basic operations one
// after the other through the same providers the interface calls, and prints
// how long each one takes until the screen is up to date again.
//
// Every line meant for the driver starts with `BENCHMARK `, followed by a JSON
// object; the last one is `BENCHMARK DONE`.
import 'dart:async';
import 'dart:convert';

import 'package:excellium_app/app/excellium_app.dart';
import 'package:excellium_app/bootstrap/assistant.dart';
import 'package:excellium_app/bootstrap/clipboard.dart';
import 'package:excellium_app/bootstrap/file_dialogs.dart';
import 'package:excellium_app/bootstrap/formulas.dart';
import 'package:excellium_app/bootstrap/fractional_scale.dart';
import 'package:excellium_app/bootstrap/google_drive.dart';
import 'package:excellium_app/bootstrap/link_opener.dart';
import 'package:excellium_app/bootstrap/storage.dart';
import 'package:excellium_app/bootstrap/workbook_catalog.dart';
import 'package:excellium_app/bootstrap/workbook_storage.dart';
import 'package:excellium_app/bootstrap/workbook_windows.dart';
import 'package:excellium_app/features/assistant/api_key_store.dart';
import 'package:excellium_app/features/assistant/assistant_chat.dart';
import 'package:excellium_app/features/clipboard/system_clipboard.dart';
import 'package:excellium_app/features/files/file_dialogs.dart';
import 'package:excellium_app/features/files/google_drive.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/features/workbook/workbook_providers.dart';
import 'package:excellium_app/features/workbooks/current_workbook.dart';
import 'package:excellium_app/features/workbooks/workbook_catalog.dart';
import 'package:excellium_app/features/workbooks/workbook_storage.dart';
import 'package:excellium_app/features/workbooks/workbook_windows.dart';
import 'package:excellium_app/shared/linked_text.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../large_workbook.dart' show largeWorkbook;
import 'benchmark_environment.dart';

/// The operations in the order the report lists them; they run in another
/// order, the ones that may last minutes last. The labels are those of the
/// report.
const operationCatalog = [
  (id: 'import_workbook', group: 'Classeur', label: 'Importer le classeur'),
  (id: 'open_sheet', group: 'Classeur', label: 'Ouvrir la feuille'),
  (id: 'select_cell', group: 'Se déplacer', label: 'Sélectionner une case'),
  (
    id: 'select_column',
    group: 'Se déplacer',
    label: 'Sélectionner une colonne',
  ),
  (
    id: 'go_to_last_row',
    group: 'Se déplacer',
    label: 'Aller à la dernière ligne',
  ),
  (
    id: 'switch_sheet',
    group: 'Se déplacer',
    label: 'Passer sur une autre feuille',
  ),
  (
    id: 'back_to_large_sheet',
    group: 'Se déplacer',
    label: 'Revenir sur la grande feuille',
  ),
  (id: 'write_empty_cell', group: 'Cases', label: 'Écrire dans une case vide'),
  (id: 'edit_text', group: 'Cases', label: 'Modifier un texte'),
  (
    id: 'edit_number',
    group: 'Cases',
    label: 'Modifier un nombre repris par une formule',
  ),
  (id: 'check_checkbox', group: 'Cases', label: 'Cocher une case à cocher'),
  (id: 'change_category', group: 'Cases', label: 'Changer une catégorie'),
  (id: 'clear_cell', group: 'Cases', label: 'Effacer une case'),
  (id: 'bold_cell', group: 'Cases', label: 'Mettre une case en gras'),
  (id: 'paste_100_cells', group: 'Cases', label: 'Coller 100 cases'),
  (id: 'clear_100_cells', group: 'Cases', label: 'Effacer 100 cases'),
  (id: 'add_row', group: 'Lignes', label: 'Ajouter une ligne'),
  (id: 'resize_row', group: 'Lignes', label: 'Changer la hauteur d’une ligne'),
  (
    id: 'swap_neighbour_rows',
    group: 'Lignes',
    label: 'Échanger deux lignes voisines',
  ),
  (
    id: 'move_middle_row_to_top',
    group: 'Lignes',
    label: 'Déplacer une ligne du milieu au début',
  ),
  (id: 'delete_row', group: 'Lignes', label: 'Supprimer une ligne'),
  (id: 'delete_100_rows', group: 'Lignes', label: 'Supprimer 100 lignes'),
  (id: 'undo_entry', group: 'Annuler et rétablir', label: 'Annuler une saisie'),
  (
    id: 'redo_entry',
    group: 'Annuler et rétablir',
    label: 'Rétablir une saisie',
  ),
  (
    id: 'undo_delete_100_rows',
    group: 'Annuler et rétablir',
    label: 'Annuler la suppression de 100 lignes',
  ),
  (id: 'sort', group: 'Vue', label: 'Trier par un nombre'),
  (id: 'clear_sort', group: 'Vue', label: 'Enlever le tri'),
  (id: 'filter_category', group: 'Vue', label: 'Filtrer sur une catégorie'),
  (id: 'clear_filter', group: 'Vue', label: 'Enlever le filtre'),
  (id: 'filter_text', group: 'Vue', label: 'Filtrer un texte (« contient »)'),
  (id: 'group_rows', group: 'Vue', label: 'Grouper par catégorie'),
  (id: 'hide_column', group: 'Vue', label: 'Masquer une colonne'),
  (id: 'kanban', group: 'Vue', label: 'Afficher en kanban'),
  (id: 'calendar', group: 'Vue', label: 'Afficher en calendrier'),
  (id: 'timeline', group: 'Vue', label: 'Afficher en chronologie'),
  (id: 'back_to_grid', group: 'Vue', label: 'Revenir à la grille'),
  (id: 'add_column', group: 'Colonnes', label: 'Ajouter une colonne'),
  (id: 'rename_column', group: 'Colonnes', label: 'Renommer une colonne'),
  (id: 'widen_column', group: 'Colonnes', label: 'Élargir une colonne'),
  (
    id: 'swap_neighbour_columns',
    group: 'Colonnes',
    label: 'Échanger deux colonnes voisines',
  ),
  (id: 'rename_category', group: 'Colonnes', label: 'Renommer une catégorie'),
  (id: 'delete_category', group: 'Colonnes', label: 'Supprimer une catégorie'),
  (id: 'bold_column', group: 'Colonnes', label: 'Mettre une colonne en gras'),
  (id: 'delete_column', group: 'Colonnes', label: 'Supprimer une colonne'),
  (
    id: 'change_column_type',
    group: 'Colonnes',
    label: 'Changer le type d’une colonne (pourcentage → texte)',
  ),
];

final class BenchmarkParameters {
  BenchmarkParameters.read()
    : rowCount = int.parse(benchmarkSetting('rows') ?? '10000'),
      skipped = _names(benchmarkSetting('skip')),
      only = _names(benchmarkSetting('only')),
      longestOperation = Duration(
        seconds: int.parse(benchmarkSetting('timeout_seconds') ?? '300'),
      );

  final int rowCount;
  final Set<String> skipped;

  /// Empty for every operation.
  final Set<String> only;

  /// An operation that lasts longer is given up, and every one after it is
  /// skipped.
  final Duration longestOperation;

  static Set<String> _names(String? commaSeparated) => {
    for (final name in (commaSeparated ?? '').split(','))
      if (name.trim().isNotEmpty) name.trim(),
  };
}

/// The longest time the main thread went without running a timer: how long
/// the application stayed frozen.
final class Stalls {
  Stalls() {
    _timer = Timer.periodic(const Duration(milliseconds: 2), (_) => _tick());
  }

  final Stopwatch _clock = Stopwatch()..start();
  late final Timer _timer;
  int _lastTickInMicroseconds = 0;
  int _longestInMicroseconds = 0;

  void _tick() {
    final now = _clock.elapsedMicroseconds;
    if (now - _lastTickInMicroseconds > _longestInMicroseconds) {
      _longestInMicroseconds = now - _lastTickInMicroseconds;
    }
    _lastTickInMicroseconds = now;
  }

  Future<int> takeLongestInMilliseconds() async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _tick();
    final longest = _longestInMicroseconds;
    _longestInMicroseconds = 0;
    return (longest / 1000).round();
  }

  void stop() => _timer.cancel();
}

Future<void> until(bool Function() condition) async {
  while (!condition()) {
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
}

/// False once a frame was awaited in vain: a window that is not shown draws
/// nothing, and every duration then misses the screen.
bool framesAreDrawn = true;

Future<void> framesDrawn(int count) async {
  for (var index = 0; index < count; index++) {
    await SchedulerBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 20),
      onTimeout: () => framesAreDrawn = false,
    );
  }
}

void emit(Map<String, Object?> event) {
  // ignore: avoid_print
  print('BENCHMARK ${jsonEncode(event)}');
}

Future<void> main() async {
  FractionalScaleBinding.ensureInitialized();
  try {
    await measure(BenchmarkParameters.read());
  } catch (error, stackTrace) {
    emit({'event': 'error', 'message': '$error\n$stackTrace'});
  }
  // ignore: avoid_print
  print('BENCHMARK DONE');
}

Future<void> measure(BenchmarkParameters parameters) async {
  final rowCount = parameters.rowCount;
  emit({
    'event': 'catalog',
    'rows': rowCount,
    'operations': [
      for (final operation in operationCatalog)
        {
          'id': operation.id,
          'group': operation.group,
          'label': operation.label,
        },
    ],
  });
  bool isMeasured(String id) =>
      !parameters.skipped.contains(id) &&
      (parameters.only.isEmpty || parameters.only.contains(id));

  final stalls = Stalls();
  final watch = Stopwatch()..start();

  // A database of its own, deleted at the end, so that the workbooks of the
  // user are never touched.
  final workbook = (
    id: 'benchmark-$rowCount-${DateTime.now().microsecondsSinceEpoch}',
    name: 'Mesure $rowCount',
  );
  final store = await openStore(workbook.id);
  final engine = createFormulaEngine();
  final seedService = WorkbookService(store, formulaEngine: engine);
  final content = largeWorkbook(rowCount);
  await stalls.takeLongestInMilliseconds();
  watch.reset();
  await seedService.replaceWorkbook(content);
  emit({
    'event': 'operation',
    'id': 'import_workbook',
    'total_ms': watch.elapsedMilliseconds,
    'freeze_ms': await stalls.takeLongestInMilliseconds(),
  });
  emit({'event': 'database', 'bytes': await databaseSizeInBytes(workbook.id)});

  final sheets = await store.sheets.getSheets();
  final tasks = sheets.firstWhere((sheet) => sheet.name == 'Tâches');
  final team = sheets.firstWhere((sheet) => sheet.name == 'Équipe');
  final middle = rowCount ~/ 2;

  final container = ProviderContainer(
    overrides: [
      storeProvider.overrideWithValue(store),
      openedWorkbookProvider.overrideWithValue(workbook),
      workbookCatalogProvider.overrideWithValue(const SystemWorkbookCatalog()),
      workbookStorageProvider.overrideWithValue(const SystemWorkbookStorage()),
      workbookWindowsProvider.overrideWithValue(const SystemWorkbookWindows()),
      formulaEngineProvider.overrideWithValue(engine),
      fileDialogsProvider.overrideWithValue(const SystemFileDialogs()),
      googleDriveProvider.overrideWith(
        (ref) => createSystemGoogleDrive(clock: ref.watch(clockProvider)),
      ),
      linkOpenerProvider.overrideWithValue(const SystemLinkOpener()),
      systemClipboardProvider.overrideWithValue(const NativeSystemClipboard()),
      assistantEngineProvider.overrideWith(
        (ref) => createAssistantEngine(clock: ref.watch(clockProvider)),
      ),
      apiKeyStoreProvider.overrideWithValue(const SystemApiKeyStore()),
      savedAssistantChoiceProvider.overrideWithValue(null),
    ],
  );

  List<SheetRow> stored() =>
      container.read(storedRowsProvider(tasks.id)).value!;
  List<SheetRow> shown() => container.read(rowsProvider(tasks.id)).value!;
  List<ColumnDef> columns() => container.read(columnsProvider(tasks.id)).value!;
  // The import gives the columns new identifiers, and one of them is renamed
  // below.
  late final columnIdsByFirstName = {
    for (final column in columns()) column.name: column.id,
  };
  ColumnDef column(String firstName) => columns().firstWhere(
    (column) => column.id == columnIdsByFirstName[firstName],
  );
  SheetRow? storedAt(int index, RowId id) {
    final rows = stored();
    if (index < rows.length && rows[index].id == id) return rows[index];
    for (final row in rows) {
      if (row.id == id) return row;
    }
    return null;
  }

  var givenUp = false;

  /// [act] is what the interface calls. The operation is over once [act] has
  /// completed, [done] holds, no saved value is still waiting for the store,
  /// and [frames] frames have been drawn.
  Future<void> operation(
    String id, {
    required FutureOr<void> Function() act,
    bool Function()? done,
    int frames = 2,
  }) async {
    final result = <String, Object?>{'event': 'operation', 'id': id};
    if (givenUp || !isMeasured(id)) {
      emit(result..['skipped'] = true);
      return;
    }
    await framesDrawn(1);
    await stalls.takeLongestInMilliseconds();
    final clock = Stopwatch()..start();
    try {
      final measured = () async {
        final acting = Future<void>.sync(act);
        unawaited(acting.catchError((Object _) {}));
        await acting;
        if (done != null) await until(done);
        await until(() => container.read(pendingSavesProvider).isEmpty);
        await framesDrawn(frames);
        result['total_ms'] = clock.elapsedMilliseconds;
      }();
      final tooLong = await Future.any([
        measured.then((_) => false),
        Future<bool>.delayed(parameters.longestOperation, () => true),
      ]);
      if (tooLong) {
        // What it still does would weigh on every operation after it.
        result['given_up_after_ms'] = clock.elapsedMilliseconds;
        givenUp = true;
        unawaited(measured.catchError((Object _) {}));
      }
    } catch (error) {
      final text = '$error';
      result['error'] = text.length > 400 ? text.substring(0, 400) : text;
    }
    result['freeze_ms'] = await stalls.takeLongestInMilliseconds();
    emit(result);
  }

  await stalls.takeLongestInMilliseconds();
  watch.reset();
  final chosenSheet = container.read(chosenSheetIdProvider.notifier);
  chosenSheet.choose(tasks.id);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ExcelliumApp(),
    ),
  );
  await until(() => container.read(storedRowsProvider(tasks.id)).hasValue);
  await until(() => container.read(columnsProvider(tasks.id)).hasValue);
  await framesDrawn(3);
  emit({
    'event': 'operation',
    'id': 'open_sheet',
    'total_ms': watch.elapsedMilliseconds,
    'freeze_ms': await stalls.takeLongestInMilliseconds(),
  });

  final service = container.read(workbookServiceProvider);
  final saves = container.read(pendingSavesProvider.notifier);
  final selection = container.read(selectionProvider.notifier);
  final reveal = container.read(rowToRevealProvider.notifier);
  final view = container.read(viewSpecProvider(tasks.id).notifier);
  final taskName = column('Tâche');
  final amount = column('Montant');
  final status = column('Statut');
  final isDone = column('Fait');
  final period = column('Période');
  final notes = column('Notes');
  String statusId(String name) => column('Statut').categoryNamed(name)!.id;

  Future<void> showTheMiddleRows() async {
    reveal.reveal(stored()[middle].id, columnId: taskName.id);
    await framesDrawn(3);
  }

  // Moving around, without writing anything.
  await operation(
    'select_cell',
    act: () => selection.select(stored()[0].id, taskName.id),
  );
  await operation(
    'select_column',
    act: () => selection.selectColumn(amount.id),
  );
  selection.clear();
  await operation(
    'go_to_last_row',
    act: () => reveal.reveal(stored().last.id, columnId: taskName.id),
    frames: 3,
  );
  await operation(
    'switch_sheet',
    act: () => chosenSheet.choose(team.id),
    frames: 3,
  );
  await operation(
    'back_to_large_sheet',
    act: () => chosenSheet.choose(tasks.id),
    frames: 3,
  );
  // The rows written below are the ones on screen, as for a user.
  await showTheMiddleRows();

  // Cells.
  {
    final rows = shown();
    var index = middle;
    while (rows[index][notes.id] != null) {
      index++;
    }
    final row = rows[index];
    await operation(
      'write_empty_cell',
      act: () => saves.enterText(row, notes, 'nouvelle note'),
      done: () => storedAt(index, row.id)?[notes.id] != null,
    );
  }
  {
    final index = middle + 1;
    final row = shown()[index];
    final before = row[taskName.id];
    await operation(
      'edit_text',
      act: () => saves.enterText(row, taskName, 'tâche modifiée'),
      done: () => storedAt(index, row.id)?[taskName.id] != before,
    );
  }
  {
    final index = middle + 2;
    final row = shown()[index];
    final before = row[amount.id];
    await operation(
      'edit_number',
      act: () => saves.enterText(row, amount, '4321'),
      done: () => storedAt(index, row.id)?[amount.id] != before,
    );
  }
  {
    final rows = shown();
    var index = middle + 3;
    while (rows[index][isDone.id] != null) {
      index++;
    }
    final row = rows[index];
    await operation(
      'check_checkbox',
      act: () => saves.save(row, {isDone: const BoolValue(true)}),
      done: () => storedAt(index, row.id)?[isDone.id] != null,
    );
  }
  {
    final index = middle + 30;
    final row = shown()[index];
    final before = row[status.id];
    final other = before == CategoryValue.single(statusId('Terminé'))
        ? 'À faire'
        : 'Terminé';
    await operation(
      'change_category',
      act: () => saves.toggleCellCategory(row, status, other),
      done: () => storedAt(index, row.id)?[status.id] != before,
    );
  }
  {
    final index = middle + 31;
    final row = shown()[index];
    await operation(
      'clear_cell',
      act: () => saves.clearCells([row], [taskName]),
      done: () => storedAt(index, row.id)?[taskName.id] == null,
    );
  }
  {
    final index = middle + 32;
    final row = shown()[index];
    final before = row.styles[taskName.id];
    await operation(
      'bold_cell',
      act: () => service.styleCell(row, taskName, const CellStyle(bold: true)),
      done: () => storedAt(index, row.id)?.styles[taskName.id] != before,
    );
  }
  {
    final first = middle + 200;
    final rows = shown().sublist(first, first + 50);
    final last = rows.last;
    final before = last[taskName.id];
    await operation(
      'paste_100_cells',
      act: () => saves.pasteCells(tasks.id, [
        for (final (offset, row) in rows.indexed)
          (
            row: row,
            values: <ColumnDef, CellValue?>{
              taskName: TextValue('collée $offset'),
              notes: TextValue('note collée $offset'),
            },
          ),
      ]),
      done: () => storedAt(first + 49, last.id)?[taskName.id] != before,
    );
  }
  {
    final first = middle + 200;
    final rows = shown().sublist(first, first + 50);
    final last = rows.last;
    await operation(
      'clear_100_cells',
      act: () => saves.clearCells(rows, [taskName, notes]),
      done: () => storedAt(first + 49, last.id)?[taskName.id] == null,
    );
  }

  // Rows.
  {
    final count = stored().length;
    await operation(
      'add_row',
      act: () => service.addRow(tasks.id),
      done: () => stored().length == count + 1,
    );
  }
  {
    final index = middle + 40;
    final row = shown()[index];
    await operation(
      'resize_row',
      act: () => service.resizeRow(row, 64),
      done: () => storedAt(index, row.id)?.height != row.height,
    );
  }
  {
    final index = middle + 20;
    final rows = stored();
    final moved = rows[index];
    final neighbour = rows[index + 1];
    await operation(
      'swap_neighbour_rows',
      act: () => service.moveRows(
        tasks.id,
        {moved.id},
        grabbed: moved.id,
        target: neighbour.id,
      ),
      done: () => stored()[index].id == neighbour.id,
    );
  }
  {
    final count = stored().length;
    final row = stored()[middle + 100];
    await operation(
      'delete_row',
      act: () => service.deleteRows([row]),
      done: () => stored().length == count - 1,
    );
  }
  {
    final count = stored().length;
    final rows = stored().sublist(middle + 300, middle + 400);
    await operation(
      'delete_100_rows',
      act: () => service.deleteRows(rows),
      done: () => stored().length == count - 100,
    );
    // The history.
    await operation(
      'undo_delete_100_rows',
      act: service.undo,
      done: () => stored().length == count,
    );
  }
  {
    final index = middle + 5;
    final row = shown()[index];
    final before = row[taskName.id];
    await saves.enterText(row, taskName, 'saisie à annuler');
    await until(() => storedAt(index, row.id)?[taskName.id] != before);
    await until(() => container.read(pendingSavesProvider).isEmpty);
    await framesDrawn(2);
    final written = storedAt(index, row.id)?[taskName.id];
    await operation(
      'undo_entry',
      act: service.undo,
      done: () => storedAt(index, row.id)?[taskName.id] == before,
    );
    await operation(
      'redo_entry',
      act: service.redo,
      done: () => storedAt(index, row.id)?[taskName.id] == written,
    );
  }

  // The view.
  await operation(
    'sort',
    act: () => view.toggleSort(amount.id, ascending: true),
    frames: 3,
  );
  await operation('clear_sort', act: view.clearSort, frames: 3);
  await operation(
    'filter_category',
    act: () => view.setFilter(status.id, CategoryAnyOf([statusId('En cours')])),
    frames: 3,
  );
  await operation(
    'clear_filter',
    act: () => view.setFilter(status.id, null),
    frames: 3,
  );
  await operation(
    'filter_text',
    act: () => view.setFilter(taskName.id, const TextContains('atelier')),
    frames: 3,
  );
  view.setFilter(taskName.id, null);
  await framesDrawn(3);
  await operation(
    'group_rows',
    act: () => view.setGroupBy(status.id),
    frames: 3,
  );
  view.setGroupBy(null);
  await framesDrawn(3);
  await operation(
    'hide_column',
    act: () => view.setHidden(notes.id, hidden: true),
    frames: 3,
  );
  view.showAllColumns();
  await framesDrawn(3);
  await operation(
    'kanban',
    act: () => view.setLayout(ViewLayout.kanban(status.id)),
    frames: 4,
  );
  await operation(
    'calendar',
    act: () => view.setLayout(ViewLayout.calendar(period.id)),
    frames: 4,
  );
  await operation(
    'timeline',
    act: () => view.setLayout(ViewLayout.timeline(period.id)),
    frames: 4,
  );
  await operation(
    'back_to_grid',
    act: () => view.setLayout(const ViewLayout.grid()),
    frames: 4,
  );
  await showTheMiddleRows();

  // Columns.
  {
    final count = columns().length;
    await operation(
      'add_column',
      act: () => service.addColumn(tasks.id),
      done: () => columns().length == count + 1,
    );
  }
  await operation(
    'rename_column',
    act: () => service.renameColumn(column('Notes'), 'Remarques'),
    done: () => column('Notes').name == 'Remarques',
  );
  {
    final before = column('Tâche').width;
    await operation(
      'widen_column',
      act: () => service.resizeColumn(column('Tâche'), before + 80),
      done: () => column('Tâche').width != before,
    );
  }
  {
    final moved = column('Montant');
    final neighbour = column('Statut');
    await operation(
      'swap_neighbour_columns',
      act: () => service.moveColumns(
        tasks.id,
        {moved.id},
        grabbed: moved.id,
        target: neighbour.id,
      ),
      done: () => column('Statut').position < column('Montant').position,
    );
  }
  {
    // Every row holds a status: renaming one used to write every cell that
    // held it.
    final renamed = statusId('En revue');
    await operation(
      'rename_category',
      act: () => service.renameCategory(column('Statut'), renamed, 'À relire'),
      done: () => column('Statut').categoryOfId(renamed)?.name == 'À relire',
    );
    await operation(
      'delete_category',
      act: () => service.deleteCategory(column('Statut'), renamed),
      done: () => column('Statut').categoryOfId(renamed) == null,
    );
  }
  await operation(
    'bold_column',
    act: () =>
        service.styleColumn(column('Durée'), const CellStyle(bold: true)),
    done: () => column('Durée').style.bold == true,
  );
  {
    final deleted = column('Distance');
    await operation(
      'delete_column',
      act: () => service.deleteColumns([deleted]),
      done: () =>
          !columns().any((column) => column.id == deleted.id) &&
          stored()[1][deleted.id] == null,
    );
  }

  // The operations that may last very long come last.
  {
    final rows = stored();
    final moved = rows[middle];
    final first = rows[0];
    await operation(
      'move_middle_row_to_top',
      act: () => service.moveRows(
        tasks.id,
        {moved.id},
        grabbed: moved.id,
        target: first.id,
      ),
      done: () => stored()[0].id == moved.id,
    );
  }
  {
    final converted = column('Avancement');
    final row = stored()[1];
    final before = row[converted.id];
    await operation(
      'change_column_type',
      act: () => service.changeColumnType(converted, ColumnType.text),
      done: () =>
          column('Avancement').type == ColumnType.text &&
          storedAt(1, row.id)?[converted.id] != before,
    );
  }

  // Before the workbook is freed below.
  emit({'event': 'memory', 'bytes': await memoryInBytes()});
  emit({'event': 'end', 'frames_drawn': framesAreDrawn});
  stalls.stop();

  // An operation given up may still be writing: its database is left for the
  // driver to remove with the rest of the run.
  if (givenUp) return;
  runApp(const SizedBox.shrink());
  await framesDrawn(1);
  container.dispose();
  await store.close();
  await deleteStore(workbook.id);
}
