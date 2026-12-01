import 'package:http/http.dart' as http;

/// Cuts its requests off as soon as [stopped] completes, even when their answer
/// has begun.
///
/// Genkit and the SDK only notice a cancellation between two pieces of an
/// answer, or not at all, and closing a client does not interrupt the answers
/// it is receiving in a browser.
final class StoppableClient extends http.BaseClient {
  StoppableClient(this._inner, {required this.stopped});

  final http.Client _inner;
  final Future<void> stopped;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request is http.Request ? _stoppable(request) : request);

  http.Request _stoppable(http.Request request) =>
      http.AbortableRequest(request.method, request.url, abortTrigger: stopped)
        ..headers.addAll(request.headers)
        ..bodyBytes = request.bodyBytes
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection;

  @override
  void close() => _inner.close();
}
