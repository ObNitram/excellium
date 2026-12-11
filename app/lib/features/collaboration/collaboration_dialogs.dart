import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/confirm.dart';
import '../workbooks/workbook_actions.dart';
import '../workbooks/workbook_catalog.dart';
import 'collaboration.dart';

/// Asks the name to go by, then opens a room for the workbook of this window.
Future<void> shareWorkbook(BuildContext context, WidgetRef ref) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(
      title: 'Partager le classeur',
      explanation:
          'Les personnes à qui vous donnerez le code du partage modifieront '
          'ce classeur avec vous, et verront où vous êtes. Votre copie fait '
          'référence : elle range les modifications de chacun.',
      action: 'Partager',
      initialName: ref.read(participantNameProvider),
    ),
  );
  if (name == null) return;
  ref.read(collaborationProvider.notifier).share(name: name);
}

/// Asks the code of the room and the name to go by, then opens a new workbook,
/// in a new tab or window, that becomes a copy of the shared one.
Future<void> joinSharedWorkbook(BuildContext context, WidgetRef ref) async {
  final answer = await showDialog<({String room, String name})>(
    context: context,
    builder: (_) => _JoinDialog(initialName: ref.read(participantNameProvider)),
  );
  if (answer == null || !context.mounted) return;
  ref.read(participantNameProvider.notifier).remember(answer.name);
  final WorkbookEntry created;
  try {
    created = await createWorkbook(ref, name: sharedWorkbookCopyName);
  } on Object catch (error) {
    if (!context.mounted) return;
    await showMessage(
      context,
      title: 'Le classeur partagé n\'a pas pu être ouvert',
      message: 'Détail technique : $error',
    );
    return;
  }
  if (!context.mounted) return;
  await showInNewWindow(
    context,
    ref,
    created,
    invitation: (room: answer.room, participantName: answer.name),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.explanation,
    required this.action,
    required this.initialName,
  });

  final String title;
  final String explanation;
  final String action;
  final String initialName;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initialName)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _confirm() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.explanation),
          const SizedBox(height: 16),
          _NameField(controller: _name, onSubmitted: _confirm, autofocus: true),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: _name.text.trim().isEmpty ? null : _confirm,
        child: Text(widget.action),
      ),
    ],
  );
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog({required this.initialName});

  final String initialName;

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _room = TextEditingController();
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void initState() {
    super.initState();
    _room.addListener(() => setState(() {}));
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _room.dispose();
    _name.dispose();
    super.dispose();
  }

  /// The code alone, or the whole address of an invitation, from which the
  /// code is taken.
  String get _roomCode {
    final typed = _room.text.trim();
    final fromAddress = Uri.tryParse(typed)?.queryParameters['partage'];
    return (fromAddress ?? typed).trim();
  }

  bool get _isComplete => _roomCode.length >= 4 && _name.text.trim().isNotEmpty;

  void _confirm() {
    if (!_isComplete) return;
    Navigator.of(context).pop((room: _roomCode, name: _name.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rejoindre un classeur partagé'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Le classeur s\'ouvre à côté de celui-ci, en copie de celui de la '
            'personne qui le partage : vos modifications passent par elle.',
          ),
          const SizedBox(height: 16),
          Semantics(
            label: 'Code du partage',
            child: TextField(
              controller: _room,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              style: AppText.mono,
              decoration: const InputDecoration(
                labelText: 'Code du partage, ou son adresse',
              ),
              onSubmitted: (_) => _confirm(),
            ),
          ),
          const SizedBox(height: 12),
          _NameField(controller: _name, onSubmitted: _confirm),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: _isComplete ? _confirm : null,
        child: const Text('Rejoindre'),
      ),
    ],
  );
}

class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    required this.onSubmitted,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final VoidCallback onSubmitted;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Votre nom',
    child: TextField(
      controller: controller,
      autofocus: autofocus,
      maxLength: 40,
      decoration: const InputDecoration(
        labelText: 'Votre nom, tel que les autres le verront',
        counterText: '',
      ),
      onSubmitted: (_) => onSubmitted(),
    ),
  );
}
