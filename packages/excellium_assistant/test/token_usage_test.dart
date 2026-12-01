import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:test/test.dart';

void main() {
  const usage = AssistantTokenUsage(
    uncachedInputTokens: 3,
    cacheWriteTokens: 800,
    cacheReadTokens: 7000,
    outputTokens: 60,
    thinkingTokens: 25,
  );

  test('l\'entrée réunit ce qui est hors cache, écrit et lu ; la réflexion, '
      'déjà dans la sortie, n\'est pas comptée deux fois', () {
    expect(usage.inputTokens, 7803);
    expect(usage.totalTokens, 7863);
  });

  test('rien de consommé fait zéro', () {
    expect(const AssistantTokenUsage().totalTokens, 0);
    expect(const AssistantTokenUsage().thinkingTokens, isNull);
  });

  test('deux consommations s\'additionnent poste par poste', () {
    const other = AssistantTokenUsage(
      uncachedInputTokens: 1,
      cacheWriteTokens: 20,
      cacheReadTokens: 300,
      outputTokens: 4000,
      thinkingTokens: 5,
    );

    expect(
      usage + other,
      const AssistantTokenUsage(
        uncachedInputTokens: 4,
        cacheWriteTokens: 820,
        cacheReadTokens: 7300,
        outputTokens: 4060,
        thinkingTokens: 30,
      ),
    );
  });

  test('une réflexion inconnue n\'efface pas celle qui est connue, et deux '
      'inconnues le restent', () {
    const unknown = AssistantTokenUsage(outputTokens: 1);

    expect((usage + unknown).thinkingTokens, 25);
    expect((unknown + usage).thinkingTokens, 25);
    expect((unknown + unknown).thinkingTokens, isNull);
  });

  test('deux consommations de mêmes chiffres sont égales', () {
    AssistantTokenUsage make({int input = 1, int? thinking = 5}) =>
        AssistantTokenUsage(
          uncachedInputTokens: input,
          cacheWriteTokens: 2,
          cacheReadTokens: 3,
          outputTokens: 4,
          thinkingTokens: thinking,
        );

    expect(make(), make());
    expect(make().hashCode, make().hashCode);
    expect(make(), isNot(make(input: 2)));
    expect(make(), isNot(make(thinking: null)));
  });

  test('deux requêtes diffèrent par leurs chiffres, leur fin ou leur '
      'échéance', () {
    final expiresAt = DateTime(2026, 12, 1, 12, 5);
    AssistantRequestUsage make({
      AssistantTokenUsage tokens = usage,
      bool isComplete = true,
      DateTime? cacheExpiresAt,
    }) => AssistantRequestUsage(
      tokens,
      isComplete: isComplete,
      cacheExpiresAt: cacheExpiresAt,
    );

    expect(make(), make());
    expect(make().hashCode, make().hashCode);
    expect(make(), isNot(make(tokens: const AssistantTokenUsage())));
    expect(make(), isNot(make(isComplete: false)));
    expect(make(), isNot(make(cacheExpiresAt: expiresAt)));
  });
}
