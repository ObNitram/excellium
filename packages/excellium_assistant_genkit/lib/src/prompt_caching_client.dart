import 'dart:convert';

import 'package:http/http.dart' as http;

/// Anthropic only caches the requests that ask for it, which Genkit's plugin
/// has no option for: the request is completed on its way out.
///
/// Rendered, a request is the tools, then the instructions, then the messages,
/// and a breakpoint caches everything before it. The one on the instructions
/// serves the other conversations; the one on the whole request moves along
/// with the conversation.
final class PromptCachingClient extends http.BaseClient {
  PromptCachingClient(this._inner);

  final http.Client _inner;

  static const _breakpoint = {'type': 'ephemeral'};

  /// Set by Anthropic for such a breakpoint. Counted from the start of the last
  /// request that used it: the time taken to answer is part of it.
  static const cacheLifetime = Duration(minutes: 5);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request is http.Request && request.url.path.endsWith('/messages')) {
      // In place: a copy would lose what the caller attached to the request.
      request.bodyBytes = utf8.encode(
        jsonEncode(
          _withBreakpoints(
            jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, Object?>,
          ),
        ),
      );
    }
    return _inner.send(request);
  }

  static Map<String, Object?> _withBreakpoints(Map<String, Object?> body) => {
    ...body,
    'cache_control': _breakpoint,
    if (body['system'] case final String instructions)
      'system': [
        {'type': 'text', 'text': instructions, 'cache_control': _breakpoint},
      ],
  };

  @override
  void close() => _inner.close();
}
