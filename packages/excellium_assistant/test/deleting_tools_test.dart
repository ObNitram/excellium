import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  group('delete_rows', () {
    test('demande l\'accord puis supprime les lignes et renumérote', () async {
      final output = await book.run('delete_rows', {
        'sheet_id': book.tasks.id.value,
        'rows': [3, 1],
      });

      expect(
        book.askedConfirmations.single.question,
        'Supprimer 2 lignes de la feuille « Tâches » ?',
      );
      expect(
        book.askedConfirmations.single.detail,
        'Lignes 1 et 3. 17 valeurs seront supprimées. Ctrl+Z annule la '
        'suppression.',
      );
      expect(book.askedConfirmations.single.confirmLabel, 'Supprimer');
      expect(output['deleted_rows'], [1, 3]);
      expect(output['row_count'], 3);
      expect(await book.columnTexts('Tâche'), ['Import CSV', '', '']);
    });

    test('pour une seule ligne, la question la nomme', () async {
      await book.run('delete_rows', {
        'sheet_id': book.tasks.id.value,
        'rows': [2],
      });

      expect(
        book.askedConfirmations.single.question,
        'Supprimer la ligne 2 de la feuille « Tâches » ?',
      );
      expect(
        book.askedConfirmations.single.detail,
        '8 valeurs seront supprimées. Ctrl+Z annule la suppression.',
      );
    });

    test('sans l\'accord de l\'utilisateur, rien n\'est supprimé', () async {
      book.userAgrees = false;

      final result = await book.call('delete_rows', {
        'sheet_id': book.tasks.id.value,
        'rows': [1],
      });

      expect(result.outcome, ToolCallOutcome.declined);
      expect(await book.rows(), hasLength(5));
      expect(book.service.history.canUndo, isFalse);
    });

    test('des lignes vides se suppriment sans rien demander', () async {
      await book.run('delete_rows', {
        'sheet_id': book.tasks.id.value,
        'rows': [4, 5],
      });

      expect(book.askedConfirmations, isEmpty);
      expect(await book.rows(), hasLength(3));
    });

    test('retire la ligne des cellules Référence qui la visaient', () async {
      await book.run('delete_rows', {
        'sheet_id': book.team.id.value,
        'rows': [1],
      });

      expect(await book.cell(1, 'Responsable'), isNull);
      expect(await book.cell(2, 'Responsable'), isNotNull);
    });

    test('refuse une ligne qui n\'existe pas, sans rien demander', () async {
      expect(
        await book.rejection('delete_rows', {
          'sheet_id': book.tasks.id.value,
          'rows': [1, 8],
        }),
        contains('has no row 8'),
      );
      expect(book.askedConfirmations, isEmpty);
      expect(await book.rows(), hasLength(5));
    });

    test('refuse une liste vide', () async {
      expect(
        await book.rejection('delete_rows', {
          'sheet_id': book.tasks.id.value,
          'rows': <Object?>[],
        }),
        '"rows" is empty.',
      );
    });

    test('s\'annule d\'un coup', () async {
      await book.service.history.group(
        () => book.run('delete_rows', {
          'sheet_id': book.tasks.id.value,
          'rows': [1, 2, 3],
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await book.columnTexts('Tâche'), [
        'Maquette',
        'Import CSV',
        'Atelier client',
        '',
        '',
      ]);
      expect(book.service.history.canUndo, isFalse);
    });
  });

  group('delete_column', () {
    test('demande l\'accord en annonçant ce qui sera perdu, puis '
        'supprime', () async {
      final output = await book.run('delete_column', {
        'column_id': await book.columnId('Budget'),
      });

      expect(
        book.askedConfirmations.single.question,
        'Supprimer la colonne « Budget » de la feuille « Tâches » ?',
      );
      expect(
        book.askedConfirmations.single.detail,
        '3 valeurs seront supprimées. Ctrl+Z annule la suppression.',
      );
      expect(output['deleted_column'], 'Budget');
      expect(
        (await book.columns()).map((column) => column.label),
        isNot(contains('Budget')),
      );
    });

    test('une colonne vide ou à une seule valeur le dit', () async {
      await book.service.addColumn(book.team.id);
      await book.run('delete_column', {
        'column_id': (await book.columns(book.team)).last.id.value,
      });
      expect(
        book.askedConfirmations.last.detail,
        'Aucune valeur ne sera perdue. Ctrl+Z annule la suppression.',
      );

      await book.store.rows.setCell(
        (await book.rows(book.team)).first.id,
        (await book.column('Pôle', book.team)).id,
        null,
      );
      await book.store.rows.setCell(
        (await book.rows(book.team))[1].id,
        (await book.column('Pôle', book.team)).id,
        null,
      );
      await book.run('delete_column', {
        'column_id': await book.columnId('Pôle', book.team),
      });
      expect(
        book.askedConfirmations.last.detail,
        'Une valeur sera supprimée. Ctrl+Z annule la suppression.',
      );
    });

    test('sans l\'accord de l\'utilisateur, la colonne reste', () async {
      book.userAgrees = false;

      final result = await book.call('delete_column', {
        'column_id': await book.columnId('Budget'),
      });

      expect(result.outcome, ToolCallOutcome.declined);
      expect(await book.columns(), hasLength(10));
    });

    test('retire la colonne de la vue que l\'utilisateur regarde', () async {
      final budget = await book.column('Budget');
      final statut = await book.column('Statut');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(
          sort: SortSpec(budget.id),
          filters: {
            budget.id: const NumberRange(min: 700),
            statut.id: CategoryAnyOf(['À faire']),
          },
        ),
        hiddenColumnIds: [budget.id],
      );

      await book.run('delete_column', {'column_id': budget.id.value});

      final view = book.view(book.tasks.id);
      expect(view.query.sort, isNull);
      expect(view.query.filters.keys, [statut.id]);
      expect(view.hiddenColumnIds, isEmpty);
    });

    test('refuse de supprimer la dernière colonne, sans rien '
        'demander', () async {
      await book.service.deleteColumn(await book.column('Pôle', book.team));

      expect(
        await book.rejection('delete_column', {
          'column_id': await book.columnId('Nom', book.team),
        }),
        contains('a sheet always keeps at least one column'),
      );
      expect(book.askedConfirmations, isEmpty);
      expect(await book.columns(book.team), hasLength(1));
    });
  });

  group('delete_sheet', () {
    test('demande l\'accord en annonçant les colonnes qui seront '
        'vidées', () async {
      final output = await book.run('delete_sheet', {
        'sheet_id': book.team.id.value,
      });

      expect(
        book.askedConfirmations.single.question,
        'Supprimer la feuille « Équipe » ?',
      );
      expect(
        book.askedConfirmations.single.detail,
        'Ses colonnes, ses lignes et ses vues enregistrées seront supprimées. '
        'Ctrl+Z annule la suppression. La colonne « Responsable » (Tâches) y '
        'fait référence : elle sera vidée.',
      );
      expect(output['deleted_sheet'], 'Équipe');
      expect((await book.sheets()).map((sheet) => sheet.name), ['Tâches']);
      expect(await book.cell(1, 'Responsable'), isNull);
    });

    test('plusieurs colonnes liées sont toutes annoncées', () async {
      await book.run('add_column', {
        'sheet_id': book.tasks.id.value,
        'name': 'Renforts',
        'type': 'reference',
      });
      await book.run('set_column_reference', {
        'column_id': await book.columnId('Renforts'),
        'linked_sheet_id': book.team.id.value,
      });

      await book.run('delete_sheet', {'sheet_id': book.team.id.value});

      expect(
        book.askedConfirmations.single.detail,
        endsWith(
          'Les colonnes « Responsable » (Tâches) et « Renforts » (Tâches) y '
          'font référence : elles seront vidées.',
        ),
      );
    });

    test('une feuille à laquelle rien ne fait référence ne parle pas de '
        'colonnes vidées', () async {
      await book.run('delete_sheet', {'sheet_id': book.tasks.id.value});

      expect(
        book.askedConfirmations.single.detail,
        'Ses colonnes, ses lignes et ses vues enregistrées seront supprimées. '
        'Ctrl+Z annule la suppression.',
      );
    });

    test('sans l\'accord de l\'utilisateur, la feuille reste', () async {
      book.userAgrees = false;

      final result = await book.call('delete_sheet', {
        'sheet_id': book.team.id.value,
      });

      expect(result.outcome, ToolCallOutcome.declined);
      expect(await book.sheets(), hasLength(2));
    });

    test(
      'refuse de supprimer la dernière feuille, sans rien demander',
      () async {
        await book.service.deleteSheet(book.team.id);

        expect(
          await book.rejection('delete_sheet', {
            'sheet_id': book.tasks.id.value,
          }),
          contains('a workbook always keeps at least one sheet'),
        );
        expect(book.askedConfirmations, isEmpty);
        expect(await book.sheets(), hasLength(1));
      },
    );
  });
}
