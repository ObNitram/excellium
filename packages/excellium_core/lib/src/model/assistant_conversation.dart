import 'package:meta/meta.dart';

import 'ids.dart';

/// What the history shows of a conversation with the assistant, without its
/// content.
@immutable
final class AssistantConversationSummary {
  const AssistantConversationSummary({
    required this.id,
    required this.title,
    required this.lastMessageAt,
    required this.modelId,
  });

  final AssistantConversationId id;

  /// Names the conversation in the history.
  final String title;
  final DateTime lastMessageAt;

  /// The model that replied, as its provider names it: a conversation goes on
  /// with the model it started with.
  final String modelId;

  @override
  bool operator ==(Object other) =>
      other is AssistantConversationSummary &&
      other.id == id &&
      other.title == title &&
      other.lastMessageAt == lastMessageAt &&
      other.modelId == modelId;

  @override
  int get hashCode => Object.hash(id, title, lastMessageAt, modelId);

  @override
  String toString() =>
      'AssistantConversationSummary($id, $title, $lastMessageAt, $modelId)';
}

/// A conversation with the assistant, as it is kept between two sessions.
///
/// The core does not know what a conversation is made of: [transcript] and
/// [modelMemory] are written and read back by those who own them.
@immutable
final class SavedAssistantConversation {
  const SavedAssistantConversation({
    required this.summary,
    required this.transcript,
    required this.modelMemory,
  });

  final AssistantConversationSummary summary;

  /// What the user saw of the conversation, in the format of the interface.
  final String transcript;

  /// What the model remembers of it, in the format of its engine.
  final String modelMemory;

  @override
  bool operator ==(Object other) =>
      other is SavedAssistantConversation &&
      other.summary == summary &&
      other.transcript == transcript &&
      other.modelMemory == modelMemory;

  @override
  int get hashCode => Object.hash(summary, transcript, modelMemory);
}
