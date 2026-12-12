import 'dart:async';
import 'dart:io';

import 'package:excellium_app/app/excellium_app.dart';
import 'package:excellium_app/features/assistant/api_key_store.dart';
import 'package:excellium_app/features/assistant/assistant_chat.dart';
import 'package:excellium_app/features/editing/edit_bar.dart';
import 'package:excellium_app/features/files/file_dialogs.dart';
import 'package:excellium_app/features/files/google_drive.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/workbooks/current_workbook.dart';
import 'package:excellium_app/features/workbooks/workbook_catalog.dart';
import 'package:excellium_app/features/workbooks/workbook_storage.dart';
import 'package:excellium_app/features/workbooks/workbook_windows.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A sample workbook on the in-memory store: a "Tâches" sheet with one column
/// of each type and three rows, and an "Équipe" sheet referenced by the
/// Responsable column.
class Workbook {
  Workbook._(this.store, this.service);

  final InMemoryStore store;
  final WorkbookService service;

  late Sheet tasks;
  late Sheet team;

  static const titles = [
    'Tâche',
    'Budget',
    'Statut',
    'Étiquettes',
    'Validé',
    'Échéance',
    'Durée',
    'Avancement',
    'Responsable',
  ];

  static Future<Workbook> create() async {
    final store = InMemoryStore();
    final book = Workbook._(store, WorkbookService(store));
    await book._seed();
    return book;
  }

  Future<List<ColumnDef>> columns([Sheet? sheet]) =>
      store.columns.getColumns((sheet ?? tasks).id);

  Future<List<SheetRow>> rows([Sheet? sheet]) =>
      store.rows.getRows((sheet ?? tasks).id);

  Future<ColumnDef> column(String name, [Sheet? sheet]) async =>
      (await columns(sheet)).firstWhere((c) => c.name == name);

  Future<CellValue?> cell(int rowIndex, String columnName) async =>
      (await rows())[rowIndex][(await column(columnName)).id];

  /// The categories of a cell, as its column names them.
  Future<List<String>> categoryNamesAt(int rowIndex, String columnName) async =>
      (await column(columnName))
          .categoryNamesOf(await cell(rowIndex, columnName));

  Future<void> _seed() async {
    team = await service.createSheet(
      name: 'Équipe',
      columnCount: 2,
      rowCount: 3,
    );
    final teamColumns = await columns(team);
    await service.renameColumn(teamColumns[0], 'Nom');
    await service.renameColumn(teamColumns[1], 'Pôle');
    final people = await rows(team);
    const names = [
      ('Camille Martin', 'Design'),
      ('Hugo Petit', 'Développement'),
      ('Inès Moreau', 'Design'),
    ];
    for (final (index, (name, pole)) in names.indexed) {
      await store.rows.setCell(
        people[index].id,
        teamColumns[0].id,
        TextValue(name),
      );
      await store.rows.setCell(
        people[index].id,
        teamColumns[1].id,
        TextValue(pole),
      );
    }

    tasks = await service.createSheet(
      name: 'Tâches',
      columnCount: 9,
      rowCount: 3,
    );
    const types = [
      ColumnType.text,
      ColumnType.number,
      ColumnType.singleCategory,
      ColumnType.multiCategory,
      ColumnType.boolean,
      ColumnType.date,
      ColumnType.duration,
      ColumnType.percent,
      ColumnType.reference,
    ];
    for (final (index, type) in types.indexed) {
      var column = (await columns())[index];
      await service.renameColumn(column, titles[index]);
      column = (await columns())[index];
      await service.changeColumnType(column, type);
    }
    await service.configureReference(
      await column('Responsable'),
      ReferenceConfig(targetSheetId: team.id),
    );
    // Known by their name, as the categories of a workbook made before they
    // had an identifier: the tests cite them by it.
    await store.columns.updateColumn(
      (await column('Statut')).copyWith(
        categories: const [
          Category.identifiedByItsName('À faire'),
          Category.identifiedByItsName('En cours'),
          Category.identifiedByItsName('Terminé'),
        ],
      ),
    );
    await store.columns.updateColumn(
      (await column('Étiquettes')).copyWith(
        categories: const [
          Category.identifiedByItsName('Design'),
          Category.identifiedByItsName('Urgent'),
          Category.identifiedByItsName('Technique'),
          Category.identifiedByItsName('Client'),
        ],
      ),
    );

    final cols = await columns();
    final taskRows = await rows();
    final data = <List<CellValue?>>[
      [
        const TextValue('Maquette'),
        const NumberValue(1200),
        CategoryValue.single('En cours'),
        CategoryValue(['Design', 'Urgent']),
        const BoolValue(true),
        DateValue(2026, 12, 4),
        const DurationValue(Duration(hours: 6, minutes: 30)),
        const NumberValue(60),
        ReferenceValue([people[0].id]),
      ],
      [
        const TextValue('Import CSV'),
        const NumberValue(850),
        CategoryValue.single('À faire'),
        CategoryValue(['Technique']),
        null,
        DateValue(2026, 12, 11),
        const DurationValue(Duration(hours: 4)),
        const NumberValue(0),
        ReferenceValue([people[1].id]),
      ],
      [
        const TextValue('Atelier client'),
        const NumberValue(600),
        CategoryValue.single('Terminé'),
        CategoryValue(['Client']),
        const BoolValue(true),
        DateValue(2026, 11, 27),
        const DurationValue(Duration(hours: 3)),
        const NumberValue(100),
        null,
      ],
    ];
    for (final (r, values) in data.indexed) {
      for (final (c, value) in values.indexed) {
        if (value != null) {
          await store.rows.setCell(taskRows[r].id, cols[c].id, value);
        }
      }
    }
  }
}

