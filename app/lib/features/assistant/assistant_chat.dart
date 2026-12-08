import 'dart:async';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../grid/cell_range.dart';
import '../grid/grid_providers.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'api_key_store.dart';
import 'chat_transcript.dart';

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
    clock: ref.watch(clockProvider),
    activeSheetId: () => ref.read(activeSheetProvider)?.id,
    showSheet: (sheetId) =>
        ref.read(chosenSheetIdProvider.notifier).choose(sheetId),
    selection: () => switch (ref.read(selectionProvider)) {
      null => null,
      CellSelected(:final rowId, :final columnId) => (
        columnIds: [columnId],
        rowIds: [rowId],
        calcCellIndex: null,
      ),
      CalcCellSelected(:final index, :final columnId) => (
        columnIds: [columnId],
        rowIds: const [],
        calcCellIndex: index,
      ),
      ColumnSelected(:final columnId) || GroupCalcSelected(:final columnId) => (
        columnIds: [columnId],
        rowIds: const [],
        calcCellIndex: null,
      ),
      ColumnsSelected(:final columnIds) => (
        columnIds: [...columnIds],
        rowIds: const [],
        calcCellIndex: null,
      ),
      RowSelected(:final rowId) => (
        columnIds: const [],
        rowIds: [rowId],
        calcCellIndex: null,
      ),
      RowsSelected(:final rowIds) => (
        columnIds: const [],
        rowIds: [...rowIds],
        calcCellIndex: null,
      ),
      CellRangeSelected() => switch (ref.read(selectedCellRangeProvider)) {
        null => null,
        (:final rows, :final columns) => (
          columnIds: [for (final column in columns) column.id],
          rowIds: [for (final row in rows) row.id],
          calcCellIndex: null,
        ),
      },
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

  void close() => state = false;
}

/// Only kept for the session. `null` until the user drags the edge of the
/// panel, which then has its default width.
final assistantPanelWidthProvider =
    NotifierProvider<AssistantPanelWidth, double?>(AssistantPanelWidth.new);

class AssistantPanelWidth extends Notifier<double?> {
  @override
  double? build() => null;

  void choose(double width) => state = width;

  void backToDefault() => state = null;
}

/// What the store held at startup, read in `main.dart`: the model and the
/// effort last chosen, in a previous session.
final savedAssistantChoiceProvider = Provider<AssistantChoice?>((ref) => null);

typedef ModelAndEffort = ({AssistantModel model, AssistantEffort? effort});

/// Kept between two sessions. Starts on the last choice, as far as the engine
/// still offers it: otherwise on its default model, or on the default effort
/// of the model.
final chosenModelAndEffortProvider =
    NotifierProvider<ChosenModelAndEffort, ModelAndEffort>(
      ChosenModelAndEffort.new,
    );

class ChosenModelAndEffort extends Notifier<ModelAndEffort> {
  @override
  ModelAndEffort build() {
    final models = ref.watch(assistantEngineProvider).models;
    final saved = ref.watch(savedAssistantChoiceProvider);
    final savedModel = models
        .where((model) => model.id == saved?.modelId)
        .firstOrNull;
    if (savedModel == null) {
      return (model: models.first, effort: models.first.defaultEffort);
    }
    final savedEffort = AssistantEffort.values.asNameMap()[saved?.effort];
    return (
      model: savedModel,
      effort: savedModel.efforts.contains(savedEffort)
          ? savedEffort
          : savedModel.defaultEffort,
    );
  }

  /// Another model starts on its own default effort.
  void chooseModel(AssistantModel model) {
    if (model == state.model) return;
    _choose((model: model, effort: model.defaultEffort));
  }

  void chooseEffort(AssistantEffort effort) =>
      _choose((model: state.model, effort: effort));

  void _choose(ModelAndEffort chosen) {
    if (chosen == state) return;
    state = chosen;
    unawaited(
      ref
          .read(storeProvider)
          .assistantChoice
          .saveChoice(
            AssistantChoice(
              modelId: chosen.model.id,
              effort: chosen.effort?.name,
            ),
          ),
    );
  }
}

final chosenAssistantModelProvider = Provider<AssistantModel>(
  (ref) => ref.watch(chosenModelAndEffortProvider).model,
);

