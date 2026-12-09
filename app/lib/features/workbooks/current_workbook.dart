import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import 'workbook_catalog.dart';

/// The workbook of this tab or window, as chosen at startup (`main.dart`).
final openedWorkbookProvider = Provider<WorkbookIdentity>(
  (ref) => throw UnimplementedError(
    'openedWorkbookProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);

/// The name of the workbook of this tab or window, as the catalog keeps it.
final workbookNameProvider = NotifierProvider<WorkbookName, String>(
  WorkbookName.new,
);

class WorkbookName extends Notifier<String> {
  @override
  String build() => ref.watch(openedWorkbookProvider).name;

  String get _id => ref.read(openedWorkbookProvider).id;

  /// Puts the workbook first in the list of the workbooks, and adds it there
  /// if it is new: the catalog may then give it another name, if another tab
  /// or window took the same one in the meantime.
  Future<void> recordOpening() async {
    final at = ref.read(clockProvider)();
    final catalog = ref.read(workbookCatalogProvider);
    await catalog.update(
      (workbooks) =>
          withWorkbookOpened(workbooks, (id: _id, name: state), at: at),
    );
    final saved = (await catalog.read())
        .where((workbook) => workbook.id == _id)
        .firstOrNull;
    if (saved != null && ref.mounted) state = saved.name;
  }

  /// An empty name keeps the previous one.
  Future<void> rename(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state) return;
    state = trimmed;
    await ref
        .read(workbookCatalogProvider)
        .update((workbooks) => withWorkbookRenamed(workbooks, _id, trimmed));
  }
}

/// Whether the title bar shows an input field in place of the name of the
/// workbook. Shared because the File menu opens that field too.
final renamingWorkbookProvider = NotifierProvider<RenamingWorkbook, bool>(
  RenamingWorkbook.new,
);

class RenamingWorkbook extends Notifier<bool> {
  @override
  bool build() => false;

  void start() => state = true;

  void stop() => state = false;
}
