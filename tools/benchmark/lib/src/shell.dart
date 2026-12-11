import 'dart:convert';
import 'dart:io';

typedef Logger = void Function(String message);

final class ProcessFailure implements Exception {
  ProcessFailure(this.command, this.exitCode, this.output);

  final String command;
  final int exitCode;
  final String output;

  @override
  String toString() {
    final lines = const LineSplitter().convert(output.trim());
    final tail = lines.length > 30 ? lines.sublist(lines.length - 30) : lines;
    return '$command a échoué (code $exitCode) :\n${tail.join('\n')}';
  }
}

/// Runs [executable] to its end, and gives its standard output. Its output,
/// both streams, also goes to [logFile] when given.
Future<String> runChecked(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  File? logFile,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: workingDirectory,
  );
  final standardOutput = result.stdout as String;
  final standardError = result.stderr as String;
  logFile?.writeAsStringSync('$standardOutput\n$standardError');
  if (result.exitCode != 0) {
    throw ProcessFailure(
      '$executable ${arguments.join(' ')}',
      result.exitCode,
      '$standardOutput\n$standardError',
    );
  }
  return standardOutput;
}

/// The path of [command] in `PATH`, if it is there.
String? findInPath(String command) {
  final path = Platform.environment['PATH'] ?? '';
  for (final directory in path.split(':')) {
    if (directory.isEmpty) continue;
    final file = File('$directory/$command');
    if (file.existsSync() && file.statSync().mode & 0x49 != 0) {
      return file.path;
    }
  }
  return null;
}

/// Asks [process] to stop, then forces it after [patience].
Future<void> stopProcess(
  Process process, {
  Duration patience = const Duration(seconds: 5),
}) async {
  process.kill(ProcessSignal.sigterm);
  final stopped = await process.exitCode
      .then((_) => true)
      .timeout(patience, onTimeout: () => false);
  if (!stopped) {
    process.kill(ProcessSignal.sigkill);
    await process.exitCode.timeout(patience, onTimeout: () => -1);
  }
}

/// Deletes [directory], trying again for a while: a browser that was just
/// stopped may still be writing to its profile.
Future<void> deleteDirectory(Directory directory) async {
  for (var attempt = 0; attempt < 10; attempt++) {
    try {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
}
