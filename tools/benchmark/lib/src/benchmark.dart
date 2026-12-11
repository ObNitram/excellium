import 'dart:io';

import 'checkouts.dart';
import 'results.dart';
import 'runs.dart';
import 'shell.dart';
import 'web_runs.dart';

enum DesktopDisplayChoice {
  /// A virtual KWin when the machine has one, a window otherwise.
  auto,
  virtual,
  session,
}

final class BenchmarkPlan {
  const BenchmarkPlan({
    required this.versionSpecifications,
    required this.sizes,
    required this.platforms,
    required this.runs,
    required this.skipped,
    required this.only,
    required this.longestOperation,
    required this.workDirectory,
    required this.outputDirectory,
    required this.display,
    required this.remote,
    this.chrome,
  });

  /// `[label=]ref`, the reference first.
  final List<String> versionSpecifications;
  final List<int> sizes;

  /// `desktop` and `web`.
  final List<String> platforms;
  final int runs;
  final Set<String> skipped;
  final Set<String> only;
  final Duration longestOperation;

  /// Where the versions are extracted and built, kept from one run to the
  /// next.
  final Directory workDirectory;

  /// Where `results.json`, the logs and the report go.
  final Directory outputDirectory;
  final DesktopDisplayChoice display;
  final String remote;
  final String? chrome;
}

/// Builds every version, then measures them platform by platform and size by
/// size. At each size, the versions run one after the other, in an order that
/// alternates from one run to the next: a machine that slows down for a while
/// then weighs on all of them.
Future<BenchmarkResults> runBenchmark(BenchmarkPlan plan, Logger log) async {
  final repository = await Repository.ofThisTool();
  final versions = [
    for (final specification in plan.versionSpecifications)
      await repository.resolve(specification, plan.remote),
  ];
  final labels = {for (final version in versions) version.label};
  if (labels.length != versions.length) {
    throw ArgumentError('Deux versions portent le même nom.');
  }
  for (final version in versions) {
    log('${version.label} : ${version.shortCommit} ${version.subject}');
  }

  final flutter = await flutterVersion();
  final targets = [
    for (final platform in plan.platforms)
      platform == 'web' ? BuildTarget.web : BuildTarget.desktop,
  ];
  final checkouts = <String, Checkout>{};
  for (final version in versions) {
    final checkout = await Checkout.prepare(
      repository,
      version,
      plan.workDirectory,
      log,
    );
    for (final target in targets) {
      await checkout.build(target, repository.entryPointSources, flutter, log);
    }
    checkouts[version.label] = checkout;
  }

  final output = plan.outputDirectory..createSync(recursive: true);
  final logs = Directory('${output.path}/logs')..createSync();
  final scratch = Directory('${plan.workDirectory.path}/scratch')
    ..createSync(recursive: true);
  final resultsFile = File('${output.path}/results.json');
  final results = BenchmarkResults(
    startedAt: DateTime.now(),
    host: HostDescription.current(),
    flutterVersion: flutter,
    versions: versions,
    sizes: plan.sizes,
    platforms: [for (final target in targets) target.name],
    runs: plan.runs,
  );

  Future<void> measureAll(
    BuildTarget target,
    Future<void> Function(
      Checkout checkout,
      RunSettings settings,
      Measurement measurement,
      File logFile,
    )
    measure,
  ) async {
    for (final size in plan.sizes) {
      final settings = RunSettings(
        rowCount: size,
        skipped: plan.skipped,
        only: plan.only,
        longestOperation: plan.longestOperation,
      );
      for (var run = 1; run <= plan.runs; run++) {
        final order = run.isOdd ? versions : versions.reversed;
        for (final version in order) {
          final logName =
              '${target.name}-${_fileNameOf(version.label)}-$size-$run.log';
          final measurement = Measurement(
            version: version.label,
            platform: target.name,
            rowCount: size,
            run: run,
            logFile: 'logs/$logName',
          );
          final started = DateTime.now();
          log(
            '${target.name} ${version.label} ${_rows(size)} lignes, '
            'passe $run/${plan.runs}…',
          );
          try {
            await measure(
              checkouts[version.label]!,
              settings,
              measurement,
              File('${logs.path}/$logName'),
            );
          } catch (error) {
            measurement.failure ??= '$error';
          }
          results.measurements.add(measurement);
          results.save(resultsFile);
          log('  ${_summary(measurement, DateTime.now().difference(started))}');
        }
      }
    }
  }

  for (final target in targets) {
    if (target == BuildTarget.web) {
      final chrome = findChrome(plan.chrome);
      results.browserVersion = await chromeVersion(chrome);
      final servers = {
        for (final version in versions)
          version.label: await WebBuildServer.start(
            checkouts[version.label]!.webBuild,
          ),
      };
      final runner = WebRunner(chrome);
      try {
        await measureAll(target, (checkout, settings, measurement, logFile) {
          return runner.run(
            servers[checkout.version.label]!,
            settings,
            measurement,
            logFile,
            scratch,
          );
        });
      } finally {
        for (final server in servers.values) {
          await server.stop();
        }
      }
    } else {
      final display = await _startDisplay(plan.display, target, logs, log);
      results.desktopDisplay = display == null ? 'session' : 'virtual';
      final runner = DesktopRunner(target, display: display);
      try {
        await measureAll(target, (checkout, settings, measurement, logFile) {
          return runner.run(checkout, settings, measurement, logFile, scratch);
        });
      } finally {
        await display?.stop();
      }
    }
    results.save(resultsFile);
  }
  await deleteDirectory(scratch);
  return results;
}

Future<LinuxVirtualDisplay?> _startDisplay(
  DesktopDisplayChoice choice,
  BuildTarget target,
  Directory logs,
  Logger log,
) async {
  if (target != BuildTarget.linux) return null;
  switch (choice) {
    case DesktopDisplayChoice.session:
      return null;
    case DesktopDisplayChoice.virtual:
      if (!LinuxVirtualDisplay.isAvailable) {
        throw StateError(
          'Un bureau virtuel demande kwin_wayland et dbus-run-session.',
        );
      }
    case DesktopDisplayChoice.auto:
      if (!LinuxVirtualDisplay.isAvailable) {
        log(
          'Pas de kwin_wayland : l\'application s\'ouvre dans une fenêtre de '
          'la session, qui doit rester visible pendant la mesure.',
        );
        return null;
      }
  }
  log('Bureau virtuel : KWin sans écran, 1920 × 1080');
  return LinuxVirtualDisplay.start(File('${logs.path}/kwin.log'));
}

String _fileNameOf(String label) =>
    label.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');

String _rows(int count) => count.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ' ',
);

String _summary(Measurement measurement, Duration elapsed) {
  final results = measurement.operations.values;
  final measured = results.where((result) => result.totalMilliseconds != null);
  final errors = results.where((result) => result.error != null).length;
  final givenUp = results
      .where((result) => result.givenUpAfterMilliseconds != null)
      .length;
  return [
    '${measured.length} opérations mesurées',
    if (errors > 0) '$errors en erreur',
    if (givenUp > 0) '$givenUp abandonnée',
    if (measurement.framesDrawn == false) 'images non dessinées',
    if (measurement.failure case final failure?)
      'échec : ${failure.split('\n').first}',
    'en ${elapsed.inMinutes} min ${elapsed.inSeconds % 60} s',
  ].join(', ');
}
