import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';

/// In tab order.
final sheetsProvider = StreamProvider<List<Sheet>>(
  (ref) => ref.watch(storeProvider).sheets.watchSheets(),
);

/// `null` until the user chooses a tab.
final chosenSheetIdProvider = NotifierProvider<ChosenSheet, SheetId?>(
  ChosenSheet.new,
);

class ChosenSheet extends Notifier<SheetId?> {
  @override
  SheetId? build() => null;

  void choose(SheetId id) => state = id;
}

/// The chosen sheet if it still exists, otherwise the first one.
final activeSheetProvider = Provider<Sheet?>((ref) {
  final sheets = ref.watch(sheetsProvider).value ?? const <Sheet>[];
  if (sheets.isEmpty) return null;
  final chosen = ref.watch(chosenSheetIdProvider);
  for (final sheet in sheets) {
    if (sheet.id == chosen) return sheet;
  }
  return sheets.first;
});

/// The sheet whose tab shows an input field in place of its name, if any. The
/// state is shared because the File menu opens that field too.
final renamingSheetProvider = NotifierProvider<RenamingSheet, SheetId?>(
  RenamingSheet.new,
);

class RenamingSheet extends Notifier<SheetId?> {
  @override
  SheetId? build() => null;

  void start(SheetId id) => state = id;

  /// The input of another sheet, started while the name of [id] was being
  /// saved, goes on.
  void stop(SheetId id) {
    if (state == id) state = null;
  }
}
