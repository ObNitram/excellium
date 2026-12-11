import 'dart:async';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/excellium_app.dart';
import 'app/startup_error_app.dart';
import 'app/workbook_open_elsewhere_app.dart';
import 'bootstrap/assistant.dart';
import 'bootstrap/clipboard.dart';
import 'bootstrap/file_dialogs.dart';
import 'bootstrap/formulas.dart';
import 'bootstrap/fractional_scale.dart';
import 'bootstrap/google_drive.dart';
import 'bootstrap/link_opener.dart';
import 'bootstrap/persistent_storage.dart';
import 'bootstrap/relay.dart';
import 'bootstrap/storage.dart';
import 'bootstrap/workbook_catalog.dart';
import 'bootstrap/workbook_lock.dart';
import 'bootstrap/workbook_storage.dart';
import 'bootstrap/workbook_windows.dart';
import 'features/assistant/api_key_store.dart';
import 'features/assistant/assistant_chat.dart';
import 'features/clipboard/system_clipboard.dart';
import 'features/collaboration/collaboration.dart';
import 'features/files/file_dialogs.dart';
import 'features/files/google_drive.dart';
import 'features/workbooks/current_workbook.dart';
import 'features/workbooks/workbook_catalog.dart';
import 'features/workbooks/workbook_startup.dart';
import 'features/workbooks/workbook_storage.dart';
import 'features/workbooks/workbook_title.dart';
import 'features/workbooks/workbook_windows.dart';
import 'shared/linked_text.dart';
import 'shared/providers.dart';

/// On the desktop, [arguments] may name the workbook of the window
/// (`--classeur=<id>`); in a browser, the address of the tab does.
void main(List<String> arguments) {
  // Flutter never calls PlatformDispatcher.onError in a browser: a zone is
  // the way to see the errors that nothing handled.
  runZonedGuarded(
    () => unawaited(_startApplication(arguments)),
    _handleUnhandledError,
  );
}

/// An edit of a shared workbook that the host refused is expected: its error
/// stops the edit, so that the undo history does not keep it, and the window
/// already says so (see refusedSharedEditCountProvider). Every other error
/// goes on as if there were no zone.
void _handleUnhandledError(Object error, StackTrace stackTrace) {
  if (error is SharedEditRefused) return;
  Zone.root.handleUncaughtError(error, stackTrace);
}

Future<void> _startApplication(List<String> arguments) async {
  // Like WidgetsFlutterBinding, plus the actual screen scale on Linux (125 %,
  // 150 %…).
  FractionalScaleBinding.ensureInitialized();
  // The application does not wait for the answer: Firefox asks the user.
  unawaited(askBrowserToKeepWorkbooks());

  // Composition root: the concrete storage and formula engines are chosen and
  // injected here, and only here.
  const catalog = SystemWorkbookCatalog();
  const storage = SystemWorkbookStorage();
  const windows = SystemWorkbookWindows();

  final invitation = requestedInvitation(arguments);
  final requestedWorkbook = requestedWorkbookId(arguments);

  final WorkbookIdentity workbook;
  final ExcelliumStore store;
  final AssistantChoice? savedAssistantChoice;
  try {
    if (invitation != null && requestedWorkbook == null) {
      // The address someone sharing a workbook gave: its copy goes in a
      // workbook of its own, that nobody else knows yet.
      workbook = (id: newWorkbookId(), name: sharedWorkbookCopyName);
      await storage.tryLock(workbook.id);
    } else {
      // Before opening the database: another tab may be writing to it.
      workbook = await lockWorkbookToOpen(
        requested: requestedWorkbook,
        catalog: catalog,
        storage: storage,
        waitForLock: (workbook) => lockWorkbook(
          workbook.id,
          onWaiting: () {
            windows.setTitle(windowTitleFor(workbook.name));
            runApp(WorkbookOpenElsewhereApp(workbookName: workbook.name));
          },
        ),
      );
    }
    showWorkbookAddress(workbook.id);
    // Unchanged while the workbook is not shared.
    store = SharedStore(await openStore(workbook.id));
    savedAssistantChoice = await store.assistantChoice.getChoice();
  } catch (error) {
    runApp(StartupErrorApp(error: error));
    return;
  }

  runApp(
    ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        openedWorkbookProvider.overrideWithValue(workbook),
        workbookCatalogProvider.overrideWithValue(catalog),
        workbookStorageProvider.overrideWithValue(storage),
        workbookWindowsProvider.overrideWithValue(windows),
        formulaEngineProvider.overrideWithValue(createFormulaEngine()),
        fileDialogsProvider.overrideWithValue(const SystemFileDialogs()),
        googleDriveProvider.overrideWith(
          (ref) => createSystemGoogleDrive(clock: ref.watch(clockProvider)),
        ),
        linkOpenerProvider.overrideWithValue(const SystemLinkOpener()),
        systemClipboardProvider.overrideWithValue(
          const NativeSystemClipboard(),
        ),
        assistantEngineProvider.overrideWith(
          (ref) => createAssistantEngine(clock: ref.watch(clockProvider)),
        ),
        apiKeyStoreProvider.overrideWithValue(const SystemApiKeyStore()),
        savedAssistantChoiceProvider.overrideWithValue(savedAssistantChoice),
        relayAccessProvider.overrideWithValue(systemRelayAccess()),
        invitationAtStartupProvider.overrideWithValue(invitation),
      ],
      child: const ExcelliumApp(),
    ),
  );
}
