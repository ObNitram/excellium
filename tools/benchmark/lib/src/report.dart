import 'dart:convert';
import 'dart:math';

import 'results.dart';

/// A version is faster or slower than the reference only past both, and,
/// with several runs, when the runs of one are all below those of the other:
/// below, the difference is within what two runs of the same version give.
const significantRatio = 1.25;

/// A frame takes longer in a Chrome without a window than on the desktop.
int significantMillisecondsOn(String platform) => platform == 'web' ? 100 : 50;

/// The colours of the durations, in seconds, as in the earlier reports.
const _thresholdsInSeconds = [0.5, 1, 2, 5];

/// Merges results files measured separately, for instance a size measured
/// again: the measurements of every file count as runs.
BenchmarkResults mergeResults(List<BenchmarkResults> all) {
  final first = all.first;
  final versions = <String, MeasuredVersion>{};
  final sizes = <int>{};
  final platforms = <String>[];
  for (final results in all) {
    for (final version in results.versions) {
      versions.putIfAbsent(version.label, () => version);
    }
    sizes.addAll(results.sizes);
    for (final platform in results.platforms) {
      if (!platforms.contains(platform)) platforms.add(platform);
    }
  }
  return BenchmarkResults(
    startedAt: first.startedAt,
    host: first.host,
    flutterVersion: first.flutterVersion,
    browserVersion: all
        .map((results) => results.browserVersion)
        .nonNulls
        .firstOrNull,
    desktopDisplay: all
        .map((results) => results.desktopDisplay)
        .nonNulls
        .firstOrNull,
    versions: versions.values.toList(),
    sizes: sizes.toList()..sort(),
    platforms: platforms,
    runs: all.map((results) => results.runs).reduce(max),
    measurements: [for (final results in all) ...results.measurements],
  );
}

/// The report of [results], as a page of its own. [findings], when given, is
/// HTML written by a person about what the measures show.
String buildReport(
  BenchmarkResults results, {
  String? title,
  String? findings,
}) => _Report(results).build(title: title, findings: findings);

enum _Change { faster, similar, slower }

/// What the runs of one operation gave, for one version, platform and size.
final class _Durations {
  _Durations(List<OperationResult> runs)
    : measured = [for (final run in runs) ?run.totalMilliseconds],
      givenUpAfter = runs
          .map((run) => run.givenUpAfterMilliseconds)
          .nonNulls
          .firstOrNull,
      error = runs.map((run) => run.error).nonNulls.firstOrNull,
      longestFreeze = runs
          .map((run) => run.freezeMilliseconds)
          .nonNulls
          .fold<int?>(null, (longest, freeze) => max(longest ?? 0, freeze));

  final List<int> measured;
  final int? givenUpAfter;
  final String? error;
  final int? longestFreeze;

  /// The median of the runs; for an operation given up, how long it had
  /// lasted, which it exceeds.
  int? get milliseconds {
    if (givenUpAfter != null) return givenUpAfter;
    if (measured.isEmpty) return null;
    final sorted = [...measured]..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[middle]
        : ((sorted[middle - 1] + sorted[middle]) / 2).round();
  }

  bool get isLowerBound => givenUpAfter != null;
}

final class _Report {
  _Report(this.results)
    : reference = results.versions.first,
      operations = _catalogOf(results);

  final BenchmarkResults results;
  final MeasuredVersion reference;
  final List<OperationDescription> operations;

  List<MeasuredVersion> get versions => results.versions;
  List<MeasuredVersion> get candidates => versions.skip(1).toList();

  static List<OperationDescription> _catalogOf(BenchmarkResults results) {
    final byId = <String, OperationDescription>{};
    for (final measurement in results.measurements) {
      for (final operation in measurement.catalog) {
        byId.putIfAbsent(operation.id, () => operation);
      }
    }
    final groups = <String>[];
    for (final operation in byId.values) {
      if (!groups.contains(operation.group)) groups.add(operation.group);
    }
    return [
      for (final group in groups)
        ...byId.values.where((operation) => operation.group == group),
    ];
  }

  Iterable<Measurement> _measurementsOf(
    String platform,
    String version,
    int size,
  ) => results.measurements.where(
    (measurement) =>
        measurement.platform == platform &&
        measurement.version == version &&
        measurement.rowCount == size,
  );

  _Durations _durations(
    String platform,
    String version,
    int size,
    String operation,
  ) => _Durations([
    for (final measurement in _measurementsOf(platform, version, size))
      ?measurement.operations[operation],
  ]);

  bool _wasMeasured(String platform, int size) => results.measurements.any(
    (measurement) =>
        measurement.platform == platform && measurement.rowCount == size,
  );

