@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:excellium_app/bootstrap/workbook_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart';

/// The databases and their locks, in a temporary folder that stands for the
/// data folder of the application.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const storage = SystemWorkbookStorage();
  late Directory directory;

  setUp(() async {
    directory = Directory.systemTemp.createTempSync('workbook_storage_test_');
    messenger.setMockMethodCallHandler(
      pathProvider,
      (call) async => directory.path,
    );
    // Never the actual data folder of the application.
    expect((await getApplicationSupportDirectory()).path, directory.path);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(pathProvider, null);
    directory.deleteSync(recursive: true);
  });

  List<String> fileNames() =>
      [for (final file in directory.listSync()) file.uri.pathSegments.last]
        ..sort();

  /// Another window: a process that holds the lock of [workbookId] until
  /// killed.
  Future<Process> holdElsewhere(String workbookId) async {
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
    final process = await Process.start('dart', [
      script.path,
      '${directory.path}/$workbookId.lock',
    ]);
    await process.stdout
        .transform(utf8.decoder)
        .firstWhere((output) => output.contains('verrouillé'));
    script.deleteSync();
    return process;
  }

  test('un classeur pris ici ne l\'est pas une deuxième fois, ni dit ouvert '
      'ailleurs, et se reprend une fois rendu', () async {
    final lock = await storage.tryLock('budget');
    expect(lock, isNotNull);
    expect(await storage.tryLock('budget'), isNull);
    expect(await storage.openElsewhere(['budget', 'notes']), isEmpty);

    await lock!.release();
    final again = await storage.tryLock('budget');
    expect(again, isNotNull);
    await again!.release();
  });

  test('un classeur pris par une autre fenêtre est dit ouvert ailleurs, et ne '
      'se prend pas', () async {
    final other = await holdElsewhere('budget');
    addTearDown(other.kill);

    expect(await storage.openElsewhere(['budget', 'notes']), {'budget'});
    expect(await storage.tryLock('budget'), isNull);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('un classeur supprimé ne laisse aucun fichier, et ceux des autres '
      'restent', () async {
    File('${directory.path}/notes.sqlite').writeAsStringSync('');
    File('${directory.path}/notes.lock').writeAsStringSync('');
    final lock = await storage.tryLock('budget');
    final store = await storage.open('budget');
    await store.close();
    expect(fileNames(), containsAll(['budget.lock', 'budget.sqlite']));

    await storage.delete('budget');
    await lock!.release();

    expect(fileNames(), ['notes.lock', 'notes.sqlite']);
  });
}
