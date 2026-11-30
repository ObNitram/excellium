import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Télécharge dans `web/` les deux fichiers dont Drift a besoin dans un
/// navigateur, aux versions inscrites dans `pubspec.lock` :
///
/// - `sqlite3.wasm` : SQLite compilé en WebAssembly ;
/// - `drift_worker.js` : le script qui tient la base ouverte pour tous les
///   onglets de l'application.
///
/// À relancer après un changement de version de `drift` ou de `sqlite3` ;
/// `test/web_storage_test.dart` échoue tant que ce n'est pas fait.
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

/// Un fichier publié avec chaque version d'un paquet, à copier dans `web/`.
final class WebStorageFile {
  const WebStorageFile(
    this.name, {
    required this.package,
    required this.repository,
    this.header = const [],
  });

  /// Nom du fichier dans `web/`, celui que donne `lib/bootstrap/storage.dart`.
  final String name;

  /// Paquet dont la version décide du fichier à prendre.
  final String package;

  /// Dépôt GitHub qui publie le fichier, sous l'étiquette `paquet-version`.
  final String repository;

  /// Premiers octets attendus, quand le format en impose.
  final List<int> header;

  Uri url(String version) => Uri.https(
    'github.com',
    '/$repository/releases/download/$package-$version/$name',
  );

  /// Écarte une page d'erreur enregistrée à la place du fichier.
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
    // « \0asm » : début de tout module WebAssembly.
    header: [0x00, 0x61, 0x73, 0x6d],
  ),
  WebStorageFile(
    'drift_worker.js',
    package: 'drift',
    repository: 'simolus3/drift',
  ),
];

/// Versions pour lesquelles les fichiers de `web/` ont été téléchargés.
const versionsPath = 'tool/web_storage.json';

/// Versions de `drift` et de `sqlite3` retenues par `pubspec.lock`.
///
/// Le fichier est celui de l'espace de travail, un dossier au-dessus de
/// l'application.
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
