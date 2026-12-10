import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/dates.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_catalog.dart';
import 'drive_save.dart';
import 'google_drive.dart';
import 'workbook_file_actions.dart';

/// A disk for a workbook saved on the disk of a computer, a cloud for one
/// saved on Google Drive. A browser cannot write a file of the disk: there,
/// the button only shows for a workbook whose file is on Drive.
class SaveWorkbookButton extends ConsumerWidget {
  const SaveWorkbookButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final file = ref.watch(workbookFileProvider);
    final autoSave = ref.watch(workbookAutoSaveProvider);
    if (file.driveFile case final driveFile?) {
      return _SaveToDriveButton(driveFile: driveFile, autoSave: autoSave);
    }
    if (kIsWeb) return const SizedBox.shrink();
    return IconBtn(
      key: const Key('save-workbook'),
      tooltip: [
        if (file.fileLocation case final fileLocation?) ...[
          'Enregistrer (Ctrl+S)',
          fileLocation,
        ] else
          'Enregistrer… (Ctrl+S)',
        if (autoSave) 'Sauvegarde automatique activée',
      ].join('\n'),
      icon: AppIcons.save,
      onPressed: () => saveWorkbook(context, ref),
    );
  }
}

/// The cloud tells where the workbook stands with its Drive file; what calls
/// for the user is in the warning color, and a click deals with it.
class _SaveToDriveButton extends ConsumerWidget {
  const _SaveToDriveButton({required this.driveFile, required this.autoSave});

  final WorkbookDriveFile driveFile;
  final bool autoSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final save = ref.watch(driveSaveProvider);
    final account = ref.watch(driveAccountProvider).value;
    final callsForTheUser = switch (save.status) {
      DriveSaveStatus.nothingToSave ||
      DriveSaveStatus.unsavedChanges ||
      DriveSaveStatus.saving => false,
      DriveSaveStatus.connectionRequired ||
      DriveSaveStatus.changedElsewhere ||
      DriveSaveStatus.missing ||
      DriveSaveStatus.failed => true,
    };
    final (icon, whereItStands) = switch (save.status) {
      DriveSaveStatus.nothingToSave => switch (save.savedAt) {
        null => (AppIcons.cloud, null),
        final savedAt => (
          AppIcons.cloudSaved,
          'Enregistré à ${shortTime(savedAt)}',
        ),
      },
      DriveSaveStatus.unsavedChanges => (
        AppIcons.cloudUnsaved,
        'Modifications pas encore enregistrées',
      ),
      DriveSaveStatus.saving => (
        AppIcons.cloudSaving,
        'Enregistrement en cours…',
      ),
      DriveSaveStatus.connectionRequired => (
        AppIcons.cloudWarning,
        'Connexion à Google à refaire : cliquez pour vous reconnecter',
      ),
      DriveSaveStatus.changedElsewhere => (
        AppIcons.cloudWarning,
        'Le fichier a changé sur Drive : cliquez pour choisir la version à '
            'garder',
      ),
      DriveSaveStatus.missing => (
        AppIcons.cloudWarning,
        'Le fichier n\'est plus sur Drive : cliquez pour l\'enregistrer de '
            'nouveau',
      ),
      DriveSaveStatus.failed => (
        AppIcons.cloudWarning,
        'Le dernier enregistrement a échoué : cliquez pour recommencer',
      ),
    };
    return IconBtn(
      key: const Key('save-workbook'),
      tooltip: [
        'Enregistrer sur Google Drive (Ctrl+S)',
        account == null ? driveFile.name : '${driveFile.name} — $account',
        ?whereItStands,
        if (autoSave) 'Sauvegarde automatique activée',
      ].join('\n'),
      icon: icon,
      color: callsForTheUser ? AppColors.warning : AppColors.textSubtle,
      onPressed: () => saveWorkbook(context, ref),
    );
  }
}
