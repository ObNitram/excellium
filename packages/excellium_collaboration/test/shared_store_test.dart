import 'dart:async';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The host as a guest sees it, without a relay: it answers each edit as the
/// test says.
final class _HostOfTheGuest implements WorkbookSharing {
  _HostOfTheGuest(this._guestStore);

  final SharedStore _guestStore;
  final List<List<StoreOperation>> submittedEdits = [];
  SubmittedEditOutcome answer = SubmittedEditOutcome.written;
  bool hasSentTheWorkbook = true;

  /// Runs before the answer, while the edit waits for it.
  Future<void> Function()? beforeAnswering;

  @override
  bool get ordersEdits => false;

  @override
  bool get holdsSharedWorkbook => hasSentTheWorkbook;

  @override
  void published(List<StoreOperation> operations) =>
      throw StateError('Seul l\'hôte publie ses modifications.');

  @override
  Future<SubmittedEditOutcome> submitted(
    List<StoreOperation> operations,
  ) async {
    submittedEdits.add(operations);
    await beforeAnswering?.call();
    if (answer == SubmittedEditOutcome.written) {
      await _guestStore.applyOrderedEdit(operations);
    }
    return answer;
  }
}

/// What the guests see of the host, without a relay.
final class _GuestsOfTheHost implements WorkbookSharing {
  final List<List<StoreOperation>> publishedEdits = [];

  @override
  bool get ordersEdits => true;

  @override
  bool get holdsSharedWorkbook => true;

  @override
  void published(List<StoreOperation> operations) =>
      publishedEdits.add(operations);

  @override
  Future<SubmittedEditOutcome> submitted(List<StoreOperation> operations) =>
      throw StateError('L\'hôte ne soumet pas ses modifications.');
}

