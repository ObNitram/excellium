import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The file of the database, and those SQLite may have left beside it.
/// [sqlite3Wasm] and [driftWorker] only serve in a browser.
Future<void> deleteDatabaseFiles(
  String name, {
  required Uri sqlite3Wasm,
  required Uri driftWorker,
}) async {
  final directory = await getApplicationSupportDirectory();
  for (final suffix in const [
    '.sqlite',
    '.sqlite-wal',
    '.sqlite-shm',
    '.sqlite-journal',
  ]) {
    final file = File('${directory.path}/$name$suffix');
    if (await file.exists()) await file.delete();
  }
}