bool _fontsLoaded = false;

/// Without it, tests use a font whose characters are all squares, much wider:
/// measurements (bar heights, overflows) would not be those of the application.
Future<void> loadAppFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  const families = {
    'inter': 'Inter',
    'liberation-serif': 'Liberation Serif',
    'jetbrains-mono': 'JetBrains Mono',
  };
  for (final MapEntry(key: folder, value: family) in families.entries) {
    final loader = FontLoader(family);
    for (final file in Directory('assets/fonts/$folder').listSync()) {
      if (file is File &&
          (file.path.endsWith('.otf') || file.path.endsWith('.ttf'))) {
        final bytes = file.readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }
}

/// As with SQLite: the rows read again after a save arrive a few frames later.
Override rowsReadAgainLater(InMemoryStore store) =>
    storedRowsProvider.overrideWith(
      (ref, sheetId) => store.rows
          .watchRows(sheetId)
          .asyncMap(
            (rows) =>
                Future.delayed(const Duration(milliseconds: 100), () => rows),
          ),
    );

/// The list of the workbooks, in memory.
class FakeWorkbookCatalog implements WorkbookCatalog {
  FakeWorkbookCatalog([List<WorkbookEntry> workbooks = const []])
    : workbooks = [...workbooks];

  List<WorkbookEntry> workbooks;

  /// Thrown when the list is read.
  Object? readError;

  /// Thrown when the list is changed.
  Object? updateError;

  @override
  Future<List<WorkbookEntry>> read() async {
    if (readError case final error?) throw error;
    return [...workbooks];
  }

  @override
  Future<void> update(
    List<WorkbookEntry> Function(List<WorkbookEntry> workbooks) change,
  ) async {
    if (updateError case final error?) throw error;
    workbooks = change([...workbooks]);
  }
}

/// A database in memory per workbook, created at its first opening.
class FakeWorkbookStorage implements WorkbookStorage {
  final Map<String, InMemoryStore> stores = {};

  /// Held by another tab or window.
  final Set<String> heldElsewhere = {};

  /// Held here, until released.
  final Set<String> heldHere = {};

  /// Thrown when a database is opened.
  Object? openError;

  /// Thrown when a database is deleted.
  Object? deleteError;

  /// Completes when the databases open: the time a large file takes.
  Future<void>? openingFinishes;

  @override
  Future<WorkbookLock?> tryLock(String workbookId) async {
    if (heldElsewhere.contains(workbookId) || heldHere.contains(workbookId)) {
      return null;
    }
    heldHere.add(workbookId);
    return _FakeWorkbookLock(() => heldHere.remove(workbookId));
  }

  @override
  Future<Set<String>> openElsewhere(Iterable<String> workbookIds) async => {
    for (final id in workbookIds)
      if (heldElsewhere.contains(id)) id,
  };

  @override
  Future<ExcelliumStore> open(String workbookId) async {
    if (openError case final error?) throw error;
    if (!heldHere.contains(workbookId)) {
      throw StateError('$workbookId ouvert sans son verrou');
    }
    if (openingFinishes case final finishing?) await finishing;
    return stores.putIfAbsent(workbookId, InMemoryStore.new);
  }

  @override
  Future<void> delete(String workbookId) async {
    if (!heldHere.contains(workbookId)) {
      throw StateError('$workbookId supprimé sans son verrou');
    }
    if (deleteError case final error?) throw error;
    stores.remove(workbookId);
  }
}

final class _FakeWorkbookLock implements WorkbookLock {
  _FakeWorkbookLock(this._onRelease);

  final void Function() _onRelease;

  @override
  Future<void> release() async => _onRelease();
}

/// Records what the application asks of the windows.
class FakeWorkbookWindows implements WorkbookWindows {
  FakeWorkbookWindows({this.opensTabs = false});

  @override
  final bool opensTabs;

  /// False: the browser blocks the tabs.
  bool allowed = true;

  /// Thrown when a window is opened: the application could not be started
  /// again.
  Object? openError;

  final List<String> opened = [];
  final List<SharedWorkbookInvitation?> invitations = [];
  final List<String> titles = [];

  @override
  Future<bool> open(
    String workbookId, {
    SharedWorkbookInvitation? invitation,
  }) async {
    if (openError case final error?) throw error;
    if (!allowed) return false;
    opened.add(workbookId);
    invitations.add(invitation);
    return true;
  }

  @override
  void setTitle(String title) => titles.add(title);
}

/// A Google Drive in memory, with the account that connects to it. Not
/// offered unless a test says so: the File menu then shows nothing about
/// Drive.
class FakeGoogleDrive implements GoogleDrive {
  FakeGoogleDrive({this.isConfigured = true, this.account});

  @override
  final bool isConfigured;

  /// The connected account; `null` while the user has to connect.
  String? account;

  /// The account the user picks in the page of Google; `null` if they close
  /// the page.
  String? accountToConnect = 'camille@example.org';

  /// Completed by the test when the user is done with the page of Google;
  /// without one, they are at once.
  Completer<void>? pageOfGoogle;

  /// Thrown by whatever reaches Drive.
  Object? error;

  /// Completed by the test when Drive answers; without one, it does at once.
  Completer<void>? answer;

  /// The modification time of the next write.
  DateTime now = testNow;

  final Map<String, ({DriveFile file, Uint8List bytes})> files = {};

  /// One per call that wrote a file, in order: "create Budget.excellium",
  /// "overwrite Budget.excellium".
  final List<String> writes = [];

  int connections = 0;
  int _lastFileNumber = 0;
  int _lastRevisionNumber = 0;
  Completer<String?>? _connecting;

  DriveFile _write(String id, String name, Uint8List bytes) {
    final file = (
      id: id,
      name: name,
      revision: 'revision-${++_lastRevisionNumber}',
      modifiedAt: now,
    );
    files[id] = (file: file, bytes: bytes);
    return file;
  }

  /// As another device does.
  DriveFile writeElsewhere(String fileId, Uint8List bytes, {DateTime? at}) {
    if (at != null) now = at;
    return _write(fileId, files[fileId]!.file.name, bytes);
  }

  /// A file Excellium saved from another device.
  DriveFile addFile(String name, Uint8List bytes, {DateTime? at}) {
    if (at != null) now = at;
    return _write('file-${++_lastFileNumber}', name, bytes);
  }

  Future<void> _reach() async {
    if (account == null) throw const DriveConnectionRequired();
    if (answer case final answer?) await answer.future;
    if (error case final error?) throw error;
  }

  @override
  Future<String?> connectedAccount() async => account;

  @override
  Future<String?> connect() async {
    connections++;
    final connecting = _connecting = Completer<String?>();
    final page = pageOfGoogle;
    if (page == null) {
      connecting.complete(accountToConnect);
    } else {
      unawaited(
        page.future.then((_) {
          if (!connecting.isCompleted) connecting.complete(accountToConnect);
        }),
      );
    }
    return account = await connecting.future;
  }

  @override
  void cancelConnecting() {
    final connecting = _connecting;
    if (connecting != null && !connecting.isCompleted) {
      connecting.complete(null);
    }
  }

  @override
  Future<void> disconnect() async => account = null;

  @override
  Future<List<DriveFile>> listFiles() async {
    await _reach();
    return [for (final stored in files.values) stored.file]
      ..sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
  }

  @override
  Future<DriveFile?> describe(String fileId) async {
    await _reach();
    return files[fileId]?.file;
  }

  @override
  Future<({DriveFile file, Uint8List bytes})> read(String fileId) async {
    await _reach();
    return files[fileId] ?? (throw const DriveFileMissing());
  }

  @override
  Future<DriveFile> create({
    required String name,
    required Uint8List bytes,
  }) async {
    await _reach();
    writes.add('create $name');
    return _write('file-${++_lastFileNumber}', name, bytes);
  }

  @override
  Future<DriveFile> overwrite({
    required String fileId,
    required Uint8List bytes,
  }) async {
    await _reach();
    final stored = files[fileId] ?? (throw const DriveFileMissing());
    writes.add('overwrite ${stored.file.name}');
    return _write(fileId, stored.file.name, bytes);
  }
}

/// Today in every test, whatever the day it runs: a test never depends on the
/// date of the machine. A Monday.
final DateTime testNow = DateTime(2026, 12, 7, 10);

/// For the tests that build their own provider scope.
final Override fixedClock = clockProvider.overrideWithValue(() => testNow);

/// For the tests that build their own provider scope: the first workbook,
/// alone in the list, in a window of its own.
List<Override> workbookFakes() => [
  openedWorkbookProvider.overrideWithValue(firstWorkbook),
  workbookCatalogProvider.overrideWithValue(FakeWorkbookCatalog()),
  workbookStorageProvider.overrideWithValue(FakeWorkbookStorage()),
  workbookWindowsProvider.overrideWithValue(FakeWorkbookWindows()),
  googleDriveProvider.overrideWithValue(FakeGoogleDrive(isConfigured: false)),
];

/// In a desktop window. [clock] defaults to [testNow].
Future<ProviderContainer> pumpApp(
  WidgetTester tester,
  ExcelliumStore store, {
  Size size = const Size(1600, 1000),
  FileDialogs? fileDialogs,
  AssistantEngine? assistantEngine,
  ApiKeyStore? apiKeyStore,
  DateTime Function()? clock,
  WorkbookIdentity openedWorkbook = firstWorkbook,
  WorkbookCatalog? workbookCatalog,
  WorkbookStorage? workbookStorage,
  WorkbookWindows? workbookWindows,
  GoogleDrive? googleDrive,
  List<Override> overrides = const [],
}) async {
  await tester.runAsync(loadAppFonts);
  // As main.dart does: the session starts on the last choice.
  final savedAssistantChoice = await store.assistantChoice.getChoice();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        formulaEngineProvider.overrideWithValue(ExcelliumFormulaEngine()),
        apiKeyStoreProvider.overrideWithValue(
          apiKeyStore ?? InMemoryApiKeyStore(),
        ),
        savedAssistantChoiceProvider.overrideWithValue(savedAssistantChoice),
        clockProvider.overrideWithValue(clock ?? () => testNow),
        openedWorkbookProvider.overrideWithValue(openedWorkbook),
        workbookCatalogProvider.overrideWithValue(
          workbookCatalog ?? FakeWorkbookCatalog(),
        ),
        workbookStorageProvider.overrideWithValue(
          workbookStorage ?? FakeWorkbookStorage(),
        ),
        workbookWindowsProvider.overrideWithValue(
          workbookWindows ?? FakeWorkbookWindows(),
        ),
        googleDriveProvider.overrideWithValue(
          googleDrive ?? FakeGoogleDrive(isConfigured: false),
        ),
        if (assistantEngine != null)
          assistantEngineProvider.overrideWithValue(assistantEngine),
        if (fileDialogs != null)
          fileDialogsProvider.overrideWithValue(fileDialogs),
        ...overrides,
      ],
      child: const ExcelliumApp(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(ExcelliumApp)));
}

