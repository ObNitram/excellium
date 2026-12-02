import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import 'assistant_chat.dart';

/// Sets how hard the model works on the next messages. Not shown for a model
/// without such a setting.
class AssistantEffortButton extends ConsumerWidget {
  const AssistantEffortButton({super.key});

  /// Below it, the name of the effort would be cut, and "Effort : m…" could be
  /// two of them.
  static const double _narrowestWithPrefix = 144;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(chosenAssistantModelProvider);
    final chosenEffort = ref.watch(chosenAssistantEffortProvider);
    final conversationHasStarted = ref.watch(
      assistantChatProvider.select((chat) => chat.entries.isNotEmpty),
    );
    if (chosenEffort == null) return const SizedBox.shrink();
    return Popover(
      width: 260,
      above: true,
      anchorBuilder: (context, toggle, isOpen) => LayoutBuilder(
        builder: (context, constraints) => DropButton(
          tooltip: 'Effort',
          label: constraints.maxWidth < _narrowestWithPrefix
              ? _effortLabel(chosenEffort)
              : 'Effort : ${_effortLabel(chosenEffort).toLowerCase()}',
          color: AppColors.textSubtle,
          onPressed: toggle,
        ),
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const PanelTitle('Effort'),
          for (final effort in model.efforts)
            PanelItem(
              label: effort == model.defaultEffort
                  ? '${_effortLabel(effort)} (par défaut)'
                  : _effortLabel(effort),
              selected: effort == chosenEffort,
              onTap: () {
                close();
                ref
                    .read(chosenModelAndEffortProvider.notifier)
                    .chooseEffort(effort);
              },
            ),
          const PanelNote(
            'Plus l\'effort est élevé, plus le modèle réfléchit, et plus il '
            'consomme de tokens.',
          ),
          if (conversationHasStarted)
            const PanelNote(
              'En cours de conversation, changer d\'effort fait relire '
              'l\'historique hors cache au prochain message.',
            ),
        ],
      ),
    );
  }
}

String _effortLabel(AssistantEffort effort) => switch (effort) {
  AssistantEffort.low => 'Faible',
  AssistantEffort.medium => 'Moyen',
  AssistantEffort.high => 'Élevé',
  AssistantEffort.veryHigh => 'Très élevé',
  AssistantEffort.maximum => 'Maximal',
};
