import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_storage_drift/excellium_storage_drift.dart';
import 'package:test/test.dart';

/// The store of the application, over a database in memory. Like on a device,
/// it fails a write that the edits of the others left nothing to apply to: a
/// row added to a deleted sheet.
ExcelliumStore newDeviceStore() {
  // Each device of a test has its own database, on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return DriftStore(NativeDatabase.memory());
}

/// Everything [store] holds, identifiers included, as a `.excellium` file has
/// it: two copies are identical when their contents are.
Future<String> contentOf(ExcelliumStore store) async => encodeWorkbookJson(
  WorkbookContent([
    for (final sheet in await store.sheets.getSheets())
      SheetContent(
        sheet: sheet,
        columns: await store.columns.getColumns(sheet.id),
        rows: await store.rows.getRows(sheet.id),
        views: await store.views.getViews(sheet.id),
      ),
  ]),
);

/// Waits until [condition] holds: a message of the relay, and the writes it
/// leads to, take a few turns of the event loop.
Future<void> eventually(
  FutureOr<bool> Function() condition, {
  String reason = '',
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Toujours faux au bout de 5 s. $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}
