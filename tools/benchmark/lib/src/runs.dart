import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'checkouts.dart';
import 'results.dart';
import 'shell.dart';

/// What the measured application is told to do, the same on every platform.
final class RunSettings {
  const RunSettings({
    required this.rowCount,
    required this.skipped,
    required this.only,
    required this.longestOperation,
  });

  final int rowCount;
  final Set<String> skipped;

  /// Empty for every operation.
  final Set<String> only;

  /// The application gives up an operation that lasts longer, and skips the
  /// ones after it.
  final Duration longestOperation;

  /// Without a line from the application for that long, it is considered
  /// stuck.
  Duration get silenceLimit => longestOperation + const Duration(minutes: 3);

  Map<String, String> get parameters => {
    'rows': '$rowCount',
    if (skipped.isNotEmpty) 'skip': skipped.join(','),
    if (only.isNotEmpty) 'only': only.join(','),
    'timeout_seconds': '${longestOperation.inSeconds}',
  };
}

/// Feeds the lines of an application to [recorder] and [log] until it prints
/// its last one, stops, or stays silent too long.
final class OutputWatcher {
  OutputWatcher(this.recorder, this.log, this.silenceLimit);

  final MeasurementRecorder recorder;
  final IOSink log;
  final Duration silenceLimit;
  DateTime _lastLine = DateTime.now();
  bool _ended = false;

  void line(String text) {
    _lastLine = DateTime.now();
    log.writeln(text);
    recorder.record(text);
  }

  void end() => _ended = true;

  Future<void> untilFinished() async {
    while (!recorder.measurement.finished && !_ended) {
      if (DateTime.now().difference(_lastLine) > silenceLimit) {
        recorder.measurement.failure ??=
            'Aucune sortie de l\'application pendant '
            '${silenceLimit.inMinutes} minutes : mesure abandonnée.';
        log.writeln('ABANDON : ${recorder.measurement.failure}');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!recorder.measurement.finished) {
      recorder.measurement.failure ??=
          'L\'application s\'est arrêtée avant la fin de la mesure.';
    }
  }
}

/// A KWin of its own on Linux, drawing into memory: the application is
/// measured without a window in the session of the user, and with nothing
/// covering it.
final class LinuxVirtualDisplay {
  LinuxVirtualDisplay._(this._session, this._compositorPid, this._runtime);

  static const _socketName = 'excellium-benchmark';

  final Process _session;
  final int _compositorPid;
  final Directory _runtime;

  static bool get isAvailable =>
      Platform.isLinux &&
      findInPath('kwin_wayland') != null &&
      findInPath('dbus-run-session') != null;

  static Future<LinuxVirtualDisplay> start(File logFile) async {
    // The path of a Wayland socket must stay under 108 bytes: the runtime
    // folder of the session is short, a temporary folder may not be.
    final base = Platform.environment['XDG_RUNTIME_DIR'] ?? '/tmp';
    final runtime = Directory('$base/excellium-benchmark-$pid')
      ..createSync(recursive: true);
    await runChecked('chmod', ['700', runtime.path]);
    // A D-Bus session of its own, so that this KWin does not take the names
    // of the one of the user. The shell gives the pid of KWin, which it
    // becomes.
    final session = await Process.start(
      'dbus-run-session',
      [
        '--',
        'sh',
        '-c',
        r'echo "$$"; exec kwin_wayland --virtual --width 1920 --height 1080 '
            '--no-lockscreen --socket $_socketName',
      ],
      environment: {'XDG_RUNTIME_DIR': runtime.path},
    );
    final log = logFile.openWrite();
    final firstLine = Completer<String>();
    session.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (!firstLine.isCompleted) {
            firstLine.complete(line);
          } else {
            log.writeln(line);
          }
        });
    session.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(log.writeln);
    final compositorPid = int.parse(
      (await firstLine.future.timeout(const Duration(seconds: 10))).trim(),
    );
    final display = LinuxVirtualDisplay._(session, compositorPid, runtime);
    final socket = File('${runtime.path}/$_socketName');
    for (var attempt = 0; attempt < 100; attempt++) {
      if (socket.existsSync()) return display;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await display.stop();
    throw StateError(
      'Le KWin virtuel n\'a pas ouvert son socket (voir ${logFile.path}).',
    );
  }