/// A reopened conversation starts on the effort of its last message.
final chosenAssistantEffortProvider = Provider<AssistantEffort?>(
  (ref) => ref.watch(chosenModelAndEffortProvider).effort,
);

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
    this.requests = const [],
    this.effort,
    this.isInProgress = false,
    this.wasStopped = false,
    this.failure,
  });

  final List<ReplyPart> parts;

  /// What each request of the reply consumed. Empty for a reply saved before
  /// tokens were counted.
  final List<AssistantRequestUsage> requests;

  /// With which the reply was asked for. `null` when the model decided.
  final AssistantEffort? effort;
  final bool isInProgress;

  /// Whether the user stopped it, in which case the model forgets it.
  final bool wasStopped;

  /// Set when the reply stopped before its end.
  final AssistantFailure? failure;

  AssistantTokenUsage get tokens => requests.fold(
    const AssistantTokenUsage(),
    (total, request) => total + request.tokens,
  );

  AssistantReply copyWith({
    List<ReplyPart>? parts,
    List<AssistantRequestUsage>? requests,
    bool? wasStopped,
    AssistantFailure? failure,
  }) => AssistantReply(
    parts: parts ?? this.parts,
    requests: requests ?? this.requests,
    effort: effort,
    isInProgress: isInProgress,
    wasStopped: wasStopped ?? this.wasStopped,
    failure: failure ?? this.failure,
  );

  /// As it stays once nothing more will come.
  AssistantReply get ended => AssistantReply(
    parts: [
      for (final part in parts)
        // A tool interrupted halfway will never report its end.
        if (part case ReplyToolCall(status: ToolCallStatus.running))
          ReplyToolCall(part.activityLabel, ToolCallStatus.failed)
        else
          part,
    ],
    requests: requests,
    effort: effort,
    wasStopped: wasStopped,
    failure: failure,
  );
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

/// What the provider keeps of a conversation, as far as the next message can
/// read it: [tokens] of it, at least until [expiresAt], when sent with [effort].
typedef ConversationCache = ({
  int tokens,
  DateTime expiresAt,
  AssistantEffort? effort,
});

@immutable
final class AssistantChatState {
  const AssistantChatState({
    this.entries = const [],
    this.isReplying = false,
    this.pendingConfirmation,
    this.conversationId,
  });

  final List<ChatEntry> entries;
  final bool isReplying;

  /// Under which the history keeps the conversation. `null` until its first
  /// message.
  final AssistantConversationId? conversationId;

  /// What the running tool waits for the user to agree to, if anything. The
  /// reply does not go on until [AssistantChat.answerConfirmation].
  final ToolConfirmation? pendingConfirmation;

  /// `null` when nothing of the conversation is known to be in the cache.
  ConversationCache? get cache {
    ConversationCache? cache;
    for (final reply in entries.whereType<AssistantReply>()) {
      if (reply.requests.isEmpty) continue;
      cache = reply.wasStopped
          ? _cacheAfterStopped(reply, cache)
          : _cacheAfter(reply);
    }
    return cache;
  }

  static ConversationCache? _cacheAfter(AssistantReply reply) {
    final AssistantRequestUsage(:tokens, :cacheExpiresAt) = reply.requests.last;
    return cacheExpiresAt == null
        ? null
        : (
            tokens: tokens.cacheReadTokens + tokens.cacheWriteTokens,
            expiresAt: cacheExpiresAt,
            effort: reply.effort,
          );
  }

  /// The model forgets a stopped reply, and what it cached with it. At most,
  /// its first request read again what the conversation already had there:
  /// reading less means that it was not found, and that only the tools and the
  /// instructions were.
  static ConversationCache? _cacheAfterStopped(
    AssistantReply reply,
    ConversationCache? before,
  ) {
    final AssistantRequestUsage(:tokens, :cacheExpiresAt) =
        reply.requests.first;
    if (before == null ||
        cacheExpiresAt == null ||
        tokens.cacheReadTokens < before.tokens) {
      return before;
    }
    return (
      tokens: before.tokens,
      expiresAt: cacheExpiresAt,
      effort: before.effort,
    );
  }

  AssistantTokenUsage get tokens => entries.whereType<AssistantReply>().fold(
    const AssistantTokenUsage(),
    (total, reply) => total + reply.tokens,
  );
}

