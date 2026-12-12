import 'dart:async';

import 'dart:convert';

import 'package:excellium_app/features/collaboration/collaboration.dart';
import 'package:excellium_app/features/collaboration/collaboration_button.dart';
import 'package:excellium_app/features/grid/cell_view.dart';
import 'package:excellium_app/features/workbooks/current_workbook.dart';
import 'package:excellium_app/features/workbooks/workbook_windows.dart';
import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_collaboration/in_memory_relay.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

final _defaultRelay = Uri.parse('wss://relais.test');
const _room = 'salle-de-test';

Uri _invitationAddress(String room, Uri relay) => Uri.parse(
  'https://excellium.test/',
).replace(queryParameters: {invitationCodeParameter: sharingCode(room, relay)});

Override _relayThrough(InMemoryRelay relay) =>
    relayAccessProvider.overrideWithValue((
      defaultAddress: _defaultRelay,
      openSocket: relay.openSocket,
      invitationAddress: _invitationAddress,
    ));

Override _invitedAs(String name) =>
    invitationAtStartupProvider.overrideWithValue((
      room: _room,
      participantName: name,
      relay: _defaultRelay,
    ));

/// The relay and the stores answer through timers of zero duration and
/// microtasks; the presence waits 60 ms between two messages.
Future<void> _letTheMessagesArrive(WidgetTester tester) async {
  for (var step = 0; step < 5; step++) {
    // Cancelling a stream subscription completes in the root zone, which the
    // fake clock of the test does not run: a leaving participant closes its
    // connection only then.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// The window leaves the shared workbook as it closes.
Future<void> _closeTheWindow(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _letTheMessagesArrive(tester);
}

Finder _field(String label) => find.widgetWithText(TextField, label);

final _nameField = _field('Votre nom, tel que les autres le verront');
final _relayField = _field('Adresse du relais');
final _codeField = _field('Code du partage, ou son lien');

FilledButton _button(WidgetTester tester, String label) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));

/// The cell [reference] of the grid shows [text].
Finder _cellShowing(String reference, String text) =>
    find.bySemanticsLabel(RegExp('^Cellule $reference\n$text'));

