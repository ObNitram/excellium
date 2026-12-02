import 'package:meta/meta.dart';

/// The model and the effort last chosen for the assistant: the next session
/// starts on them.
///
/// The core does not know the efforts: [effort] is written and read back by
/// the interface.
@immutable
final class AssistantChoice {
  const AssistantChoice({required this.modelId, this.effort});

  /// As its provider names it.
  final String modelId;

  /// `null` for a model whose effort cannot be set.
  final String? effort;

  @override
  bool operator ==(Object other) =>
      other is AssistantChoice &&
      other.modelId == modelId &&
      other.effort == effort;

  @override
  int get hashCode => Object.hash(modelId, effort);

  @override
  String toString() => 'AssistantChoice($modelId, $effort)';
}
