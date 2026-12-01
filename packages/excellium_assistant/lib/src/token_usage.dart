import 'package:meta/meta.dart';

/// What one request to the provider consumed, or several of them added up.
@immutable
final class AssistantTokenUsage {
  const AssistantTokenUsage({
    this.uncachedInputTokens = 0,
    this.cacheWriteTokens = 0,
    this.cacheReadTokens = 0,
    this.outputTokens = 0,
    this.thinkingTokens,
  });

  final int uncachedInputTokens;

  /// Input the provider stored, for the next requests to read.
  final int cacheWriteTokens;

  /// Input the provider had stored from an earlier request.
  final int cacheReadTokens;

  /// Thinking included.
  final int outputTokens;

  /// Already counted in [outputTokens]. `null` when the provider did not tell.
  final int? thinkingTokens;

  int get inputTokens =>
      uncachedInputTokens + cacheWriteTokens + cacheReadTokens;

  int get totalTokens => inputTokens + outputTokens;

  AssistantTokenUsage operator +(AssistantTokenUsage other) =>
      AssistantTokenUsage(
        uncachedInputTokens: uncachedInputTokens + other.uncachedInputTokens,
        cacheWriteTokens: cacheWriteTokens + other.cacheWriteTokens,
        cacheReadTokens: cacheReadTokens + other.cacheReadTokens,
        outputTokens: outputTokens + other.outputTokens,
        thinkingTokens: thinkingTokens == null && other.thinkingTokens == null
            ? null
            : (thinkingTokens ?? 0) + (other.thinkingTokens ?? 0),
      );

  @override
  bool operator ==(Object other) =>
      other is AssistantTokenUsage &&
      other.uncachedInputTokens == uncachedInputTokens &&
      other.cacheWriteTokens == cacheWriteTokens &&
      other.cacheReadTokens == cacheReadTokens &&
      other.outputTokens == outputTokens &&
      other.thinkingTokens == thinkingTokens;

  @override
  int get hashCode => Object.hash(
    uncachedInputTokens,
    cacheWriteTokens,
    cacheReadTokens,
    outputTokens,
    thinkingTokens,
  );
}

/// One request of a reply: a reply takes one more each time the model calls
/// tools and reads their results.
@immutable
final class AssistantRequestUsage {
  const AssistantRequestUsage(this.tokens, {required this.isComplete});

  final AssistantTokenUsage tokens;

  /// False until the request ends, and for good when it was stopped: its input
  /// is exact, but its output is only what was known when it started.
  final bool isComplete;

  @override
  bool operator ==(Object other) =>
      other is AssistantRequestUsage &&
      other.tokens == tokens &&
      other.isComplete == isComplete;

  @override
  int get hashCode => Object.hash(tokens, isComplete);
}
