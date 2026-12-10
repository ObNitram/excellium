import 'dart:typed_data';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/confirm.dart';
import '../../shared/dates.dart';
import '../../shared/providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_actions.dart';
import '../workbooks/workbook_catalog.dart';
import '../workbooks/workbook_storage.dart';
import '../workbooks/workbook_windows.dart';
import 'drive_save.dart';
import 'google_drive.dart';
import 'new_workbook_from_file.dart';

void _say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        width: 520,
        content: Text(message),
      ),
    );
}

/// The email of the connected Google account, once the user has connected if
/// they had to; `null` if they give up.
///
/// In a browser, to be called during a click: see [GoogleDrive.connect].
Future<String?> connectToDriveIfNeeded(
  BuildContext context,
  WidgetRef ref,
) async {
  String? connected;
  try {
    connected = await ref.read(googleDriveProvider).connectedAccount();
  } on Object {
    connected = null;
  }
  if (connected != null) {
    ref.read(driveAccountProvider.notifier).connectionWasFound(connected);
    return connected;
  }
  if (!context.mounted) return null;
  return _connectToDrive(context, ref);
}

Future<String?> _connectToDrive(BuildContext context, WidgetRef ref) async {
  final drive = ref.read(googleDriveProvider);
  final navigator = Navigator.of(context);
  // Before the dialog: in a browser, the page of Google only opens during the
  // click.
  final connecting = ref.read(driveAccountProvider.notifier).connect();
  final waiting = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Connexion à Google Drive'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Choisissez votre compte et autorisez Excellium dans la page '
                'de Google qui vient de s\'ouvrir.',
              ),
              SizedBox(height: 8),
              Text(
                'Excellium ne verra de votre Drive que les classeurs qu\'il y '
                'a lui-même enregistrés.',
                style: AppText.help,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: drive.cancelConnecting,
            child: const Text('Annuler'),
          ),
        ],
      ),
    ),
  );
  String? account;
  Object? failure;
  try {
    account = await connecting;
  } on Object catch (error) {
    failure = error;
  }
  navigator.pop();
  await waiting;
  if (failure != null && context.mounted) {
    await showMessage(
      context,
      title: 'La connexion à Google Drive a échoué',
      message: 'Détail technique : $failure',
    );
  }
  return account;
}

Future<void> disconnectFromDrive(BuildContext context, WidgetRef ref) async {
  try {
    await ref.read(driveAccountProvider.notifier).disconnect();
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'La déconnexion de Google Drive a échoué',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  _say(
    context,
    'Déconnecté de Google Drive. Les classeurs gardent leur fichier sur '
    'Drive.',
  );
}

/// File → Enregistrer, for a workbook whose file is on Google Drive: writes it
/// there, unless the file changed elsewhere meanwhile; the user then chooses
/// which content to keep.
Future<void> saveWorkbookToItsDriveFile(
  BuildContext context,
  WidgetRef ref, {
  bool afterConnectingAgain = false,
}) async {
  if (await connectToDriveIfNeeded(context, ref) == null) return;
  final DriveSaveOutcome outcome;
  try {
    outcome = await ref.read(driveSaveProvider.notifier).save();
  } on Object catch (error) {
    if (!context.mounted) return;
    await _tellDriveSaveFailed(context, ref, error);
    return;
  }
  if (!context.mounted) return;
  if (outcome == DriveSaveOutcome.connectionRequired && !afterConnectingAgain) {
    // Google no longer accepts the connection this device kept: the user
    // connects again, once.
    return saveWorkbookToItsDriveFile(context, ref, afterConnectingAgain: true);
  }
  await _afterDriveSave(context, ref, outcome);
}

Future<void> _tellDriveSaveFailed(
  BuildContext context,
  WidgetRef ref,
  Object error,
) => showMessage(
  context,
  title: 'Le classeur n\'a pas pu être enregistré sur Google Drive',
  message:
      'Il reste dans Excellium, avec toutes ses modifications.\n\n'
      'Détail technique : $error',
);

Future<void> _afterDriveSave(
  BuildContext context,
  WidgetRef ref,
  DriveSaveOutcome outcome,
) async {
  switch (outcome) {
    case DriveSaveOutcome.done:
      final fileName = ref.read(workbookDriveFileProvider)?.name;
      _say(context, 'Enregistré sur Google Drive dans « $fileName ».');
    case DriveSaveOutcome.connectionRequired:
      await showMessage(
        context,
        title: 'Le classeur n\'a pas été enregistré sur Google Drive',
        message:
            'Google demande de se reconnecter. Enregistrez de nouveau : '
            'Excellium ouvrira la page de connexion.',
      );
    case DriveSaveOutcome.changedElsewhere:
      await chooseVersionToKeep(context, ref);
    case DriveSaveOutcome.missing:
      await offerToSaveToNewDriveFile(context, ref);
  }
}

/// Google Drive did not take what the automatic saving wrote: the user is
/// told why, and what to do about it.
Future<void> tellWhyAutoSaveWaitsForDrive(
  BuildContext context,
  WidgetRef ref,
  DriveSaveOutcome outcome,
) async {
  switch (outcome) {
    case DriveSaveOutcome.done:
      return;
    case DriveSaveOutcome.changedElsewhere:
      return chooseVersionToKeep(context, ref);
    case DriveSaveOutcome.missing:
      return offerToSaveToNewDriveFile(context, ref);
    case DriveSaveOutcome.connectionRequired:
      final connect = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('La sauvegarde automatique attend Google Drive'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: const Text(
              'Google demande de se reconnecter. Vos modifications restent '
              'dans Excellium ; elles iront sur Drive dès la reconnexion.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Plus tard'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Se reconnecter'),
            ),
          ],
        ),
      );
      if (connect != true || !context.mounted) return;
      // During the click on « Se reconnecter »: see [GoogleDrive.connect].
      await saveWorkbookToItsDriveFile(context, ref);
  }
}

