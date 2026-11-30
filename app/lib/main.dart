import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/excellium_app.dart';
import 'app/startup_error_app.dart';
import 'bootstrap/file_dialogs.dart';
import 'bootstrap/formulas.dart';
import 'bootstrap/fractional_scale.dart';
import 'bootstrap/storage.dart';
import 'features/files/file_dialogs.dart';
import 'shared/providers.dart';

Future<void> main() async {
  // Like WidgetsFlutterBinding, plus the actual screen scale on Linux (125 %,
  // 150 %…).
  FractionalScaleBinding.ensureInitialized();

  // Composition root: the concrete storage and formula engines are chosen and
  // injected here, and only here.
  final ExcelliumStore store;
  try {
    store = await openStore();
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
      ],
      child: const ExcelliumApp(),
    ),
  );
}
