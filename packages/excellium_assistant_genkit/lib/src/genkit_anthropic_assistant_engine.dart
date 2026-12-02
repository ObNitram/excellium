import 'dart:async';
import 'dart:convert';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:genkit/genkit.dart';
import 'package:genkit_anthropic/genkit_anthropic.dart';
import 'package:http/http.dart' as http;
import 'package:schemantic/schemantic.dart';

import 'prompt_caching_client.dart';
import 'stoppable_client.dart';
import 'usage_metering_client.dart';

/// Runs the assistant on Anthropic's models, through Genkit, inside the
/// application: requests go straight from the user's computer to Anthropic's
/// API, with the user's own key. Genkit drives the loop in which the model
/// calls tools until it has its answer.
final class GenkitAnthropicAssistantEngine implements AssistantEngine {
  const GenkitAnthropicAssistantEngine({
    this.runsInBrowser = false,
    this.createHttpClient = http.Client.new,
    this.clock = DateTime.now,
  });

  /// Anthropic's API refuses the requests of a web page unless they carry a
  /// header acknowledging that the key is exposed to that page.
  final bool runsInBrowser;

  /// One client per reply, closed with it. Replaced in tests by a client that
  /// answers in place of Anthropic.
  final http.Client Function() createHttpClient;

  /// Replaced in tests, which decide what time it is.
  final DateTime Function() clock;

  /// Not [AssistantEffort.maximum]: hidden from the menu, though the engine
  /// still knows how to send it.
  static const _offeredEfforts = [
    AssistantEffort.low,
    AssistantEffort.medium,
    AssistantEffort.high,
    AssistantEffort.veryHigh,
  ];

  @override
  List<AssistantModel> get models => const [
    AssistantModel(
      id: 'claude-opus-5-5',
      label: 'Claude Opus 5.5',
      efforts: _offeredEfforts,
      defaultEffort: AssistantEffort.medium,
    ),
    AssistantModel(
      id: 'claude-sonnet-5-5',
      label: 'Claude Sonnet 5.5',
      efforts: _offeredEfforts,
      defaultEffort: AssistantEffort.high,
    ),
    AssistantModel(
      id: 'claude-haiku-5-5',
      label: 'Claude Haiku 5.5',
      efforts: _offeredEfforts,
      defaultEffort: AssistantEffort.medium,
    ),
  ];

  @override
  AssistantConversation startConversation({
    required AssistantModel model,
    required String instructions,
    required List<AssistantTool> tools,
    String? memory,
  }) => _GenkitAnthropicConversation(
    engine: this,
    model: model,
    instructions: instructions,
    tools: tools,
    history: _historyFromMemory(memory),
  );

  /// The memory is the list of the messages of Genkit, in JSON.
  static List<Message> _historyFromMemory(String? memory) {
    if (memory == null || memory.isEmpty) return [];
    try {
      return [
        for (final message in jsonDecode(memory) as List<Object?>)
          Message.fromJson(message! as Map<String, dynamic>),
      ];
    } catch (_) {
      // Written by another engine, or by a version whose messages were made
      // differently: the conversation starts afresh.
      return [];
    }
  }

  Genkit _createGenkit({
    required String apiKey,
    required http.Client httpClient,
  }) => Genkit(
    plugins: [
      anthropic(
        apiKey: apiKey,
        httpClient: httpClient,
        headers: runsInBrowser
            ? const {'anthropic-dangerous-direct-browser-access': 'true'}
            : null,
      ),
    ],
    // Neither the developer tools of Genkit nor its prompt files: both look
    // for things on the disk of the user.
    isDevEnv: false,
    promptDir: null,
  );
}

/// Genkit stops after 5 by default, which a request such as "fill these three
/// sheets" exceeds: each turn is one answer of the model, with or without tool
/// calls.
const int _highestModelTurnCount = 30;

/// Thinking counts in it, and takes a lot of room at the highest efforts. It is
/// only a ceiling: what is not generated is not billed.
const int _highestReplyTokenCount = 64000;

String _effortName(AssistantEffort effort) => switch (effort) {
  AssistantEffort.low => 'low',
  AssistantEffort.medium => 'medium',
  AssistantEffort.high => 'high',
  AssistantEffort.veryHigh => 'xhigh',
  AssistantEffort.maximum => 'max',
};

final class _GenkitAnthropicConversation implements AssistantConversation {
  _GenkitAnthropicConversation({
    required this.engine,
    required this.model,
    required this.instructions,
    required this.tools,
    required this._history,
  });

  final GenkitAnthropicAssistantEngine engine;
  final AssistantModel model;
  final String instructions;
  final List<AssistantTool> tools;

  /// Everything said so far, tool requests and results included, without the
  /// instructions. Only ever extended: the models check that the thinking they
  /// are given back comes with the unmodified conversation that produced it.
  List<Message> _history;

  @override
  String get memory =>
      jsonEncode([for (final message in _history) message.toJson()]);

  @override
  Stream<AssistantEvent> send(
    String message, {
    required String apiKey,
    required ConfirmToolCall confirm,
    AssistantEffort? effort,
  }) {
    final cancellation = CancellationController();
    late final StreamController<AssistantEvent> events;
    events = StreamController(
      onListen: () => unawaited(
        _reply(message, apiKey, confirm, effort, events, cancellation),
      ),
      onCancel: cancellation.cancel,
    );
    return events.stream;
  }

