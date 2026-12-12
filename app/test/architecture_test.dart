import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Only the composition root (`lib/bootstrap/`) may know the storage engine. If
/// this test fails, a screen or a provider has come to depend on Drift, which
/// would make changing the backend costly.
void main() {
  const forbidden = [
    'package:drift/',
    'package:drift_flutter/',
    'package:excellium_storage_drift/',
    'package:sqlite3/',
    // The formula engine is replaced in the same way.
    'package:excellium_formula/',
    // So are the system file dialogs: screens go through the `FileDialogs`
    // interface.
    'package:file_selector/',
    // So is the opening of links: screens go through the `LinkOpener`
    // interface.
    'package:url_launcher/',
    // So are the framework and the provider behind the assistant, and the
    // place where the system keeps its key.
    'package:excellium_assistant_genkit/',
    'package:genkit',
    'package:flutter_secure_storage',
    // So is the clipboard of the system: screens go through the
    // `SystemClipboard` interface.
    'package:super_clipboard',
    'package:super_native_extensions',
    // So are Google Drive and the connection to Google: screens go through
    // the `GoogleDrive` interface.
    'package:googleapis',
    'package:google_identity_services_web',
    'package:web_socket_channel',
  ];

  test('seul lib/bootstrap/ importe les moteurs concrets', () {
    final offenders = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.startsWith('lib/bootstrap/'));

    for (final file in files) {
      for (final line in file.readAsLinesSync()) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        if (forbidden.any(trimmed.contains)) {
          offenders.add('${file.path}: $trimmed');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('les boutons passent par AppInkWell, pas par InkWell', () {
    // On desktop, an InkWell keeps the arrow where a hand is expected, and no
    // theme can change that. AppInkWell does so by default; what is not a
    // button picks its own cursor there.
    const only = 'lib/shared/app_ink_well.dart';
    final direct = RegExp(r'(?<!\w)Ink(Well|Response)\b');
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(files.map((file) => file.path), contains(only));

    final offenders = <String>[];
    for (final file in files) {
      if (file.path == only) continue;
      for (final (index, line) in file.readAsLinesSync().indexed) {
        final code = line.split('//').first;
        if (direct.hasMatch(code)) {
          offenders.add('${file.path}:${index + 1}: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  /// The lines of the Dart files of [directory] that read the time of the
  /// machine, comments aside.
  List<String> readingsOfMachineTime(String directory, {String? except}) {
    final reading = RegExp(r'DateTime\.(now|timestamp)\b');
    final files = Directory(directory)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => file.path != except);
    return [
      for (final file in files)
        for (final (index, line) in file.readAsLinesSync().indexed)
          if (reading.hasMatch(line.split('//').first))
            '${file.path}:${index + 1}: ${line.trim()}',
    ];
  }

  test('seul clockProvider lit l\'heure de la machine', () {
    // The tests replace clockProvider with a fixed date: a screen that read
    // the time itself would make them depend on the day they run.
    const only = 'lib/shared/providers.dart';
    // The guard does find the reading of clockProvider.
    expect(readingsOfMachineTime('lib/shared'), [startsWith('$only:')]);
    final offenders = readingsOfMachineTime('lib', except: only);
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('les tests ne lisent jamais l\'heure de la machine', () {
    // A test that compares with today passes one day and fails the next: it
    // uses testNow, the date that pumpApp and fixedClock give.
    final offenders = readingsOfMachineTime('test');
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('le garde-fou parcourt bien les fichiers de l\'application', () {
    final checked = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.startsWith('lib/bootstrap/'));
    expect(checked.length, greaterThan(5));
    expect(File('lib/bootstrap/storage.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/formulas.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/file_dialogs.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/link_opener.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/assistant.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/clipboard.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/google_drive.dart').existsSync(), isTrue);
  });
}