/// The accessibility label of a cell starts with "Cellule B2", followed by its
/// content when it is not empty.
Finder cell(String reference) =>
    find.bySemanticsLabel(RegExp('^Cellule $reference(\\n|\$)'));

/// Only shown when the cell is selected.
Finder cellField(String reference) =>
    find.descendant(of: cell(reference), matching: find.byType(TextField));

/// The text field of the edit bar, which shows the same input.
Finder barField() =>
    find.descendant(of: find.byType(EditBar), matching: find.byType(TextField));

/// The colored box of the edit bar, if it displays [text]: "Budget:2" for a
/// cell, "Budget" for a column, "Calcul 1 · Budget"… The name and the row
/// number are two texts there: what they form together is read.
Finder editReference(String text) => find.byElementPredicate((element) {
  if (element.widget.key != const Key('edit-reference')) return false;
  final shown = StringBuffer();
  void read(Element child) {
    if (child.widget case Text(:final data?)) shown.write(data);
    child.visitChildren(read);
  }

  element.visitChildren(read);
  return shown.toString() == text;
}, description: 'case colorée « $text »');

/// Not to be confused with the same text displayed in the grid.
Finder inPanel(String text) => find.descendant(
  of: find.byKey(const Key('popover-panel')),
  matching: find.text(text),
);

Future<void> openColumnMenu(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Options de la colonne $label'));
  await tester.pumpAndSettle();
}

/// The number of a row, to the left of the table.
Finder rowNumber(int number) =>
    find.byTooltip('Clic droit : options de la ligne $number');

/// By a right click on its number.
Future<void> openRowMenu(WidgetTester tester, int number) async {
  await tester.tap(
    rowNumber(number),
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

/// By clicking outside.
Future<void> closePanel(WidgetTester tester) async {
  await tester.tapAt(const Offset(1590, 990));
  await tester.pumpAndSettle();
}

Future<void> enterInEditBar(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}
