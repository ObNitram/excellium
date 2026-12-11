import 'dart:convert';
import 'dart:io';

import 'results.dart';
import 'shell.dart';

/// The git repository the versions come from.
final class Repository {
  Repository(this.root);

  /// The repository that holds this tool.
  static Future<Repository> ofThisTool() async {
    final toolDirectory = File.fromUri(Platform.script).parent.path;
    final root = await runChecked('git', [
      'rev-parse',
      '--show-toplevel',
    ], workingDirectory: toolDirectory);
    return Repository(Directory(root.trim()));
  }

  final Directory root;

  Directory get entryPointSources =>
      Directory('${root.path}/tools/benchmark/app_entry');

  Future<String> _git(List<String> arguments) async =>
      (await runChecked('git', arguments, workingDirectory: root.path)).trim();

  /// [specification] is `[label=]ref`, where ref is anything git knows, or
  /// `pr/<number>` for the head of a pull request of [remote].
  Future<MeasuredVersion> resolve(String specification, String remote) async {
    final separator = specification.indexOf('=');
    final ref = separator < 0
        ? specification
        : specification.substring(separator + 1);
    final label = separator < 0 ? ref : specification.substring(0, separator);
    final String commit;
    String? pullRequestTitle;
    if (RegExp(r'^pr/(\d+)$').firstMatch(ref) case final match?) {
      await _git(['fetch', '--quiet', remote, 'pull/${match[1]}/head']);
      commit = await _git(['rev-parse', 'FETCH_HEAD']);
      pullRequestTitle = await _pullRequestTitle(match[1]!);
    } else {
      commit = await _git(['rev-parse', '--verify', '$ref^{commit}']);
    }
    final description = await _git(['log', '-1', '--format=%s%n%cI', commit]);
    final [subject, committedAt] = description.split('\n');
    return MeasuredVersion(
      label: label,
      ref: ref,
      commit: commit,
      subject: pullRequestTitle ?? subject,
      committedAt: committedAt,
    );
  }

  /// Says more of the version than its last commit does; needs `gh`, and
  /// does without it.
  Future<String?> _pullRequestTitle(String number) async {
    if (findInPath('gh') == null) return null;
    try {
      final title = await runChecked('gh', [
        'pr',
        'view',
        number,
        '--json',
        'title',
        '--jq',
        '.title',
      ], workingDirectory: root.path);
      return title.trim().isEmpty ? null : title.trim();
    } on ProcessFailure {
      return null;
    }
  }

  /// The files of [commit], without their history: `git archive` leaves the
  /// repository untouched, unlike a worktree.
  Future<void> extract(String commit, Directory destination) async {
    destination.createSync(recursive: true);
    final archive = File('${destination.path}.tar');
    await _git(['archive', '--format=tar', '-o', archive.path, commit]);
    try {
      await runChecked('tar', ['-xf', archive.path, '-C', destination.path]);
    } finally {
      archive.deleteSync();
    }
  }
}

enum BuildTarget {
  linux,
  macos,
  web;

  /// The desktop of the machine the tool runs on.
  static BuildTarget get desktop {
    if (Platform.isLinux) return linux;
    if (Platform.isMacOS) return macos;
    throw UnsupportedError(
      'Le bureau mesurable est Linux ou macOS, pas '
      '${Platform.operatingSystem}.',
    );
  }
}

/// A version of the application, extracted in the working folder of the tool
/// with the measured entry point, and built from it.
final class Checkout {
  Checkout(this.version, this.directory);

  static const _entryPoint = 'tool/benchmark/operations_benchmark.dart';
  static const _readyMarker = '.benchmark-ready';

  final MeasuredVersion version;
  final Directory directory;

  Directory get app => Directory('${directory.path}/app');

