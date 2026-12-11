import 'dart:convert';
import 'dart:io';

/// A commit of the repository, measured under [label].
final class MeasuredVersion {
  const MeasuredVersion({
    required this.label,
    required this.ref,
    required this.commit,
    required this.subject,
    required this.committedAt,
  });

  factory MeasuredVersion.fromJson(Map<String, Object?> json) =>
      MeasuredVersion(
        label: json['label']! as String,
        ref: json['ref']! as String,
        commit: json['commit']! as String,
        subject: json['subject']! as String,
        committedAt: json['committed_at']! as String,
      );

  final String label;

  /// As given on the command line: a branch, a commit or `pr/<number>`.
  final String ref;
  final String commit;
  final String subject;
  final String committedAt;

  String get shortCommit => commit.substring(0, 7);

  Map<String, Object?> toJson() => {
    'label': label,
    'ref': ref,
    'commit': commit,
    'subject': subject,
    'committed_at': committedAt,
  };
}

final class OperationDescription {
  const OperationDescription({
    required this.id,
    required this.group,
    required this.label,
  });

  factory OperationDescription.fromJson(Map<String, Object?> json) =>
      OperationDescription(
        id: json['id']! as String,
        group: json['group']! as String,
        label: json['label']! as String,
      );

  final String id;
  final String group;
  final String label;

  Map<String, Object?> toJson() => {'id': id, 'group': group, 'label': label};
}

final class OperationResult {
  const OperationResult({
    this.totalMilliseconds,
    this.freezeMilliseconds,
    this.givenUpAfterMilliseconds,
    this.error,
    this.skipped = false,
  });

  factory OperationResult.fromJson(Map<String, Object?> json) =>
      OperationResult(
        totalMilliseconds: (json['total_ms'] as num?)?.toInt(),
        freezeMilliseconds: (json['freeze_ms'] as num?)?.toInt(),
        givenUpAfterMilliseconds: (json['given_up_after_ms'] as num?)?.toInt(),
        error: json['error'] as String?,
        skipped: json['skipped'] == true,
      );

  /// From the action until the screen is up to date again.
  final int? totalMilliseconds;

  /// The longest time the application could not run anything else.
  final int? freezeMilliseconds;
  final int? givenUpAfterMilliseconds;
  final String? error;
  final bool skipped;

  Map<String, Object?> toJson() => {
    'total_ms': ?totalMilliseconds,
    'freeze_ms': ?freezeMilliseconds,
    'given_up_after_ms': ?givenUpAfterMilliseconds,
    'error': ?error,
    if (skipped) 'skipped': true,
  };
}

/// One run of every operation, by one version, on one platform, at one size.
final class Measurement {
  Measurement({
    required this.version,
    required this.platform,
    required this.rowCount,
    required this.run,
    required this.logFile,
    List<OperationDescription>? catalog,
    Map<String, OperationResult>? operations,
    this.databaseBytes,
    this.memoryBytes,
    this.framesDrawn,
    this.finished = false,
    this.failure,
  }) : catalog = catalog ?? [],
       operations = operations ?? {};

  factory Measurement.fromJson(Map<String, Object?> json) => Measurement(
    version: json['version']! as String,
    platform: json['platform']! as String,
    rowCount: (json['rows']! as num).toInt(),
    run: (json['run']! as num).toInt(),
    logFile: json['log']! as String,
    catalog: [
      for (final operation in json['catalog']! as List<Object?>)
        OperationDescription.fromJson(operation! as Map<String, Object?>),
    ],
    operations: {
      for (final MapEntry(:key, :value)
          in (json['operations']! as Map<String, Object?>).entries)
        key: OperationResult.fromJson(value! as Map<String, Object?>),
    },
    databaseBytes: (json['database_bytes'] as num?)?.toInt(),
    memoryBytes: (json['memory_bytes'] as num?)?.toInt(),
    framesDrawn: json['frames_drawn'] as bool?,
    finished: json['finished'] == true,
    failure: json['failure'] as String?,
  );

  /// The label of the [MeasuredVersion].
  final String version;

  /// `linux`, `macos` or `web`.
  final String platform;
  final int rowCount;

  /// From 1.
  final int run;

  /// Relative to the results file.
  final String logFile;
  final List<OperationDescription> catalog;
  final Map<String, OperationResult> operations;

  /// Right after the import: the file on the desktop, all that the site
  /// stores in a browser.
  int? databaseBytes;

  /// Measured by the application once its last operation is over: the most
  /// resident memory it ever held on the desktop, its JavaScript heap after a
  /// garbage collection in a browser.
  int? memoryBytes;
  bool? framesDrawn;

  /// The application printed its last line.
  bool finished;

  /// What went wrong outside of an operation.
  String? failure;

  Map<String, Object?> toJson() => {
    'version': version,
    'platform': platform,
    'rows': rowCount,
    'run': run,
    'log': logFile,
    'catalog': [for (final operation in catalog) operation.toJson()],
    'operations': {
      for (final MapEntry(:key, :value) in operations.entries)
        key: value.toJson(),
    },
    'database_bytes': ?databaseBytes,
    'memory_bytes': ?memoryBytes,
    'frames_drawn': ?framesDrawn,
    'finished': finished,
    'failure': ?failure,
  };
}

