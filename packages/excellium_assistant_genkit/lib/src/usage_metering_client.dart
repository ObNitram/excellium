import 'dart:convert';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:http/http.dart' as http;

import 'prompt_caching_client.dart';

/// Reads what each request consumed as its answer goes by: Genkit's plugin
/// leaves out everything that concerns the cache.
final class UsageMeteringClient extends http.BaseClient {
  UsageMeteringClient(
    this._inner, {
    required this.onUsage,
    this.clock = DateTime.now,
  });

  final http.Client _inner;
  final void Function(AssistantUsageUpdated event) onUsage;
  final DateTime Function() clock;

  /// Refused requests are not counted: they consume nothing.
  int _answeredRequestCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final sentAt = clock();
    final response = await _inner.send(request);
    if (response.statusCode != 200 || !request.url.path.endsWith('/messages')) {
      return response;
    }
    final requestIndex = _answeredRequestCount++;
    final reader = _UsageReader(
      cacheExpiresAt: sentAt.add(PromptCachingClient.cacheLifetime),
      onUsage: (usage) => onUsage(AssistantUsageUpdated(requestIndex, usage)),
    );
    return http.StreamedResponse(
      // `map` hands the cancellation over to the answer, which a generator
      // would only do at the next piece.
      response.stream.map((bytes) {
        reader.bytes.add(bytes);
        return bytes;
      }),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// Follows a streamed answer of the Messages API: its first event tells the
/// input, its last one the output.
final class _UsageReader {
  _UsageReader({required this.cacheExpiresAt, required this.onUsage});

  /// If the request turns out to use the cache.
  final DateTime cacheExpiresAt;
  final void Function(AssistantRequestUsage usage) onUsage;

  late final ByteConversionSink bytes = const Utf8Decoder(allowMalformed: true)
      .startChunkedConversion(
        const LineSplitter().startChunkedConversion(_LineSink(_readLine)),
      );

  Map<String, Object?> _usage = const {};

  void _readLine(String line) {
    const prefix = 'data:';
    if (!line.startsWith(prefix) || !line.contains('"usage"')) return;
    final Object? event;
    try {
      event = jsonDecode(line.substring(prefix.length));
    } on FormatException {
      // Not counted: the reply goes on, and so do the next lines.
      return;
    }
    switch (event) {
      case {
        'type': 'message_start',
        'message': {'usage': final Map<String, Object?> usage},
      }:
        _report(usage, isComplete: false);
      case {'type': 'message_delta', 'usage': final Map<String, Object?> usage}:
        _report(usage, isComplete: true);
    }
  }

  void _report(Map<String, Object?> usage, {required bool isComplete}) {
    // The last event repeats the counts of the first one, or leaves them out.
    _usage = {
      ..._usage,
      for (final MapEntry(:key, :value) in usage.entries) key: ?value,
    };
    final tokens = AssistantTokenUsage(
      uncachedInputTokens: _count('input_tokens'),
      cacheWriteTokens: _count('cache_creation_input_tokens'),
      cacheReadTokens: _count('cache_read_input_tokens'),
      outputTokens: _count('output_tokens'),
      thinkingTokens: switch (_usage['output_tokens_details']) {
        {'thinking_tokens': final int thinkingTokens} => thinkingTokens,
        _ => null,
      },
    );
    final usedTheCache = tokens.cacheWriteTokens + tokens.cacheReadTokens > 0;
    onUsage(
      AssistantRequestUsage(
        tokens,
        isComplete: isComplete,
        cacheExpiresAt: usedTheCache ? cacheExpiresAt : null,
      ),
    );
  }

  int _count(String name) => switch (_usage[name]) {
    final int count => count,
    _ => 0,
  };
}

final class _LineSink implements Sink<String> {
  _LineSink(this._onLine);

  final void Function(String line) _onLine;

  @override
  void add(String line) => _onLine(line);

  @override
  void close() {}
}
