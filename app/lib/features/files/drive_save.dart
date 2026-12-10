import 'dart:async';
import 'dart:typed_data';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_catalog.dart';
import 'google_drive.dart';

/// Where the workbook stands with its file on Google Drive, as the title bar
/// tells it.
enum DriveSaveStatus {
  /// Nothing changed in this window since the workbook was opened, read from
  /// Drive or written there.
  nothingToSave,
  unsavedChanges,
  saving,

  /// The user has to connect to Google again before anything is written.
  connectionRequired,

  /// The file was written from another device, tab or window since the
  /// workbook last read or wrote it: nothing is written over it until the
  /// user chooses which content to keep.
  changedElsewhere,

  /// Deleted, in the bin, or out of reach of the connected account.
  missing,
  failed,
}

/// [savedAt] is the last time this window wrote the file, `null` before.
typedef DriveSaveState = ({DriveSaveStatus status, DateTime? savedAt});

/// What became of a write, or of a reading, when Drive answered.
enum DriveSaveOutcome { done, connectionRequired, changedElsewhere, missing }

/// Thrown once the file is created on Drive, when the list of the workbooks
/// could not record it: the workbook will not find it at its next opening.
final class DriveFileNotRecorded implements Exception {
  const DriveFileNotRecorded(this.fileName, this.error);

  final String fileName;
  final Object error;

  @override
  String toString() => '$error';
}

final driveSaveProvider = NotifierProvider<DriveSave, DriveSaveState>(
  DriveSave.new,
);

/// Writes the workbook of this tab or window to its file on Google Drive, and
/// reads it back from there. One thing at a time: the workbook is read when
/// the previous write ends.
class DriveSave extends Notifier<DriveSaveState> {
  int _changesOfTheWorkbook = 0;
  Future<void> _inProgress = Future.value();
  Future<DriveSaveOutcome>? _waitingSave;

  @override
  DriveSaveState build() {
    final changes = ref
        .watch(workbookServiceProvider)
        .history
        .changes
        .listen((_) => _workbookChanged());
    ref.onDispose(changes.cancel);
    return (status: DriveSaveStatus.nothingToSave, savedAt: null);
  }

  void _workbookChanged() {
    _changesOfTheWorkbook++;
    if (state.status == DriveSaveStatus.nothingToSave) {
      _tell(DriveSaveStatus.unsavedChanges);
    }
  }

  void _tell(DriveSaveStatus status) {
    // The window may have closed while Drive was answering.
    if (ref.mounted) state = (status: status, savedAt: state.savedAt);
  }

