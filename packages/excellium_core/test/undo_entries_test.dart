import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// The entries of the history: their names, going back to one of them, and
/// undoing one alone while the later ones stay.
void main() {
  late InMemoryStore store;
  late WorkbookService service;
  late DateTime now;
  late Sheet sheet;

  Future<List<SheetRow>> rows([Sheet? of]) =>
      store.rows.getRows((of ?? sheet).id);

  Future<List<ColumnDef>> columns([Sheet? of]) =>
      store.columns.getColumns((of ?? sheet).id);

  Future<CellValue?> cellAt(int row, int column) async =>
      (await rows())[row][(await columns())[column].id];

  Future<void> write(int row, int column, CellValue? value) async =>
      service.setValue((await rows())[row], (await columns())[column], value);

  List<HistoryEntry> done() => service.history.done;

  List<String> labels() => [for (final entry in done()) entry.label];

  setUp(() async {
    store = InMemoryStore();
    now = DateTime(2026, 12, 8, 10);
    service = WorkbookService(
      store,
      history: UndoHistory(store, clock: () => now),
    );
    // Six Text columns, A to F, and 20 rows; not part of the history.
    await service.ensureDefaultSheet();
    sheet = (await store.sheets.getSheets()).single;
  });

  tearDown(() => store.close());

  group('étapes nommées', () {
    test('chaque modification entre sous un nom, la plus ancienne en '
        'premier', () async {
      await write(0, 0, const TextValue('A'));
      await write(0, 0, null);
      await service.resizeColumn((await columns())[0], 200);
      await service.renameColumn((await columns())[1], 'Prix');
      await service.addRow(sheet.id);
      final all = await rows();
      await service.deleteRows([all[2], all[3]]);
      await service.createSheet(name: 'Équipe');

      expect(labels(), [
        'Saisie dans « A », ligne 1',
        'Effacement de « A », ligne 1',
        'Largeur de la colonne « A »',
        'Renommage de la colonne « B » en « Prix »',
        'Ajout d\'une ligne',
        'Suppression de 2 lignes',
        'Ajout de la feuille « Équipe »',
      ]);
    });

    test('une saisie lettre par lettre garde le nom et l\'heure de sa '
        'première lettre', () async {
      final firstLetterAt = now;
      for (final text in ['B', 'Bu', 'Bud']) {
        await service.setFormula((await columns())[0], text);
        now = now.add(const Duration(milliseconds: 300));
      }

      expect(labels(), ['Formule de la colonne « A »']);
      expect(done().single.at, firstLetterAt);
    });

    test('annuler et rétablir font passer l\'étape d\'une liste à '
        'l\'autre', () async {
      for (final text in ['1', '2', '3']) {
        await write(0, 0, TextValue(text));
      }
      final [first, second, third] = done();

      await service.undo();
      await service.undo();
      expect(service.history.done, [first]);
      expect(service.history.undone, [second, third]);

      await service.redo();
      expect(service.history.done, [first, second]);
      expect(service.history.undone, [third]);
    });

    test('un groupe porte son nom, sinon celui de sa première '
        'modification', () async {
      await service.history.group(() async {
        await write(0, 0, const TextValue('A'));
        await write(1, 0, const TextValue('B'));
      }, label: 'Assistant : « Remplis »');
      await service.history.group(() async {
        await write(2, 0, const TextValue('C'));
        await write(3, 0, const TextValue('D'));
      });

      expect(labels(), [
        'Assistant : « Remplis »',
        'Saisie dans « A », ligne 3',
      ]);
    });

    test(
      'un groupe en cours peut s\'annuler dès sa première écriture',
      () async {
        var changes = 0;
        final subscription = service.history.changes.listen((_) => changes++);
        final groupMayEnd = Completer<void>();
        final group = service.history.group(() async {
          await write(0, 0, const TextValue('A'));
          await groupMayEnd.future;
        });
        await Future<void>.delayed(Duration.zero);

        expect(service.history.canUndo, isTrue);
        expect(service.history.done, isEmpty);
        expect(changes, 1);

        groupMayEnd.complete();
        await group;
        await subscription.cancel();
        expect(labels(), ['Saisie dans « A », ligne 1']);
      },
    );

    test('une écriture qui ne change rien n\'entre pas dans '
        'l\'historique', () async {
      final column = (await columns())[0];
      await service.setPillColor(column, 'Rouge', null);
      await service.reorderCategories(column, [
        for (final category in column.categories) category.id,
      ]);

      expect(service.history.canUndo, isFalse);
    });
  });

  group('revenir à un point', () {
    late List<HistoryEntry> entries;

    setUp(() async {
      for (final text in ['1', '2', '3', '4']) {
        await write(0, 0, TextValue(text));
      }
      entries = done();
    });

    test('revenir à une étape annule les suivantes, qui restent à '
        'rétablir', () async {
      await service.history.goTo(entries[1]);

      expect(await cellAt(0, 0), const TextValue('2'));
      expect(service.history.done, entries.sublist(0, 2));
      expect(service.history.undone, entries.sublist(2));
    });

    test(
      'revenir à une étape annulée la rétablit, avec celles d\'avant',
      () async {
        await service.history.goTo(entries[0]);
        await service.history.goTo(entries[2]);

        expect(await cellAt(0, 0), const TextValue('3'));
        expect(service.history.undone, [entries[3]]);
      },
    );

    test('revenir au début annule tout', () async {
      await service.history.goTo(null);

      expect(await cellAt(0, 0), isNull);
      expect(service.history.done, isEmpty);
      expect(service.history.undone, entries);
    });

    test('revenir à l\'étape en cours ne change rien', () async {
      var changes = 0;
      final subscription = service.history.changes.listen((_) => changes++);

      await service.history.goTo(entries.last);
      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();

      expect(changes, 0);
      expect(service.history.done, entries);
    });
  });

  group('annuler une seule étape', () {
    test('les modifications suivantes restent, et l\'annulation devient une '
        'étape', () async {
      await write(0, 0, const TextValue('A'));
      await write(1, 0, const TextValue('B'));
      final first = done().first;

      await service.revert(first);

      expect(await cellAt(0, 0), isNull);
      expect(await cellAt(1, 0), const TextValue('B'));
      expect(labels(), [
        'Saisie dans « A », ligne 1',
        'Saisie dans « A », ligne 2',
        'Annulation : Saisie dans « A », ligne 1',
      ]);
      expect(done().last.revertedEntry, first);
      expect(service.history.canRedo, isFalse);
    });

    test('Ctrl+Z défait l\'annulation, puis la rétablit', () async {
      await write(0, 0, const TextValue('A'));
      await write(1, 0, const TextValue('B'));
      await service.revert(done().first);

      await service.undo();
      expect(await cellAt(0, 0), const TextValue('A'));
      expect(await cellAt(1, 0), const TextValue('B'));

      await service.redo();
      expect(await cellAt(0, 0), isNull);
    });

    test(
      'une modification plus récente de la même cellule est écrasée',
      () async {
        await write(0, 0, const TextValue('A'));
        await write(0, 0, const TextValue('B'));

        await service.revert(done().first);

        expect(await cellAt(0, 0), isNull);
      },
    );

    test('une colonne ne reprend que les réglages que l\'étape avait '
        'changés', () async {
      await service.resizeColumn((await columns())[0], 200);
      await service.renameColumn((await columns())[0], 'Prix');

      await service.revert(done().first);

      final column = (await columns())[0];
      expect(column.width, ColumnDef.defaultWidth);
      expect(column.name, 'Prix');
    });

    test('une vue ne reprend que ce que l\'étape avait changé', () async {
      final column = (await columns())[0];
      final view = await service.saveView(sheet.id, ViewSpec(), name: 'Suivi');
      final recording = service.history.recordingStore;
      await service.history.change(
        'Renommage de la vue',
        () => recording.views.updateView(view.copyWith(name: 'Suivi 2')),
      );
      await service.history.change(
        'Colonne masquée',
        () async => recording.views.updateView(
          (await store.views.getView(view.id))!
              .copyWith(spec: ViewSpec(hiddenColumnIds: {column.id})),
        ),
      );

      await service.revert(done()[1]);

      final saved = (await store.views.getView(view.id))!;
      expect(saved.name, 'Suivi');
      expect(saved.spec.hiddenColumnIds, {column.id});
    });

    test('une colonne ajoutée puis remplie disparaît avec ses valeurs, que '
        'Ctrl+Z rend', () async {
      final added = await service.addColumn(sheet.id);
      await service.setValue((await rows())[0], added, const TextValue('X'));

      await service.revert(done().first);
      expect(await columns(), hasLength(6));

      await service.undo();
      final back = await columns();
      expect(back.last.id, added.id);
      expect((await rows())[0][added.id], const TextValue('X'));
    });

    test('des lignes supprimées reviennent à leur place', () async {
      for (var i = 0; i < 5; i++) {
        await write(i, 0, TextValue('$i'));
      }
      final before = await rows();
      await service.deleteRows([before[1], before[3]]);
      await write(0, 0, const TextValue('x'));

      await service.revert(done()[5]);

      final after = await rows();
      expect(after.map((row) => row.id), before.map((row) => row.id));
      expect(after[0][(await columns())[0].id], const TextValue('x'));
      expect(after[3][(await columns())[0].id], const TextValue('3'));
    });

    test('une feuille supprimée revient avec son contenu', () async {
      await write(2, 1, const TextValue('Z'));
      final other = await service.createSheet(name: 'Équipe');
      await service.deleteSheet(sheet.id);
      await service.renameSheet(other, 'Équipe 2');

      await service.revert(done()[2]);

      expect((await store.sheets.getSheets()).map((s) => s.name), [
        'Feuille 1',
        'Équipe 2',
      ]);
      expect(await cellAt(2, 1), const TextValue('Z'));
    });

    test('un déplacement annulé seul garde les feuilles ajoutées '
        'depuis', () async {
      final other = await service.createSheet(name: 'B');
      await service.moveSheet(0, 1);
      final third = await service.createSheet(name: 'C');

      await service.revert(done()[1]);

      expect((await store.sheets.getSheets()).map((s) => s.id), [
        sheet.id,
        other.id,
        third.id,
      ]);
    });

    test('la dernière feuille du classeur n\'est pas supprimée', () async {
      final other = await service.createSheet(name: 'Équipe');
      await service.deleteSheet(sheet.id);

      await service.revert(done().first);

      expect((await store.sheets.getSheets()).map((s) => s.id), [other.id]);
      expect(await columns(other), isNotEmpty);
    });

    test('la dernière colonne d\'une feuille n\'est pas supprimée', () async {
      final added = await service.addColumn(sheet.id);
      await service.deleteColumns([
        for (final column in await columns())
          if (column.id != added.id) column,
      ]);

      await service.revert(done().first);

      expect((await columns()).map((c) => c.id), [added.id]);
    });

    test('ce qui a été supprimé depuis est laissé de côté, sans nouvelle '
        'étape', () async {
      await write(1, 0, const TextValue('A'));
      await service.deleteRow((await rows())[1]);

      await service.revert(done().first);

      expect(done(), hasLength(2));
      expect(await rows(), hasLength(19));
    });

    test('une étape annulée ne s\'annule pas seule', () async {
      await write(0, 0, const TextValue('A'));
      final entry = done().single;
      await service.undo();

      await service.revert(entry);

      expect(done(), isEmpty);
      expect(service.history.undone, [entry]);
      expect(await cellAt(0, 0), isNull);
    });
  });

  group('réparation après une annulation isolée', () {
    test('une valeur reprend le type de sa colonne', () async {
      await write(0, 0, const TextValue('12'));
      await service.changeColumnType((await columns())[0], ColumnType.number);
      await write(1, 0, const NumberValue(5));

      await service.revert(done()[1]);

      expect((await columns())[0].type, ColumnType.text);
      expect(await cellAt(0, 0), const TextValue('12'));
      expect(await cellAt(1, 0), const TextValue('5'));
    });

    test('une catégorie définie depuis reste dans celles de sa '
        'colonne', () async {
      await service.changeColumnType(
        (await columns())[0],
        ColumnType.singleCategory,
      );
      service.history.clear();
      await write(0, 0, CategoryValue.ofNewCategories(['Rouge']));
      await write(1, 0, CategoryValue.ofNewCategories(['Vert']));

      await service.revert(done().first);

      final column = (await columns())[0];
      expect(await cellAt(0, 0), isNull);
      expect(column.categoryNamesOf(await cellAt(1, 0)), ['Vert']);
      expect(column.categoryNames, ['Vert']);
    });

    test('une référence perd les lignes qui n\'existent plus', () async {
      final team = await service.createSheet(
        name: 'Équipe',
        columnCount: 1,
        rowCount: 1,
      );
      await service.changeColumnType(
        (await columns())[1],
        ColumnType.reference,
      );
      await service.configureReference(
        (await columns())[1],
        ReferenceConfig(targetSheetId: team.id),
      );
      service.history.clear();
      final person = await service.addRow(team.id);
      await write(0, 1, ReferenceValue([person.id]));

      await service.revert(done().first);

      expect(await rows(team), hasLength(1));
      expect(await cellAt(0, 1), isNull);
    });

    test('une colonne Référence perd sa feuille liée disparue', () async {
      final team = await service.createSheet(name: 'Équipe');
      await service.changeColumnType(
        (await columns())[1],
        ColumnType.reference,
      );
      await service.configureReference(
        (await columns())[1],
        ReferenceConfig(targetSheetId: team.id),
      );

      await service.revert(done().first);

      expect(await store.sheets.getSheets(), [sheet]);
      final reference = (await columns())[1].reference!;
      expect(reference.targetSheetId, isNull);
    });

    test('une vue ne cite plus une colonne disparue', () async {
      final added = await service.addColumn(sheet.id);
      final view = await service.saveView(
        sheet.id,
        ViewSpec(hiddenColumnIds: {added.id}),
        name: 'Sans la colonne',
      );

      await service.revert(done().first);

      final saved = (await store.views.getView(view.id))!;
      expect(saved.spec.hiddenColumnIds, isEmpty);
    });
  });

  group('transactions', () {
    test('une transaction qui échoue n\'enregistre pas ce qu\'elle avait '
        'écrit', () async {
      final before = await rows();
      await service.history.group(() async {
        await write(0, 0, const TextValue('A'));
        await expectLater(
          service.atomically(() async {
            await service.deleteRow((await rows())[1]);
            throw StateError('refusé');
          }),
          throwsStateError,
        );
      });
      expect((await rows()).map((row) => row.id), before.map((row) => row.id));

      expect(await service.undo(), isTrue);
      final after = await rows();
      expect(after.map((row) => row.id), before.map((row) => row.id));
      expect(after.map((row) => row.position), [
        for (var i = 0; i < 20; i++) i,
      ]);
      expect(after.first[(await columns())[0].id], isNull);
    });

    test('deux annulations lancées sans attendre s\'appliquent l\'une après '
        'l\'autre', () async {
      for (final text in ['1', '2', '3']) {
        await write(0, 0, TextValue(text));
      }

      final first = service.undo();
      final second = service.undo();

      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(await cellAt(0, 0), const TextValue('1'));
      expect(await service.redo(), isTrue);
      expect(await cellAt(0, 0), const TextValue('2'));
    });
  });

  // Enter saves the input without waiting: a Ctrl+Z right after it reaches
  // the history while the input is still being saved.
  group('annuler pendant une modification', () {
    test('Ctrl+Z juste après une saisie l\'annule, elle, une fois '
        'enregistrée', () async {
      await write(0, 0, const TextValue('A'));
      final row = (await rows())[1];
      final column = (await columns())[0];

      final input = service.enterText(row, column, 'B');
      final undone = service.undo();
      await input;
      expect(await undone, isTrue);

      expect(await cellAt(1, 0), isNull);
      expect(await cellAt(0, 0), const TextValue('A'));
      expect(labels(), ['Saisie dans « A », ligne 1']);
      expect(await service.redo(), isTrue);
      expect(await cellAt(1, 0), const TextValue('B'));
    });

    test('Ctrl+Z pendant l\'écriture d\'une valeur l\'annule, elle', () async {
      await write(0, 0, const TextValue('A'));
      final row = (await rows())[1];
      final column = (await columns())[0];

      final input = service.setValue(row, column, const TextValue('B'));
      final undone = service.undo();
      await input;
      expect(await undone, isTrue);

      expect(await cellAt(1, 0), isNull);
      expect(await cellAt(0, 0), const TextValue('A'));
      expect(await service.redo(), isTrue);
      expect(await cellAt(1, 0), const TextValue('B'));
    });

    test('Ctrl+Z juste après avoir renommé une feuille annule le '
        'renommage', () async {
      await write(0, 0, const TextValue('A'));

      final renamed = service.renameSheet(sheet, 'Budget');
      final undone = service.undo();
      await renamed;
      await undone;

      expect((await store.sheets.getSheets()).single.name, sheet.name);
      expect(await cellAt(0, 0), const TextValue('A'));
    });

    test('une modification commencée pendant une annulation vient après '
        'elle', () async {
      await write(0, 0, const TextValue('A'));
      await write(1, 0, const TextValue('B'));
      final row = (await rows())[2];
      final column = (await columns())[0];

      final undone = service.undo();
      final input = service.setValue(row, column, const TextValue('C'));
      await undone;
      await input;

      expect(await cellAt(1, 0), isNull);
      expect(await cellAt(2, 0), const TextValue('C'));
      expect(labels(), [
        'Saisie dans « A », ligne 1',
        'Saisie dans « A », ligne 3',
      ]);
      expect(service.history.canRedo, isFalse);
      await service.undo();
      expect(await cellAt(2, 0), isNull);
      expect(await cellAt(0, 0), const TextValue('A'));
    });

    test('pendant un groupe, Ctrl+Z annule ce qu\'il a déjà écrit sans '
        'attendre sa fin', () async {
      final groupMayEnd = Completer<void>();
      final group = service.history.group(() async {
        await write(0, 0, const TextValue('A'));
        await groupMayEnd.future;
        await write(1, 0, const TextValue('B'));
      });
      await Future<void>.delayed(Duration.zero);

      expect(await service.undo(), isTrue);
      expect(await cellAt(0, 0), isNull);

      groupMayEnd.complete();
      await group;
      expect(await cellAt(1, 0), const TextValue('B'));
      expect(await service.undo(), isTrue);
      expect(await cellAt(1, 0), isNull);
    });
  });
}
