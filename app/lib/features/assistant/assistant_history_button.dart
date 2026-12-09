import 'dart:async';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/confirm.dart';
import '../../shared/controls.dart';
import '../../shared/dates.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import 'assistant_chat.dart';
import 'assistant_history.dart';

/// Lists the past conversations; picking one shows it again in the panel,
/// where it can be continued.
class AssistantHistoryButton extends ConsumerWidget {
  const AssistantHistoryButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(assistantHistoryProvider).value ?? const [];
    final models = ref.watch(assistantEngineProvider).models;
    final shownConversationId = ref.watch(
      assistantChatProvider.select((chat) => chat.conversationId),
    );
    return Popover(
      width: 300,
      anchorBuilder: (context, toggle, isOpen) => IconBtn(
        tooltip: 'Historique des conversations',
        icon: AppIcons.history,
        onPressed: toggle,
      ),
      panelBuilder: (context, close) {
        final now = ref.read(clockProvider)();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const PanelTitle('Conversations'),
            if (history.isEmpty)
              const PanelNote('Aucune conversation pour l\'instant.'),
            for (final conversation in history)
              _HistoryEntry(
                title: conversation.title,
                detail:
                    '${recentDateLabel(conversation.lastMessageAt, now: now)}'
                    ' · ${_modelLabel(models, conversation.modelId)}',
                shown: conversation.id == shownConversationId,
                onTap: () {
                  close();
                  unawaited(
                    ref
                        .read(assistantChatProvider.notifier)
                        .reopen(conversation.id),
                  );
                },
                onDelete: () =>
                    _deleteAfterConfirmation(context, ref, conversation),
              ),
          ],
        );
      },
    );
  }
}

/// The list stays open: several conversations can be deleted in a row.
Future<void> _deleteAfterConfirmation(
  BuildContext context,
  WidgetRef ref,
  AssistantConversationSummary conversation,
) async {
  const longestQuotedTitle = 60;
  final title = conversation.title.length > longestQuotedTitle
      ? '${conversation.title.substring(0, longestQuotedTitle).trimRight()}…'
      : conversation.title;
  final confirmed = await confirmDelete(
    context,
    title: 'Supprimer la conversation « $title » ?',
    message:
        'Elle disparaîtra de l\'historique et ne pourra plus être reprise. '
        'Ctrl+Z ne la fera pas revenir : seul le classeur s\'annule.',
  );
  if (!confirmed || !context.mounted) return;
  await ref
      .read(assistantChatProvider.notifier)
      .deleteConversation(conversation.id);
}

/// A model that is no longer offered keeps the name its provider gave it.
String _modelLabel(List<AssistantModel> models, String modelId) =>
    models.where((model) => model.id == modelId).firstOrNull?.label ?? modelId;

class _HistoryEntry extends StatelessWidget {
  const _HistoryEntry({
    required this.title,
    required this.detail,
    required this.shown,
    required this.onTap,
    required this.onDelete,
  });

  final String title;

  /// When it was last used, and with which model.
  final String detail;

  /// Whether the panel is showing this conversation.
  final bool shown;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: shown ? AppColors.accentTint : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              selected: shown,
              child: AppInkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: shown ? AppColors.accent : AppColors.text,
                          fontWeight: shown ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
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
          ),
          IconBtn(
            tooltip: 'Supprimer la conversation',
            icon: AppIcons.delete,
            size: AppSizes.smallControl,
            iconSize: 14,
            color: AppColors.textMuted,
            hoverColor: AppColors.hoverOnTint,
            onPressed: onDelete,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