Future<void> _chooseInFileMenu(WidgetTester tester, String item) async {
  await tester.tap(find.text('Fichier'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

void main() {
  late Workbook book;
  late InMemoryRelay relay;

  setUp(() async {
    book = await Workbook.create();
    relay = InMemoryRelay();
  });
  tearDown(() => book.store.close());

  testWidgets('sans relais, le partage n\'est pas proposé', (tester) async {
    await pumpApp(tester, SharedStore(book.store));

    expect(find.byKey(const Key('share-workbook')), findsNothing);
    await tester.tap(find.text('Fichier'));
    await tester.pumpAndSettle();
    expect(find.text('Partager le classeur…'), findsNothing);
    expect(find.text('Rejoindre un classeur partagé…'), findsNothing);
  });

  group('partager', () {
    testWidgets('le partage passe par le relais saisi, et son code contient '
        'ce relais', (tester) async {
      final container = await pumpApp(
        tester,
        SharedStore(book.store),
        overrides: [_relayThrough(relay)],
      );
      await _chooseInFileMenu(tester, 'Partager le classeur…');
      expect(
        tester.widget<TextField>(_relayField).controller!.text,
        'wss://relais.test',
      );

      await tester.enterText(_nameField, 'Alice');
      await tester.enterText(_relayField, 'http://localhost:5190');
      await tester.tap(find.widgetWithText(FilledButton, 'Partager'));
      await _letTheMessagesArrive(tester);

      final state = container.read(collaborationProvider)!;
      final typedRelay = Uri.parse('ws://localhost:5190');
      expect(state.status, CollaborationStatus.connected);
      expect(state.isHost, isTrue);
      expect(relay.hostOf(state.room), isNotNull);
      expect(
        container.read(collaborationProvider.notifier).relayInUse,
        typedRelay,
      );
      expect(container.read(relayAddressProvider), typedRelay);
      expect(container.read(participantNameProvider), 'Alice');

      await tester.tap(find.byKey(const Key('shared-workbook')));
      await tester.pumpAndSettle();
      expect(inPanel('${state.room}@ws://localhost:5190'), findsOneWidget);
      expect(
        inPanel(_invitationAddress(state.room, typedRelay).toString()),
        findsOneWidget,
      );
      expect(inPanel('vous, hôte'), findsOneWidget);

      await tester.tap(inPanel('Arrêter le partage'));
      await _letTheMessagesArrive(tester);
      expect(container.read(collaborationProvider), isNull);
      expect(relay.roomCount, 0);
    });

    testWidgets('une adresse de relais illisible est signalée, et ne permet '
        'pas de partager', (tester) async {
      final container = await pumpApp(
        tester,
        SharedStore(book.store),
        overrides: [_relayThrough(relay)],
      );
      await tester.tap(find.byKey(const Key('share-workbook')));
      await tester.pumpAndSettle();
      await tester.enterText(_nameField, 'Alice');

      await tester.enterText(_relayField, 'ftp://relais.test');
      await tester.pump();
      expect(
        find.text('Une adresse comme relais.exemple.fr ou ws://localhost:5180'),
        findsOneWidget,
      );
      expect(_button(tester, 'Partager').onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Partager le classeur'), findsOneWidget);

      // A name alone is enough: the relay goes through wss.
      await tester.enterText(_relayField, 'relais.exemple.fr');
      // The error fades out.
      await tester.pumpAndSettle();
      expect(
        find.text('Une adresse comme relais.exemple.fr ou ws://localhost:5180'),
        findsNothing,
      );
      expect(_button(tester, 'Partager').onPressed, isNotNull);

      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(container.read(collaborationProvider), isNull);
      expect(relay.roomCount, 0);
    });
  });

  group('rejoindre', () {
    late FakeWorkbookWindows windows;

    Future<ProviderContainer> openTheJoinDialog(WidgetTester tester) async {
      windows = FakeWorkbookWindows();
      final container = await pumpApp(
        tester,
        SharedStore(book.store),
        workbookWindows: windows,
        overrides: [_relayThrough(relay)],
      );
      await _chooseInFileMenu(tester, 'Rejoindre un classeur partagé…');
      return container;
    }

    Future<void> join(WidgetTester tester, String code) async {
      await tester.enterText(_codeField, code);
      await tester.enterText(_nameField, 'Bob');
      // The button is enabled on the next frame.
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Rejoindre'));
      await tester.pumpAndSettle();
    }

    testWidgets('un code avec son relais ouvre une copie dans une nouvelle '
        'fenêtre, par ce relais', (tester) async {
      final container = await openTheJoinDialog(tester);

      await join(tester, 'abcd2345ef@relais.exemple.fr');

      final relayOfTheCode = Uri.parse('wss://relais.exemple.fr');
      expect(windows.opened, hasLength(1));
      expect(windows.invitations, [
        (room: 'abcd2345ef', participantName: 'Bob', relay: relayOfTheCode),
      ]);
      expect(container.read(relayAddressProvider), relayOfTheCode);
      expect(container.read(participantNameProvider), 'Bob');
      // This window keeps its workbook, unshared.
      expect(container.read(collaborationProvider), isNull);
    });

    testWidgets('un code sans relais passe par le dernier relais '
        'utilisé', (tester) async {
      await openTheJoinDialog(tester);

      await join(tester, 'abcd2345ef');

      expect(windows.invitations, [
        (room: 'abcd2345ef', participantName: 'Bob', relay: _defaultRelay),
      ]);
    });

    testWidgets('le lien d\'une invitation donne le code et son '
        'relais', (tester) async {
      await openTheJoinDialog(tester);
      final relayOfTheLink = Uri.parse('ws://localhost:5190');

      await join(
        tester,
        _invitationAddress('abcd2345ef', relayOfTheLink).toString(),
      );

      expect(windows.invitations, [
        (room: 'abcd2345ef', participantName: 'Bob', relay: relayOfTheLink),
      ]);
    });

    testWidgets('un code illisible est signalé, et ne permet pas de '
        'rejoindre', (tester) async {
      await openTheJoinDialog(tester);

      await tester.enterText(_codeField, 'abcd2345ef@ftp://relais.test');
      await tester.enterText(_nameField, 'Bob');
      await tester.pump();

      expect(
        find.text('Un code comme abcd2345ef@relais.exemple.fr'),
        findsOneWidget,
      );
      expect(_button(tester, 'Rejoindre').onPressed, isNull);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(windows.opened, isEmpty);
    });
  });

  group('dans un classeur partagé', () {
    late Workbook hostBook;

    setUp(() async => hostBook = await Workbook.create());
    tearDown(() => hostBook.store.close());

    testWidgets('une fenêtre ouverte avec une invitation devient une copie du '
        'classeur partagé, où chacun voit les modifications et la position '
        'des autres', (tester) async {
      final hostStore = SharedStore(hostBook.store);
      final host = CollaborationSession.host(
        store: hostStore,
        relay: _defaultRelay,
        openSocket: relay.openSocket,
        name: 'Alice Martin',
        workbookName: () => 'Budget',
        room: _room,
      );
      await _letTheMessagesArrive(tester);

      final container = await pumpApp(
        tester,
        SharedStore(InMemoryStore()),
        overrides: [_relayThrough(relay), _invitedAs('Bob')],
      );
      await _letTheMessagesArrive(tester);

      final state = container.read(collaborationProvider)!;
      expect(state.status, CollaborationStatus.connected);
      expect(state.isHost, isFalse);
      expect(container.read(workbookNameProvider), 'Budget');
      expect(
        find.descendant(
          of: find.byType(ParticipantBadge),
          matching: find.text('AM'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      expect(_cellShowing('A2', 'Import CSV'), findsOneWidget);

      // The host stands on A3.
      final rows = await hostBook.rows();
      final taskColumn = await hostBook.column('Tâche');
      host.showPosition(
        hostBook.tasks.id,
        SharedCell(rows[2].id, taskColumn.id),
      );
      await _letTheMessagesArrive(tester);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RemoteCursorName && widget.name == 'Alice Martin',
        ),
        findsOneWidget,
      );

      // The guest's edit reaches the host's copy.
      await tester.tap(cell('A2'));
      await tester.pumpAndSettle();
      await enterInEditBar(tester, 'Export');
      await _letTheMessagesArrive(tester);
      expect(await hostBook.cell(1, 'Tâche'), const TextValue('Export'));

      // The host's edit reaches the guest's grid, outside the cell the guest
      // is in.
      await WorkbookService(hostStore)
          .setValue(rows[0], taskColumn, const TextValue('Revue'));
      await _letTheMessagesArrive(tester);
      expect(_cellShowing('A1', 'Revue'), findsOneWidget);

      await _closeTheWindow(tester);
      expect(relay.peersOf(_room), hasLength(1));
      // Awaited, leaving would wait for the root zone (see
      // _letTheMessagesArrive).
      unawaited(host.leave());
      await _letTheMessagesArrive(tester);
      expect(relay.roomCount, 0);
    });

    testWidgets('une modification que l\'hôte refuse s\'efface de la grille, '
        'et un message le dit', (tester) async {
      final encodedWorkbook = base64Encode(
        encodeWorkbookFile(
          await SharedStore(hostBook.store).readWholeWorkbook(whenRead: () {}),
        ),
      );
      final opening = relay.openSocket(
        roomAddress(_defaultRelay, _room, asHost: true),
      );
      await tester.pump(Duration.zero);
      final host = await opening;
      final editsOfTheGuest = <({String from, String batch})>[];
      void send(String to, Map<String, Object?> data) =>
          host.send(jsonEncode({'to': to, 'data': data}));
      host.messages.listen((message) {
        if (jsonDecode(message) case {
          'type': 'message',
          'from': final String from,
          'data': final Map<String, Object?> data,
        }) {
          switch (data['kind']) {
            case 'sync':
              send(from, {
                'kind': 'snapshot',
                'sequence': 0,
                'name': 'Budget',
                'workbook': encodedWorkbook,
              });
            case 'edits':
              editsOfTheGuest.add((
                from: from,
                batch: data['batch']! as String,
              ));
          }
        }
      });

      final container = await pumpApp(
        tester,
        SharedStore(InMemoryStore()),
        overrides: [_relayThrough(relay), _invitedAs('Bob')],
      );
      await _letTheMessagesArrive(tester);
      expect(
        container.read(collaborationProvider)?.status,
        CollaborationStatus.connected,
      );
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      await tester.tap(cell('A2'));
      await tester.pumpAndSettle();

      await enterInEditBar(tester, 'Export');
      await _letTheMessagesArrive(tester);
      // Shown while the host has not answered.
      expect(_cellShowing('A2', 'Export'), findsOneWidget);
      expect(editsOfTheGuest, hasLength(1));

      final (:from, :batch) = editsOfTheGuest.single;
      send(from, {'kind': 'refused', 'batch': batch});
      await _letTheMessagesArrive(tester);

      expect(_cellShowing('A2', 'Import CSV'), findsOneWidget);
      expect(find.text(refusedSharedEditText), findsOneWidget);
      expect(container.read(refusedSharedEditCountProvider), 1);

      await _closeTheWindow(tester);
      await host.close();
      await _letTheMessagesArrive(tester);
    });
  });
}
