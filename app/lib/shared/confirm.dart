import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Demande confirmation avant une suppression, ou toute action qui fait
/// disparaître du contenu ; [action] nomme le bouton qui confirme. Renvoie
/// `true` si l'utilisateur confirme.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Supprimer',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Text(message),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Affiche un message que l'utilisateur ferme par « OK ».
Future<void> showMessage(
  BuildContext context, {
  required String title,
  required String message,
}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Text(message),
    ),
    actions: [
      FilledButton(
        autofocus: true,
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('OK'),
      ),
    ],
  ),
);