  /// Extracts the version once, and gets its packages.
  static Future<Checkout> prepare(
    Repository repository,
    MeasuredVersion version,
    Directory workDirectory,
    Logger log,
  ) async {
    final directory = Directory(
      '${workDirectory.path}/checkouts/${version.commit}',
    );
    final checkout = Checkout(version, directory);
    if (!File('${directory.path}/$_readyMarker').existsSync()) {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      log('${version.label} : extraction de ${version.shortCommit}');
      await repository.extract(version.commit, directory);
      if (!File('${checkout.app.path}/tool/large_workbook.dart').existsSync()) {
        throw StateError(
          '${version.label} (${version.shortCommit}) n\'a pas '
          'app/tool/large_workbook.dart, dont la mesure tire son classeur.',
        );
      }
      log('${version.label} : flutter pub get');
      try {
        await runChecked('flutter', [
          'pub',
          'get',
          '--offline',
        ], workingDirectory: directory.path);
      } on ProcessFailure {
        await runChecked('flutter', [
          'pub',
          'get',
        ], workingDirectory: directory.path);
      }
      File('${directory.path}/$_readyMarker').writeAsStringSync('');
    }
    return checkout;
  }

  /// Builds [target] in profile mode, unless the build already there was made
  /// from the same entry point with the same Flutter.
  Future<void> build(
    BuildTarget target,
    Directory entryPointSources,
    String flutterVersion,
    Logger log,
  ) async {
    final destination = Directory('${app.path}/tool/benchmark');
    destination.createSync(recursive: true);
    final stamp = StringBuffer('Flutter $flutterVersion\n');
    final sources =
        entryPointSources
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final source in sources) {
      final name = source.uri.pathSegments.last;
      final content = source.readAsStringSync();
      File('${destination.path}/$name').writeAsStringSync(content);
      stamp.write('== $name\n$content');
    }
    final stampFile = File('${app.path}/build/benchmark-${target.name}.stamp');
    if (stampFile.existsSync() &&
        stampFile.readAsStringSync() == '$stamp' &&
        _builtApplication(target) != null) {
      log('${version.label} : ${target.name} déjà compilé');
      return;
    }
    log('${version.label} : compilation ${target.name} en mode profile');
    final logFile = File('${directory.path}/build-${target.name}.log');
    await runChecked(
      'flutter',
      [
        'build',
        target.name,
        '--profile',
        '-t',
        _entryPoint,
        if (target == BuildTarget.web) '--no-web-resources-cdn',
      ],
      workingDirectory: app.path,
      logFile: logFile,
    );
    if (_builtApplication(target) == null) {
      throw StateError(
        'La compilation ${target.name} de ${version.label} n\'a rien '
        'produit (voir ${logFile.path}).',
      );
    }
    stampFile.writeAsStringSync('$stamp');
  }

  /// The executable of a desktop build.
  File desktopExecutable(BuildTarget target) => _builtApplication(target)!;

  Directory get webBuild => Directory('${app.path}/build/web');

  File? _builtApplication(BuildTarget target) {
    switch (target) {
      case BuildTarget.linux:
        final builds = Directory('${app.path}/build/linux');
        if (!builds.existsSync()) return null;
        for (final architecture in builds.listSync().whereType<Directory>()) {
          final bundle = Directory('${architecture.path}/profile/bundle');
          if (!bundle.existsSync()) continue;
          for (final file in bundle.listSync().whereType<File>()) {
            if (file.statSync().mode & 0x49 != 0) return file;
          }
        }
        return null;
      case BuildTarget.macos:
        final products = Directory(
          '${app.path}/build/macos/Build/Products/Profile',
        );
        if (!products.existsSync()) return null;
        for (final bundle in products.listSync().whereType<Directory>()) {
          if (!bundle.path.endsWith('.app')) continue;
          final executables = Directory('${bundle.path}/Contents/MacOS');
          if (!executables.existsSync()) continue;
          for (final file in executables.listSync().whereType<File>()) {
            return file;
          }
        }
        return null;
      case BuildTarget.web:
        final index = File('${webBuild.path}/main.dart.js');
        return index.existsSync() ? index : null;
    }
  }
}

/// `flutter --version`, in one line.
Future<String> flutterVersion() async {
  final machine = jsonDecode(
    await runChecked('flutter', ['--version', '--machine']),
  ) as Map<String, Object?>;
  return '${machine['frameworkVersion']} '
      '(Dart ${machine['dartSdkVersion']})';
}