  /// [environment] with the application sent to this display alone.
  Map<String, String> showIn(Map<String, String> environment) => {
    ...environment,
    // An absolute path: the application keeps the runtime folder of the
    // session for everything else.
    'WAYLAND_DISPLAY': '${_runtime.path}/$_socketName',
    'GDK_BACKEND': 'wayland',
  }..remove('DISPLAY');

  Future<void> stop() async {
    Process.killPid(_compositorPid, ProcessSignal.sigterm);
    final stopped = await _session.exitCode
        .then((_) => true)
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!stopped) {
      Process.killPid(_compositorPid, ProcessSignal.sigkill);
      await stopProcess(_session);
    }
    await deleteDirectory(_runtime);
  }
}

/// Runs the desktop application built for [target], on the machine the tool
/// runs on.
final class DesktopRunner {
  DesktopRunner(this.target, {this.display});

  final BuildTarget target;

  /// Null for a window in the session of the user.
  final LinuxVirtualDisplay? display;

  Future<void> run(
    Checkout checkout,
    RunSettings settings,
    Measurement measurement,
    File logFile,
    Directory scratch,
  ) async {
    final executable = checkout.desktopExecutable(target);
    final data = Directory(
      '${scratch.path}/data-${measurement.version}-${measurement.rowCount}'
      '-${measurement.run}',
    );
    var environment = <String, String>{
      ...Platform.environment,
      for (final MapEntry(:key, :value) in settings.parameters.entries)
        'EXCELLIUM_BENCHMARK_${key.toUpperCase()}': value,
    };
    if (target == BuildTarget.linux) {
      // The database goes there, away from the workbooks of the user.
      data.createSync(recursive: true);
      environment['XDG_DATA_HOME'] = data.path;
      if (display case final display?) {
        environment = display.showIn(environment);
      }
    }
    final log = logFile.openWrite();
    final watcher = OutputWatcher(
      MeasurementRecorder(measurement),
      log,
      settings.silenceLimit,
    );
    final process = await Process.start(
      executable.path,
      const [],
      environment: environment,
      includeParentEnvironment: false,
      workingDirectory: executable.parent.path,
    );
    for (final stream in [process.stdout, process.stderr]) {
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(watcher.line);
    }
    unawaited(process.exitCode.then((_) => watcher.end()));
    await watcher.untilFinished();
    await stopProcess(process);
    await log.flush();
    await log.close();
    await deleteDirectory(data);
    if (target == BuildTarget.macos) _removeMacOSDatabases(executable);
  }

  /// The application deletes its database at the end of a run, but not after
  /// an operation it gave up, nor when it is stopped: whatever it left goes
  /// here. Its databases are named `benchmark-…`; those of the user never
  /// are.
  void _removeMacOSDatabases(File executable) {
    final informationList = File('${executable.parent.parent.path}/Info.plist');
    if (!informationList.existsSync()) return;
    final identifier = RegExp(
      r'<key>CFBundleIdentifier</key>\s*<string>([^<]+)</string>',
    ).firstMatch(informationList.readAsStringSync())?[1];
    final home = Platform.environment['HOME'];
    if (identifier == null || home == null) return;
    for (final folder in [
      '$home/Library/Containers/$identifier/Data/Library/Application Support/'
          '$identifier',
      '$home/Library/Application Support/$identifier',
    ]) {
      final directory = Directory(folder);
      if (!directory.existsSync()) continue;
      for (final file in directory.listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (name.startsWith('benchmark-') && name.contains('.sqlite')) {
          file.deleteSync();
        }
      }
    }
  }
}
