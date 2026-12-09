@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:excellium_app/app/workbook_open_elsewhere_app.dart';
import 'package:excellium_app/bootstrap/workbook_lock_native.dart';
import 'package:flutter_test/flutter_test.dart';

/// A workbook opens in a single window at a time; the lock is that of a file,
/// held by a process until it ends.
void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('lock_test_'));
  tearDown(() => directory.deleteSync(recursive: true));

  /// Another window: a process that holds the lock of [file] until killed.
  Future<Process> holdElsewhere(File file) async {
    final script = File('${directory.path}/hold.dart')
      ..writeAsStringSync('''
import 'dart:io';

Future<void> main(List<String> arguments) async {
  final file = await File(arguments.single).open(mode: FileMode.append);
  await file.lock(FileLock.exclusive);
  print('verrouillé');
  await stdin.drain<void>();
}
''');
    final process = await Process.start('dart', [script.path, file.path]);
    await process.stdout
        .transform(utf8.decoder)
        .firstWhere((output) => output.contains('verrouillé'));
    return process;
  }

  /// Whether another window could take the lock of [file] right now.
  Future<bool> isFreeForAnotherProcess(File file) async {
    final script = File('${directory.path}/try.dart')
      ..writeAsStringSync('''
import 'dart:io';

Future<void> main(List<String> arguments) async {
  final file = await File(arguments.single).open(mode: FileMode.append);
  try {
    await file.lock(FileLock.exclusive);
    print('libre');
  } on FileSystemException {
    print('occupé');
  }
}
''');
    final result = await Process.run('dart', [script.path, file.path]);
    return (result.stdout as String).trim() == 'libre';
  }

  test('un classeur libre s\'ouvre sans attendre', () async {
    var waited = false;
    await lockFile(
      File('${directory.path}/libre.lock'),
      onWaiting: () => waited = true,
    );
    expect(waited, isFalse);
  });

  test('un classeur ouvert dans une autre fenêtre attend qu\'elle se ferme, '
      'puis s\'ouvre', () async {
    final file = File('${directory.path}/excellium.lock');
    final other = await holdElsewhere(file);
    var waited = false;
    var opened = false;

    final locking = lockFile(
      file,
      onWaiting: () => waited = true,
      retryEvery: const Duration(milliseconds: 50),
    ).then((_) => opened = true);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(waited, isTrue);
    expect(opened, isFalse);

    other.kill();
    await other.exitCode;
    await locking.timeout(const Duration(seconds: 10));
    expect(opened, isTrue);
  }, timeout: const Timeout(Duration(minutes: 1)));

  group('sans attendre', () {
    test('un classeur libre est pris, puis rendu', () async {
      final file = File('${directory.path}/budget.lock');

      final lock = await tryLockFile(file);
      expect(lock, isNotNull);
      expect(await isFreeForAnotherProcess(file), isFalse);

      await lock!.release();
      expect(await isFreeForAnotherProcess(file), isTrue);
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('un classeur ouvert dans une autre fenêtre n\'est pas pris', () async {
      final file = File('${directory.path}/budget.lock');
      final other = await holdElsewhere(file);
      addTearDown(other.kill);

      expect(await isLockedElsewhere(file), isTrue);
      expect(await tryLockFile(file), isNull);
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('un classeur pris ici ne l\'est pas une deuxième fois, et n\'est pas '
        '« ouvert ailleurs »', () async {
      final file = File('${directory.path}/budget.lock');
      final lock = await tryLockFile(file);
      addTearDown(() => lock!.release());

      expect(await tryLockFile(file), isNull);
      expect(await isLockedElsewhere(file), isFalse);
      // Closing a second handle on the file would have released the lock.
      expect(await isFreeForAnotherProcess(file), isFalse);
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('regarder un classeur fermé ne le prend pas, ni ne crée son '
        'verrou', () async {
      final missing = File('${directory.path}/jamais.lock');
      expect(await isLockedElsewhere(missing), isFalse);
      expect(missing.existsSync(), isFalse);

      final closed = File('${directory.path}/ferme.lock')..createSync();
      expect(await isLockedElsewhere(closed), isFalse);
      expect(await isFreeForAnotherProcess(closed), isTrue);
    }, timeout: const Timeout(Duration(minutes: 1)));
  });

  testWidgets('l\'écran d\'attente dit quel classeur est ouvert, et où', (
    tester,
  ) async {
    await tester.pumpWidget(
      const WorkbookOpenElsewhereApp(workbookName: 'Budget', inBrowser: true),
    );
    expect(
      find.text('« Budget » est déjà ouvert dans un autre onglet'),
      findsOne,
    );
    expect(find.textContaining('Fermez l\'autre onglet'), findsOne);

    await tester.pumpWidget(
      const WorkbookOpenElsewhereApp(workbookName: 'Budget', inBrowser: false),
    );
    expect(
      find.text('« Budget » est déjà ouvert dans une autre fenêtre'),
      findsOne,
    );
  });
}
