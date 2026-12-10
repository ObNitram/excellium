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
  ///
  /// A list that cannot be read or written is left as it is: the workbook
  /// works without it, and the recent documents tell what went wrong.
  Future<void> recordOpening() async {
    final at = ref.read(clockProvider)();
    final catalog = ref.read(workbookCatalogProvider);
    final WorkbookEntry? saved;
    try {
      await catalog.update(
        (workbooks) =>
            withWorkbookOpened(workbooks, (id: _id, name: state), at: at),
      );
      saved = (await catalog.read())
          .where((workbook) => workbook.id == _id)
          .firstOrNull;
    } on Object {
      return;
    }
    if (saved == null || !ref.mounted) return;
    state = saved.name;
    ref.read(workbookFileProvider.notifier).rememberFileOf(saved);
    ref.read(workbookAutoSaveProvider.notifier).remember(saved.autoSave);
  }

  /// An empty name keeps the previous one. If the list of the workbooks
  /// cannot be written, the workbook keeps its name, and the error is thrown.
  Future<void> rename(String name) async {
    final trimmed = name.trim();
    final previous = state;
    if (trimmed.isEmpty || trimmed == previous) return;
    state = trimmed;
    try {
      await ref
          .read(workbookCatalogProvider)
          .update((workbooks) => withWorkbookRenamed(workbooks, _id, trimmed));
    } on Object {
      if (ref.mounted) state = previous;
      rethrow;
    }
  }
}

/// On the disk or on Google Drive, never both.
typedef WorkbookFile = ({String? fileLocation, WorkbookDriveFile? driveFile});

/// The file of the workbook of this tab or window, where « Enregistrer »
/// writes: the one it was opened from or last saved to, as the catalog keeps
/// it. Neither until known, and for a workbook never tied to a file.
final workbookFileProvider =
    NotifierProvider<WorkbookFileOfThisWindow, WorkbookFile>(
      WorkbookFileOfThisWindow.new,
    );

class WorkbookFileOfThisWindow extends Notifier<WorkbookFile> {
  @override
  WorkbookFile build() => (fileLocation: null, driveFile: null);

  void rememberFileOf(WorkbookEntry workbook) => state = (
    fileLocation: workbook.fileLocation,
    driveFile: workbook.driveFile,
  );

  void rememberFileOnDisk(String fileLocation) =>
      state = (fileLocation: fileLocation, driveFile: null);

  void rememberFileOnDrive(WorkbookDriveFile driveFile) =>
      state = (fileLocation: null, driveFile: driveFile);
}

/// The full path of the file of the workbook on a computer, its name in a
/// browser; `null` for a workbook whose file is on Google Drive.
final workbookFileLocationProvider = Provider<String?>(
  (ref) => ref.watch(workbookFileProvider).fileLocation,
);

final workbookDriveFileProvider = Provider<WorkbookDriveFile?>(
  (ref) => ref.watch(workbookFileProvider).driveFile,
);

/// Whether every change of the workbook of this tab or window is written to
/// its file too, as the catalog keeps it. Off until known.
final workbookAutoSaveProvider = NotifierProvider<WorkbookAutoSave, bool>(
  WorkbookAutoSave.new,
);

class WorkbookAutoSave extends Notifier<bool> {
  @override
  bool build() => false;

  void remember(bool autoSave) => state = autoSave;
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