enum _VersionToKeep { onDrive, ofThisWindow }

/// The Drive file of the workbook was written elsewhere since the workbook
/// last read or wrote it. The two contents cannot be merged: the user keeps
/// one, or decides later.
Future<void> chooseVersionToKeep(BuildContext context, WidgetRef ref) async {
  final driveFile = ref.read(workbookDriveFileProvider);
  if (driveFile == null) return;
  DriveFile? onDrive;
  try {
    onDrive = await ref.read(googleDriveProvider).describe(driveFile.id);
  } on Object {
    onDrive = null;
  }
  if (!context.mounted) return;
  final now = ref.read(clockProvider)();
  final here = ref.read(workbookWindowsProvider).opensTabs
      ? 'cet onglet'
      : 'cette fenêtre';
  final choice = await showDialog<_VersionToKeep>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        '« ${onDrive?.name ?? driveFile.name} » a changé sur Google Drive',
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Le fichier a été enregistré ailleurs que dans $here. Les deux '
              'versions ne se fusionnent pas : choisissez celle à garder.',
            ),
            const SizedBox(height: 12),
            Text(
              [
                'La version de Drive',
                if (onDrive != null)
                  ' (${recentDateLabel(onDrive.modifiedAt, now: now)})',
                ' remplace le contenu de ce classeur ; Ctrl+Z le fait '
                    'revenir.',
              ].join(),
              style: AppText.help,
            ),
            const SizedBox(height: 4),
            const Text(
              'Votre version remplace le fichier de Drive, qui garde un temps '
              'l\'autre dans son historique des versions.',
              style: AppText.help,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Plus tard'),
        ),
        FilledButton.tonal(
          onPressed: () =>
              Navigator.of(dialogContext).pop(_VersionToKeep.onDrive),
          child: const Text('Garder la version de Drive'),
        ),
        FilledButton.tonal(
          onPressed: () =>
              Navigator.of(dialogContext).pop(_VersionToKeep.ofThisWindow),
          child: const Text('Garder ma version'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  final driveSave = ref.read(driveSaveProvider.notifier);
  switch (choice) {
    case _VersionToKeep.ofThisWindow:
      final DriveSaveOutcome outcome;
      try {
        outcome = await driveSave.saveOverChangesMadeElsewhere();
      } on Object catch (error) {
        if (!context.mounted) return;
        await _tellDriveSaveFailed(context, ref, error);
        return;
      }
      if (!context.mounted) return;
      await _afterDriveSave(context, ref, outcome);
    case _VersionToKeep.onDrive:
      await _loadDriveVersion(context, ref, driveFile.name);
  }
}

Future<void> _loadDriveVersion(
  BuildContext context,
  WidgetRef ref,
  String fileName,
) async {
  final DriveSaveOutcome outcome;
  try {
    outcome = await whileShowing(
      context,
      'Lecture de « $fileName » sur Google Drive…',
      ref.read(driveSaveProvider.notifier).loadDriveVersion,
    );
  } on WorkbookFileException catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'La version de Google Drive ne peut pas être ouverte',
      message:
          '${unreadableWorkbookFileText(fileName, error.problem)}\n\n'
          'Le classeur garde son contenu.',
    );
    return;
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'La version de Google Drive n\'a pas pu être lue',
      message: 'Le classeur garde son contenu.\n\nDétail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  switch (outcome) {
    case DriveSaveOutcome.done:
      _say(
        context,
        'Le classeur a repris la version de Google Drive. Ctrl+Z fait '
        'revenir la précédente.',
      );
    case DriveSaveOutcome.missing:
      await offerToSaveToNewDriveFile(context, ref);
    case DriveSaveOutcome.connectionRequired ||
        DriveSaveOutcome.changedElsewhere:
      await showMessage(
        context,
        title: 'La version de Google Drive n\'a pas pu être lue',
        message:
            'Google demande de se reconnecter. Le classeur garde son contenu.',
      );
  }
}

