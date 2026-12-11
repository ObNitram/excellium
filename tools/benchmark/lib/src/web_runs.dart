import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'results.dart';
import 'runs.dart';
import 'shell.dart';

/// Serves a web build on the local machine, with the headers that let Drift
/// keep its database in OPFS, as the published application does.
final class WebBuildServer {
  WebBuildServer._(this._server, this._root);

  static Future<WebBuildServer> start(Directory root) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final webServer = WebBuildServer._(server, root.absolute);
    server.listen(webServer._answer);
    return webServer;
  }

  static const _contentTypes = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript',
    'mjs': 'text/javascript',
    'wasm': 'application/wasm',
    'json': 'application/json',
    'css': 'text/css',
    'png': 'image/png',
    'svg': 'image/svg+xml',
    'ttf': 'font/ttf',
    'otf': 'font/otf',
    'woff2': 'font/woff2',
  };

  final HttpServer _server;
  final Directory _root;

  Uri get address => Uri.parse('http://127.0.0.1:${_server.port}/');

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set('Cross-Origin-Opener-Policy', 'same-origin')
      ..set('Cross-Origin-Embedder-Policy', 'require-corp')
      ..set('Cache-Control', 'no-store');
    final segments = request.uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.any((segment) => segment == '..')) {
      response.statusCode = HttpStatus.forbidden;
      await response.close();
      return;
    }
    final path = segments.isEmpty ? 'index.html' : segments.join('/');
    final file = File('${_root.path}/$path');
    if (!file.existsSync()) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final extension = path.contains('.') ? path.split('.').last : '';
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      _contentTypes[extension] ?? 'application/octet-stream',
    );
    await response.addStream(file.openRead());
    await response.close();
  }

  Future<void> stop() => _server.close(force: true);
}

/// The Chrome or Chromium of the machine.
String findChrome([String? given]) {
  final candidates = [
    ?given,
    ?Platform.environment['CHROME_EXECUTABLE'],
    if (Platform.isMacOS) ...[
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      '/Applications/Chromium.app/Contents/MacOS/Chromium',
      '${Platform.environment['HOME']}/Applications/Google Chrome.app/'
          'Contents/MacOS/Google Chrome',
    ],
    for (final command in const [
      'google-chrome',
      'google-chrome-stable',
      'chromium',
      'chromium-browser',
    ])
      ?findInPath(command),
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  throw StateError(
    'Chrome introuvable : donnez son chemin par --chrome ou par la variable '
    'CHROME_EXECUTABLE.',
  );
}

Future<String> chromeVersion(String chrome) async =>
    (await runChecked(chrome, ['--version'])).trim();

/// A connection to a page through the Chrome DevTools protocol.
final class DevToolsPage {
  DevToolsPage._(this._socket) {
    _socket.listen(
      (message) => _receive(message as String),
      onDone: _closed,
      onError: (Object _) => _closed(),
    );
  }

  static Future<DevToolsPage> connect(int port) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port/json/list'),
      );
      final response = await request.close();
      final targets = jsonDecode(
        await response.transform(utf8.decoder).join(),
      ) as List<Object?>;
      final page = targets.cast<Map<String, Object?>>().firstWhere(
        (target) => target['type'] == 'page',
      );
      return DevToolsPage._(
        await WebSocket.connect(page['webSocketDebuggerUrl']! as String),
      );
    } finally {
      client.close();
    }
  }

  final WebSocket _socket;
  final _answers = <int, Completer<Map<String, Object?>>>{};
  final _listeners = <String, void Function(Map<String, Object?>)>{};
  var _nextId = 1;

  void on(String method, void Function(Map<String, Object?> params) listener) =>
      _listeners[method] = listener;

  Future<Map<String, Object?>> send(
    String method, [
    Map<String, Object?> params = const {},
  ]) {
    final id = _nextId++;
    final answer = Completer<Map<String, Object?>>();
    _answers[id] = answer;
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    return answer.future;
  }

  void _receive(String text) {
    final message = jsonDecode(text) as Map<String, Object?>;
    if (message['id'] case final int id) {
      final answer = _answers.remove(id);
      final error = message['error'];
      if (error != null) {
        answer?.completeError(StateError('$error'));
      } else {
        answer?.complete(
          (message['result'] as Map<String, Object?>?) ?? const {},
        );
      }
      return;
    }
    if (message['method'] case final String method) {
      _listeners[method]?.call(
        (message['params'] as Map<String, Object?>?) ?? const {},
      );
    }
  }

  void _closed() {
    for (final answer in _answers.values) {
      if (!answer.isCompleted) {
        answer.completeError(StateError('Chrome a fermé la connexion.'));
      }
    }
    _answers.clear();
  }

  Future<void> close() => _socket.close();
}

