import 'workbook_catalog.dart';
import 'workbook_storage.dart';

/// Chooses the workbook of a new tab or window, and returns once its lock is
/// held:
/// - [requested] (by the address of the tab, or on the command line), waiting
///   for it if another tab or window has it open;
/// - otherwise, or if no workbook has that identifier any more, the most
///   recently opened workbook that is not open elsewhere;
/// - if they all are, a new empty workbook.
///
/// [waitForLock] calls its `onWaiting` if it has to wait.
Future<WorkbookIdentity> lockWorkbookToOpen({
  required String? requested,
  required WorkbookCatalog catalog,
  required WorkbookStorage storage,
  required Future<WorkbookLock> Function(WorkbookIdentity workbook) waitForLock,
}) async {
  final known = byMostRecentlyOpened(await catalog.read());
  final workbooks = known.isEmpty
      ? const [firstWorkbook]
      : [for (final entry in known) (id: entry.id, name: entry.name)];

  for (final workbook in workbooks) {
    if (workbook.id != requested) continue;
    await waitForLock(workbook);
    return workbook;
  }
  for (final workbook in workbooks) {
    if (await storage.tryLock(workbook.id) != null) return workbook;
  }
  final created = (
    id: newWorkbookId(),
    name: uniqueWorkbookName(known, newWorkbookName),
  );
  // Nobody else knows its identifier yet.
  await storage.tryLock(created.id);
  return created;
}
