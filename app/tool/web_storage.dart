import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Downloads into `web/` the two files Drift needs in a browser, in the
/// versions written in `pubspec.lock`:
///
/// - `sqlite3.wasm`: SQLite compiled to WebAssembly;
/// - `drift_worker.js`: the script that keeps the database open for all the
///   tabs of the application.
///
/// Must be run again after changing the version of `drift` or `sqlite3`;
/// `test/web_storage_test.dart` fails until then.
///
/// ```bash
/// cd app && dart run tool/web_storage.dart
/// ```
Future<void> main() async {
  final versions = lockedVersions();
  final client = HttpClient();
  try {
    for (final file in webStorageFiles) {
      final url = file.url(versions[file.package]!);
      stdout.writeln('${file.name} ← $url');
      final bytes = await _download(client, url);
      if (!file.looksValid(bytes)) {
        throw StateError('$url : ce n\'est pas le fichier attendu.');
      }
      File('web/${file.name}').writeAsBytesSync(bytes);
    }
  } finally {
    client.close();
  }
  File(versionsPath).writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(versions)}\n',
  );
}

/// A file published with each version of a package, to be copied into `web/`.
final class WebStorageFile {
  const WebStorageFile(
    this.name, {
    required this.package,
    required this.repository,
    this.header = const [],
  });

  /// File name inside `web/`, the one given by `lib/bootstrap/storage.dart`.
  final String name;

  /// The package whose version decides which file to take.
  final String package;

  /// The GitHub repository that publishes the file, under the `package-version`
  /// tag.
  final String repository;

  /// First expected bytes, when the format requires some.
  final List<int> header;

  Uri url(String version) => Uri.https(
    'github.com',
    '/$repository/releases/download/$package-$version/$name',
  );

  /// Rules out an error page saved in place of the file.
  bool looksValid(List<int> bytes) {
    if (bytes.length < 1024) return false;
    for (var i = 0; i < header.length; i++) {
      if (bytes[i] != header[i]) return false;
    }
    return true;
  }
}

const webStorageFiles = [
  WebStorageFile(
    'sqlite3.wasm',
    package: 'sqlite3',
    repository: 'simolus3/sqlite3.dart',
    // "\0asm": the start of every WebAssembly module.
    header: [0x00, 0x61, 0x73, 0x6d],
  ),
  WebStorageFile(
    'drift_worker.js',
    package: 'drift',
    repository: 'simolus3/drift',
  ),
];

/// Versions for which the files of `web/` were downloaded.
const versionsPath = 'tool/web_storage.json';

/// Versions of `drift` and `sqlite3` kept by `pubspec.lock`.
///
/// It is that of the workspace, one folder above the application.
Map<String, String> lockedVersions() {
  final lock = File('../pubspec.lock').readAsStringSync();
  return {
    for (final file in webStorageFiles)
      file.package: _lockedVersion(lock, file.package),
  };
}

String _lockedVersion(String lock, String package) {
  final match = RegExp(
    '^  ${RegExp.escape(package)}:\n(?:    .*\n)*?    version: "([^"]+)"',
    multiLine: true,
  ).firstMatch(lock);
  if (match == null) {
    throw StateError('$package est absent de pubspec.lock.');
  }
  return match.group(1)!;
}

Future<List<int>> _download(HttpClient client, Uri url) async {
  final request = await client.getUrl(url);
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) {
    await response.drain<void>();
    throw HttpException('réponse ${response.statusCode}', uri: url);
  }
  final bytes = BytesBuilder(copy: false);
  await response.forEach(bytes.add);
  return bytes.takeBytes();
}
