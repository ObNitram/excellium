import 'dart:convert';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Records what the host publishes, without a relay.
final class _PublishedEdits implements WorkbookSharing {
  final List<List<StoreOperation>> edits = [];

  @override
  bool get ordersEdits => true;

  @override
  bool get holdsSharedWorkbook => true;

  @override
  void published(List<StoreOperation> operations) => edits.add(operations);

  @override
  Future<SubmittedEditOutcome> submitted(List<StoreOperation> operations) =>
      throw StateError('Seul un invité soumet ses modifications.');
}

void main() {
  late SharedStore author;
  late ExcelliumStore copy;
  late _PublishedEdits published;

  setUp(() {
    author = SharedStore(newDeviceStore());
    copy = newDeviceStore();
    published = _PublishedEdits();
    author.sharing = published;
  });

  tearDown(() async {
    await author.close();
    await copy.close();
  });

  /// Sends the edits published so far to [copy] as they travel, through JSON,
  /// and checks it is then identical to [author].
  Future<void> expectCopyIdenticalOnceReplicated() async {
    for (final edit in published.edits) {
      final travelled = jsonDecode(
        jsonEncode([for (final op in edit) op.toJson()]),
      ) as List<Object?>;
      await copy.transaction(() async {
        for (final json in travelled) {
          await StoreOperation.fromJson(json).applyTo(copy);
        }
      });
    }
    published.edits.clear();
    expect(await contentOf(copy), await contentOf(author));
  }

  test('chaque sorte d\'écriture, passée en JSON, fait de la copie le '
      'double de l\'original, identifiants compris', () async {
    final tasks = await author.sheets.createSheet(name: 'Tâches');
    final archives = await author.sheets.createSheet(name: 'Archives');
    final title = await author.columns.addColumn(tasks.id, name: 'Titre');
    final amount = await author.columns.addColumn(
      tasks.id,
      name: 'Montant',
      type: ColumnType.number,
    );
    final due = await author.columns.addColumn(
      tasks.id,
      name: 'Échéance',
      type: ColumnType.date,
    );
    final meeting = await author.columns.addColumn(
      tasks.id,
      name: 'Réunion',
      type: ColumnType.event,
    );
    final spent = await author.columns.addColumn(
      tasks.id,
      name: 'Temps passé',
      type: ColumnType.duration,
    );
    final status = await author.columns.addColumn(
      tasks.id,
      name: 'Statut',
      type: ColumnType.singleCategory,
    );
    final done = await author.columns.addColumn(
      tasks.id,
      name: 'Fait',
      type: ColumnType.boolean,
    );
    final linked = await author.columns.addColumn(
      tasks.id,
      name: 'Liées',
      type: ColumnType.reference,
    );
    await author.columns.updateColumn(
      status.copyWith(
        categories: const [
          Category(id: 'en-cours', name: 'En cours'),
          Category(id: 'fini', name: 'Fini'),
        ],
        width: 180,
      ),
    );
    final first = await author.rows.addRow(tasks.id);
    final second = await author.rows.addRow(tasks.id);
    final third = SheetRow(
      id: const RowId('ligne-ajoutée'),
      sheetId: tasks.id,
      position: 2,
      height: 44,
      cells: {title.id: const TextValue('Ajoutée entière')},
      styles: {title.id: const CellStyle(italic: true)},
    );
    await author.rows.addRows(tasks.id, [third]);
    await expectCopyIdenticalOnceReplicated();

    await author.rows.setCell(first.id, title.id, const TextValue('Devis'));
    await author.rows.setCell(first.id, amount.id, const NumberValue(1234.5));
    await author.rows.setCell(first.id, due.id, DateValue(2026, 12, 12));
    await author.rows.setCell(
      first.id,
      meeting.id,
      EventValue.timed(DateTime(2026, 12, 14, 9), DateTime(2026, 12, 14, 10)),
    );
    await author.rows.setCell(
      second.id,
      meeting.id,
      EventValue.allDay(DateValue(2026, 12, 15), DateValue(2026, 12, 16)),
    );
    await author.rows.setCell(
      first.id,
      spent.id,
      const DurationValue(Duration(hours: 2, minutes: 30)),
    );
    await author.rows.setCell(
      first.id,
      status.id,
      CategoryValue.single('en-cours'),
    );
    await author.rows.setCell(first.id, done.id, const BoolValue(true));
    await author.rows.setCell(
      first.id,
      linked.id,
      ReferenceValue([second.id, third.id]),
    );
    await author.rows.setCellsOfColumn(amount.id, {
      second.id: const NumberValue(-3),
      third.id: const NumberValue(0.25),
    });
    await author.rows.setCell(third.id, title.id, null);
    await author.rows.setCellStyle(
      first.id,
      title.id,
      const CellStyle(
        bold: true,
        align: TextAlignment.center,
        textColor: 0xFF2B8A3E,
      ),
    );
    await author.rows.setCellStyle(third.id, title.id, null);
    await author.rows.setRowHeight(first.id, 40);
    await author.rows.setRowHeight(third.id, null);
    await expectCopyIdenticalOnceReplicated();

    await author.columns.updateColumn(title.copyWith(name: 'Intitulé'));
    await author.columns.reorderColumns(tasks.id, [
      for (final column in (await author.columns.getColumns(tasks.id)).reversed)
        column.id,
    ]);
    await author.rows.moveRowsTo(tasks.id, {third.id: 0});
    await author.sheets.renameSheet(tasks.id, 'Tâches de décembre');
    await author.sheets.reorderSheets([archives.id, tasks.id]);
    await expectCopyIdenticalOnceReplicated();

    final board = await author.views.createView(
      tasks.id,
      name: 'Tableau',
      spec: ViewSpec(
        layout: ViewLayout.kanban(status.id),
        hiddenColumnIds: [due.id],
      ),
    );
    await author.views.updateView(board.copyWith(name: 'Tableau de suivi'));
    await author.views.setDefaultView(tasks.id, board.id);
    await expectCopyIdenticalOnceReplicated();
    await author.views.setDefaultView(tasks.id, null);
    await expectCopyIdenticalOnceReplicated();

    final doneWithItsCells = (await author.columns.getColumn(done.id))!;
    await author.columns.deleteColumn(done.id);
    final secondAsItWas = (await author.rows.getRow(second.id))!;
    await author.rows.deleteRows([second.id]);
    final boardAsItWas = (await author.views.getView(board.id))!;
    await author.views.deleteView(board.id);
    await author.sheets.deleteSheet(archives.id);
    await expectCopyIdenticalOnceReplicated();

    // What undoing a deletion writes back, identifiers included.
    await author.columns.insertColumn(
      doneWithItsCells,
      cells: {first.id: const BoolValue(true)},
      styles: {first.id: const CellStyle(fillColor: 0xFFFFF3BF)},
    );
    await author.rows.insertRows([secondAsItWas]);
    await author.views.insertView(boardAsItWas);
    await author.sheets.insertSheet(archives);
    await expectCopyIdenticalOnceReplicated();
  });

  test('les écritures d\'une transaction voyagent ensemble, dans leur '
      'ordre', () async {
    final sheet = await author.sheets.createSheet(name: 'Feuille');
    await expectCopyIdenticalOnceReplicated();

    await author.transaction(() async {
      final column = await author.columns.addColumn(sheet.id, name: 'A');
      final row = await author.rows.addRow(sheet.id);
      await author.rows.setCell(row.id, column.id, const TextValue('x'));
    });

    expect(published.edits, hasLength(1));
    expect(published.edits.single.map((op) => op.toJson()['op']), [
      'insertColumn',
      'addRows',
      'setCell',
    ]);
    await expectCopyIdenticalOnceReplicated();
  });

  test('une opération qu\'une autre version a écrite, ou mal formée, est '
      'refusée plutôt que mal appliquée', () {
    for (final json in <Object?>[
      'setCell',
      {'op': 'operationDuFutur'},
      {'op': 'setCell', 'row': 3, 'column': 'c'},
      {'op': 'renameSheet', 'id': 's'},
      {'op': 'reorderSheets', 'ids': 'pas une liste'},
    ]) {
      expect(
        () => StoreOperation.fromJson(json),
        throwsFormatException,
        reason: '$json',
      );
    }
  });
}