/// Runs the web build in a Chrome without a window, with a profile of its own
/// for each run: the database always starts empty.
final class WebRunner {
  WebRunner(this.chrome);

  final String chrome;

  Future<void> run(
    WebBuildServer server,
    RunSettings settings,
    Measurement measurement,
    File logFile,
    Directory scratch,
  ) async {
    final profile = Directory(
      '${scratch.path}/chrome-${measurement.version}-${measurement.rowCount}'
      '-${measurement.run}',
    );
    await deleteDirectory(profile);
    profile.createSync(recursive: true);
    final log = logFile.openWrite();
    final watcher = OutputWatcher(
      MeasurementRecorder(measurement),
      log,
      settings.silenceLimit,
    );
    final browser = await Process.start(chrome, [
      '--headless=new',
      '--remote-debugging-port=0',
      '--user-data-dir=${profile.path}',
      '--no-first-run',
      '--no-default-browser-check',
      // A page that is not in front would otherwise be slowed down.
      '--disable-background-timer-throttling',
      '--disable-renderer-backgrounding',
      '--disable-backgrounding-occluded-windows',
      '--window-size=1920,1080',
      // So that the application can collect its garbage, then read its heap
      // to the byte, before it frees the workbook.
      '--js-flags=--expose-gc',
      '--enable-precise-memory-info',
      'about:blank',
    ]);
    // Chrome writes much that is not about the page.
    unawaited(browser.stdout.drain<void>());
    unawaited(browser.stderr.drain<void>());
    DevToolsPage? page;
    try {
      page = await DevToolsPage.connect(await _debuggingPort(profile));
      page.on('Runtime.consoleAPICalled', (params) {
        final arguments = params['args']! as List<Object?>;
        watcher.line(
          [
            for (final argument in arguments.cast<Map<String, Object?>>())
              argument['value'] ?? argument['description'] ?? '',
          ].join(' '),
        );
      });
      page.on('Runtime.exceptionThrown', (params) {
        final details = jsonEncode(params['exceptionDetails']);
        watcher.line(
          'EXCEPTION ${details.length > 2000 ? details.substring(0, 2000) : details}',
        );
      });
      await page.send('Runtime.enable');
      await page.send('Page.enable');
      await page.send('Page.bringToFront');
      await page.send('Page.navigate', {
        'url': server.address
            .replace(queryParameters: settings.parameters)
            .toString(),
      });
      await watcher.untilFinished();
    } catch (error) {
      measurement.failure ??= 'Pilotage de Chrome : $error';
      log.writeln('ERREUR DU PILOTE $error');
    } finally {
      await page?.close().timeout(const Duration(seconds: 2), onTimeout: () {});
      browser.kill(ProcessSignal.sigkill);
      await browser.exitCode;
      await log.flush();
      await log.close();
      await deleteDirectory(profile);
    }
  }

  /// Chrome writes the port it chose into the profile.
  Future<int> _debuggingPort(Directory profile) async {
    final file = File('${profile.path}/DevToolsActivePort');
    for (var attempt = 0; attempt < 200; attempt++) {
      if (file.existsSync()) {
        final port = int.tryParse(file.readAsLinesSync().firstOrNull ?? '');
        if (port != null) return port;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('Chrome n\'a pas ouvert son port de débogage.');
  }
}