  List<int> _sizesOf(String platform) => [
    for (final size in results.sizes)
      if (_wasMeasured(platform, size)) size,
  ];

  _Change? _compare(String platform, _Durations before, _Durations after) {
    final from = before.milliseconds;
    final to = after.milliseconds;
    if (from == null || to == null) return null;
    final noise = significantMillisecondsOn(platform);
    if (before.isLowerBound && after.isLowerBound) return null;
    if (before.isLowerBound) {
      return to < from - noise ? _Change.faster : null;
    }
    if (after.isLowerBound) {
      return to > from + noise ? _Change.slower : null;
    }
    if ((to - from).abs() < noise) return _Change.similar;
    if (before.measured.length > 1 && after.measured.length > 1) {
      final runsOverlap =
          before.measured.reduce(min) <= after.measured.reduce(max) &&
          after.measured.reduce(min) <= before.measured.reduce(max);
      if (runsOverlap) return _Change.similar;
    }
    if (to >= from * significantRatio) return _Change.slower;
    if (to * significantRatio <= from) return _Change.faster;
    return _Change.similar;
  }

  /// Microseconds per row: the slope of the line fitted over the sizes.
  double? _costPerRow(String platform, String version, String operation) {
    final points = <(int, int)>[];
    for (final size in _sizesOf(platform)) {
      final durations = _durations(platform, version, size, operation);
      final milliseconds = durations.milliseconds;
      if (milliseconds == null || durations.isLowerBound) return null;
      points.add((size, milliseconds));
    }
    if (points.length < 3) return null;
    final meanSize =
        points.map((point) => point.$1).reduce((a, b) => a + b) / points.length;
    final meanDuration =
        points.map((point) => point.$2).reduce((a, b) => a + b) / points.length;
    var covariance = 0.0;
    var variance = 0.0;
    for (final (size, milliseconds) in points) {
      covariance += (size - meanSize) * (milliseconds - meanDuration);
      variance += (size - meanSize) * (size - meanSize);
    }
    if (variance == 0) return null;
    return covariance / variance * 1000;
  }

  String build({String? title, String? findings}) {
    final page = StringBuffer();
    final heading =
        title ??
        (versions.length == 1
            ? 'Durée des opérations de base'
            : 'Durée des opérations de base : '
                  '${_list(versions.map((version) => version.label))}');
    page.write(_head(heading));
    page.write('<main>\n<header>\n<h1>${_escape(heading)}</h1>\n');
    page.write('<p class="lede">${_lede()}</p>\n');
    page.write(_legend());
    page.write('</header>\n');
    page.write(_versionsSection());
    page.write(_overview());
    if (findings != null && findings.trim().isNotEmpty) {
      page.write(
        '<section class="prose">\n<h2>Ce qui ressort</h2>\n$findings\n'
        '</section>\n',
      );
    }
    if (candidates.isNotEmpty) page.write(_largestChanges());
    for (final platform in results.platforms) {
      page.write(_operationsTable(platform));
    }
    page.write(_resourcesTable());
    page.write(_problems());
    page.write(_method());
    page.write('</main>\n</body>\n</html>\n');
    return '$page';
  }

  String _lede() {
    final sizes = _list(results.sizes.map(_rows));
    final platforms = _list(results.platforms.map(_platformName));
    final comparison = candidates.isEmpty
        ? ''
        : ' Chaque version est comparée à ${_escape(reference.label)}, la '
              'référence.';
    return '${operations.length} opérations courantes, mesurées dans '
        'l’application compilée en mode profile, sur une feuille de '
        '<strong>$sizes lignes</strong>, sous $platforms. Chaque durée va de '
        'l’action jusqu’à l’écran entièrement à jour.$comparison';
  }

  String _legend() {
    final buffer = StringBuffer('<ul class="legend">\n');
    final labels = [
      'moins de 0,5 s',
      'de 0,5 à 1 s',
      'de 1 à 2 s',
      'de 2 à 5 s',
      'plus de 5 s',
    ];
    for (var index = 0; index < labels.length; index++) {
      buffer.write(
        '<li><span class="chip d${index + 1}">${labels[index]}</span></li>\n',
      );
    }
    if (candidates.isNotEmpty) {
      buffer.write(
        '<li><span class="change faster">÷2</span> deux fois plus rapide '
        'que la référence</li>\n'
        '<li><span class="change slower">×1,5</span> une fois et demie plus '
        'lent</li>\n',
      );
    }
    buffer.write('</ul>\n');
    return '$buffer';
  }

