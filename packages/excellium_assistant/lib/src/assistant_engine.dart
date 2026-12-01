import 'package:meta/meta.dart';

import 'assistant_tool.dart';
import 'token_usage.dart';
import 'tool_call.dart';

/// Port of the model that drives the assistant.
///
/// The application only knows these types. The engine itself lives in another
/// package (`excellium_assistant_genkit` today), so the provider or the
/// framework can be replaced without touching the tools or the interface.
abstract interface class AssistantEngine {
  /// Offered to the user. The first one is the default.
  List<AssistantModel> get models;

  /// [instructions] tell the model its role; [tools] are everything it can do.
  ///
  /// [memory] is what [AssistantConversation.memory] gave of a past
  /// conversation held with this same [model]: the conversation goes on from
  /// there. A memory the engine cannot read is ignored, and the conversation
  /// starts afresh.
  AssistantConversation startConversation({
    required AssistantModel model,
    required String instructions,
    required List<AssistantTool> tools,
    String? memory,
  });
}

@immutable
final class AssistantModel {
  const AssistantModel({
    required this.id,
    required this.label,
    this.efforts = const [],
    this.defaultEffort,
  });

  /// As the provider names it.
  final String id;

  /// As the user reads it.
  final String label;

  /// From the lowest to the highest. Empty for a model whose effort cannot be
  /// set.
  final List<AssistantEffort> efforts;

  /// The provider's own default. `null` when [efforts] is empty.
  final AssistantEffort? defaultEffort;

  @override
  bool operator ==(Object other) =>
      other is AssistantModel && other.id == id && other.label == label;

  @override
  int get hashCode => Object.hash(id, label);
}

/// How much the model thinks, and how many steps it takes, before it answers.
enum AssistantEffort { low, medium, high, veryHigh, maximum }

/// Remembers what was said, tool calls included, from one message to the next.
abstract interface class AssistantConversation {
  /// The reply to [message], as it is produced. The model may call tools along
  /// the way, as many times as it needs.
  ///
  /// [apiKey] is given with each message rather than once: the user may
  /// replace a rejected key and go on with the same conversation. [confirm]
  /// asks the user before a tool that wants their agreement. [effort] may
  /// change from one message to the next; `null` leaves it to the model.
  ///
  /// The stream ends with an [AssistantFailure] error when the reply could not
  /// be completed. Cancelling the subscription stops the reply; what the tools
  /// already changed stays changed.
  Stream<AssistantEvent> send(
    String message, {
    required String apiKey,
    required ConfirmToolCall confirm,
    AssistantEffort? effort,
  });

  /// Everything said so far, tool calls included, in a form that only the
  /// engine that wrote it reads back (see [AssistantEngine.startConversation]).
  /// Changes when a reply ends, not while it is being written.
  String get memory;
}

@immutable
sealed class AssistantEvent {
  const AssistantEvent();
}

/// A piece of the text of the reply, to append to the previous ones.
final class AssistantTextDelta extends AssistantEvent {
  const AssistantTextDelta(this.text);

  final String text;
}

final class AssistantToolStarted extends AssistantEvent {
  const AssistantToolStarted(this.tool);

  final AssistantTool tool;
}

final class AssistantToolFinished extends AssistantEvent {
  const AssistantToolFinished(this.tool, this.outcome);

  final AssistantTool tool;
  final ToolCallOutcome outcome;
}

/// What a request of the reply consumes. Comes when the request starts being
/// answered and again when it ends, replacing what was known of it.
final class AssistantUsageUpdated extends AssistantEvent {
  const AssistantUsageUpdated(this.requestIndex, this.usage);

  /// From 0, in the order of the requests of the reply.
  final int requestIndex;
  final AssistantRequestUsage usage;
}

enum AssistantFailureKind {
  /// The provider does not know the key.
  invalidApiKey,

  /// The key is valid but may not use this model.
  accessDenied,

  /// Too many requests or tokens in a short time.
  rateLimited,

  /// The provider is temporarily unable to answer.
  overloaded,

  /// No answer from the provider: no network, or a blocked request.
  unreachable,

  /// The model declined to answer.
  refused,

  /// The reply was cut because it was too long.
  truncated,

  /// The model kept calling tools without concluding.
  tooManySteps,

  other,
}

final class AssistantFailure implements Exception {
  const AssistantFailure(this.kind, {this.detail = ''});

  final AssistantFailureKind kind;

  /// What the provider said, when it said something. Not translated.
  final String detail;

  @override
  String toString() => 'AssistantFailure(${kind.name}, $detail)';
}
