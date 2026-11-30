import 'package:excellium_assistant/excellium_assistant.dart';

String assistantFailureMessage(AssistantFailure failure, AssistantModel model) {
  final detail = failure.detail.trim();
  return switch (failure.kind) {
    AssistantFailureKind.invalidApiKey =>
      'Anthropic ne reconnaît pas cette clé API. Vérifiez-la ou saisissez-en '
          'une autre.',
    AssistantFailureKind.accessDenied =>
      'Cette clé API ne donne pas accès au modèle ${model.label}. Choisissez '
          'un autre modèle ou une autre clé.',
    AssistantFailureKind.rateLimited =>
      'Trop de demandes en peu de temps pour cette clé API. Réessayez dans un '
          'instant.',
    AssistantFailureKind.overloaded =>
      'Le service d\'Anthropic est momentanément surchargé. Réessayez dans un '
          'instant.',
    AssistantFailureKind.unreachable =>
      'Anthropic est injoignable. Vérifiez la connexion à Internet.',
    AssistantFailureKind.refused =>
      'Le modèle a refusé de répondre à cette demande.',
    AssistantFailureKind.truncated =>
      'La réponse a été coupée parce qu\'elle était trop longue.',
    AssistantFailureKind.tooManySteps =>
      'L\'assistant s\'est arrêté après un trop grand nombre d\'étapes. Ce '
          'qu\'il a déjà modifié le reste : Ctrl+Z l\'annule.',
    AssistantFailureKind.other =>
      detail.isEmpty ? 'La demande a échoué.' : 'La demande a échoué : $detail',
  };
}
