import 'dart:async';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../grid/grid_providers.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'api_key_store.dart';

/// Provided at startup, like the store.
final assistantEngineProvider = Provider<AssistantEngine>(
  (ref) => throw UnimplementedError(
    'assistantEngineProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);

/// What the tools read and change: the workbook, and what the user has in
/// front of them (shown sheet, selection, view).
final workbookToolContextProvider = Provider<WorkbookToolContext>(
  (ref) => WorkbookToolContext(
    service: ref.watch(workbookServiceProvider),
    store: ref.watch(storeProvider),
    formulaEngine: ref.watch(formulaEngineProvider),
    activeSheetId: () => ref.read(activeSheetProvider)?.id,
    showSheet: (sheetId) =>
        ref.read(chosenSheetIdProvider.notifier).choose(sheetId),
    selection: () => switch (ref.read(selectionProvider)) {
      null => null,
      CellSelected(:final rowId, :final columnId) => (
        columnId: columnId,
        rowId: rowId,
        calcCellIndex: null,
      ),
      CalcCellSelected(:final index, :final columnId) => (
        columnId: columnId,
        rowId: null,
        calcCellIndex: index,
      ),
      ColumnSelected(:final columnId) || GroupCalcSelected(:final columnId) => (
        columnId: columnId,
        rowId: null,
        calcCellIndex: null,
      ),
    },
    currentView: (sheetId) => ref.read(viewSpecProvider(sheetId)),
    showView: (sheetId, view) =>
        ref.read(viewSpecProvider(sheetId).notifier).apply(view),
    showCalcCells: () => ref.read(calcPaneProvider.notifier).show(),
  ),
);

final assistantToolsProvider = Provider<List<AssistantTool>>(
  (ref) => workbookTools(ref.watch(workbookToolContextProvider)),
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

enum ToolCallStatus {
  running,
  succeeded,

  /// The tool refused the call or failed; the model was told.
  failed,

  /// The user did not agree to it.
  declined,
}

final class ReplyToolCall extends ReplyPart {
  const ReplyToolCall(this.activityLabel, this.status);

  final String activityLabel;
  final ToolCallStatus status;
}

@immutable
final class AssistantChatState {
  const AssistantChatState({
    this.entries = const [],
    this.isReplying = false,
    this.pendingConfirmation,
  });

  final List<ChatEntry> entries;
  final bool isReplying;

  /// What the running tool waits for the user to agree to, if anything. The
  /// reply does not go on until [AssistantChat.answerConfirmation].
  final ToolConfirmation? pendingConfirmation;
}

final assistantChatProvider =
    NotifierProvider<AssistantChat, AssistantChatState>(AssistantChat.new);

class AssistantChat extends Notifier<AssistantChatState> {
  AssistantConversation? _conversation;
  StreamSubscription<AssistantEvent>? _replyEvents;
  Completer<void>? _replyEnd;
  Completer<bool>? _confirmationAnswer;

  @override
  AssistantChatState build() {
    // Another model starts another conversation: a model cannot take over the
    // thinking of the previous one.
    ref.watch(chosenAssistantModelProvider);
    _conversation = null;
    ref.onDispose(_endReply);
    return const AssistantChatState();
  }

  void startNewConversation() {
    _endReply();
    _conversation = null;
    state = const AssistantChatState();
  }

  /// What the tools already changed stays changed. A tool waiting for the
  /// agreement of the user does not run.
  void stopReplying() {
    _endReply();
    state = AssistantChatState(
      entries: state.entries,
      isReplying: state.isReplying,
    );
  }

  void answerConfirmation({required bool approved}) {
    final answer = _confirmationAnswer;
    _confirmationAnswer = null;
    state = AssistantChatState(
      entries: state.entries,
      isReplying: state.isReplying,
    );
    if (answer != null && !answer.isCompleted) answer.complete(approved);
  }

  /// Does not touch the state: also called when the notifier is disposed.
  void _endReply() {
    unawaited(_replyEvents?.cancel());
    _replyEvents = null;
    final answer = _confirmationAnswer;
    _confirmationAnswer = null;
    if (answer != null && !answer.isCompleted) answer.complete(false);
    final replyEnd = _replyEnd;
    if (replyEnd != null && !replyEnd.isCompleted) replyEnd.complete();
  }

  Future<bool> _askTheUser(AssistantTool tool, ToolConfirmation confirmation) {
    final answer = _confirmationAnswer = Completer<bool>();
    state = AssistantChatState(
      entries: state.entries,
      isReplying: state.isReplying,
      pendingConfirmation: confirmation,
    );
    return answer.future;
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

    // The model reads what the user had in front of them when they wrote.
    final userView = await describeUserView(
      ref.read(workbookToolContextProvider),
    );
    if (!ref.mounted || _replyEnd != replyEnd) return;

    // Whatever the model changes while it replies is undone in one step.
    await ref.read(workbookServiceProvider).history.group(() {
      if (replyEnd.isCompleted) return replyEnd.future;
      _replyEvents = conversation
          .send(
            messageWithUserView(message, userView),
            apiKey: apiKey,
            confirm: _askTheUser,
          )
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
        case AssistantToolFinished(:final tool, :final outcome):
          final running = parts.lastIndexWhere(
            (part) =>
                part is ReplyToolCall &&
                part.status == ToolCallStatus.running &&
                part.activityLabel == tool.activityLabel,
          );
          if (running >= 0) {
            parts[running] = ReplyToolCall(
              tool.activityLabel,
              switch (outcome) {
                ToolCallOutcome.succeeded => ToolCallStatus.succeeded,
                ToolCallOutcome.rejected => ToolCallStatus.failed,
                ToolCallOutcome.declined => ToolCallStatus.declined,
              },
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
    state = AssistantChatState(
      entries: entries,
      isReplying: isReplying,
      pendingConfirmation: isReplying ? state.pendingConfirmation : null,
    );
  }
}