  String _versionsSection() {
    final buffer = StringBuffer(
      '<section class="versions">\n<h2>Versions mesurées</h2>\n<dl>\n',
    );
    for (final version in versions) {
      final role = version == reference && candidates.isNotEmpty
          ? ' <span class="role">référence</span>'
          : '';
      buffer.write(
        '<dt>${_escape(version.label)}$role</dt>\n'
        '<dd><code>${version.shortCommit}</code> '
        '${_escape(version.subject)} '
        '<span class="muted">(${_escape(version.ref)}, '
        '${_escape(version.committedAt.substring(0, 10))})</span></dd>\n',
      );
    }
    buffer.write('</dl>\n</section>\n');
    return '$buffer';
  }

  int _thresholdClass(int milliseconds) {
    for (var index = 0; index < _thresholdsInSeconds.length; index++) {
      if (milliseconds < _thresholdsInSeconds[index] * 1000) return index + 1;
    }
    return _thresholdsInSeconds.length + 1;
  }

  String _overview() {
    final buffer = StringBuffer('<div class="overview">\n');
    for (final platform in results.platforms) {
      buffer.write(
        '<section class="summary">\n<h3>${_platformName(platform)}</h3>\n'
        '<div class="lines">\n',
      );
      for (final size in _sizesOf(platform)) {
        var first = true;
        for (final version in versions) {
          final counts = List.filled(_thresholdsInSeconds.length + 1, 0);
          for (final operation in operations) {
            final milliseconds = _durations(
              platform,
              version.label,
              size,
              operation.id,
            ).milliseconds;
            if (milliseconds != null) {
              counts[_thresholdClass(milliseconds) - 1]++;
            }
          }
          final overOneSecond = counts.skip(2).fold(0, (a, b) => a + b);
          final overFiveSeconds = counts.last;
          final verdict = overOneSecond == 0
              ? 'toutes sous 1 s'
              : '$overOneSecond au-delà de 1 s'
                    '${overFiveSeconds > 0 ? ', dont $overFiveSeconds au-delà de 5 s' : ''}';
          final changes = version == reference
              ? ''
              : ' · ${_changeCounts(platform, size, version)}';
          buffer.write(
            '<div class="size">${first ? '${_rows(size)} lignes' : ''}</div>'
            '<div class="version">${_escape(version.label)}</div>'
            '<div class="bar" role="img" aria-label="${_escape(verdict)}">',
          );
          for (var index = 0; index < counts.length; index++) {
            if (counts[index] == 0) continue;
            buffer.write(
              '<span class="d${index + 1}" style="flex:${counts[index]}" '
              'title="${counts[index]}"></span>',
            );
          }
          buffer.write(
            '</div><div class="verdict">${_escape(verdict)}$changes</div>\n',
          );
          first = false;
        }
      }
      buffer.write('</div>\n</section>\n');
    }
    buffer.write('</div>\n');
    return '$buffer';
  }

  String _changeCounts(String platform, int size, MeasuredVersion version) {
    final counts = {for (final change in _Change.values) change: 0};
    for (final operation in operations) {
      final change = _compare(
        platform,
        _durations(platform, reference.label, size, operation.id),
        _durations(platform, version.label, size, operation.id),
      );
      if (change != null) counts[change] = counts[change]! + 1;
    }
    return [
      '<span class="change faster">${counts[_Change.faster]} plus rapides</span>',
      '<span class="change slower">${counts[_Change.slower]} plus lentes</span>',
      '${counts[_Change.similar]} égales',
    ].join(', ');
  }

  String _largestChanges() {
    final buffer = StringBuffer(
      '<section class="changes">\n<h2>Les plus grands écarts</h2>\n'
      '<p class="muted">À la plus grande taille mesurée, les opérations dont '
      'la durée change nettement par rapport à ${_escape(reference.label)} '
      '(voir « Écarts » plus bas).</p>\n<div class="change-lists">\n',
    );
    for (final platform in results.platforms) {
      final sizes = _sizesOf(platform);
      if (sizes.isEmpty) continue;
      final size = sizes.last;
      for (final version in candidates) {
        final changed =
            <(OperationDescription, _Durations, _Durations, _Change)>[];
        for (final operation in operations) {
          final before = _durations(
            platform,
            reference.label,
            size,
            operation.id,
          );
          final after = _durations(platform, version.label, size, operation.id);
          final change = _compare(platform, before, after);
          if (change == _Change.faster || change == _Change.slower) {
            changed.add((operation, before, after, change!));
          }
        }
        double ratio(
          (OperationDescription, _Durations, _Durations, _Change) c,
        ) => c.$3.milliseconds! / c.$2.milliseconds!;
        changed.sort((a, b) => ratio(a).compareTo(ratio(b)));
        buffer.write(
          '<section class="change-list">\n<h3>${_platformName(platform)}, '
          '${_rows(size)} lignes : ${_escape(version.label)}</h3>\n',
        );
        if (changed.isEmpty) {
          buffer.write('<p class="muted">Aucun écart net.</p>\n');
        } else {
          buffer.write('<table class="compact">\n<tbody>\n');
          for (final (operation, before, after, change) in changed) {
            buffer.write(
              '<tr><th scope="row">${_escape(operation.label)}</th>'
              '<td>${_duration(before)}</td><td class="arrow">→</td>'
              '<td>${_duration(after)}</td>'
              '<td>${_changeMarker(before, after, change)}</td></tr>\n',
            );
          }
          buffer.write('</tbody>\n</table>\n');
        }
        buffer.write('</section>\n');
      }
    }
    buffer.write('</div>\n</section>\n');
    return '$buffer';
  }