final class HostDescription {
  const HostDescription({
    required this.operatingSystem,
    required this.operatingSystemVersion,
    required this.processorCount,
  });

  factory HostDescription.current() => HostDescription(
    operatingSystem: Platform.operatingSystem,
    operatingSystemVersion: Platform.operatingSystemVersion,
    processorCount: Platform.numberOfProcessors,
  );

  factory HostDescription.fromJson(Map<String, Object?> json) =>
      HostDescription(
        operatingSystem: json['os']! as String,
        operatingSystemVersion: json['os_version']! as String,
        processorCount: (json['processors']! as num).toInt(),
      );

  final String operatingSystem;
  final String operatingSystemVersion;
  final int processorCount;

  Map<String, Object?> toJson() => {
    'os': operatingSystem,
    'os_version': operatingSystemVersion,
    'processors': processorCount,
  };
}

/// Everything a run of the tool measured, as written to `results.json`.
final class BenchmarkResults {
  BenchmarkResults({
    required this.startedAt,
    required this.host,
    required this.flutterVersion,
    required this.versions,
    required this.sizes,
    required this.platforms,
    required this.runs,
    this.browserVersion,
    this.desktopDisplay,
    List<Measurement>? measurements,
  }) : measurements = measurements ?? [];

  factory BenchmarkResults.fromJson(Map<String, Object?> json) =>
      BenchmarkResults(
        startedAt: DateTime.parse(json['started_at']! as String),
        host: HostDescription.fromJson(json['host']! as Map<String, Object?>),
        flutterVersion: json['flutter']! as String,
        browserVersion: json['browser'] as String?,
        desktopDisplay: json['desktop_display'] as String?,
        versions: [
          for (final version in json['versions']! as List<Object?>)
            MeasuredVersion.fromJson(version! as Map<String, Object?>),
        ],
        sizes: [
          for (final size in json['sizes']! as List<Object?>)
            (size! as num).toInt(),
        ],
        platforms: [
          for (final platform in json['platforms']! as List<Object?>)
            platform! as String,
        ],
        runs: (json['runs']! as num).toInt(),
        measurements: [
          for (final measurement in json['measurements']! as List<Object?>)
            Measurement.fromJson(measurement! as Map<String, Object?>),
        ],
      );

  static BenchmarkResults load(File file) => BenchmarkResults.fromJson(
    jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
  );

  final DateTime startedAt;
  final HostDescription host;
  final String flutterVersion;
  String? browserVersion;

  /// How the desktop application was shown: `virtual` (a KWin of its own) or
  /// `session` (a window of the session).
  String? desktopDisplay;

  /// The first one is the reference the others are compared with.
  final List<MeasuredVersion> versions;
  final List<int> sizes;
  final List<String> platforms;
  final int runs;
  final List<Measurement> measurements;

  Map<String, Object?> toJson() => {
    'format': 1,
    'started_at': startedAt.toIso8601String(),
    'host': host.toJson(),
    'flutter': flutterVersion,
    'browser': ?browserVersion,
    'desktop_display': ?desktopDisplay,
    'versions': [for (final version in versions) version.toJson()],
    'sizes': sizes,
    'platforms': platforms,
    'runs': runs,
    'measurements': [
      for (final measurement in measurements) measurement.toJson(),
    ],
  };

  /// Through a temporary file, so that an interrupted run leaves the last
  /// complete results.
  void save(File file) {
    final temporary = File('${file.path}.tmp');
    temporary.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(toJson()),
    );
    temporary.renameSync(file.path);
  }
}

/// Reads the lines the application prints into [measurement].
final class MeasurementRecorder {
  MeasurementRecorder(this.measurement);

  static const _prefix = 'BENCHMARK ';

  final Measurement measurement;

  /// Whether [line] was meant for the driver.
  bool record(String line) {
    final start = line.indexOf(_prefix);
    if (start < 0) return false;
    final payload = line.substring(start + _prefix.length).trim();
    if (payload == 'DONE') {
      measurement.finished = true;
      return true;
    }
    final Map<String, Object?> event;
    try {
      event = jsonDecode(payload) as Map<String, Object?>;
    } on FormatException {
      return false;
    }
    switch (event['event']) {
      case 'catalog':
        measurement.catalog
          ..clear()
          ..addAll([
            for (final operation in event['operations']! as List<Object?>)
              OperationDescription.fromJson(operation! as Map<String, Object?>),
          ]);
      case 'operation':
        measurement.operations[event['id']! as String] =
            OperationResult.fromJson(event);
      case 'database':
        measurement.databaseBytes = (event['bytes'] as num?)?.toInt();
      case 'memory':
        measurement.memoryBytes = (event['bytes'] as num?)?.toInt();
      case 'end':
        measurement.framesDrawn = event['frames_drawn'] as bool?;
      case 'error':
        measurement.failure = event['message'] as String?;
    }
    return true;
  }
}