  Future<void> _reply(
    String message,
    String apiKey,
    ConfirmToolCall confirm,
    AssistantEffort? effort,
    StreamController<AssistantEvent> events,
    CancellationController cancellation,
  ) async {
    void emit(AssistantEvent event) {
      if (!cancellation.isCancelled) events.add(event);
    }

    // Created inside the `try`: a client that cannot be made is a failure of
    // the reply like another, not an error nobody hears about.
    http.Client? httpClient;
    Genkit? genkit;
    try {
      httpClient = UsageMeteringClient(
        PromptCachingClient(
          StoppableClient(
            engine.createHttpClient(),
            stopped: cancellation.token.whenCancelled,
          ),
        ),
        onUsage: emit,
        clock: engine.clock,
      );
      genkit = engine._createGenkit(apiKey: apiKey, httpClient: httpClient);
      final reply = genkit.generateStream<String, AnthropicOptions>(
        model: anthropic.model(model.id),
        config: AnthropicOptions(
          maxTokens: _highestReplyTokenCount,
          outputConfig: effort == null
              ? null
              : AnthropicOutputConfig(effort: _effortName(effort)),
        ),
        system: instructions,
        messages: [
          ..._history,
          Message(
            role: Role.user,
            content: [TextPart(text: message)],
          ),
        ],
        tools: [for (final tool in tools) _genkitTool(tool, confirm, emit)],
        maxTurns: _highestModelTurnCount,
        cancel: cancellation.token,
      );
      await for (final chunk in reply) {
        // Tool results are streamed too; the user is told about tools through
        // the events of [_genkitTool].
        if (chunk.role == Role.tool) continue;
        if (chunk.text.isNotEmpty) emit(AssistantTextDelta(chunk.text));
      }
      final result = await reply.onResult;
      // A stopped reply is forgotten. It may end long after it was stopped,
      // when its last tool does: the conversation has gone on without it.
      if (cancellation.isCancelled) return;
      // After a failure these are the messages up to the last complete
      // exchange, so the conversation can go on from there.
      _history = [
        for (final message in result.messages)
          if (message.role != Role.system) message,
      ];
      final failure = _failureOf(result);
      if (failure != null && !cancellation.isCancelled) {
        events.addError(failure);
      }
    } catch (error) {
      if (!cancellation.isCancelled) events.addError(_failureFrom(error));
    } finally {
      await genkit?.shutdown();
      httpClient?.close();
      await events.close();
    }
  }
}

/// Genkit only sees a tool that always answers: `callAssistantTool` turns what
/// goes wrong, and what the user declines, into an answer for the model.
Tool<Map<String, Object?>, Map<String, Object?>> _genkitTool(
  AssistantTool tool,
  ConfirmToolCall confirm,
  void Function(AssistantEvent event) emit,
) => Tool(
  name: tool.name,
  description: tool.description,
  // Genkit does not check the input against this schema: `ToolInput` does it
  // as the tool reads its properties.
  inputSchema: SchemanticType.from(
    jsonSchema: tool.inputSchema,
    parse: (json) =>
        json is Map ? json.cast<String, Object?>() : const <String, Object?>{},
  ),
  fn: (input, _) async {
    emit(AssistantToolStarted(tool));
    final (:outcome, :output) = await callAssistantTool(
      tool,
      input,
      confirm: confirm,
    );
    emit(AssistantToolFinished(tool, outcome));
    return ToolResult.response(output);
  },
);

AssistantFailure? _failureOf(GenerateResult<dynamic> result) {
  final reason = result.finishReason;
  if (reason == FinishReason.blocked) {
    return const AssistantFailure(AssistantFailureKind.refused);
  }
  if (reason == FinishReason.length) {
    return const AssistantFailure(AssistantFailureKind.truncated);
  }
  if (reason == FinishReason.aborted) {
    // The reply was not cancelled (the caller checks): Genkit gave up after
    // the highest number of turns.
    return const AssistantFailure(AssistantFailureKind.tooManySteps);
  }
  if (reason == FinishReason.failed) {
    return _failureFrom(result.cause ?? result.error?.message ?? '');
  }
  return null;
}

AssistantFailure _failureFrom(Object error) {
  if (error is! GenkitException) {
    return AssistantFailure(AssistantFailureKind.other, detail: '$error');
  }
  final detail = error.details ?? error.message;
  final kind = switch (error.status) {
    StatusCode.unauthenticated => AssistantFailureKind.invalidApiKey,
    StatusCode.permissionDenied ||
    StatusCode.notFound => AssistantFailureKind.accessDenied,
    StatusCode.resourceExhausted => AssistantFailureKind.rateLimited,
    StatusCode.unavailable => AssistantFailureKind.overloaded,
    // The plugin gives its default status to what is not an answer of the API.
    _
        when error.cause is http.ClientException ||
            error.cause is TimeoutException =>
      AssistantFailureKind.unreachable,
    _ => AssistantFailureKind.other,
  };
  return AssistantFailure(kind, detail: detail);
}
