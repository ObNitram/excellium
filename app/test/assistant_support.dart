import 'dart:async';
import 'dart:convert';

import 'package:excellium_app/features/assistant/assistant_panel.dart';
import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for the model: each message of the user gets the reply a test
/// scripted, which really calls the tools of the workbook.
class ScriptedAssistantEngine implements AssistantEngine {
  /// Replaced by each test. Says nothing by default.
  Stream<AssistantEvent> Function(ScriptedTurn turn) reply = (turn) =>
      const Stream.empty();

  /// Every message received, whatever the conversation.
  final List<ScriptedTurn> turns = [];
  int conversationCount = 0;

  static const opus = AssistantModel(
    id: 'opus',
    label: 'Claude Opus 5.5',
    efforts: AssistantEffort.values,
    defaultEffort: AssistantEffort.medium,
  );
  static const sonnet = AssistantModel(
    id: 'sonnet',
    label: 'Claude Sonnet 5.5',
    efforts: AssistantEffort.values,
    defaultEffort: AssistantEffort.high,
  );

  @override
  List<AssistantModel> models = const [opus, sonnet];

  @override
  AssistantConversation startConversation({
    required AssistantModel model,
    required String instructions,
    required List<AssistantTool> tools,
    String? memory,
  }) => _ScriptedConversation(
    this,
    ++conversationCount,
    model,
    tools,
    remembered: memory == null
        ? []
        : (jsonDecode(memory) as List).cast<String>(),
  );
}

class _ScriptedConversation implements AssistantConversation {
  _ScriptedConversation(
    this.engine,
    this.number,
    this.model,
    this.tools, {
    required this.remembered,
  });

  final ScriptedAssistantEngine engine;
  final int number;
  final AssistantModel model;
  final List<AssistantTool> tools;

  /// What the user typed in each message whose reply ended, starting with
  /// those of the memory the conversation was resumed from.
  final List<String> remembered;

  @override
  Stream<AssistantEvent> send(
    String message, {
    required String apiKey,
    required ConfirmToolCall confirm,
    AssistantEffort? effort,
  }) {
    final turn = ScriptedTurn(
      message: message,
      apiKey: apiKey,
      model: model,
      effort: effort,
      conversationNumber: number,
      rememberedBefore: List.of(remembered),
      tools: tools,
      confirm: confirm,
    );
    engine.turns.add(turn);
    // Like a real engine, a reply stopped before its end is not remembered.
    return engine
        .reply(turn)
        .transform(
          StreamTransformer.fromHandlers(
            handleDone: (sink) {
              remembered.add(turn.userText);
              sink.close();
            },
          ),
        );
  }

  @override
  String get memory => jsonEncode(remembered);
}

/// One message of the user, as the engine received it.
class ScriptedTurn {
  ScriptedTurn({
    required this.message,
    required this.apiKey,
    required this.model,
    required this.effort,
    required this.conversationNumber,
    required this.rememberedBefore,
    required this.tools,
    required this.confirm,
  });

  /// With the block the application adds in front of the words of the user.
  final String message;
  final String apiKey;
  final AssistantModel model;
  final AssistantEffort? effort;

  /// From 1, in the order the conversations started.
  final int conversationNumber;

  /// What the conversation remembered when this message arrived: what the
  /// user typed in its earlier messages, including those of a conversation it
  /// resumes.
  final List<String> rememberedBefore;
  final List<AssistantTool> tools;
  final ConfirmToolCall confirm;

  /// What the last tool called through [call] answered.
  Map<String, Object?> lastOutput = const {};

  static final _block = RegExp(
    r'^(?:<conversation_resumed>\n.*?\n</conversation_resumed>\n\n)?'
    r'<user_view>\n(.*)\n</user_view>\n\n(.*)$',
    dotAll: true,
  );

  /// Whether the application told the model that it comes back to a past
  /// conversation.
  bool get resumesPastConversation =>
      message.startsWith('$conversationResumedNotice\n\n');

  /// What the user typed.
  String get userText => _block.firstMatch(message)!.group(2)!;

  Map<String, Object?> get userView =>
      jsonDecode(_block.firstMatch(message)!.group(1)!) as Map<String, Object?>;

  /// Calls a tool the way an engine does, with the events around it.
  Stream<AssistantEvent> call(
    String toolName, [
    Map<String, Object?> input = const {},
  ]) async* {
    final tool = tools.firstWhere((tool) => tool.name == toolName);
    yield AssistantToolStarted(tool);
    final (:outcome, :output) = await callAssistantTool(
      tool,
      input,
      confirm: confirm,
    );
    lastOutput = output;
    yield AssistantToolFinished(tool, outcome);
  }

  /// The identifier of a sheet, read with the tools like the model does.
  Future<String> sheetId(String name) async =>
      (await _sheet(name))['id']! as String;

  Future<String> columnId(String sheetName, String columnName) async {
    final columns = ((await _sheet(sheetName))['columns']! as List)
        .cast<Map<String, Object?>>();
    return columns.firstWhere((column) => column['name'] == columnName)['id']!
        as String;
  }

  Future<Map<String, Object?>> _sheet(String name) async {
    final structure = await tools
        .firstWhere((tool) => tool.name == 'get_workbook_structure')
        .run(ToolInput(const {}));
    return (structure['sheets']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((sheet) => sheet['name'] == name);
  }
}

Finder assistantButton() => find.byWidgetPredicate(
  (widget) =>
      widget is Tooltip &&
      (widget.message == 'Ouvrir l\'assistant' ||
          widget.message == 'Masquer l\'assistant'),
);

Finder messageField() => find.descendant(
  of: find.byType(AssistantPanel),
  matching: find.byType(TextField),
);

Finder apiKeyField() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

/// Not to be confused with the same text elsewhere in the window.
Finder inAssistant(String text) =>
    find.descendant(of: find.byType(AssistantPanel), matching: find.text(text));

Future<void> openAssistant(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Ouvrir l\'assistant'));
  await tester.pumpAndSettle();
}

/// Types [text] in the field of the panel and presses Enter. Does not wait for
/// the reply: while it is in progress, a spinner keeps the screen from
/// settling.
Future<void> ask(WidgetTester tester, String text) async {
  await tester.enterText(messageField(), text);
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

/// For a reply that runs to its end.
Future<void> askAndWait(WidgetTester tester, String text) async {
  await ask(tester, text);
  await tester.pumpAndSettle();
}

/// Lets the reply go on until [finder] shows up.
Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Toujours introuvable : $finder');
}
