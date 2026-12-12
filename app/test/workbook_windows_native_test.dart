@TestOn('vm')
library;

import 'package:excellium_app/bootstrap/workbook_windows_native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowChannel = MethodChannel('excellium/window');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(windowChannel, null));

  test('--classeur=<id> désigne le classeur à ouvrir', () {
    expect(requestedWorkbookId([]), isNull);
    expect(requestedWorkbookId(['--verbose']), isNull);
    expect(requestedWorkbookId(['--classeur=']), isNull);
    expect(requestedWorkbookId(['--classeur=classeur-1']), 'classeur-1');
    expect(
      requestedWorkbookId(['--verbose', '--classeur=a', '--classeur=b']),
      'a',
    );
  });

  test('--partage=<code> désigne le classeur partagé à rejoindre, par le '
      'relais que le code contient', () {
    expect(
      requestedInvitation([
        '--classeur=classeur-2',
        '--partage=abcd2345ef@relais.exemple.fr',
        '--nom=Bob',
      ]),
      (
        room: 'abcd2345ef',
        participantName: 'Bob',
        relay: Uri.parse('wss://relais.exemple.fr'),
      ),
    );
    expect(requestedInvitation(['--partage=abcd2345ef@ws://localhost:5180']), (
      room: 'abcd2345ef',
      participantName: null,
      relay: Uri.parse('ws://localhost:5180'),
    ));
    // Without a relay, the window goes through the one chosen at build time.
    expect(requestedInvitation(['--partage=abcd2345ef', '--nom=']), (
      room: 'abcd2345ef',
      participantName: null,
      relay: null,
    ));
  });

  test('sans code lisible, la fenêtre ne rejoint aucun partage', () {
    expect(requestedInvitation([]), isNull);
    expect(requestedInvitation(['--nom=Bob']), isNull);
    expect(requestedInvitation(['--partage=']), isNull);
    expect(requestedInvitation(['--partage=@relais.exemple.fr']), isNull);
    expect(requestedInvitation(['--partage=abcd2345ef@ftp://relais']), isNull);
  });

  test('sur le bureau, une invitation n\'a pas d\'adresse : les autres '
      'saisissent le code', () {
    expect(
      invitationAddress('abcd2345ef', Uri.parse('wss://relais.exemple.fr')),
      isNull,
    );
  });

  test('le titre de la fenêtre est demandé au lanceur Linux', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(windowChannel, (call) async {
      calls.add(call);
      return null;
    });

    const SystemWorkbookWindows().setTitle('Budget — Excellium');
    await pumpEventQueue();

    expect(calls, hasLength(1));
    expect(calls.single.method, 'setTitle');
    expect(calls.single.arguments, 'Budget — Excellium');
  });

  test('sans lanceur pour répondre, la fenêtre garde son titre, sans '
      'erreur', () async {
    const SystemWorkbookWindows().setTitle('Budget — Excellium');
    await pumpEventQueue();
  });

  test('sur le bureau, un classeur s\'ouvre dans une fenêtre', () {
    expect(const SystemWorkbookWindows().opensTabs, isFalse);
  });
}