void main() {
  late SharedStore store;
  late WorkbookService service;
  late Sheet sheet;
  late ColumnDef column;

  Future<SheetRow> firstRow() async =>
      (await store.rows.getRows(sheet.id)).first;

  Future<CellValue?> firstCell() async => (await firstRow())[column.id];

  setUp(() async {
    store = SharedStore(newDeviceStore());
    service = WorkbookService(store);
    await service.ensureDefaultSheet();
    sheet = (await store.sheets.getSheets()).single;
    column = (await store.columns.getColumns(sheet.id)).first;
  });

  tearDown(() => store.close());

  test('sans partage, les écritures vont au stockage de l\'appareil', () async {
    expect(store.isShared, isFalse);
    await service.setValue(await firstRow(), column, const TextValue('A'));
    expect(await firstCell(), const TextValue('A'));
    expect(service.history.canUndo, isTrue);
  });

  group('chez l\'hôte', () {
    late _GuestsOfTheHost guests;

    setUp(() {
      guests = _GuestsOfTheHost();
      store.sharing = guests;
    });

    test('chaque modification est écrite, puis publiée d\'un bloc, dans '
        'l\'ordre des écritures', () async {
      await service.setValue(await firstRow(), column, const TextValue('A'));
      await service.renameSheet(sheet, 'Budget');

      expect(await firstCell(), const TextValue('A'));
      expect(guests.publishedEdits.map((edit) => edit.single.toJson()['op']), [
        'setCell',
        'renameSheet',
      ]);
      expect(service.history.canUndo, isTrue);
    });

    test('la modification d\'un invité est écrite et numérotée, sans entrer '
        'dans l\'historique de l\'hôte', () async {
      final row = await firstRow();
      var numbered = false;

      final written = await store.applyEditOfGuest([
        SetCell(row.id, column.id, const TextValue('De l\'invité')),
      ], whenWritten: () => numbered = true);

      expect(written, isTrue);
      expect(numbered, isTrue);
      expect(await firstCell(), const TextValue('De l\'invité'));
      expect(service.history.canUndo, isFalse);
      expect(guests.publishedEdits, isEmpty);
    });

    test('la modification d\'un invité qui ne s\'applique plus est refusée, '
        'sans rien en écrire', () async {
      final before = await contentOf(store);
      final rowOfADeletedSheet = SheetRow(
        id: const RowId('ligne-de-l-invité'),
        sheetId: const SheetId('feuille-supprimée'),
        position: 0,
      );
      var numbered = false;

      final written = await store.applyEditOfGuest([
        RenameSheet(sheet.id, 'Renommée par l\'invité'),
        AddRows(const SheetId('feuille-supprimée'), [rowOfADeletedSheet]),
      ], whenWritten: () => numbered = true);

      expect(written, isFalse);
      expect(numbered, isFalse);
      expect(await contentOf(store), before);
    });

    test('le classeur entier se lit entre deux modifications', () async {
      var read = false;
      final content = await store.readWholeWorkbook(
        whenRead: () => read = true,
      );
      expect(read, isTrue);
      expect(content.sheets.single.sheet, sheet);
      expect(encodeWorkbookJson(content), await contentOf(store));
    });
  });

  group('chez un invité', () {
    late _HostOfTheGuest host;
    late List<void> refusals;

    setUp(() {
      host = _HostOfTheGuest(store);
      store.sharing = host;
      refusals = [];
      store.refusedEdits.listen(refusals.add);
    });

    test('une modification n\'est écrite qu\'une fois ordonnée par l\'hôte, '
        'et entre alors dans l\'historique', () async {
      CellValue? whileWaiting = const TextValue('pas lu');
      host.beforeAnswering = () async => whileWaiting = await firstCell();

      await service.setValue(await firstRow(), column, const TextValue('A'));

      expect(whileWaiting, isNull);
      expect(host.submittedEdits.single.single, isA<SetCell>());
      expect(await firstCell(), const TextValue('A'));
      expect(service.history.canUndo, isTrue);
      expect(refusals, isEmpty);
    });

    test('refusée par l\'hôte, elle se termine normalement, sans rien '
        'écrire ni entrer dans l\'historique, et le dit', () async {
      final row = await firstRow();
      host.answer = SubmittedEditOutcome.refused;

      final outcome = await store.outcomeOf(
        () => service.setValue(row, column, const TextValue('A')),
      );

      expect(outcome.someEditNotWritten, isTrue);
      expect(await firstCell(), isNull);
      expect(service.history.canUndo, isFalse);
      await eventually(() => refusals.length == 1);
    });

    test(
      'une modification acceptée ne compte pas parmi les refusées',
      () async {
        final row = await firstRow();
        final outcome = await store.outcomeOf(
          () => service.setValue(row, column, const TextValue('A')),
        );
        expect(outcome.someEditNotWritten, isFalse);
      },
    );

    test('un Ctrl+Z refusé garde l\'étape à annuler, un Ctrl+Y refusé celle '
        'à rétablir', () async {
      await service.setValue(await firstRow(), column, const TextValue('A'));

      host.answer = SubmittedEditOutcome.refused;
      expect(await service.undo(), isFalse);
      expect(await firstCell(), const TextValue('A'));
      expect(service.history.canUndo, isTrue);
      expect(service.history.canRedo, isFalse);

      host.answer = SubmittedEditOutcome.written;
      expect(await service.undo(), isTrue);
      expect(await firstCell(), isNull);

      host.answer = SubmittedEditOutcome.refused;
      expect(await service.redo(), isFalse);
      expect(await firstCell(), isNull);
      expect(service.history.canRedo, isTrue);

      host.answer = SubmittedEditOutcome.written;
      expect(await service.redo(), isTrue);
      expect(await firstCell(), const TextValue('A'));
      await eventually(() => refusals.length == 2);
    });

    test('quand le partage s\'arrête avant que l\'hôte réponde, la '
        'modification est écrite dans la copie, qui n\'est plus qu\'à '
        'l\'appareil', () async {
      host
        ..answer = SubmittedEditOutcome.sharingEnded
        ..beforeAnswering = () async => store.sharing = null;

      await service.setValue(await firstRow(), column, const TextValue('A'));

      expect(await firstCell(), const TextValue('A'));
      expect(service.history.canUndo, isTrue);
      expect(await service.undo(), isTrue);
      expect(await firstCell(), isNull);
      expect(refusals, isEmpty);
    });

    test('… sauf si les modifications des autres reçues entre-temps ne lui '
        'laissent rien à modifier', () async {
      host
        ..answer = SubmittedEditOutcome.sharingEnded
        ..beforeAnswering = () async {
          await store.applyOrderedEdit([DeleteSheet(sheet.id)]);
          store.sharing = null;
        };

      await service.addRow(sheet.id);

      expect(await store.sheets.getSheets(), isEmpty);
      expect(service.history.canUndo, isFalse);
      await eventually(() => refusals.length == 1);
    });

    test('avant d\'avoir reçu le classeur de l\'hôte, ses modifications '
        'restent sur l\'appareil : le classeur reçu les remplacera', () async {
      host.hasSentTheWorkbook = false;

      await service.setValue(await firstRow(), column, const TextValue('A'));

      expect(host.submittedEdits, isEmpty);
      expect(await firstCell(), const TextValue('A'));
    });

    test('une transaction commencée avant le partage reste sur l\'appareil '
        'jusqu\'à sa fin', () async {
      store.sharing = null;
      final sharingStarted = Completer<void>();
      final transaction = store.transaction(() async {
        await store.rows.setCell(
          (await firstRow()).id,
          column.id,
          const TextValue('avant'),
        );
        await sharingStarted.future;
        await store.sheets.renameSheet(sheet.id, 'pendant');
      });

      store.sharing = host;
      sharingStarted.complete();
      await transaction;

      expect(host.submittedEdits, isEmpty);
      expect(await firstCell(), const TextValue('avant'));
      expect((await store.sheets.getSheets()).single.name, 'pendant');
    });

    test('les modifications des autres sont écrites sans entrer dans '
        'l\'historique : chacun n\'annule que les siennes', () async {
      await store.applyOrderedEdit([
        SetCell((await firstRow()).id, column.id, const TextValue('De Bob')),
      ]);

      expect(await firstCell(), const TextValue('De Bob'));
      expect(service.history.canUndo, isFalse);
      expect(host.submittedEdits, isEmpty);
    });

    test('le classeur de l\'hôte remplace la copie, identifiants '
        'compris', () async {
      final hostStore = newDeviceStore();
      addTearDown(hostStore.close);
      final hostSheet = await hostStore.sheets.createSheet(name: 'De l\'hôte');
      final hostColumn = await hostStore.columns.addColumn(
        hostSheet.id,
        name: 'Titre',
      );
      final hostRow = await hostStore.rows.addRow(hostSheet.id);
      await hostStore.rows.setCell(
        hostRow.id,
        hostColumn.id,
        const TextValue('Bonjour'),
      );
      final content = decodeWorkbookJson(await contentOf(hostStore));
      var replaced = false;

      await store.replaceWholeWorkbook(
        content,
        whenReplaced: () => replaced = true,
      );

      expect(replaced, isTrue);
      expect(await contentOf(store), await contentOf(hostStore));
    });
  });
}
