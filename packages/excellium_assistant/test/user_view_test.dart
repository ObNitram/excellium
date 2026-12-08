import 'dart:convert';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  group('describeUserView', () {
    test('la feuille montrée, sans sélection, dans une vue complète', () async {
      expect(await describeUserView(book.context), {
        'shown_sheet': {'id': book.tasks.id.value, 'name': 'Tâches'},
        'selection': null,
        'view': {
          'layout': 'grid',
          'sort': null,
          'filters': <Object?>[],
          'group_by_column_id': null,
          'hidden_column_ids': <Object?>[],
        },
      });
    });

    test('une cellule sélectionnée : sa colonne et le numéro de sa '
        'ligne', () async {
      final budget = await book.column('Budget');
      book.selection = (
        columnIds: [budget.id],
        rowIds: [(await book.rows())[1].id],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'cell',
        'column_id': budget.id.value,
        'column_name': 'Budget',
        'row': 2,
      });
    });

    test('une colonne entière sélectionnée', () async {
      final statut = await book.column('Statut');
      book.selection = (
        columnIds: [statut.id],
        rowIds: const [],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'column',
        'column_id': statut.id.value,
        'column_name': 'Statut',
      });
    });

    test('une ligne entière sélectionnée : son numéro', () async {
      book.selection = (
        columnIds: const [],
        rowIds: [(await book.rows())[2].id],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'row',
        'row': 3,
      });
    });

    test('plusieurs lignes entières sélectionnées : leurs numéros, dans '
        'l\'ordre de la feuille, sans celles qui ont disparu', () async {
      final rows = await book.rows();
      book.selection = (
        columnIds: const [],
        rowIds: [rows[2].id, const RowId('gone'), rows[0].id],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'rows',
        'rows': [1, 3],
      });
    });

    test('plusieurs colonnes entières sélectionnées', () async {
      final budget = await book.column('Budget');
      final statut = await book.column('Statut');
      book.selection = (
        columnIds: [statut.id, budget.id],
        rowIds: const [],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'columns',
        'columns': [
          {'column_id': budget.id.value, 'column_name': 'Budget'},
          {'column_id': statut.id.value, 'column_name': 'Statut'},
        ],
      });
    });

    test('une plage de cellules : ses colonnes et les numéros de ses lignes, '
        'dans l\'ordre de la feuille', () async {
      final budget = await book.column('Budget');
      final statut = await book.column('Statut');
      final rows = await book.rows();
      book.selection = (
        columnIds: [statut.id, budget.id],
        rowIds: [rows[1].id, rows[0].id],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'cells',
        'columns': [
          {'column_id': budget.id.value, 'column_name': 'Budget'},
          {'column_id': statut.id.value, 'column_name': 'Statut'},
        ],
        'rows': [1, 2],
      });
    });

    test('une plage dont une seule cellule reste est une cellule', () async {
      final budget = await book.column('Budget');
      book.selection = (
        columnIds: [budget.id],
        rowIds: [(await book.rows())[2].id, const RowId('gone')],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'cell',
        'column_id': budget.id.value,
        'column_name': 'Budget',
        'row': 3,
      });
    });

    test('une sélection restée sur une ligne disparue est ignorée', () async {
      book.selection = (
        columnIds: const [],
        rowIds: [const RowId('gone')],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], isNull);
    });

    test('une case de calcul sélectionnée : sa ligne à partir de 1', () async {
      final budget = await book.column('Budget');
      book.selection = (
        columnIds: [budget.id],
        rowIds: const [],
        calcCellIndex: 0,
      );

      expect((await describeUserView(book.context))['selection'], {
        'kind': 'calc_cell',
        'column_id': budget.id.value,
        'column_name': 'Budget',
        'line': 1,
      });
    });

    test('une sélection restée sur une colonne disparue est ignorée', () async {
      book.selection = (
        columnIds: [const ColumnId('gone')],
        rowIds: const [],
        calcCellIndex: null,
      );

      expect((await describeUserView(book.context))['selection'], isNull);
    });

    test('la vue : tri, filtres de chaque sorte, regroupement, colonnes '
        'masquées et affichage', () async {
      final budget = await book.column('Budget');
      final statut = await book.column('Statut');
      final responsable = await book.column('Responsable');
      final tache = await book.column('Tâche');
      book.views[book.tasks.id] = ViewSpec(
        layout: ViewLayout.kanban(statut.id),
        query: RowQuery(
          sort: SortSpec(budget.id, ascending: false),
          filters: {
            tache.id: const TextContains('a'),
            budget.id: const NumberRange(min: 700),
            statut.id: CategoryAnyOf(['À faire']),
            responsable.id: ReferenceAnyOf([
              (await book.rows(book.team))[2].id,
            ]),
            // An inactive filter hides nothing: it is not mentioned.
            (await book.column('Durée')).id: const DurationRange(),
          },
        ),
        groupBy: statut.id,
        hiddenColumnIds: [tache.id],
      );

      expect((await describeUserView(book.context))['view'], {
        'layout': 'kanban',
        'sort': {'column_id': budget.id.value, 'descending': true},
        'filters': [
          {'column_id': tache.id.value, 'contains': 'a'},
          {'column_id': budget.id.value, 'min': 700.0},
          {
            'column_id': statut.id.value,
            'any_of': ['À faire'],
          },
          {
            'column_id': responsable.id.value,
            'linked_rows': [3],
          },
        ],
        'group_by_column_id': statut.id.value,
        'hidden_column_ids': [tache.id.value],
      });
    });

    test('suit la feuille que l\'utilisateur regarde', () async {
      book.shownSheetId = book.team.id;

      expect((await describeUserView(book.context))['shown_sheet'], {
        'id': book.team.id.value,
        'name': 'Équipe',
      });
    });

    test('sans feuille montrée, le dit simplement', () async {
      book.shownSheetId = null;

      expect(await describeUserView(book.context), {'shown_sheet': null});
    });
  });

  group('messageWithUserView', () {
    test('place le bloc avant les mots de l\'utilisateur, en JSON', () {
      final text = messageWithUserView('Trie cette colonne.', {
        'shown_sheet': {'id': 's1', 'name': 'Tâches'},
      });

      final match = RegExp(
        r'^<user_view>\n(.*)\n</user_view>\n\n(.*)$',
        dotAll: true,
      ).firstMatch(text)!;
      expect(jsonDecode(match.group(1)!), {
        'shown_sheet': {'id': 's1', 'name': 'Tâches'},
      });
      expect(match.group(2), 'Trie cette colonne.');
    });

    test('pour une conversation reprise, prévient le modèle avant le bloc', () {
      final text = messageWithUserView('Et maintenant ?', {
        'shown_sheet': null,
      }, resumesPastConversation: true);

      expect(text, startsWith('$conversationResumedNotice\n\n<user_view>\n'));
      expect(text, endsWith('\n</user_view>\n\nEt maintenant ?'));
      expect(conversationResumedNotice, startsWith('<conversation_resumed>\n'));
      expect(conversationResumedNotice, endsWith('\n</conversation_resumed>'));
      expect(conversationResumedNotice, contains('read it again'));
    });

    test('les consignes expliquent au modèle le bloc d\'une reprise', () {
      expect(assistantInstructions, contains('<conversation_resumed>'));
    });
  });
}
