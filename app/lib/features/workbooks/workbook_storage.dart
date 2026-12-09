import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Held by one tab or window at a time, until [release] or until it closes.
abstract interface class WorkbookLock {
  Future<void> release();
}

/// The databases of the workbooks and their locks. A workbook is open in a
/// single place at a time: the history of each place only knows its own
/// changes, and undoing in one would write old values back over the changes of
/// the other.
///
/// The actual implementation is in `bootstrap/workbook_storage.dart`; tests
/// replace it with a fake one.
abstract interface class WorkbookStorage {
  /// `null` while another tab or window holds it.
  Future<WorkbookLock?> tryLock(String workbookId);

  /// Among [workbookIds], those open in another tab or window.
  Future<Set<String>> openElsewhere(Iterable<String> workbookIds);

  /// Only under the lock of the workbook; creates an empty one if it does not
  /// exist yet.
  Future<ExcelliumStore> open(String workbookId);

  /// For good. Only under the lock of the workbook, and while it is not open.
  Future<void> delete(String workbookId);
}

/// Provided at startup, like the store.
final workbookStorageProvider = Provider<WorkbookStorage>(
  (ref) => throw UnimplementedError(
    'workbookStorageProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);