  String _operationsTable(String platform) {
    final sizes = _sizesOf(platform);
    final versionCount = versions.length;
    final buffer = StringBuffer(
      '<section class="table-section">\n'
      '<h2>${_platformName(platform)} : toutes les opérations</h2>\n'
      '<div class="table-box">\n<table class="operations">\n<thead>\n'
      '<tr><th class="corner" rowspan="2">Opération</th>',
    );
    for (final size in sizes) {
      buffer.write(
        '<th colspan="$versionCount" class="size-head">${_rows(size)} '
        'lignes</th>',
      );
    }
    buffer.write(
      '<th colspan="$versionCount" class="size-head">Coût par ligne</th>'
      '</tr>\n<tr>',
    );
    for (var column = 0; column <= sizes.length; column++) {
      for (final version in versions) {
        buffer.write('<th class="version-head">${_escape(version.label)}</th>');
      }
    }
    buffer.write('</tr>\n</thead>\n<tbody>\n');
    String? group;
    final columnCount = 1 + (sizes.length + 1) * versionCount;
    for (final operation in operations) {
      if (operation.group != group) {
        group = operation.group;
        buffer.write(
          '<tr class="group"><th scope="rowgroup" colspan="$columnCount">'
          '${_escape(group)}</th></tr>\n',
        );
      }
      buffer.write('<tr><th scope="row">${_escape(operation.label)}</th>');
      for (final size in sizes) {
        final before = _durations(
          platform,
          reference.label,
          size,
          operation.id,
        );
        for (final version in versions) {
          final durations = _durations(
            platform,
            version.label,
            size,
            operation.id,
          );
          buffer.write(
            _durationCell(
              platform,
              durations,
              version == reference ? null : before,
              '${operation.label}, ${_rows(size)} lignes, ${version.label}',
            ),
          );
        }
      }
      for (final version in versions) {
        final cost = _costPerRow(platform, version.label, operation.id);
        buffer.write(
          '<td class="cost">${cost == null ? '—' : _microseconds(cost)}</td>',
        );
      }
      buffer.write('</tr>\n');
    }
    buffer.write('</tbody>\n</table>\n</div>\n</section>\n');
    return '$buffer';
  }

  String _durationCell(
    String platform,
    _Durations durations,
    _Durations? reference,
    String what,
  ) {
    final milliseconds = durations.milliseconds;
    if (milliseconds == null) {
      if (durations.error case final error?) {
        return '<td class="failed" title="${_escape(error)}">erreur</td>';
      }
      return '<td class="missing" title="non mesurée">—</td>';
    }
    final details = [
      what,
      if (durations.measured.length > 1)
        'passes : ${durations.measured.map(_millisecondsText).join(', ')}',
      if (durations.longestFreeze case final freeze?)
        'plus long gel : ${_millisecondsText(freeze)}',
      if (durations.isLowerBound) 'abandonnée après ce temps',
    ].join(' · ');
    final change = reference == null
        ? null
        : _compare(platform, reference, durations);
    final marker = change == null || change == _Change.similar
        ? ''
        : _changeMarker(reference!, durations, change);
    return '<td class="d${_thresholdClass(milliseconds)}" '
        'title="${_escape(details)}">${_duration(durations)}$marker</td>';
  }

  String _changeMarker(_Durations before, _Durations after, _Change change) {
    final ratio = after.milliseconds! / before.milliseconds!;
    final inexact = before.isLowerBound || after.isLowerBound;
    final text = change == _Change.faster
        ? '${inexact ? '≥ ' : ''}÷${_ratio(1 / ratio)}'
        : '${inexact ? '≥ ' : ''}×${_ratio(ratio)}';
    final words = change == _Change.faster ? 'plus rapide' : 'plus lent';
    return '<span class="change ${change.name}" title="$words">$text</span>';
  }

