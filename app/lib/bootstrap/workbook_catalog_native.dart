import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../features/workbooks/workbook_catalog.dart';

/// `classeurs.json`, in the data folder of the application, beside the
/// databases. Every window reads it and writes it: a change is made under the
/// lock of `classeurs.lock`, and written to another file renamed over it, so
/// that a reader never sees half of it.
final class SystemWorkbookCatalog implements WorkbookCatalog {
  const SystemWorkbookCatalog({
    this.directory = getApplicationSupportDirectory,
  });

  /// Replaced by a temporary folder in tests.
  final Future<Directory> Function() directory;

  /// The lock of the system does not keep two changes of this process apart.
  static Future<void> _lastChange = Future.value();

  Future<File> _file(String name) async {
    final folder = await directory();
    await folder.create(recursive: true);
    return File('${folder.path}/$name');
  }

  @override
  Future<List<WorkbookEntry>> read() async {
    final file = await _file('classeurs.json');
    if (!await file.exists()) return [];
    return decodeWorkbookCatalog(await file.readAsString());
  }

  @override
  Future<void> update(
    List<WorkbookEntry> Function(List<WorkbookEntry> workbooks) change,
  ) {
    final changed = _lastChange.then((_) => _change(change));
    _lastChange = changed.catchError((Object _) {});
    return changed;
  }

  Future<void> _change(
    List<WorkbookEntry> Function(List<WorkbookEntry> workbooks) change,
  ) async {
    final lock = await (await _file('classeurs.lock'))
        .open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      final updated = change(await read());
      final file = await _file('classeurs.json');
      final written = File('${file.path}.tmp');
      await written.writeAsString(encodeWorkbookCatalog(updated), flush: true);
      await written.rename(file.path);
    } finally {
      // Releases the lock.
      await lock.close();
    }
  }
}
