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
import 'bootstrap/link_opener.dart';
import 'bootstrap/storage.dart';
import 'bootstrap/workbook_lock.dart';
import 'features/assistant/api_key_store.dart';
import 'features/assistant/assistant_chat.dart';
import 'features/clipboard/system_clipboard.dart';
import 'features/files/file_dialogs.dart';
import 'shared/linked_text.dart';
import 'shared/providers.dart';

Future<void> main() async {
  // Like WidgetsFlutterBinding, plus the actual screen scale on Linux (125 %,
  // 150 %…).
  FractionalScaleBinding.ensureInitialized();

  // Before opening the database: another tab may be writing to it.
  await lockWorkbook(
    workbookName,
    onWaiting: () => runApp(const WorkbookOpenElsewhereApp()),
  );

  // Composition root: the concrete storage and formula engines are chosen and
  // injected here, and only here.
  final ExcelliumStore store;
  final AssistantChoice? savedAssistantChoice;
  try {
    store = await openStore();
    savedAssistantChoice = await store.assistantChoice.getChoice();
  } catch (error) {
    runApp(StartupErrorApp(error: error));
    return;
  }

  runApp(
    ProviderScope(
      overrides: [
        storeProvider.overrideWithValue(store),
        formulaEngineProvider.overrideWithValue(createFormulaEngine()),
        fileDialogsProvider.overrideWithValue(const SystemFileDialogs()),
        linkOpenerProvider.overrideWithValue(const SystemLinkOpener()),
        systemClipboardProvider.overrideWithValue(
          const NativeSystemClipboard(),
        ),
        assistantEngineProvider.overrideWith(
          (ref) => createAssistantEngine(clock: ref.watch(clockProvider)),
        ),
        apiKeyStoreProvider.overrideWithValue(const SystemApiKeyStore()),
        savedAssistantChoiceProvider.overrideWithValue(savedAssistantChoice),
      ],
      child: const ExcelliumApp(),
    ),
  );
}