/// The Drive file of the workbook is gone: deleted, in the bin, or out of
/// reach of the connected account.
Future<void> offerToSaveToNewDriveFile(
  BuildContext context,
  WidgetRef ref,
) async {
  final fileName = ref.read(workbookDriveFileProvider)?.name;
  final account = ref.read(driveAccountProvider).value;
  final saveAgain = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('« $fileName » n\'est plus sur Google Drive'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(
          [
            'Le fichier a été supprimé ou mis à la corbeille',
            if (account != null)
              ', ou le compte connecté ($account) n\'y a pas accès',
            '. Le classeur est toujours dans Excellium, avec toutes ses '
                'modifications.',
          ].join(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Enregistrer dans un nouveau fichier…'),
        ),
      ],
    ),
  );
  if (saveAgain != true || !context.mounted) return;
  await saveWorkbookToDrive(context, ref);
}

/// File → Enregistrer sur Google Drive…: creates a file there, which becomes
/// the file of the workbook, where « Enregistrer » and the automatic saving
/// write from then on.
Future<void> saveWorkbookToDrive(BuildContext context, WidgetRef ref) async {
  final account = await connectToDriveIfNeeded(context, ref);
  if (account == null || !context.mounted) return;
  final file = ref.read(workbookFileProvider);
  final fileName = await showDialog<String>(
    context: context,
    builder: (_) => _SaveToDriveDialog(
      account: account,
      suggestedFileName: workbookFileNameFor(ref.read(workbookNameProvider)),
      fileNoLongerWritten: file.driveFile?.name ?? file.fileLocation,
    ),
  );
  if (fileName == null || !context.mounted) return;
  final DriveSaveOutcome outcome;
  try {
    outcome = await whileShowing(
      context,
      'Enregistrement de « $fileName » sur Google Drive…',
      () => ref.read(driveSaveProvider.notifier).saveToNewFile(fileName),
    );
  } on DriveFileNotRecorded catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title:
          '« ${error.fileName} » est enregistré sur Google Drive, mais le '
          'classeur ne le retrouvera pas à sa prochaine ouverture',
      message: 'Détail technique : ${error.error}',
    );
    return;
  } on Object catch (error) {
    if (!context.mounted) return;
    await _tellDriveSaveFailed(context, ref, error);
    return;
  }
  if (!context.mounted) return;
  await _afterDriveSave(context, ref, outcome);
}

class _SaveToDriveDialog extends StatefulWidget {
  const _SaveToDriveDialog({
    required this.account,
    required this.suggestedFileName,
    required this.fileNoLongerWritten,
  });

