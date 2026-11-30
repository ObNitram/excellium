import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'api_key_store.dart';

Future<void> showApiKeyDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _ApiKeyDialog());

class _ApiKeyDialog extends ConsumerStatefulWidget {
  const _ApiKeyDialog();

  @override
  ConsumerState<_ApiKeyDialog> createState() => _ApiKeyDialogState();
}

class _ApiKeyDialogState extends ConsumerState<_ApiKeyDialog> {
  final _input = TextEditingController();

  /// Set when the system refused to save or delete the key.
  String? _storageError;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<void> Function(AnthropicApiKey apiKey) change,
  ) async {
    try {
      await change(ref.read(anthropicApiKeyProvider.notifier));
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _storageError = '$error');
    }
  }

  void _save() {
    if (_input.text.trim().isEmpty) return;
    _run((apiKey) => apiKey.save(_input.text));
  }

  @override
  Widget build(BuildContext context) {
    final savedKey = ref.watch(anthropicApiKeyProvider).value;
    return AlertDialog(
      title: const Text('Clé API Anthropic'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'L\'assistant fonctionne avec votre propre clé API, à créer '
              'dans la console d\'Anthropic (platform.claude.com). Les '
              'demandes sont facturées par Anthropic sur ce compte.',
            ),
            const SizedBox(height: 8),
            const Text(
              kIsWeb
                  ? 'La clé est enregistrée dans ce navigateur et n\'est '
                        'envoyée qu\'à Anthropic.'
                  : 'La clé est enregistrée dans le trousseau de cet '
                        'ordinateur et n\'est envoyée qu\'à Anthropic.',
              style: AppText.help,
            ),
            const SizedBox(height: 16),
            if (savedKey != null) ...[
              Text(
                'Clé enregistrée : ${maskedApiKey(savedKey)}',
                style: AppText.mono.copyWith(color: AppColors.textSubtle),
              ),
              const SizedBox(height: 8),
            ],
            Semantics(
              label: 'Clé API Anthropic',
              child: TextField(
                controller: _input,
                autofocus: true,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                style: AppText.mono,
                decoration: InputDecoration(
                  hintText: savedKey == null
                      ? 'sk-ant-…'
                      : 'Nouvelle clé, pour remplacer celle-ci',
                ),
                onSubmitted: (_) => _save(),
              ),
            ),
            if (_storageError != null) ...[
              const SizedBox(height: 8),
              Text(
                'La clé n\'a pas pu être enregistrée : $_storageError',
                style: AppText.help.copyWith(color: AppColors.danger),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (savedKey != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => _run((apiKey) => apiKey.forget()),
            child: const Text('Supprimer la clé'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _input.text.trim().isEmpty ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
