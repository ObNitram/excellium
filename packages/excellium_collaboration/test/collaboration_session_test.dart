import 'dart:convert';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_collaboration/in_memory_relay.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

final _relayAddress = Uri.parse('ws://relais.test');
const _room = 'salle-de-test';

/// Someone with the application open: a workbook of their own, which they
/// share or which joins a shared one.
final class _Device {
  _Device(this.name) : store = SharedStore(newDeviceStore()) {
    service = WorkbookService(store);
  }

  final String name;
  final SharedStore store;
  late final WorkbookService service;
  late CollaborationSession session;
  String workbookName = 'Classeur';
  final List<String> workbookNamesOfHost = [];
  final List<void> refusals = [];

  CollaborationState get state => session.state;

  Future<Sheet> firstSheet() async => (await store.sheets.getSheets()).first;

  Future<SheetRow> row(int index) async =>
      (await store.rows.getRows((await firstSheet()).id))[index];

  Future<ColumnDef> column(int index) async =>
      (await store.columns.getColumns((await firstSheet()).id))[index];

  Future<CellValue?> cell(int rowIndex, int columnIndex) async =>
      (await row(rowIndex))[(await column(columnIndex)).id];

  Future<void> write(int rowIndex, int columnIndex, String text) async =>
      service.setValue(
        await row(rowIndex),
        await column(columnIndex),
        TextValue(text),
      );

  void share(InMemoryRelay relay) {
    store.refusedEdits.listen(refusals.add);
    session = CollaborationSession.host(
      store: store,
      relay: _relayAddress,
      openSocket: relay.openSocket,
      name: name,
      workbookName: () => workbookName,
      room: _room,
    );
  }

  void join(InMemoryRelay relay, {String room = _room}) {
    store.refusedEdits.listen(refusals.add);
    session = CollaborationSession.join(
      room: room,
      store: store,
      relay: _relayAddress,
      openSocket: relay.openSocket,
      name: name,
      workbookName: () => workbookName,
      onWorkbookNameOfHost: workbookNamesOfHost.add,
    );
  }

  Future<void> close() async {
    await session.leave();
    await store.close();
  }
}

/// A peer of the room driven message by message by the test, to play what two
/// sessions rarely do: miss an edit, speak another version, lose an answer.
final class _ScriptedPeer {
  _ScriptedPeer(this.socket) {
    socket.messages.listen(
      (message) => received.add(jsonDecode(message) as Map<String, Object?>),
    );
  }

  static Future<_ScriptedPeer> open(
    InMemoryRelay relay, {
    required bool asHost,
  }) async => _ScriptedPeer(
    await relay.openSocket(roomAddress(_relayAddress, _room, asHost: asHost)),
  );

  final InMemoryRelaySocket socket;
  final List<Map<String, Object?>> received = [];

  void send(String to, Map<String, Object?> data) =>
      socket.send(jsonEncode({'to': to, 'data': data}));

  List<Map<String, Object?>> dataOf(String kind) => [
    for (final message in received)
      if (message
          case {'type': 'message', 'data': final Map<String, Object?> data}
          when data['kind'] == kind)
        data,
  ];

  /// The [count]th message of [kind] this peer received from the others.
  Future<Map<String, Object?>> receivedData(
    String kind, {
    int count = 1,
  }) async {
    await eventually(
      () => dataOf(kind).length >= count,
      reason: '« $kind » n°$count attendu',
    );
    return dataOf(kind)[count - 1];
  }
}

Future<String> _encodedWorkbookOf(ExcelliumStore store) async => base64Encode(
  encodeWorkbookFile(decodeWorkbookJson(await contentOf(store))),
);

Future<void> _expectSameCopies(List<_Device> devices) async {
  final reference = devices.first;
  for (final device in devices.skip(1)) {
    await eventually(
      () async =>
          await contentOf(device.store) == await contentOf(reference.store),
      reason:
          'la copie de ${device.name} diffère de celle de ${reference.name}',
    );
  }
}

Future<void> _connected(_Device device) => eventually(
  () => device.state.status == CollaborationStatus.connected,
  reason: '${device.name} : ${device.state.status}',
);