  String _resourcesTable() {
    final buffer = StringBuffer(
      '<section class="table-section">\n<h2>Base de données et mémoire</h2>\n'
      '<div class="table-box">\n<table class="operations">\n<tbody>\n',
    );
    for (final platform in results.platforms) {
      final sizes = _sizesOf(platform);
      buffer.write(
        '<tr class="group"><th scope="rowgroup">${_platformName(platform)}'
        '</th>',
      );
      for (final size in sizes) {
        buffer.write(
          '<th colspan="${versions.length}" class="size-head">${_rows(size)} '
          'lignes</th>',
        );
      }
      buffer.write('</tr>\n<tr><th></th>');
      for (var column = 0; column < sizes.length; column++) {
        for (final version in versions) {
          buffer.write(
            '<th class="version-head">${_escape(version.label)}</th>',
          );
        }
      }
      buffer.write('</tr>\n');
      for (final (label, read) in <(String, int? Function(Measurement))>[
        (
          platform == 'web'
              ? 'Stockage du site après l’import'
              : 'Fichier de la base après l’import',
          (measurement) => measurement.databaseBytes,
        ),
        (
          platform == 'web'
              ? 'Tas JavaScript en fin de série'
              : 'Mémoire résidente maximale',
          (measurement) => measurement.memoryBytes,
        ),
      ]) {
        buffer.write('<tr><th scope="row">$label</th>');
        for (final size in sizes) {
          final first = _bytesOf(platform, reference.label, size, read);
          for (final version in versions) {
            final bytes = _bytesOf(platform, version.label, size, read);
            final ratio = version == reference || bytes == null || first == null
                ? ''
                : ' <span class="muted">${_relativeSize(bytes, first)}</span>';
            buffer.write(
              '<td class="plain">${bytes == null ? '—' : _bytes(bytes)}$ratio</td>',
            );
          }
        }
        buffer.write('</tr>\n');
      }
    }
    buffer.write('</tbody>\n</table>\n</div>\n</section>\n');
    return '$buffer';
  }

  int? _bytesOf(
    String platform,
    String version,
    int size,
    int? Function(Measurement) read,
  ) {
    final values = _measurementsOf(
      platform,
      version,
      size,
    ).map(read).nonNulls.toList()..sort();
    return values.isEmpty ? null : values[values.length ~/ 2];
  }

  String _problems() {
    final lines = <String>[];
    for (final measurement in results.measurements) {
      final where =
          '${_platformName(measurement.platform)}, '
          '${_escape(measurement.version)}, ${_rows(measurement.rowCount)} '
          'lignes, passe ${measurement.run}';
      if (measurement.failure case final failure?) {
        lines.add(
          '$where : ${_escape(failure.split('\n').first)} '
          '(<code>${_escape(measurement.logFile)}</code>)',
        );
      }
      if (measurement.framesDrawn == false) {
        lines.add(
          '$where : des images attendues n’ont pas été dessinées, la fenêtre '
          'n’était sans doute pas visible ; les durées n’incluent pas '
          'toujours l’écran.',
        );
      }
      for (final operation in operations) {
        final result = measurement.operations[operation.id];
        if (result?.error case final error?) {
          lines.add(
            '$where : « ${_escape(operation.label)} » a échoué : '
            '${_escape(error.split('\n').first)}',
          );
        }
        if (result?.givenUpAfterMilliseconds case final after?) {
          lines.add(
            '$where : « ${_escape(operation.label)} » abandonnée après '
            '${_millisecondsText(after)} ; les opérations suivantes ne sont '
            'pas mesurées.',
          );
        }
      }
    }
    if (lines.isEmpty) return '';
    return '<section class="prose">\n<h2>Incidents</h2>\n<ul>\n'
        '${lines.map((line) => '<li>$line</li>').join('\n')}\n</ul>\n'
        '</section>\n';
  }

