import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:excellium_benchmark/src/benchmark.dart';
import 'package:excellium_benchmark/src/report.dart';
import 'package:excellium_benchmark/src/results.dart';
import 'package:excellium_benchmark/src/shell.dart';

Future<void> main(List<String> arguments) async {
  final runner =
      CommandRunner<void>(
          'benchmark',
          'Mesure la durée des opérations de base d\'Excellium dans une ou '
              'plusieurs versions, et en écrit le rapport.',
        )
        ..addCommand(_RunCommand())
        ..addCommand(_ReportCommand())
        ..addCommand(_CleanCommand());
  try {
    await runner.run(arguments);
  } on UsageException catch (error) {
    stderr.writeln(error);
    exitCode = 64;
  } on Object catch (error) {
    stderr.writeln('Erreur : $error');
    exitCode = 1;
  }
}

void _log(String message) {
  final now = DateTime.now();
  final time = [
    now.hour,
    now.minute,
    now.second,
  ].map((part) => part.toString().padLeft(2, '0')).join(':');
  stdout.writeln('[$time] $message');
}

Directory get _defaultWorkDirectory =>
    Directory('${Directory.systemTemp.path}/excellium-benchmark');

String _timestamp(DateTime moment) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${moment.year}-${two(moment.month)}-${two(moment.day)}-'
      '${two(moment.hour)}${two(moment.minute)}${two(moment.second)}';
}

Set<String> _names(String? commaSeparated) => {
  for (final name in (commaSeparated ?? '').split(','))
    if (name.trim().isNotEmpty) name.trim(),
};

void _writeReport(
  BenchmarkResults results,
  File destination, {
  String? title,
  File? findings,
}) {
  destination.parent.createSync(recursive: true);
  destination.writeAsStringSync(
    buildReport(results, title: title, findings: findings?.readAsStringSync()),
  );
  _log('Rapport : ${destination.path}');
}

final class _RunCommand extends Command<void> {
  _RunCommand() {
    argParser
      ..addMultiOption(
        'version',
        abbr: 'v',
        help:
            'Version à mesurer, sous la forme [nom=]référence : une branche, '
            'un commit, une étiquette, ou pr/<numéro> pour la tête d\'une '
            'pull request. La première est la référence des comparaisons.',
        valueHelp: 'nom=référence',
        splitCommas: false,
      )
      ..addOption(
        'sizes',
        help: 'Nombres de lignes de la grande feuille.',
        defaultsTo: '1000,10000,50000,100000',
      )
      ..addOption(
        'platforms',
        help:
            'desktop (l\'application Linux ou macOS de la machine) et web '
            '(Chrome sans fenêtre).',
        defaultsTo: 'desktop,web',
      )
      ..addOption(
        'runs',
        help:
            'Passes par version, taille et plateforme ; le rapport donne '
            'leur médiane.',
        defaultsTo: '1',
      )
      ..addOption('only', help: 'Ne mesurer que ces opérations (identifiants).')
      ..addOption('skip', help: 'Ne pas mesurer ces opérations (identifiants).')
      ..addOption(
        'timeout-minutes',
        help: 'Une opération plus longue est abandonnée, avec les suivantes.',
        defaultsTo: '5',
      )
      ..addOption(
        'display',
        help: 'Linux : où montrer l\'application de bureau.',
        allowed: ['auto', 'virtual', 'session'],
        allowedHelp: {
          'auto': 'un KWin virtuel s\'il est installé, sinon une fenêtre',
          'virtual': 'un KWin virtuel sans écran',
          'session': 'une fenêtre de la session, qui doit rester visible',
        },
        defaultsTo: 'auto',
      )
      ..addOption(
        'work-dir',
        help:
            'Où extraire et compiler les versions ; gardé d\'une mesure à '
            'l\'autre pour ne pas tout recompiler.',
        defaultsTo: _defaultWorkDirectory.path,
      )
      ..addOption(
        'output',
        help:
            'Où écrire results.json et les journaux '
            '(par défaut <work-dir>/runs/<date>).',
      )
      ..addOption(
        'report',
        help: 'Le rapport HTML (par défaut <output>/report.html).',
      )
      ..addOption('title', help: 'Le titre du rapport.')
      ..addOption(
        'findings',
        help: 'Un fragment HTML ajouté au rapport sous « Ce qui ressort ».',
      )
      ..addOption(
        'remote',
        help: 'Le dépôt distant des pull requests.',
        defaultsTo: 'origin',
      )
      ..addOption(
        'chrome',
        help:
            'Le chemin de Chrome (par défaut CHROME_EXECUTABLE, puis les '
            'emplacements habituels).',
      );
  }

