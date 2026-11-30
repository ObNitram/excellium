import 'assistant_tool.dart';

enum ToolCallOutcome {
  succeeded,

  /// The tool refused the call or failed. The model was told why, and usually
  /// tries again in another way.
  rejected,

  /// The user did not agree to what the tool was about to do.
  declined,
}

typedef ToolCallResult = ({
  ToolCallOutcome outcome,

  /// Sent back to the model as JSON.
  Map<String, Object?> output,
});

/// Asks the user whether [tool] may do what [confirmation] describes.
typedef ConfirmToolCall = Future<bool> Function(
  AssistantTool tool,
  ToolConfirmation confirmation,
);

/// Calls [tool] the way every engine must: the user is asked first when the
/// tool wants it, and nothing that goes wrong fails the reply. A refused, a
/// declined or a failed call is explained to the model in the output.
///
/// The call waits for the answer of the user, so the tools that follow it in
/// the same reply run after it, in the order the model meant: deleting a row
/// renumbers the next ones.
Future<ToolCallResult> callAssistantTool(
  AssistantTool tool,
  Map<String, Object?> input, {
  required ConfirmToolCall confirm,
}) async {
  try {
    final toolInput = ToolInput(input);
    final confirmation = await tool.confirmation?.call(toolInput);
    if (confirmation != null && !await confirm(tool, confirmation)) {
      return (
        outcome: ToolCallOutcome.declined,
        output: const {
          'error':
              'The user declined this action. Do not attempt it again unless '
              'they ask for it.',
        },
      );
    }
    return (
      outcome: ToolCallOutcome.succeeded,
      output: await tool.run(toolInput),
    );
  } on ToolRejection catch (rejection) {
    return (
      outcome: ToolCallOutcome.rejected,
      output: {'error': rejection.message},
    );
  } catch (error) {
    return (
      outcome: ToolCallOutcome.rejected,
      output: {'error': 'The tool failed unexpectedly: $error'},
    );
  }
}