final assistantChatProvider =
    NotifierProvider<AssistantChat, AssistantChatState>(AssistantChat.new);

class AssistantChat extends Notifier<AssistantChatState> {
  AssistantConversation? _conversation;

  /// From the first message of the conversation on screen, or from the moment
  /// it was reopened.
  AssistantModel? _modelOfShownConversation;

  /// What the model remembered of a reopened conversation. The engine takes it
  /// back with the next message.
  String? _memoryOfReopenedConversation;

  /// The first message after a conversation was reopened tells the model that
  /// the workbook may have changed.
  bool _nextMessageResumesPastConversation = false;

  StreamSubscription<AssistantEvent>? _replyEvents;
  Completer<void>? _replyEnd;
  Completer<bool>? _confirmationAnswer;

  @override
  AssistantChatState build() {
    // Another model starts another conversation: a model cannot take over the
    // thinking of the previous one. Reopening a conversation picks its model
    // again, which must not start another one.
    ref.listen(chosenAssistantModelProvider, (_, chosen) {
      if (chosen != _modelOfShownConversation) startNewConversation();
    });
    ref.onDispose(_endReply);
    return const AssistantChatState();
  }

  void startNewConversation() {
    _leaveShownConversation();
    state = const AssistantChatState();
  }

  /// Shows a past conversation again, to read it or to go on with it: the
  /// model gets back what it remembered of it.
  Future<void> reopen(AssistantConversationId id) async {
    // Reopening the conversation on screen would bring back what was saved of
    // it, and lose the reply being written.
    if (id == state.conversationId) return;
    final saved = await ref
        .read(storeProvider)
        .assistantConversations
        .getConversation(id);
    if (saved == null || !ref.mounted) return;

    _leaveShownConversation();
    final entries = decodeChatTranscript(saved.transcript);
    final model = ref
        .read(assistantEngineProvider)
        .models
        .where((model) => model.id == saved.summary.modelId)
        .firstOrNull;
    // A model that is no longer offered cannot take its conversation over: the
    // conversation is shown, and goes on with the chosen model, which knows
    // nothing of it.
    if (model != null) {
      _modelOfShownConversation = model;
      _memoryOfReopenedConversation = saved.modelMemory;
      _nextMessageResumesPastConversation = true;
      ref.read(chosenModelAndEffortProvider.notifier).chooseModel(model);
      // After the model, whose choice brings its default effort back. With
      // another effort, what the provider cached would be lost.
      final effort = entries.whereType<AssistantReply>().lastOrNull?.effort;
      if (effort != null && model.efforts.contains(effort)) {
        ref.read(chosenModelAndEffortProvider.notifier).chooseEffort(effort);
      }
    }
    state = AssistantChatState(entries: entries, conversationId: id);
  }

  /// Removes a conversation from the history for good. The one on screen goes
  /// with it: the panel starts a new one.
  Future<void> deleteConversation(AssistantConversationId id) async {
    if (id == state.conversationId) {
      // The reply being written is not saved first: what is deleted right
      // after is not worth writing.
      _leaveShownConversation(keepInHistory: false);
      state = const AssistantChatState();
    }
    await ref.read(storeProvider).assistantConversations.deleteConversation(id);
  }

  /// Ends the reply being written, if there is one, and keeps what there is of
  /// it in the history unless [keepInHistory] is false.
  void _leaveShownConversation({bool keepInHistory = true}) {
    final wasReplying = state.isReplying;
    _endReply();
    // The reply belongs to the conversation that is left: what remains of
    // `send` must not touch the next one.
    _replyEnd = null;
    if (wasReplying && keepInHistory) {
      state = AssistantChatState(
        entries: [
          for (final entry in state.entries)
            entry is AssistantReply
                ? entry
                      .copyWith(wasStopped: entry.isInProgress ? true : null)
                      .ended
                : entry,
        ],
        conversationId: state.conversationId,
      );
      unawaited(_saveShownConversation());
    }
    _conversation = null;
    _modelOfShownConversation = null;
    _memoryOfReopenedConversation = null;
    _nextMessageResumesPastConversation = false;
  }

