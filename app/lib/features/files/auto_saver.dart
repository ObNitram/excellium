import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../workbooks/current_workbook.dart';
import 'drive_file_actions.dart';
import 'drive_save.dart';
import 'workbook_file_actions.dart';

/// While File → Sauvegarde automatique is on, writes the workbook to its file
/// once it has not changed for [delay]: a burst of changes makes one write.
/// A write that fails, or that Google Drive does not take, is reported once,
/// until a write succeeds again; the next change tries again.
///
/// A change made in the very last moments before the window closes is not
/// written.
///
/// Also looks, when the window opens a workbook whose file is on Google Drive,
/// whether the file was written elsewhere since.
class AutoSaver extends ConsumerStatefulWidget {
  const AutoSaver({super.key, required this.child});

  static const delay = Duration(seconds: 2);

  final Widget child;

  @override
  ConsumerState<AutoSaver> createState() => _AutoSaverState();
}

class _AutoSaverState extends ConsumerState<AutoSaver> {
  StreamSubscription<void>? _changes;
  ProviderSubscription<String?>? _driveFile;
  Timer? _pendingSave;
  bool _failureReported = false;

  @override
  void initState() {
    super.initState();
    _changes = ref
        .read(workbookServiceProvider)
        .history
        .changes
        .listen((_) => _saveSoon());
    // Counts the changes of the workbook from the opening of the window.
    ref.read(driveSaveProvider);
    // The list of the workbooks tells the file a moment after the window
    // opens.
    _driveFile = ref.listenManual(
      workbookDriveFileProvider.select((driveFile) => driveFile?.id),
      (previous, next) {
        if (previous == null && next != null) {
          unawaited(_lookForChangesMadeElsewhere());
        }
      },
    );
  }

  @override
  void dispose() {
    _pendingSave?.cancel();
    _changes?.cancel();
    _driveFile?.close();
    super.dispose();
  }

  Future<void> _lookForChangesMadeElsewhere() async {
    await ref.read(driveSaveProvider.notifier).lookForChangesMadeElsewhere();
    if (!mounted) return;
    if (ref.read(driveSaveProvider).status ==
        DriveSaveStatus.changedElsewhere) {
      await chooseVersionToKeep(context, ref);
    }
  }

  void _saveSoon() {
    if (!ref.read(workbookAutoSaveProvider)) return;
    _pendingSave?.cancel();
    _pendingSave = Timer(AutoSaver.delay, _save);
  }

  Future<void> _save() async {
    if (!ref.read(workbookAutoSaveProvider)) return;
    final file = ref.read(workbookFileProvider);
    if (file.driveFile != null) return _saveToDrive();
    final fileLocation = file.fileLocation;
    if (fileLocation == null) return;
    try {
      await writeWorkbookFile(ref, fileLocation);
      _failureReported = false;
    } on Object catch (error) {
      if (_failureReported || !mounted) return;
      _failureReported = true;
      unawaited(
        showMessage(
          context,
          title: 'La sauvegarde automatique a échoué',
          message:
              'Dans « $fileLocation ». Le fichier garde son contenu '
              'précédent ; la prochaine modification sera de nouveau '
              'enregistrée.\n\nDétail technique : $error',
        ),
      );
    }
  }

  Future<void> _saveToDrive() async {
    // The version of Drive the user just chose to keep is a change like any
    // other, and must not be written back.
    if (ref.read(driveSaveProvider).status == DriveSaveStatus.nothingToSave) {
      return;
    }
    final DriveSaveOutcome outcome;
    try {
      outcome = await ref.read(driveSaveProvider.notifier).save();
    } on Object catch (error) {
      if (_failureReported || !mounted) return;
      _failureReported = true;
      unawaited(
        showMessage(
          context,
          title: 'La sauvegarde automatique sur Google Drive a échoué',
          message:
              'Le fichier de Drive garde son contenu précédent ; la '
              'prochaine modification sera de nouveau enregistrée.\n\n'
              'Détail technique : $error',
        ),
      );
      return;
    }
    if (outcome == DriveSaveOutcome.done) {
      _failureReported = false;
      return;
    }
    if (_failureReported || !mounted) return;
    _failureReported = true;
    unawaited(tellWhyAutoSaveWaitsForDrive(context, ref, outcome));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
