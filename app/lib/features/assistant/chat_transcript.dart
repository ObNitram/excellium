import 'dart:convert';

import 'package:excellium_assistant/excellium_assistant.dart';

import 'assistant_chat.dart';

/// What the panel showed of a conversation, to keep it between two sessions.
String encodeChatTranscript(List<ChatEntry> entries) => jsonEncode([
  for (final entry in entries)
    switch (entry) {
      UserMessage(:final text) => {'user': text},
      AssistantReply(
        :final parts,
        :final requests,
        :final effort,
        :final wasStopped,
        :final failure,
      ) =>
        {
          'reply': [
            for (final part in parts)
              switch (part) {
                ReplyText(:final text) => {'text': text},
                ReplyToolCall(:final activityLabel, :final status) => {
                  'tool': activityLabel,
                  'status': status.name,
                },
              },
          ],
          if (requests.isNotEmpty)
            'requests': [
              for (final AssistantRequestUsage(
                    :tokens,
                    :isComplete,
                    :cacheExpiresAt,
                  )
                  in requests)
                {
                  'uncached_input': tokens.uncachedInputTokens,
                  'cache_write': tokens.cacheWriteTokens,
                  'cache_read': tokens.cacheReadTokens,
                  'output': tokens.outputTokens,
                  'thinking': ?tokens.thinkingTokens,
                  'complete': isComplete,
                  'cache_expires_at': ?cacheExpiresAt?.millisecondsSinceEpoch,
                },
            ],
          'effort': ?effort?.name,
          if (wasStopped) 'stopped': true,
          if (failure != null)
            'failure': {'kind': failure.kind.name, 'detail': failure.detail},
        },
    },
]);

/// What it cannot read is left out rather than refused: a transcript may have
/// been written by a later version.
List<ChatEntry> decodeChatTranscript(String transcript) {
  final Object? entries;
  try {
    entries = jsonDecode(transcript);
  } on FormatException {
    return const [];
  }
  if (entries is! List<Object?>) return const [];
  return [
    for (final entry in entries)
      if (entry case {'user': final String text})
        UserMessage(text)
      else if (entry case {'reply': final List<Object?> parts})
        AssistantReply(
          parts: [
            for (final part in parts)
              if (part case {'text': final String text})
                ReplyText(text)
              else if (part case {
                'tool': final String activityLabel,
                'status': final String status,
              })
                ReplyToolCall(
                  activityLabel,
                  ToolCallStatus.values.asNameMap()[status] ??
                      ToolCallStatus.failed,
                ),
          ],
          requests: [
            if (entry case {'requests': final List<Object?> requests})
              for (final request in requests)
                if (request case {
                  'uncached_input': final int uncachedInputTokens,
                  'cache_write': final int cacheWriteTokens,
                  'cache_read': final int cacheReadTokens,
                  'output': final int outputTokens,
                  'complete': final bool isComplete,
                })
                  AssistantRequestUsage(
                    AssistantTokenUsage(
                      uncachedInputTokens: uncachedInputTokens,
                      cacheWriteTokens: cacheWriteTokens,
                      cacheReadTokens: cacheReadTokens,
                      outputTokens: outputTokens,
                      thinkingTokens: switch (request) {
                        {'thinking': final int thinkingTokens} =>
                          thinkingTokens,
                        _ => null,
                      },
                    ),
                    isComplete: isComplete,
                    cacheExpiresAt: switch (request) {
                      {'cache_expires_at': final int milliseconds} =>
                        DateTime.fromMillisecondsSinceEpoch(milliseconds),
                      _ => null,
                    },
                  ),
          ],
          effort: AssistantEffort.values.asNameMap()[entry['effort']],
          wasStopped: entry['stopped'] == true,
          failure: switch (entry) {
            {
              'failure': {
                'kind': final String kind,
                'detail': final String detail,
              },
            } =>
              AssistantFailure(
                AssistantFailureKind.values.asNameMap()[kind] ??
                    AssistantFailureKind.other,
                detail: detail,
              ),
            _ => null,
          },
        ).ended,
  ];
}