  /// The conversation enters the history, or takes there the place of what was
  /// saved of it. Reads everything before its first wait: the conversation on
  /// screen may be another one right after the call.
  Future<void> _saveShownConversation() {
    final id = state.conversationId;
    final model = _modelOfShownConversation;
    final firstRequest = state.entries.whereType<UserMessage>().firstOrNull;
    if (id == null || model == null || firstRequest == null) {
      return Future.value();
    }
    return ref
        .read(storeProvider)
        .assistantConversations
        .saveConversation(
          SavedAssistantConversation(
            summary: AssistantConversationSummary(
              id: id,
              title: firstRequest.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
              lastMessageAt: ref.read(clockProvider)(),
              modelId: model.id,
            ),
            transcript: encodeChatTranscript(state.entries),
            // A reply stopped before its end leaves the memory as it was
            // before its message.
            modelMemory:
                _conversation?.memory ?? _memoryOfReopenedConversation ?? '',
          ),
        );
  }

  /// What the tools already changed stays changed. A tool waiting for the
  /// agreement of the user does not run.
  void stopReplying() {
    _endReply();
    state = AssistantChatState(
      entries: [
        for (final entry in state.entries)
          entry is AssistantReply && entry.isInProgress
              ? entry.copyWith(wasStopped: true)
              : entry,
      ],
      isReplying: state.isReplying,
      conversationId: state.conversationId,
    );
  }

  void answerConfirmation({required bool approved}) {
    final answer = _confirmationAnswer;
    _confirmationAnswer = null;
    state = AssistantChatState(
      entries: state.entries,
      isReplying: state.isReplying,
      conversationId: state.conversationId,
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
      conversationId: state.conversationId,
    );
    return answer.future;
  }

  /// Does nothing without a key, or while a reply is in progress.
  Future<void> send(String text) async {
    final message = text.trim();
    if (message.isEmpty || state.isReplying) return;
    final apiKey = await ref.read(anthropicApiKeyProvider.future);
    if (apiKey == null || state.isReplying) return;

    final AssistantModel model =
        _modelOfShownConversation ?? ref.read(chosenAssistantModelProvider);
    _modelOfShownConversation = model;
    final conversation = _conversation ??= ref
        .read(assistantEngineProvider)
        .startConversation(
          model: model,
          instructions: assistantInstructions,
          tools: ref.read(assistantToolsProvider),
          memory: _memoryOfReopenedConversation,
        );
    final effort = ref.read(chosenAssistantEffortProvider);
    final resumesPastConversation = _nextMessageResumesPastConversation;
    _nextMessageResumesPastConversation = false;
    state = AssistantChatState(
      entries: [
        ...state.entries,
        UserMessage(message),
        AssistantReply(effort: effort, isInProgress: true),
      ],
      isReplying: true,
      conversationId: state.conversationId ?? AssistantConversationId(newId()),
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
            messageWithUserView(
              message,
              userView,
              resumesPastConversation: resumesPastConversation,
            ),
            apiKey: apiKey,
            confirm: _askTheUser,
            effort: effort,
          )
          .listen(
            _onReplyEvent,
            onError: (Object error) => _updateReply(
              (reply) => reply.copyWith(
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
    }, label: _historyLabel(message));

    // The conversation may have been replaced in the meantime.
    if (!ref.mounted || _replyEnd != replyEnd) return;
    _replyEvents = null;
    _replyEnd = null;
    _updateReply((reply) => reply.ended, isReplying: false);
    await _saveShownConversation();
  }

  /// Names in the history of the workbook what the model changes while it
  /// answers [message].
  static String _historyLabel(String message) {
    const longestQuotedMessage = 60;
    final oneLine = message.trim().replaceAll(RegExp(r'\s+'), ' ');
    final quoted = oneLine.length > longestQuotedMessage
        ? '${oneLine.substring(0, longestQuotedMessage).trimRight()}…'
        : oneLine;
    return 'Assistant : « $quoted »';
  }

  void _onReplyEvent(AssistantEvent event) {
    _updateReply((reply) {
      final parts = [...reply.parts];
      final requests = [...reply.requests];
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
        case AssistantUsageUpdated(:final requestIndex, :final usage):
          if (requestIndex < requests.length) {
            requests[requestIndex] = usage;
          } else {
            requests.add(usage);
          }
      }
      return reply.copyWith(parts: parts, requests: requests);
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
      conversationId: state.conversationId,
    );
  }
}
