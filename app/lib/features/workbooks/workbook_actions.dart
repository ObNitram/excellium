import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import 'workbook_catalog.dart';
import 'workbook_storage.dart';
import 'workbook_windows.dart';

/// Creates a workbook beside the others, without opening it: empty, or with
/// [content]. It starts on the model and effort chosen for the assistant in
/// this workbook. Its name is [name], or "[name] 2"… if another workbook has
/// it.
Future<WorkbookEntry> createWorkbook(
  WidgetRef ref, {
  required String name,
  WorkbookContent? content,
  String? fileLocation,
  WorkbookDriveFile? driveFile,
}) async {
  final storage = ref.read(workbookStorageProvider);
  final catalog = ref.read(workbookCatalogProvider);
  final clock = ref.read(clockProvider);
  final formulaEngine = ref.read(formulaEngineProvider);
  final assistantChoice = await ref
      .read(storeProvider)
      .assistantChoice
      .getChoice();

  final id = newWorkbookId();
  final lock = await storage.tryLock(id);
  if (lock == null) throw StateError('le classeur $id est déjà ouvert');
  try {
    try {
      final store = await storage.open(id);
      try {
        if (content != null) {
          await WorkbookService(
            store,
            formulaEngine: formulaEngine,
            clock: clock,
          ).replaceWorkbook(content);
        }
        if (assistantChoice != null) {
          await store.assistantChoice.saveChoice(assistantChoice);
        }
      } finally {
        await store.close();
      }
    } catch (_) {
      // Not in the catalog yet: nothing else would ever reach it.
      await storage.delete(id).catchError((Object _) {});
      rethrow;
    }
    late final WorkbookEntry created;
    await catalog.update((workbooks) {
      created = WorkbookEntry(
        id: id,
        name: uniqueWorkbookName(workbooks, name),
        lastOpenedAt: clock(),
        fileLocation: fileLocation,
        driveFile: driveFile,
      );
      return [...workbooks, created];
    });
    return created;
  } finally {
    await lock.release();
  }
}

/// In a browser, call it during the click, before any other wait: see
/// [WorkbookWindows.open].
Future<void> showInNewWindow(
  BuildContext context,
  WidgetRef ref,
  WorkbookEntry workbook, {
  SharedWorkbookInvitation? invitation,
}) async {
  final windows = ref.read(workbookWindowsProvider);
  final bool opened;
  try {
    opened = await windows.open(workbook.id, invitation: invitation);
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le classeur « ${workbook.name} » n\'a pas pu être ouvert',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  if (opened) {
    // A new tab comes to the front; a new window takes a moment to appear.
    if (!windows.opensTabs) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            width: 520,
            content: Text(
              '« ${workbook.name} » s\'ouvre dans une nouvelle fenêtre.',
            ),
          ),
        );
    }
    return;
  }
  // The browser blocked the tab: it lets a click of the user open it.
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('« ${workbook.name} » est prêt'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: const Text(
          'Le navigateur a empêché l\'ouverture d\'un nouvel onglet. Le '
          'classeur est aussi dans Fichier → Ouvrir les documents récents.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Fermer'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () {
            windows.open(workbook.id, invitation: invitation);
            Navigator.of(dialogContext).pop();
          },
          child: const Text('Ouvrir dans un nouvel onglet'),
        ),
      ],
    ),
  );
}

Future<void> openNewWorkbook(BuildContext context, WidgetRef ref) async {
  final WorkbookEntry created;
  try {
    created = await createWorkbook(ref, name: newWorkbookName);
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le classeur n\'a pas pu être créé',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  await showInNewWindow(context, ref, created);
}

/// After confirmation. Returns `true` once deleted.
Future<bool> deleteWorkbook(
  BuildContext context,
  WidgetRef ref,
  WorkbookEntry workbook,
) async {
  final storage = ref.read(workbookStorageProvider);
  final catalog = ref.read(workbookCatalogProvider);
  final elsewhere = ref.read(workbookWindowsProvider).opensTabs
      ? 'un autre onglet'
      : 'une autre fenêtre';
  final confirmed = await confirmDelete(
    context,
    title: 'Supprimer le classeur « ${workbook.name} » ?',
    message: [
      'Ses feuilles et ses conversations avec l\'assistant seront '
          'supprimées. Ctrl+Z ne le fera pas revenir : seul ce qui est fait '
          'dans un classeur s\'annule.',
      if (workbook.fileLocation case final fileLocation?)
        'Le fichier « $fileLocation » n\'est pas supprimé.',
      if (workbook.driveFile case final driveFile?)
        'Le fichier « ${driveFile.name} » reste sur Google Drive.',
    ].join('\n\n'),
  );
  if (!confirmed) return false;

  final lock = await storage.tryLock(workbook.id);
  if (lock == null) {
    if (!context.mounted) return false;
    await showMessage(
      context,
      title: 'Le classeur « ${workbook.name} » n\'a pas été supprimé',
      message:
          'Il vient d\'être ouvert dans $elsewhere. Fermez-le, puis '
          'recommencez.',
    );
    return false;
  }
  Object? deletionError;
  try {
    await storage.delete(workbook.id);
    await catalog.update(
      (workbooks) => withoutWorkbook(workbooks, workbook.id),
    );
  } on Object catch (error) {
    deletionError = error;
  } finally {
    // Before the message: another window may open the workbook meanwhile.
    await lock.release();
  }
  if (deletionError == null) return true;
  if (!context.mounted) return false;
  await showMessage(
    context,
    title: 'Le classeur « ${workbook.name} » n\'a pas pu être supprimé',
    message: 'Détail technique : $deletionError',
  );
  return false;
}

/// A dialog that the user cannot close, while [action] runs.
Future<T> whileShowing<T>(
  BuildContext context,
  String message,
  Future<T> Function() action,
) async {
  final navigator = Navigator.of(context);
  final shown = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            Flexible(child: Text(message)),
          ],
        ),
      ),
    ),
  );
  try {
    return await action();
  } finally {
    navigator.pop();
    await shown;
  }
}