  final String account;
  final String suggestedFileName;

  /// The file the workbook has now, on the disk or on Drive: « Enregistrer »
  /// will no longer write it.
  final String? fileNoLongerWritten;

  @override
  State<_SaveToDriveDialog> createState() => _SaveToDriveDialogState();
}

class _SaveToDriveDialogState extends State<_SaveToDriveDialog> {
  late final _fileName = TextEditingController(text: widget.suggestedFileName);

  @override
  void initState() {
    super.initState();
    // Typing replaces the name, not its extension.
    _fileName.selection = TextSelection(
      baseOffset: 0,
      extentOffset: workbookNameFromFileName(widget.suggestedFileName).length,
    );
    _fileName.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _fileName.dispose();
    super.dispose();
  }

  String get _typedName => _fileName.text.trim();

  void _save() {
    if (_typedName.isEmpty) return;
    const extension = '.$workbookFileExtension';
    Navigator.of(context).pop(
      _typedName.toLowerCase().endsWith(extension)
          ? _typedName
          : '$_typedName$extension',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Enregistrer sur Google Drive'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Le fichier sera créé à la racine de « Mon Drive » de '
              '${widget.account}. Vous pourrez ensuite le déplacer ou le '
              'renommer dans Google Drive : Excellium le retrouvera.',
            ),
            const SizedBox(height: 8),
            Text(switch (widget.fileNoLongerWritten) {
              null =>
                'Enregistrer (Ctrl+S) et la sauvegarde automatique '
                    'écriront ensuite dans ce fichier.',
              final previous =>
                'Enregistrer (Ctrl+S) et la sauvegarde automatique '
                    'écriront ensuite dans ce fichier, et plus dans '
                    '« $previous », qui reste où il est.',
            }, style: AppText.help),
            const SizedBox(height: 16),
            Semantics(
              label: 'Nom du fichier sur Google Drive',
              child: TextField(
                controller: _fileName,
                autofocus: true,
                enableSuggestions: false,
                autocorrect: false,
                onSubmitted: (_) => _save(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _typedName.isEmpty ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// File → Ouvrir depuis Google Drive…: the chosen file opens in a new tab or
/// window, as the workbook it already is in the application, or as a new one.
Future<void> openWorkbookFromDrive(BuildContext context, WidgetRef ref) async {
  final account = await connectToDriveIfNeeded(context, ref);
  if (account == null || !context.mounted) return;
  final file = await showDialog<DriveFile>(
    context: context,
    builder: (_) => _OpenFromDriveDialog(account: account),
  );
  if (file == null || !context.mounted) return;

  WorkbookEntry? workbookOfTheFile;
  try {
    workbookOfTheFile = (await ref.read(workbookCatalogProvider).read())
        .where((workbook) => workbook.driveFile?.id == file.id)
        .firstOrNull;
  } on Object {
    workbookOfTheFile = null;
  }
  if (!context.mounted) return;
  if (workbookOfTheFile != null) {
    await _showWorkbookOfDriveFile(context, ref, workbookOfTheFile);
    return;
  }

  final ({DriveFile file, Uint8List bytes}) read;
  try {
    read = await whileShowing(
      context,
      'Lecture de « ${file.name} » sur Google Drive…',
      () => ref.read(googleDriveProvider).read(file.id),
    );
  } on Object catch (error) {
    if (error is DriveConnectionRequired) {
      ref.read(driveAccountProvider.notifier).connectionWasLost();
    }
    if (!context.mounted) return;
    await showMessage(
      context,
      title: '« ${file.name} » n\'a pas pu être lu sur Google Drive',
      message: switch (error) {
        DriveFileMissing() =>
          'Le fichier vient d\'être supprimé ou mis à la corbeille.',
        DriveConnectionRequired() =>
          'Google demande de se reconnecter. Recommencez : Excellium '
              'ouvrira la page de connexion.',
        _ => 'Détail technique : $error',
      },
    );
    return;
  }
  if (!context.mounted) return;
  await openFileInNewWorkbook(
    context,
    ref,
    fileName: read.file.name,
    bytes: read.bytes,
    driveFile: (
      id: read.file.id,
      name: read.file.name,
      revision: read.file.revision,
    ),
  );
}

/// A Drive file opens once: in the workbook the application already made of
/// it, which then tells whether the file changed since.
Future<void> _showWorkbookOfDriveFile(
  BuildContext context,
  WidgetRef ref,
  WorkbookEntry workbook,
) async {
  final opensTabs = ref.read(workbookWindowsProvider).opensTabs;
  if (workbook.id == ref.read(openedWorkbookProvider).id) {
    await ref.read(driveSaveProvider.notifier).lookForChangesMadeElsewhere();
    if (!context.mounted) return;
    if (ref.read(driveSaveProvider).status ==
        DriveSaveStatus.changedElsewhere) {
      return chooseVersionToKeep(context, ref);
    }
    _say(
      context,
      opensTabs
          ? 'Ce fichier est celui du classeur de cet onglet.'
          : 'Ce fichier est celui du classeur de cette fenêtre.',
    );
    return;
  }
  Set<String> openElsewhere;
  try {
    openElsewhere = await ref.read(workbookStorageProvider).openElsewhere([
      workbook.id,
    ]);
  } on Object {
    openElsewhere = const {};
  }
  if (!context.mounted) return;
  if (openElsewhere.contains(workbook.id)) {
    await showMessage(
      context,
      title: '« ${workbook.name} » est déjà ouvert',
      message: opensTabs
          ? 'Ce fichier est celui d\'un classeur ouvert dans un autre onglet.'
          : 'Ce fichier est celui d\'un classeur ouvert dans une autre '
                'fenêtre.',
    );
    return;
  }
  await showInNewWindow(context, ref, workbook);
}

class _OpenFromDriveDialog extends ConsumerStatefulWidget {
  const _OpenFromDriveDialog({required this.account});

  final String account;

  @override
  ConsumerState<_OpenFromDriveDialog> createState() =>
      _OpenFromDriveDialogState();
}

class _OpenFromDriveDialogState extends ConsumerState<_OpenFromDriveDialog> {
  late Future<List<DriveFile>> _files = _list();

  Future<List<DriveFile>> _list() => ref.read(googleDriveProvider).listFiles();

  @override
  Widget build(BuildContext context) {
    final now = ref.read(clockProvider)();
    return AlertDialog(
      title: const Text('Ouvrir depuis Google Drive'),
      contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'Les classeurs enregistrés par Excellium sur le Drive de '
                '${widget.account}.',
                style: AppText.help,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: FutureBuilder(
                future: _files,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const SizedBox(
                      height: 96,
                      child: Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }
                  if (snapshot.error case final error?) {
                    return _ListNote(
                      error is DriveConnectionRequired
                          ? 'Google demande de se reconnecter : fermez cette '
                                'fenêtre, puis recommencez.'
                          : 'La liste n\'a pas pu être lue. Détail technique '
                                ': $error',
                      action: error is DriveConnectionRequired
                          ? null
                          : TextButton(
                              onPressed: () => setState(() {
                                _files = _list();
                              }),
                              child: const Text('Réessayer'),
                            ),
                    );
                  }
                  final files = snapshot.data ?? const <DriveFile>[];
                  if (files.isEmpty) {
                    return const _ListNote(
                      'Aucun classeur pour l\'instant. Fichier → Enregistrer '
                      'sur Google Drive… en ajoute un, depuis cet appareil ou '
                      'un autre ; un fichier déposé à la main dans Drive '
                      'n\'apparaît pas ici.',
                    );
                  }
                  return ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final file in files)
                          _DriveFileRow(
                            file: file,
                            now: now,
                            onOpen: () => Navigator.of(context).pop(file),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}

class _ListNote extends StatelessWidget {
  const _ListNote(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        if (action case final action?) ...[const SizedBox(height: 8), action],
      ],
    ),
  );
}

class _DriveFileRow extends StatelessWidget {
  const _DriveFileRow({
    required this.file,
    required this.now,
    required this.onOpen,
  });

  final DriveFile file;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: AppInkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.text),
              ),
              const SizedBox(height: 2),
              Text(
                'Modifié : ${recentDateLabel(file.modifiedAt, now: now)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
