import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:test/test.dart';

void main() {
  const confirmation = ToolConfirmation(
    question: 'Supprimer ?',
    confirmLabel: 'Supprimer',
  );

  late List<String> log;

  AssistantTool tool({
    Future<ToolConfirmation?> Function(ToolInput input)? confirmation,
    Future<Map<String, Object?>> Function(ToolInput input)? run,
  }) => AssistantTool(
    name: 'tool',
    description: 'A tool.',
    inputSchema: ToolSchema.object(),
    activityLabel: 'Outil',
    confirmation: confirmation,
    run:
        run ??
        (input) async {
          log.add('run');
          return {'echo': input['value']};
        },
  );

  ConfirmToolCall answering(bool approved) => (tool, confirmation) async {
    log.add('asked: ${confirmation.question}');
    return approved;
  };

  setUp(() => log = []);

  test('un outil sans confirmation tourne sans rien demander', () async {
    final result = await callAssistantTool(tool(), {
      'value': 1,
    }, confirm: answering(false));

    expect(result.outcome, ToolCallOutcome.succeeded);
    expect(result.output, {'echo': 1});
    expect(log, ['run']);
  });

  test('avec l\'accord de l\'utilisateur, l\'outil tourne après la '
      'question', () async {
    final result = await callAssistantTool(
      tool(confirmation: (_) async => confirmation),
      {'value': 2},
      confirm: answering(true),
    );

    expect(result.outcome, ToolCallOutcome.succeeded);
    expect(result.output, {'echo': 2});
    expect(log, ['asked: Supprimer ?', 'run']);
  });

  test('sans son accord, l\'outil ne tourne pas et le modèle est prévenu de '
      'ne pas réessayer', () async {
    final result = await callAssistantTool(
      tool(confirmation: (_) async => confirmation),
      const {},
      confirm: answering(false),
    );

    expect(result.outcome, ToolCallOutcome.declined);
    expect(result.output['error'], contains('The user declined this action'));
    expect(result.output['error'], contains('Do not attempt it again'));
    expect(log, ['asked: Supprimer ?']);
  });

  test('un appel qui ne fait rien perdre ne demande rien', () async {
    final result = await callAssistantTool(
      tool(confirmation: (_) async => null),
      const {},
      confirm: answering(false),
    );

    expect(result.outcome, ToolCallOutcome.succeeded);
    expect(log, ['run']);
  });

  test('un appel refusé avant la question ne dérange pas '
      'l\'utilisateur', () async {
    final result = await callAssistantTool(
      tool(confirmation: (_) async => throw const ToolRejection('No sheet.')),
      const {},
      confirm: answering(true),
    );

    expect(result.outcome, ToolCallOutcome.rejected);
    expect(result.output, {'error': 'No sheet.'});
    expect(log, isEmpty);
  });

  test('ce que l\'outil refuse est expliqué au modèle', () async {
    final result = await callAssistantTool(
      tool(run: (_) async => throw const ToolRejection('No such column.')),
      const {},
      confirm: answering(true),
    );

    expect(result.outcome, ToolCallOutcome.rejected);
    expect(result.output, {'error': 'No such column.'});
  });

  test('une entrée mal formée est refusée comme le reste', () async {
    final result = await callAssistantTool(
      tool(run: (input) async => {'name': input.string('name')}),
      {'name': 12},
      confirm: answering(true),
    );

    expect(result.outcome, ToolCallOutcome.rejected);
    expect(result.output, {'error': '"name" must be a string.'});
  });

  test('une panne de l\'outil ne fait pas échouer la réponse', () async {
    final result = await callAssistantTool(
      tool(run: (_) async => throw StateError('base fermée')),
      const {},
      confirm: answering(true),
    );

    expect(result.outcome, ToolCallOutcome.rejected);
    expect(
      result.output['error'],
      allOf(contains('failed unexpectedly'), contains('base fermée')),
    );
  });
}
