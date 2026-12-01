import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:test/test.dart';

void main() {
  test('deux modèles de même identifiant et de même libellé sont égaux', () {
    const opus = AssistantModel(id: 'opus', label: 'Opus');

    expect(opus, const AssistantModel(id: 'opus', label: 'Opus'));
    expect(
      opus.hashCode,
      const AssistantModel(id: 'opus', label: 'Opus').hashCode,
    );
    expect(opus, isNot(const AssistantModel(id: 'sonnet', label: 'Opus')));
    expect(opus, isNot(const AssistantModel(id: 'opus', label: 'Opus 5')));
  });

  test('un échec garde sa sorte et ce que le fournisseur a dit', () {
    const failure = AssistantFailure(
      AssistantFailureKind.rateLimited,
      detail: 'slow down',
    );

    expect(failure.kind, AssistantFailureKind.rateLimited);
    expect(failure.detail, 'slow down');
    expect('$failure', 'AssistantFailure(rateLimited, slow down)');
    expect(const AssistantFailure(AssistantFailureKind.refused).detail, '');
  });

  test('les événements d\'une réponse portent leur contenu', () {
    final tool = AssistantTool(
      name: 'read',
      description: 'Reads.',
      inputSchema: ToolSchema.object(),
      activityLabel: 'Lecture',
      run: (input) async => {},
    );

    expect(const AssistantTextDelta('Bonjour').text, 'Bonjour');
    expect(AssistantToolStarted(tool).tool, same(tool));
    final finished = AssistantToolFinished(tool, ToolCallOutcome.declined);
    expect(finished.tool, same(tool));
    expect(finished.outcome, ToolCallOutcome.declined);
  });

  test('la consommation d\'une requête est annoncée avec son rang', () {
    const usage = AssistantRequestUsage(
      AssistantTokenUsage(outputTokens: 5),
      isComplete: true,
    );

    const event = AssistantUsageUpdated(2, usage);

    expect(event.requestIndex, 2);
    expect(event.usage, usage);
  });

  test('un modèle dont l\'effort ne se règle pas n\'en propose aucun', () {
    const model = AssistantModel(id: 'simple', label: 'Simple');

    expect(model.efforts, isEmpty);
    expect(model.defaultEffort, isNull);
  });

  test('les efforts vont du plus faible au plus élevé', () {
    expect(AssistantEffort.values.map((effort) => effort.name), [
      'low',
      'medium',
      'high',
      'veryHigh',
      'maximum',
    ]);
  });

  test('un refus d\'outil se lit dans les journaux', () {
    expect('${const ToolRejection('No sheet.')}', 'ToolRejection(No sheet.)');
  });
}