  String _method() {
    final host = results.host;
    final system = switch (host.operatingSystem) {
      'linux' => 'Linux',
      'macos' => 'macOS',
      final other => other,
    };
    final desktop = results.platforms.where((platform) => platform != 'web');
    final display = switch (results.desktopDisplay) {
      'virtual' =>
        'Elle tourne dans un KWin virtuel sans écran, en 1920 × 1080, pour ne '
            'pas ouvrir de fenêtre dans la session.',
      'session' =>
        'Elle s’ouvre dans une fenêtre de la session, restée visible pendant '
            'la mesure.',
      _ => '',
    };
    final paragraphs = [
      '<strong>Durée affichée</strong> : de l’action jusqu’à l’écran à jour, '
          'c’est-à-dire l’écriture enregistrée, les lignes relues, puis deux à '
          'quatre images dessinées. Les actions passent par les mêmes appels '
          'que l’interface. Une opération instantanée affiche donc le temps '
          'de quelques images, environ 0,08 s sur le bureau et 0,2 s dans '
          'Chrome sans fenêtre : c’est le plancher de la mesure. Importer le '
          'classeur est mesuré sans interface.',
      '<strong>Classeur d’essai</strong> : celui de '
          '<code>app/tool/large_workbook.dart</code>, une feuille « Tâches » '
          'de la taille indiquée, avec 13 colonnes de tous les types, dont une '
          'référence vers une feuille « Équipe » de 200 lignes, et des cases '
          'de calcul. Les opérations portent sur des lignes du milieu de la '
          'feuille, affichées à l’écran. Chaque passe part d’une base vide.',
      if (desktop.isNotEmpty)
        '<strong>${_list(desktop.map(_platformName))}</strong> : application '
            'de bureau compilée en mode profile. $display',
      '<strong>Base et mémoire</strong> : la base est mesurée juste après '
          'l’import (le fichier sur le bureau, tout ce que le site stocke dans '
          'Chrome). La mémoire l’est après la dernière opération, la feuille '
          'encore ouverte : la mémoire résidente la plus haute atteinte sur le '
          'bureau, le tas JavaScript après un ramasse-miettes dans Chrome.',
      if (results.platforms.contains('web'))
        '<strong>Web</strong> : version web compilée en mode profile, servie '
            'avec les en-têtes qui placent la base dans OPFS, dans un Chrome '
            'sans fenêtre (${_escape(results.browserVersion ?? 'version inconnue')}) '
            'avec un profil neuf à chaque passe.',
      '<strong>Passes</strong> : ${results.runs} par version, taille et '
          'plateforme${results.runs > 1 ? ' ; la durée affichée est leur médiane, et survoler une case donne chacune' : ''}. '
          'À chaque taille, les versions passent l’une après l’autre, dans un '
          'ordre qui alterne d’une passe à l’autre : une machine qui ralentit '
          'un moment pèse sur toutes. Les durées varient pourtant d’une passe '
          'à l’autre, parfois du simple au double : une case proche d’un seuil '
          'peut changer de couleur.',
      if (candidates.isNotEmpty)
        '<strong>Écarts</strong> : une version n’est dite plus rapide ou plus '
            'lente que ${_escape(reference.label)} que si la durée change de '
            'plus de ${_percent(significantRatio)}, et de plus de '
            '${significantMillisecondsOn('linux')} ms sur le bureau ou de '
            '${significantMillisecondsOn('web')} ms dans Chrome'
            '${results.runs > 1 ? ', et si toutes ses passes sont du même côté que celles de la référence' : ''}. '
            '÷2 signifie deux fois plus rapide, ×1,5 une fois et demie plus '
            'lent.',
      '<strong>Coût par ligne</strong> : pente de la droite ajustée sur les '
          'tailles mesurées ; « ≈ 0 » veut dire moins de 0,6 µs par ligne. '
          'Une opération abandonnée à une taille n’en a pas.',
      '<strong>Abandon</strong> : une opération qui dure plus que la limite '
          'fixée est abandonnée, et les suivantes de la même passe ne sont '
          'pas mesurées.',
      '<strong>Machine</strong> : $system '
          '(${_escape(host.operatingSystemVersion)}), ${host.processorCount} '
          'cœurs logiques ; Flutter ${_escape(results.flutterVersion)}. '
          'Mesuré le ${_date(results.startedAt)} avec '
          '<code>tools/benchmark</code>.',
    ];
    return '<section class="prose method">\n<h2>Comment lire ces mesures'
        '</h2>\n${paragraphs.map((paragraph) => '<p>$paragraph</p>').join('\n')}'
        '\n</section>\n';
  }
}

String _escape(String text) => const HtmlEscape().convert(text);

String _platformName(String platform) => switch (platform) {
  'linux' => 'Linux',
  'macos' => 'macOS',
  'web' => 'Web (Chrome)',
  final other => other,
};

String _list(Iterable<String> items) {
  final all = items.toList();
  if (all.length < 2) return all.join();
  return '${all.sublist(0, all.length - 1).join(', ')} et ${all.last}';
}

String _decimal(double value, int digits) =>
    value.toStringAsFixed(digits).replaceAll('.', ',');

String _rows(int count) => count.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ' ',
);

String _millisecondsText(int milliseconds) {
  if (milliseconds < 1000) return '${_decimal(milliseconds / 1000, 2)} s';
  if (milliseconds < 10000) return '${_decimal(milliseconds / 1000, 1)} s';
  if (milliseconds < 60000) return '${(milliseconds / 1000).round()} s';
  final seconds = (milliseconds / 1000).round();
  return '${seconds ~/ 60} min ${(seconds % 60).toString().padLeft(2, '0')} s';
}

