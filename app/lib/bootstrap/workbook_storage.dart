import 'package:excellium_core/excellium_core.dart';

import '../features/workbooks/workbook_storage.dart';
import 'storage.dart';
import 'workbook_lock.dart';

/// The databases of `storage.dart` and the locks of `workbook_lock.dart`.
final class SystemWorkbookStorage implements WorkbookStorage {
  const SystemWorkbookStorage();

  @override
  Future<WorkbookLock?> tryLock(String workbookId) =>
      tryLockWorkbook(workbookId);

  @override
  Future<Set<String>> openElsewhere(Iterable<String> workbookIds) =>
      workbooksOpenElsewhere(workbookIds);

  @override
  Future<ExcelliumStore> open(String workbookId) => openStore(workbookId);

  @override
  Future<void> delete(String workbookId) async {
    await deleteStore(workbookId);
    await deleteWorkbookLock(workbookId);
  }
}
