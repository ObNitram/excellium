import 'dart:async';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../workbook/workbook_providers.dart';
import 'api_key_store.dart';

/// Provided at startup, like the store.
final assistantEngineProvider = Provider<AssistantEngine>(
  (ref) => throw UnimplementedError(
    'assistantEngineProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);

final assistantToolsProvider = Provider<List<AssistantTool>>(
  (ref) => workbookTools(
    WorkbookToolContext(
      service: ref.watch(workbookServiceProvider),
      store: ref.watch(storeProvider),
      formulaEngine: ref.watch(formulaEngineProvider),
      activeSheetId: () => ref.read(activeSheetProvider)?.id,
      showSheet: (sheetId) =>
          ref.read(chosenSheetIdProvider.notifier).choose(sheetId),
    ),
  ),
);

/// Only kept for the session.
final assistantPanelOpenProvider = NotifierProvider<AssistantPanelOpen, bool>(
  AssistantPanelOpen.new,
);

class AssistantPanelOpen extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;

  void open() => state = true;

  void close() => state = false;
}

/// Only kept for the session. Starts on the default model of the engine.
final chosenAssistantModelProvider =
    NotifierProvider<ChosenAssistantModel, AssistantModel>(
      ChosenAssistantModel.new,
    );

class ChosenAssistantModel extends Notifier<AssistantModel> {
  @override
  AssistantModel build() => ref.watch(assistantEngineProvider).models.first;

  void choose(AssistantModel model) => state = model;
}

@immutable
sealed class ChatEntry {
  const ChatEntry();
}

final class UserMessage extends ChatEntry {
  const UserMessage(this.text);

  final String text;
}

/// What the assistant answered to one message: text and tool calls, in the
/// order they came.
final class AssistantReply extends ChatEntry {
  const AssistantReply({
    this.parts = const [],
    this.isInProgress = false,
    this.failure,
  });

  final List<ReplyPart> parts;
  final bool isInProgress;

  /// Set when the reply stopped before its end.
  final AssistantFailure? failure;
}

@immutable
sealed class ReplyPart {
  const ReplyPart();
}

final class ReplyText extends ReplyPart {
  const ReplyText(this.text);

  final String text;
}

enum ToolCallStatus { running, succeeded, failed }

final class ReplyToolCall extends ReplyPart {
  const ReplyToolCall(this.activityLabel, this.status);

  final String activityLabel;
  final ToolCallStatus status;
}

@immutable
final class AssistantChatState {
  const AssistantChatState({this.entries = const [], this.isReplying = false});

  final List<ChatEntry> entries;
  final bool isReplying;
}

final assistantChatProvider =
    NotifierProvider<AssistantChat, AssistantChatState>(AssistantChat.new);

class AssistantChat extends Notifier<AssistantChatState> {
  AssistantConversation? _conversation;
  StreamSubscription<AssistantEvent>? _replyEvents;
  Completer<void>? _replyEnd;

  @override
  AssistantChatState build() {
    // Another model starts another conversation: a model cannot take over the
    // thinking of the previous one.
    ref.watch(chosenAssistantModelProvider);
    _conversation = null;
    ref.onDispose(stopReplying);
    return const AssistantChatState();
  }

  void startNewConversation() {
    stopReplying();
    _conversation = null;
    state = const AssistantChatState();
  }

  /// What the tools already changed stays changed.
  void stopReplying() {
    unawaited(_replyEvents?.cancel());
    _replyEvents = null;
    final replyEnd = _replyEnd;
    if (replyEnd != null && !replyEnd.isCompleted) replyEnd.complete();
  }

  /// Does nothing without a key, or while a reply is in progress.
  Future<void> send(String text) async {
    final message = text.trim();
    if (message.isEmpty || state.isReplying) return;
    final apiKey = await ref.read(anthropicApiKeyProvider.future);
    if (apiKey == null || state.isReplying) return;

    final conversation = _conversation ??= ref
        .read(assistantEngineProvider)
        .startConversation(
          model: ref.read(chosenAssistantModelProvider),
          instructions: assistantInstructions,
          tools: ref.read(assistantToolsProvider),
        );
    state = AssistantChatState(
      entries: [
        ...state.entries,
        UserMessage(message),
        const AssistantReply(isInProgress: true),
      ],
      isReplying: true,
    );

    final replyEnd = _replyEnd = Completer<void>();
    // Whatever the model changes while it replies is undone in one step.
    await ref.read(workbookServiceProvider).history.group(() {
      _replyEvents = conversation
          .send(message, apiKey: apiKey)
          .listen(
            _onReplyEvent,
            onError: (Object error) => _updateReply(
              (reply) => AssistantReply(
                parts: reply.parts,
                isInProgress: true,
                failure: error is AssistantFailure
                    ? error
                    : AssistantFailure(
                        AssistantFailureKind.other,
                        detail: '$error',
                      ),
              ),
            ),
            onDone: () {
              if (!replyEnd.isCompleted) replyEnd.complete();
            },
          );
      return replyEnd.future;
    });

    // The conversation may have been replaced in the meantime.
    if (!ref.mounted || _replyEnd != replyEnd) return;
    _replyEvents = null;
    _replyEnd = null;
    _updateReply(
      (reply) => AssistantReply(
        parts: [
          for (final part in reply.parts)
            // A tool interrupted halfway will never report its end.
            if (part case ReplyToolCall(status: ToolCallStatus.running))
              ReplyToolCall(part.activityLabel, ToolCallStatus.failed)
            else
              part,
        ],
        failure: reply.failure,
      ),
      isReplying: false,
    );
  }

  void _onReplyEvent(AssistantEvent event) {
    _updateReply((reply) {
      final parts = [...reply.parts];
      switch (event) {
        case AssistantTextDelta(:final text):
          if (parts.lastOrNull case ReplyText(text: final written)) {
            parts.last = ReplyText(written + text);
          } else {
            parts.add(ReplyText(text));
          }
        case AssistantToolStarted(:final tool):
          parts.add(ReplyToolCall(tool.activityLabel, ToolCallStatus.running));
        case AssistantToolFinished(:final tool, :final succeeded):
          final running = parts.lastIndexWhere(
            (part) =>
                part is ReplyToolCall &&
                part.status == ToolCallStatus.running &&
                part.activityLabel == tool.activityLabel,
          );
          if (running >= 0) {
            parts[running] = ReplyToolCall(
              tool.activityLabel,
              succeeded ? ToolCallStatus.succeeded : ToolCallStatus.failed,
            );
          }
      }
      return AssistantReply(
        parts: parts,
        isInProgress: true,
        failure: reply.failure,
      );
    });
  }

  /// The reply in progress is always the last entry.
  void _updateReply(
    AssistantReply Function(AssistantReply reply) change, {
    bool isReplying = true,
  }) {
    final entries = [...state.entries];
    if (entries.lastOrNull case final AssistantReply reply) {
      entries.last = change(reply);
    }
    state = AssistantChatState(entries: entries, isReplying: isReplying);
  }
}