String _duration(_Durations durations) {
  final text = _millisecondsText(durations.milliseconds!);
  return durations.isLowerBound ? '&gt; $text' : text;
}

String _ratio(double ratio) {
  if (ratio < 10) return _decimal(ratio, 1);
  return '${ratio.round()}';
}

String _percent(double ratio) => '${((ratio - 1) * 100).round()} %';

String _microseconds(double microseconds) {
  if (microseconds.abs() < 0.6) return '≈ 0';
  if (microseconds.abs() < 10) return '${_decimal(microseconds, 1)} µs';
  if (microseconds.abs() < 1000) return '${microseconds.round()} µs';
  return '${_decimal(microseconds / 1000, 1)} ms';
}

String _bytes(int bytes) {
  final megabytes = bytes / (1024 * 1024);
  if (megabytes >= 1024) return '${_decimal(megabytes / 1024, 1)} Go';
  if (megabytes >= 10) return '${megabytes.round()} Mo';
  return '${_decimal(megabytes, 1)} Mo';
}

String _relativeSize(int bytes, int reference) {
  final ratio = bytes / reference;
  if ((ratio - 1).abs() < 0.05) return '=';
  return ratio < 1 ? '÷${_ratio(1 / ratio)}' : '×${_ratio(ratio)}';
}

String _date(DateTime moment) {
  const months = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];
  return '${moment.day} ${months[moment.month - 1]} ${moment.year}';
}

String _head(String title) =>
    '''
<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${_escape(title)}</title>
<style>
$_style
</style>
</head>
<body>
''';

