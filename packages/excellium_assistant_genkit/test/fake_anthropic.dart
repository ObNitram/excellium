import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// One block of a reply of the model.
typedef ReplyBlock = Map<String, Object?>;

ReplyBlock text(String text) => {'type': 'text', 'text': text};

ReplyBlock toolUse(String name, [Map<String, Object?> input = const {}]) => {
  'type': 'tool_use',
  'name': name,
  'input': input,
};

/// What the application sent to the Messages API.
final class SentRequest {
  SentRequest(this.headers, this.body);

  final Map<String, String> headers;
  final Map<String, Object?> body;

  List<Map<String, Object?>> get messages => (body['messages']! as List).cast();

  /// The text of the only block of the instructions.
  String get instructions =>
      ((body['system']! as List).single as Map<String, Object?>)['text']!
          as String;

  /// The tool results the application sends back are JSON in a text block.
  List<Map<String, Object?>> get toolResults => [
    for (final block
        in (messages.last['content']! as List).cast<Map<String, Object?>>())
      if (block['type'] == 'tool_result')
        jsonDecode(
          ((block['content']! as List).first as Map<String, Object?>)['text']!
              as String,
        ) as Map<String, Object?>,
  ];
}

/// Answers in place of Anthropic: each request gets the next scripted reply,
/// streamed the way the API does.
final class FakeAnthropic {
  /// [replies] are called in turn; the last one answers every later request.
  FakeAnthropic(this.replies);

  final List<http.StreamedResponse Function(SentRequest request)> replies;
  final List<SentRequest> requests = [];
  int closedClientCount = 0;

  http.Client createClient() => _CountingClient(
    MockClient.streaming((request, body) async {
      final sent = SentRequest(
        request.headers,
        jsonDecode(await body.bytesToString()) as Map<String, Object?>,
      );
      requests.add(sent);
      final index = requests.length - 1;
      return replies[index < replies.length ? index : replies.length - 1](sent);
    }),
    onClose: () => closedClientCount++,
  );
}

final class _CountingClient extends http.BaseClient {
  _CountingClient(this._inner, {required this.onClose});

  final http.Client _inner;
  final void Function() onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);

  @override
  void close() {
    onClose();
    _inner.close();
  }
}

/// A complete reply made of [blocks], which ends for [stopReason]. [usage] is
/// what its first event tells, [finalUsage] its last one.
http.StreamedResponse reply(
  List<ReplyBlock> blocks, {
  String stopReason = 'end_turn',
  Map<String, Object?> usage = const {'input_tokens': 10, 'output_tokens': 1},
  Map<String, Object?> finalUsage = const {'output_tokens': 5},
}) {
  final events = <Map<String, Object?>>[
    {
      'type': 'message_start',
      'message': {
        'id': 'msg_1',
        'type': 'message',
        'role': 'assistant',
        'model': 'claude-opus-5-5',
        'content': <Object?>[],
        'stop_reason': null,
        'stop_sequence': null,
        'usage': usage,
      },
    },
    for (final (index, block) in blocks.indexed) ...[
      if (block['type'] == 'text') ...[
        {
          'type': 'content_block_start',
          'index': index,
          'content_block': {'type': 'text', 'text': ''},
        },
        // Two deltas, as a real reply comes in pieces.
        for (final piece in _halves(block['text']! as String))
          {
            'type': 'content_block_delta',
            'index': index,
            'delta': {'type': 'text_delta', 'text': piece},
          },
      ] else ...[
        {
          'type': 'content_block_start',
          'index': index,
          'content_block': {
            'type': 'tool_use',
            'id': 'toolu_${block['name']}_$index',
            'name': block['name'],
            'input': <String, Object?>{},
          },
        },
        {
          'type': 'content_block_delta',
          'index': index,
          'delta': {
            'type': 'input_json_delta',
            'partial_json': jsonEncode(block['input']),
          },
        },
      ],
      {'type': 'content_block_stop', 'index': index},
    ],
    {
      'type': 'message_delta',
      'delta': {'stop_reason': stopReason, 'stop_sequence': null},
      'usage': finalUsage,
    },
    {'type': 'message_stop'},
  ];
  return http.StreamedResponse(
    Stream.value(
      utf8.encode(
        [
          for (final event in events)
            'event: ${event['type']}\ndata: ${jsonEncode(event)}\n\n',
        ].join(),
      ),
    ),
    200,
    headers: {'content-type': 'text/event-stream'},
  );
}

List<String> _halves(String text) => text.length < 2
    ? [text]
    : [text.substring(0, text.length ~/ 2), text.substring(text.length ~/ 2)];

/// An error of the API, in its JSON form.
http.StreamedResponse apiError(int status, String type, String message) =>
    http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode({
            'type': 'error',
            'error': {'type': type, 'message': message},
          }),
        ),
      ),
      status,
      headers: {'content-type': 'application/json', 'retry-after': '0'},
    );