  Future<T> _afterWhatIsInProgress<T>(Future<T> Function() action) {
    final next = _inProgress.then((_) => action());
    _inProgress = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  /// Writes the workbook to its Drive file, unless the file changed elsewhere
  /// meanwhile. Several calls during a write make a single one after it: it
  /// writes what the workbook has become by then.
  ///
  /// Throws what Drive or the network throws.
  Future<DriveSaveOutcome> save() =>
      _waitingSave ??= _afterWhatIsInProgress(() {
        _waitingSave = null;
        return _write(overChangesMadeElsewhere: false);
      });

  /// Replaces what was written elsewhere, which Google Drive keeps for a while
  /// among the versions of the file.
  Future<DriveSaveOutcome> saveOverChangesMadeElsewhere() =>
      _afterWhatIsInProgress(() => _write(overChangesMadeElsewhere: true));

  Future<DriveSaveOutcome> _write({required bool overChangesMadeElsewhere}) {
    final driveFile = ref.read(workbookDriveFileProvider);
    if (driveFile == null) {
      throw StateError('le classeur n\'a pas de fichier sur Google Drive');
    }
    final drive = ref.read(googleDriveProvider);
    return _reachingDrive(isWrite: true, () async {
      final onDrive = await drive.describe(driveFile.id);
      if (onDrive == null) return DriveSaveOutcome.missing;
      if (onDrive.revision != driveFile.revision && !overChangesMadeElsewhere) {
        return DriveSaveOutcome.changedElsewhere;
      }
      final changesWritten = _changesOfTheWorkbook;
      final bytes = await _workbookFile();
      final written = await drive.overwrite(fileId: driveFile.id, bytes: bytes);
      // Kept for this window even if the list cannot be written: only the
      // next opening would then see a change made elsewhere.
      await _rememberFile(written).catchError((Object _) {});
      _tellSaved(changesWritten: changesWritten);
      return DriveSaveOutcome.done;
    });
  }

  /// Creates a file on Drive, which becomes the file of the workbook in place
  /// of the one it had, on the disk or on Drive.
  ///
  /// Throws what Drive or the network throws, and [DriveFileNotRecorded].
  Future<DriveSaveOutcome> saveToNewFile(String name) => _afterWhatIsInProgress(
    () => _reachingDrive(isWrite: true, () async {
      final changesWritten = _changesOfTheWorkbook;
      final bytes = await _workbookFile();
      final created = await ref
          .read(googleDriveProvider)
          .create(name: name, bytes: bytes);
      try {
        await _rememberFile(created);
      } on Object catch (error) {
        throw DriveFileNotRecorded(created.name, error);
      } finally {
        _tellSaved(changesWritten: changesWritten);
      }
      return DriveSaveOutcome.done;
    }),
  );

  /// Replaces the content of the workbook with the one of its Drive file, in
  /// one step that Ctrl+Z undoes.
  ///
  /// Throws what Drive or the network throws, and [WorkbookFileException] for
  /// a file that is no longer a workbook.
  Future<DriveSaveOutcome> loadDriveVersion() => _afterWhatIsInProgress(() {
    final driveFile = ref.read(workbookDriveFileProvider);
    if (driveFile == null) {
      throw StateError('le classeur n\'a pas de fichier sur Google Drive');
    }
    return _reachingDrive(isWrite: false, () async {
      final read = await ref.read(googleDriveProvider).read(driveFile.id);
      final content = decodeWorkbookFile(read.bytes);
      await ref.read(workbookServiceProvider).replaceWorkbook(content);
      // The replacement is a change of the workbook like any other: it is
      // counted before the workbook is said to have nothing to save.
      await Future<void>.delayed(Duration.zero);
      await _rememberFile(read.file).catchError((Object _) {});
      _tell(DriveSaveStatus.nothingToSave);
      return DriveSaveOutcome.done;
    });
  });

  /// Looks whether the Drive file was written elsewhere since the workbook
  /// last read or wrote it. Says nothing when Drive cannot be reached without
  /// asking the user to connect, or not at all: the next save will tell.
  Future<void> lookForChangesMadeElsewhere() =>
      _afterWhatIsInProgress(() async {
        final driveFile = ref.read(workbookDriveFileProvider);
        if (driveFile == null) return;
        final drive = ref.read(googleDriveProvider);
        try {
          if (await drive.connectedAccount() == null) return;
          final onDrive = await drive.describe(driveFile.id);
          if (!ref.mounted) return;
          if (onDrive == null) {
            _tell(DriveSaveStatus.missing);
          } else if (onDrive.revision != driveFile.revision) {
            _tell(DriveSaveStatus.changedElsewhere);
          }
        } on Object {
          return;
        }
      });

  /// Tells what became of [action]; a reading that fails leaves the workbook
  /// where it stood.
  Future<DriveSaveOutcome> _reachingDrive(
    Future<DriveSaveOutcome> Function() action, {
    required bool isWrite,
  }) async {
    if (isWrite) _tell(DriveSaveStatus.saving);
    try {
      final outcome = await action();
      switch (outcome) {
        case DriveSaveOutcome.done:
          break;
        case DriveSaveOutcome.connectionRequired:
          _tell(DriveSaveStatus.connectionRequired);
        case DriveSaveOutcome.changedElsewhere:
          _tell(DriveSaveStatus.changedElsewhere);
        case DriveSaveOutcome.missing:
          _tell(DriveSaveStatus.missing);
      }
      return outcome;
    } on DriveConnectionRequired {
      _tell(DriveSaveStatus.connectionRequired);
      ref.read(driveAccountProvider.notifier).connectionWasLost();
      return DriveSaveOutcome.connectionRequired;
    } on DriveFileMissing {
      _tell(DriveSaveStatus.missing);
      return DriveSaveOutcome.missing;
    } on DriveFileNotRecorded {
      rethrow;
    } on Object {
      if (isWrite) _tell(DriveSaveStatus.failed);
      rethrow;
    }
  }

  Future<Uint8List> _workbookFile() async => encodeWorkbookFile(
    await ref.read(workbookServiceProvider).exportWorkbook(),
  );

  void _tellSaved({required int changesWritten}) {
    if (!ref.mounted) return;
    state = (
      status: _changesOfTheWorkbook == changesWritten
          ? DriveSaveStatus.nothingToSave
          : DriveSaveStatus.unsavedChanges,
      savedAt: ref.read(clockProvider)(),
    );
  }

  /// For this window, then for the next openings of the workbook.
  Future<void> _rememberFile(DriveFile file) {
    final driveFile = (id: file.id, name: file.name, revision: file.revision);
    ref.read(workbookFileProvider.notifier).rememberFileOnDrive(driveFile);
    final workbookId = ref.read(openedWorkbookProvider).id;
    return ref
        .read(workbookCatalogProvider)
        .update(
          (workbooks) =>
              withWorkbookDriveFile(workbooks, workbookId, driveFile),
        );
  }
}