void main() {
  late InMemoryRelay relay;
  late _Device alice;
  late _Device bob;
  late _Device carole;

  setUp(() async {
    relay = InMemoryRelay();
    alice = _Device('Alice');
    bob = _Device('Bob');
    carole = _Device('Carole');
    for (final device in [alice, bob, carole]) {
      await device.service.ensureDefaultSheet();
    }
    await alice.write(0, 0, 'Bonjour');
    alice.workbookName = 'Budget';
  });

  tearDown(() async {
    for (final device in [alice, bob, carole]) {
      try {
        await device.close();
      } on Error {
        // This device never took part in a session.
        await device.store.close();
      }
    }
  });

  Future<void> aliceSharesWithBobAndCarole() async {
    alice.share(relay);
    await _connected(alice);
    bob.join(relay);
    await _connected(bob);
    carole.join(relay);
    await _connected(carole);
  }

  group('arrivée', () {
    test('l\'invité reçoit le classeur entier de l\'hôte, identifiants et nom '
        'compris, à la place du sien', () async {
      alice.share(relay);
      await _connected(alice);
      expect(alice.state.isHost, isTrue);
      expect(relay.hostOf(_room), 'p1');

      bob.join(relay);
      await _connected(bob);

      expect(bob.state.isHost, isFalse);
      expect(bob.workbookNamesOfHost, ['Budget']);
      await _expectSameCopies([alice, bob]);
      expect(await bob.cell(0, 0), const TextValue('Bonjour'));
    });

    test('chacun voit les autres participants, avec leur nom et le rôle de '
        'l\'hôte', () async {
      await aliceSharesWithBobAndCarole();

      await eventually(
        () =>
            alice.state.others.map((other) => other.name).join(',') ==
            'Bob,Carole',
      );
      await eventually(
        () =>
            carole.state.others.map((other) => other.name).join(',') ==
            'Alice,Bob',
      );
      expect(carole.state.others.first.isHost, isTrue);
      expect(carole.state.me?.name, 'Carole');
      expect(carole.state.me?.isHost, isFalse);
    });

    test('rejoindre une salle qui n\'existe pas termine le partage', () async {
      bob.join(relay, room: 'salle-inconnue');

      await eventually(() => bob.state.status == CollaborationStatus.ended);
      expect(bob.state.end, CollaborationEnd.roomNotFound);
      expect(bob.store.isShared, isFalse);
    });
  });

  group('modifications', () {
    setUp(aliceSharesWithBobAndCarole);

    test('les modifications de chacun arrivent chez tous, et les copies '
        'restent identiques, même faites en même temps', () async {
      await Future.wait([
        alice.write(1, 0, 'Alice'),
        bob.write(2, 0, 'Bob'),
        carole.write(3, 0, 'Carole'),
        // The same cell, by all three: the order of the host decides.
        alice.write(4, 1, 'Alice'),
        bob.write(4, 1, 'Bob'),
        carole.write(4, 1, 'Carole'),
      ]);

      await _expectSameCopies([alice, bob, carole]);
      expect(await carole.cell(1, 0), const TextValue('Alice'));
      expect(await alice.cell(2, 0), const TextValue('Bob'));
      expect(await bob.cell(3, 0), const TextValue('Carole'));
    });

    test('la modification d\'un invité est finie une fois écrite chez lui : '
        'ce qui la suit la lit', () async {
      await bob.write(1, 0, 'Bob');
      expect(await bob.cell(1, 0), const TextValue('Bob'));
    });

    test('chacun n\'annule que ses propres modifications', () async {
      await bob.write(1, 0, 'Bob');
      await alice.write(1, 1, 'Alice');
      await _expectSameCopies([alice, bob, carole]);

      expect(await bob.service.undo(), isTrue);

      await _expectSameCopies([alice, bob, carole]);
      expect(await alice.cell(1, 0), isNull);
      expect(await alice.cell(1, 1), const TextValue('Alice'));
      expect(carole.service.history.canUndo, isFalse);
    });

    test('une modification que l\'hôte ne peut plus appliquer n\'est écrite '
        'nulle part, et son auteur le sait', () async {
      final draft = await alice.service.createSheet(name: 'Brouillon');
      await _expectSameCopies([alice, bob, carole]);

      // Bob adds a row to the sheet that Alice deletes at the same moment:
      // his edit reaches her once the sheet is gone.
      final bobAddsARow = bob.service.addRow(draft.id);
      final aliceDeletesTheSheet = alice.service.deleteSheet(draft.id);
      await Future.wait([bobAddsARow, aliceDeletesTheSheet]);

      await _expectSameCopies([alice, bob, carole]);
      expect(
        (await bob.store.sheets.getSheets()).map((sheet) => sheet.name),
        isNot(contains('Brouillon')),
      );
      await eventually(() => bob.refusals.length == 1);
      expect(alice.refusals, isEmpty);
    });
  });

  group('présence', () {
    setUp(aliceSharesWithBobAndCarole);

    test('chacun voit la feuille et la sélection des autres', () async {
      final sheet = await alice.firstSheet();
      final selection = SharedCell(
        (await alice.row(2)).id,
        (await alice.column(1)).id,
      );

      alice.session.showPosition(sheet.id, selection);

      for (final device in [bob, carole]) {
        await eventually(
          () => device.state.others.first.selection == selection,
          reason: device.name,
        );
        expect(device.state.others.first.sheetId, sheet.id);
      }
      expect(alice.state.me?.selection, selection);
    });

    test('un nouveau nom se voit chez les autres', () async {
      bob.session.rename('Robert');
      await eventually(
        () => alice.state.others.any((other) => other.name == 'Robert'),
      );
    });

    test('celui qui arrive voit où sont déjà les autres', () async {
      final sheet = await alice.firstSheet();
      alice.session.showPosition(
        sheet.id,
        SharedRows([(await alice.row(0)).id]),
      );
      await eventually(() => bob.state.others.first.selection is SharedRows);

      final david = _Device('David');
      addTearDown(david.close);
      david.join(relay);
      await _connected(david);

      await eventually(() => david.state.others.first.selection is SharedRows);
    });

    test('un invité qui quitte le partage disparaît chez les autres', () async {
      await bob.session.leave();

      await eventually(
        () => alice.state.others.map((other) => other.name).join() == 'Carole',
      );
      expect(bob.state.status, CollaborationStatus.ended);
      expect(bob.state.end, CollaborationEnd.left);
      expect(relay.peersOf(_room), hasLength(2));
    });
  });

  group('fin et départs', () {
    setUp(aliceSharesWithBobAndCarole);

    test('l\'hôte qui arrête le partage le termine pour tous : chacun garde '
        'sa copie, qu\'il modifie seul ensuite', () async {
      await bob.write(1, 0, 'Bob');
      await _expectSameCopies([alice, bob, carole]);

      await alice.session.leave();

      for (final device in [bob, carole]) {
        await eventually(
          () => device.state.status == CollaborationStatus.ended,
          reason: device.name,
        );
        expect(device.state.end, CollaborationEnd.stoppedByHost);
        expect(device.store.isShared, isFalse);
      }
      await bob.write(1, 0, 'Seul');
      expect(await bob.cell(1, 0), const TextValue('Seul'));
      expect(await carole.cell(1, 0), const TextValue('Bob'));
    });

    test('quand l\'hôte perd la connexion, l\'invité arrivé le premier '
        'devient l\'hôte ; l\'ancien revient en invité avec ce qu\'il a '
        'modifié entre-temps', () async {
      relay.loseConnection(_room, 'p1');
      await eventually(() => bob.state.isHost);
      await eventually(
        () => alice.state.status == CollaborationStatus.reconnecting,
      );

      // Written while Alice is away from the room, which goes on without her.
      await alice.write(1, 0, 'Alice hors connexion');
      await carole.write(2, 0, 'Carole');
      await _expectSameCopies([bob, carole]);
      expect(await bob.cell(2, 0), const TextValue('Carole'));

      // Alice comes back as host, is refused, and joins as a guest.
      await eventually(
        () =>
            alice.state.status == CollaborationStatus.connected &&
            !alice.state.isHost,
      );
      await _expectSameCopies([bob, alice, carole]);
      expect(await carole.cell(1, 0), const TextValue('Alice hors connexion'));
      expect(relay.hostOf(_room), bob.state.me?.peerId);
    });
  });

  group('face à un hôte qui ne répond pas comme prévu', () {
    late _ScriptedPeer host;

    setUp(() async {
      host = await _ScriptedPeer.open(relay, asHost: true);
      bob.join(relay);
    });

    Future<void> sendTheWorkbook({required int sequence}) async {
      final sync = await host.receivedData('sync');
      expect(sync, isNotNull);
      host.send('p2', {
        'kind': 'snapshot',
        'sequence': sequence,
        'name': 'Budget',
        'workbook': await _encodedWorkbookOf(alice.store),
      });
      await _connected(bob);
    }

    test('un invité qui a manqué une modification redemande le classeur '
        'entier', () async {
      await sendTheWorkbook(sequence: 3);
      final sheet = await alice.firstSheet();

      host.send('all', {
        'kind': 'ordered',
        'sequence': 5,
        'author': 'p1',
        'batch': 'lot-5',
        'operations': [RenameSheet(sheet.id, 'Manqué').toJson()],
      });

      await host.receivedData('sync', count: 2);
      expect(bob.state.status, CollaborationStatus.synchronizing);
      expect((await bob.firstSheet()).name, isNot('Manqué'));

      await alice.store.sheets.renameSheet(sheet.id, 'Manqué');
      host.send('p2', {
        'kind': 'snapshot',
        'sequence': 5,
        'name': 'Budget',
        'workbook': await _encodedWorkbookOf(alice.store),
      });
      await _connected(bob);
      expect((await bob.firstSheet()).name, 'Manqué');
    });

    test('une modification écrite par une autre version arrête le partage '
        'plutôt que de faire différer la copie', () async {
      await sendTheWorkbook(sequence: 0);

      host.send('all', {
        'kind': 'ordered',
        'sequence': 1,
        'author': 'p1',
        'batch': 'lot-1',
        'operations': [
          {'op': 'operationDuFutur'},
        ],
      });

      await eventually(() => bob.state.status == CollaborationStatus.ended);
      expect(bob.state.end, CollaborationEnd.incompatibleVersion);
    });

    test('un classeur illisible arrête le partage', () async {
      await host.receivedData('sync');
      host.send('p2', {
        'kind': 'snapshot',
        'sequence': 0,
        'name': 'Budget',
        'workbook': base64Encode(utf8.encode('pas un classeur')),
      });

      await eventually(() => bob.state.status == CollaborationStatus.ended);
      expect(bob.state.end, CollaborationEnd.incompatibleVersion);
    });

    test('une modification en route quand la connexion se perd est renvoyée, '
        'et finie quand l\'hôte la reconnaît', () async {
      await sendTheWorkbook(sequence: 0);

      final edit = bob.write(1, 0, 'Bob');
      final sent = await host.receivedData('edits');
      relay.loseConnection(_room, 'p2');

      // Bob comes back as p3, asks for the workbook, then sends his edit again.
      await host.receivedData('sync', count: 2);
      host.send('p3', {
        'kind': 'snapshot',
        'sequence': 0,
        'name': 'Budget',
        'workbook': await _encodedWorkbookOf(alice.store),
      });
      final sentAgain = await host.receivedData('edits', count: 2);
      expect(sentAgain['batch'], sent['batch']);

      host.send('p3', {'kind': 'known', 'batch': sent['batch']});
      await edit;
      expect(bob.refusals, isEmpty);
    });

    test('une modification que l\'hôte refuse se termine sans rien '
        'écrire', () async {
      await sendTheWorkbook(sequence: 0);

      final edit = bob.write(1, 0, 'Bob');
      final sent = await host.receivedData('edits');
      host.send('p2', {'kind': 'refused', 'batch': sent['batch']});
      await edit;

      expect(await bob.cell(1, 0), isNull);
      expect(bob.service.history.canUndo, isFalse);
      await eventually(() => bob.refusals.length == 1);
    });
  });

  group('face à un invité', () {
    late _ScriptedPeer guest;

    setUp(() async {
      alice.share(relay);
      await _connected(alice);
      guest = await _ScriptedPeer.open(relay, asHost: false);
    });

    test('l\'hôte envoie le classeur à qui le demande, avec le numéro de sa '
        'dernière modification', () async {
      await alice.write(1, 0, 'Une');
      await alice.write(1, 1, 'Deux');

      guest.send('host', {'kind': 'sync'});
      final snapshot = await guest.receivedData('snapshot');

      expect(snapshot['sequence'], 2);
      expect(snapshot['name'], 'Budget');
      expect(
        encodeWorkbookJson(
          decodeWorkbookFile(base64Decode(snapshot['workbook']! as String)),
        ),
        await contentOf(alice.store),
      );
    });

    test('l\'hôte numérote la modification d\'un invité, la publie à tous, '
        'et reconnaît celle qu\'il reçoit deux fois', () async {
      final row = await alice.row(1);
      final column = await alice.column(0);
      final edit = {
        'kind': 'edits',
        'batch': 'lot-de-l-invité',
        'operations': [
          SetCell(row.id, column.id, const TextValue('x')).toJson(),
        ],
      };

      guest.send('host', edit);
      final ordered = await guest.receivedData('ordered');
      expect(ordered['sequence'], 1);
      expect(ordered['author'], 'p2');
      expect(await alice.cell(1, 0), const TextValue('x'));

      guest.send('host', edit);
      final known = await guest.receivedData('known');
      expect(known['batch'], 'lot-de-l-invité');
      expect(guest.dataOf('ordered'), hasLength(1));
    });

    test('l\'hôte refuse à son auteur une modification qu\'il ne sait pas '
        'lire', () async {
      guest.send('host', {
        'kind': 'edits',
        'batch': 'lot-illisible',
        'operations': [
          {'op': 'operationDuFutur'},
        ],
      });

      final refused = await guest.receivedData('refused');
      expect(refused['batch'], 'lot-illisible');
    });
  });
}