const _style = '''
:root {
  --paper: #f3f5f7;
  --surface: #ffffff;
  --ink: #18222c;
  --muted: #5b6875;
  --line: #d6dde4;
  --accent: #1d5fa6;
  --faster: #17663a;
  --slower: #a3261e;
  --d1: #2f9a5c; --d1-ink: #ffffff;
  --d2: #b5e3a9; --d2-ink: #173d1f;
  --d3: #f5d94e; --d3-ink: #3a3000;
  --d4: #f29a3c; --d4-ink: #3d1f00;
  --d5: #d5443b; --d5-ink: #ffffff;
  --display: "IBM Plex Sans Condensed", "Arial Narrow", Arial, sans-serif;
  --body: "IBM Plex Sans", "Segoe UI", Helvetica, Arial, sans-serif;
  --figures: "IBM Plex Mono", "DejaVu Sans Mono", Menlo, Consolas, monospace;
}
@media (prefers-color-scheme: dark) {
  :root {
    color-scheme: dark;
    --paper: #11161b;
    --surface: #192027;
    --ink: #e5eaef;
    --muted: #9ba8b4;
    --line: #2d3843;
    --accent: #82b4ea;
    --faster: #8fe0a9;
    --slower: #ff9c94;
    --d1: #2a8752; --d1-ink: #ffffff;
    --d2: #9dd193; --d2-ink: #12301a;
    --d3: #e2c746; --d3-ink: #2e2600;
    --d4: #de8b36; --d4-ink: #2f1800;
    --d5: #cb4037; --d5-ink: #ffffff;
  }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--paper); color: var(--ink); font-family: var(--body); font-size: 16px; line-height: 1.5; }
main { max-width: 1560px; margin: 0 auto; padding: 40px 20px 64px; display: flex; flex-direction: column; gap: 32px; }
h1, h2, h3 { font-family: var(--display); margin: 0; text-wrap: balance; }
h1 { font-size: 2.1rem; line-height: 1.15; font-weight: 600; }
h2 { font-size: 1.3rem; font-weight: 600; }
h3 { font-size: 1.05rem; font-weight: 600; }
p { margin: 0; }
code { font-family: var(--figures); font-size: 0.9em; }
header { display: flex; flex-direction: column; gap: 12px; }
.lede { max-width: 72ch; color: var(--muted); }
.lede strong { color: var(--ink); font-weight: 600; }
.muted { color: var(--muted); }
.legend { list-style: none; margin: 0; padding: 0; display: flex; flex-wrap: wrap; gap: 10px 22px; font-size: 0.93rem; align-items: center; }
.legend li { display: flex; align-items: center; gap: 8px; }
.chip { display: inline-block; padding: 2px 10px; border-radius: 3px; font-weight: 500; white-space: nowrap; }
.d1 { background: var(--d1); color: var(--d1-ink); }
.d2 { background: var(--d2); color: var(--d2-ink); }
.d3 { background: var(--d3); color: var(--d3-ink); }
.d4 { background: var(--d4); color: var(--d4-ink); }
.d5 { background: var(--d5); color: var(--d5-ink); }
.change { font-family: var(--figures); font-size: 0.78rem; font-weight: 600; white-space: nowrap; }
.legend .change, .verdict .change, .compact .change { padding: 1px 6px; border-radius: 3px; background: var(--surface); border: 1px solid var(--line); }
.change.faster { color: var(--faster); }
.change.slower { color: var(--slower); }
td .change { display: block; margin-top: 2px; padding: 0 4px; border-radius: 3px; background: var(--surface); width: fit-content; margin-left: auto; }
.versions dl { margin: 12px 0 0; display: grid; grid-template-columns: max-content 1fr; gap: 6px 16px; }
.versions dt { font-weight: 600; }
.versions dd { margin: 0; }
.role { font-size: 0.78rem; font-weight: 500; color: var(--accent); border: 1px solid var(--accent); border-radius: 3px; padding: 0 5px; margin-left: 4px; }
.overview { display: grid; grid-template-columns: repeat(auto-fit, minmax(420px, 1fr)); gap: 20px; }
.summary, .change-list, .prose, .versions { background: var(--surface); border: 1px solid var(--line); border-radius: 6px; padding: 18px 20px; min-width: 0; }
.summary { display: flex; flex-direction: column; gap: 14px; }
.lines { display: grid; grid-template-columns: max-content max-content minmax(60px, 1fr); gap: 6px 12px; align-items: center; font-size: 0.9rem; }
.lines .verdict { grid-column: 2 / -1; color: var(--muted); margin: -4px 0 8px; }
.size { font-family: var(--figures); white-space: nowrap; }
.version { color: var(--muted); }
.bar { display: flex; height: 14px; border-radius: 2px; overflow: hidden; gap: 1px; background: var(--line); }
.bar span { min-width: 3px; }
.prose { display: flex; flex-direction: column; gap: 12px; }
.prose ul { margin: 0; padding-left: 20px; display: flex; flex-direction: column; gap: 8px; max-width: 90ch; }
.prose p { max-width: 90ch; }
.changes { display: flex; flex-direction: column; gap: 12px; }
.change-lists { display: grid; grid-template-columns: repeat(auto-fit, minmax(440px, 1fr)); gap: 20px; }
.change-list { display: flex; flex-direction: column; gap: 10px; }
table { border-collapse: separate; border-spacing: 0; font-size: 0.9rem; }
.compact th[scope="row"] { text-align: left; font-weight: 400; padding: 4px 12px 4px 0; }
.compact td { font-family: var(--figures); text-align: right; padding: 4px 6px; white-space: nowrap; }
.compact td.arrow { color: var(--muted); }
.table-section { display: flex; flex-direction: column; gap: 12px; }
.table-box { overflow-x: auto; background: var(--surface); border: 1px solid var(--line); border-radius: 6px; }
table.operations { width: 100%; }
.operations thead th, .operations .size-head, .operations .version-head { font-family: var(--display); font-weight: 600; padding: 8px 9px; white-space: nowrap; text-align: center; }
.operations .size-head { border-bottom: 1px solid var(--line); border-left: 1px solid var(--line); }
.operations .version-head { font-weight: 500; color: var(--muted); font-size: 0.85rem; border-bottom: 1px solid var(--line); }
.operations thead th.corner { text-align: left; color: var(--muted); font-weight: 500; vertical-align: bottom; border-bottom: 1px solid var(--line); }
.operations th[scope="row"] { text-align: left; font-weight: 400; padding: 7px 14px; position: sticky; left: 0; background: var(--surface); border-bottom: 1px solid var(--line); min-width: 240px; max-width: 320px; }
.operations tr.group th { text-align: left; font-family: var(--display); font-weight: 600; font-size: 0.82rem; letter-spacing: 0.08em; text-transform: uppercase; color: var(--accent); padding: 16px 14px 6px; border-bottom: 1px solid var(--line); }
.operations td { font-family: var(--figures); font-variant-numeric: tabular-nums; text-align: right; padding: 6px 9px; white-space: nowrap; border-bottom: 1px solid var(--surface); border-left: 1px solid var(--surface); vertical-align: top; }
.operations td.cost, .operations td.plain { color: var(--ink); border-bottom: 1px solid var(--line); }
.operations td.cost { color: var(--muted); }
.operations td.missing { color: var(--muted); border-bottom: 1px solid var(--line); }
.operations td.failed { color: var(--slower); border-bottom: 1px solid var(--line); }
.method p strong { font-weight: 600; }
''';