  @override
  String get name => 'run';

  @override
  String get description =>
      'Compile les versions en mode profile, les mesure, puis écrit le '
      'rapport.';

  @override
  Future<void> run() async {
    final arguments = argResults!;
    final versions = arguments.multiOption('version');
    if (versions.isEmpty) usageException('Donnez au moins une --version.');
    final platforms = arguments.option('platforms')!.split(',');
    for (final platform in platforms) {
      if (platform != 'desktop' && platform != 'web') {
        usageException('Plateforme inconnue : $platform.');
      }
    }
    final workDirectory = Directory(arguments.option('work-dir')!).absolute;
    final output = Directory(
      arguments.option('output') ??
          '${workDirectory.path}/runs/${_timestamp(DateTime.now())}',
    ).absolute;
    final plan = BenchmarkPlan(
      versionSpecifications: versions,
      sizes: [
        for (final size in arguments.option('sizes')!.split(','))
          int.parse(size.trim()),
      ],
      platforms: platforms,
      runs: int.parse(arguments.option('runs')!),
      skipped: _names(arguments.option('skip')),
      only: _names(arguments.option('only')),
      longestOperation: Duration(
        minutes: int.parse(arguments.option('timeout-minutes')!),
      ),
      workDirectory: workDirectory,
      outputDirectory: output,
      display: DesktopDisplayChoice.values.byName(arguments.option('display')!),
      remote: arguments.option('remote')!,
      chrome: arguments.option('chrome'),
    );
    final results = await runBenchmark(plan, _log);
    _log('Résultats : ${output.path}/results.json');
    _writeReport(
      results,
      File(arguments.option('report') ?? '${output.path}/report.html'),
      title: arguments.option('title'),
      findings: switch (arguments.option('findings')) {
        final path? => File(path),
        null => null,
      },
    );
  }
}

final class _ReportCommand extends Command<void> {
  _ReportCommand() {
    argParser
      ..addOption(
        'output',
        abbr: 'o',
        help: 'Le rapport HTML à écrire.',
        mandatory: true,
      )
      ..addOption('title', help: 'Le titre du rapport.')
      ..addOption(
        'findings',
        help: 'Un fragment HTML ajouté au rapport sous « Ce qui ressort ».',
      );
  }

  @override
  String get name => 'report';

  @override
  String get description =>
      'Écrit le rapport d\'un ou plusieurs results.json (par exemple une '
      'taille mesurée à nouveau) ; leurs mesures comptent comme des passes.';

  @override
  String get invocation =>
      '${runner!.executableName} report '
      '<results.json>... --output <rapport.html>';

  @override
  void run() {
    final arguments = argResults!;
    if (arguments.rest.isEmpty) usageException('Donnez un results.json.');
    final results = mergeResults([
      for (final path in arguments.rest) BenchmarkResults.load(File(path)),
    ]);
    _writeReport(
      results,
      File(arguments.option('output')!),
      title: arguments.option('title'),
      findings: switch (arguments.option('findings')) {
        final path? => File(path),
        null => null,
      },
    );
  }
}

final class _CleanCommand extends Command<void> {
  _CleanCommand() {
    argParser.addOption(
      'work-dir',
      help: 'Le dossier de travail à effacer.',
      defaultsTo: _defaultWorkDirectory.path,
    );
  }

  @override
  String get name => 'clean';

  @override
  String get description =>
      'Efface les versions extraites et compilées, et les mesures du dossier '
      'de travail.';

  @override
  Future<void> run() async {
    final directory = Directory(argResults!.option('work-dir')!);
    await deleteDirectory(directory);
    _log('Effacé : ${directory.path}');
  }
}
