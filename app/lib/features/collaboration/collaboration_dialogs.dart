import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/confirm.dart';
import '../workbooks/workbook_actions.dart';
import '../workbooks/workbook_catalog.dart';
import '../workbooks/workbook_windows.dart';
import 'collaboration.dart';

/// Asks the name to go by and the relay, then opens a room for the workbook of
/// this window.
Future<void> shareWorkbook(BuildContext context, WidgetRef ref) async {
  final answer = await showDialog<({String name, Uri relay})>(
    context: context,
    builder: (_) => _ShareDialog(
      initialName: ref.read(participantNameProvider),
      initialRelay: ref.read(relayAddressProvider),
    ),
  );
  if (answer == null) return;
  ref
      .read(collaborationProvider.notifier)
      .share(name: answer.name, relay: answer.relay);
}

/// Asks the sharing code and the name to go by, then opens a new workbook, in a
/// new tab or window, that becomes a copy of the shared one.
Future<void> joinSharedWorkbook(BuildContext context, WidgetRef ref) async {
  final answer = await showDialog<({String room, Uri relay, String name})>(
    context: context,
    builder: (_) => _JoinDialog(
      initialName: ref.read(participantNameProvider),
      initialRelay: ref.read(relayAddressProvider),
    ),
  );
  if (answer == null || !context.mounted) return;
  ref.read(participantNameProvider.notifier).remember(answer.name);
  ref.read(relayAddressProvider.notifier).remember(answer.relay);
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
    invitation: (
      room: answer.room,
      participantName: answer.name,
      relay: answer.relay,
    ),
  );
}

class _ShareDialog extends StatefulWidget {
  const _ShareDialog({required this.initialName, required this.initialRelay});

  final String initialName;
  final Uri? initialRelay;

  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  late final _name = TextEditingController(text: widget.initialName)
    ..addListener(() => setState(() {}));
  late final _relay = TextEditingController(
    text: widget.initialRelay?.toString() ?? '',
  )..addListener(() => setState(() {}));

  @override
  void dispose() {
    _name.dispose();
    _relay.dispose();
    super.dispose();
  }

  void _confirm() {
    final name = _name.text.trim();
    if (relayAddressFrom(_relay.text) case final relay? when name.isNotEmpty) {
      Navigator.of(context).pop((name: name, relay: relay));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Partager le classeur'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Les personnes à qui vous donnerez le code du partage, ou son '
            'lien, modifieront ce classeur avec vous, et verront où vous '
            'êtes. Votre copie fait référence : elle range les modifications '
            'de chacun. Le code contient l\'adresse du relais.',
          ),
          const SizedBox(height: 16),
          _NameField(controller: _name, onSubmitted: _confirm, autofocus: true),
          const SizedBox(height: 12),
          _RelayField(controller: _relay, onSubmitted: _confirm),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed:
            _name.text.trim().isEmpty || relayAddressFrom(_relay.text) == null
            ? null
            : _confirm,
        child: const Text('Partager'),
      ),
    ],
  );
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog({required this.initialName, required this.initialRelay});

  final String initialName;
  final Uri? initialRelay;

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _code = TextEditingController();
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  /// The sharing code alone, or the one of the address of an invitation. A
  /// code without a relay goes through the last one used here.
  ({String room, Uri relay})? get _roomAndRelay {
    final typed = _code.text.trim();
    final code =
        Uri.tryParse(typed)?.queryParameters[invitationCodeParameter] ?? typed;
    return switch ((roomAndRelayOf(code), widget.initialRelay)) {
      ((:final room, relay: final relay?), _) ||
      (
        (:final room, relay: null),
        final relay?,
      ) when room.length >= 4 => (room: room, relay: relay),
      _ => null,
    };
  }

  void _confirm() {
    final name = _name.text.trim();
    if (_roomAndRelay case (:final room, :final relay)? when name.isNotEmpty) {
      Navigator.of(context).pop((room: room, relay: relay, name: name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final typedCode = _code.text.trim();
    return AlertDialog(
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
                controller: _code,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                style: AppText.mono,
                decoration: InputDecoration(
                  labelText: 'Code du partage, ou son lien',
                  errorText: typedCode.length < 4 || _roomAndRelay != null
                      ? null
                      : 'Un code comme abcd2345ef@relais.exemple.fr',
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
          onPressed: _roomAndRelay != null && _name.text.trim().isNotEmpty
              ? _confirm
              : null,
          child: const Text('Rejoindre'),
        ),
      ],
    );
  }
}

class _RelayField extends StatelessWidget {
  const _RelayField({required this.controller, required this.onSubmitted});

  final TextEditingController controller;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final typed = controller.text.trim();
    return Semantics(
      label: 'Adresse du relais',
      child: TextField(
        controller: controller,
        autocorrect: false,
        enableSuggestions: false,
        style: AppText.mono,
        decoration: InputDecoration(
          labelText: 'Adresse du relais',
          helperText: 'Le serveur qui met les participants en relation.',
          errorText: typed.isEmpty || relayAddressFrom(typed) != null
              ? null
              : 'Une adresse comme relais.exemple.fr ou ws://localhost:5180',
        ),
        onSubmitted: (_) => onSubmitted(),
      ),
    );
  }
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
