import 'package:excellium_app/features/schema/schema_model.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const team = Sheet(id: SheetId('team'), name: 'Équipe', position: 0);
  const tasks = Sheet(id: SheetId('tasks'), name: 'Tâches', position: 1);

  ColumnDef column(
    String id,
    SheetId sheetId,
    int position, {
    String name = '',
    ColumnType type = ColumnType.text,
    ReferenceConfig? reference,
  }) => ColumnDef(
    id: ColumnId(id),
    sheetId: sheetId,
    position: position,
    name: name,
    type: type,
    reference: reference,
  );

  final name = column('name', team.id, 0, name: 'Nom');
  final title = column('title', tasks.id, 0, name: 'Tâche');
  final owner = column(
    'owner',
    tasks.id,
    1,
    name: 'Responsable',
    type: ColumnType.reference,
    reference: ReferenceConfig(targetSheetId: team.id),
  );
  final helpers = column(
    'helpers',
    tasks.id,
    2,
    name: 'Renforts',
    type: ColumnType.reference,
    reference: ReferenceConfig(
      targetSheetId: team.id,
      cardinality: Cardinality.many,
    ),
  );
  final unlinked = column(
    'unlinked',
    tasks.id,
    3,
    name: 'Client',
    type: ColumnType.reference,
    reference: const ReferenceConfig(),
  );
  final lost = column(
    'lost',
    tasks.id,
    4,
    name: 'Projet',
    type: ColumnType.reference,
    reference: const ReferenceConfig(targetSheetId: SheetId('deleted')),
  );

  final schema = WorkbookSchema([
    SchemaTable(team, [name]),
    SchemaTable(tasks, [title, owner, helpers, unlinked, lost]),
  ]);

  group('liens', () {
    test('un lien par colonne Référence liée à une feuille du classeur', () {
      expect(
        [
          for (final link in schema.links)
            (link.from, link.attributeIndex, link.to, link.cardinality),
        ],
        [
          (tasks.id, 1, team.id, Cardinality.one),
          (tasks.id, 2, team.id, Cardinality.many),
        ],
      );
    });

    test('une colonne sans feuille liée, ou liée à une feuille disparue, '
        'n\'est qu\'un attribut', () {
      expect(
        schema.links.map((link) => link.attributeIndex),
        isNot(anyOf(contains(3), contains(4))),
      );
    });

    test('un classeur sans colonne Référence n\'a aucun lien', () {
      expect(
        WorkbookSchema([
          SchemaTable(team, [name]),
        ]).links,
        isEmpty,
      );
    });

    test('une colonne qui garde un lien sans être de type Référence ne '
        'compte pas', () {
      final formerReference = column(
        'former',
        tasks.id,
        0,
        reference: ReferenceConfig(targetSheetId: team.id),
      );

      expect(
        WorkbookSchema([
          SchemaTable(team, [name]),
          SchemaTable(tasks, [formerReference]),
        ]).links,
        isEmpty,
      );
    });
  });

  group('type d\'un attribut', () {
    test('le nom du type, comme dans la grille', () {
      expect(schema.typeLabel(title), 'Texte');
      expect(
        [
          for (final type in [
            ColumnType.number,
            ColumnType.percent,
            ColumnType.date,
            ColumnType.duration,
            ColumnType.singleCategory,
            ColumnType.multiCategory,
            ColumnType.boolean,
            ColumnType.formula,
          ])
            schema.typeLabel(column('c', tasks.id, 0, type: type)),
        ],
        [
          'Nombre',
          'Pourcentage',
          'Date',
          'Durée',
          'Catégorie unique',
          'Catégorie multiple',
          'Booléen',
          'Formule',
        ],
      );
    });

    test('une quantité donne son unité, une fois choisie', () {
      final quantity = column('q', tasks.id, 0, type: ColumnType.quantity);

      expect(schema.typeLabel(quantity), 'Quantité');
      expect(
        schema.typeLabel(
          quantity.copyWith(quantityUnit: QuantityUnit.kilometer),
        ),
        'Quantité (km)',
      );
    });

    test('pour une référence, la table liée et sa multiplicité', () {
      expect(schema.typeLabel(owner), 'Équipe [0..1]');
      expect(schema.typeLabel(helpers), 'Équipe [*]');
    });

    test('une référence sans table liée le dit', () {
      expect(schema.typeLabel(unlinked), 'Référence (non liée)');
      expect(schema.typeLabel(lost), 'Référence (non liée)');
    });
  });

  test('retrouve une table par sa feuille', () {
    expect(schema.table(tasks.id)!.sheet, tasks);
    expect(schema.table(const SheetId('deleted')), isNull);
  });

  test('les tables et leurs colonnes gardent l\'ordre du classeur', () {
    expect(schema.tables.map((table) => table.sheet.name), [
      'Équipe',
      'Tâches',
    ]);
    expect(schema.tables.last.columns.map((column) => column.name), [
      'Tâche',
      'Responsable',
      'Renforts',
      'Client',
      'Projet',
    ]);
  });

  test('multiplicités UML des deux bouts d\'un lien', () {
    expect(multiplicityOfLinkedRows(Cardinality.one), '0..1');
    expect(multiplicityOfLinkedRows(Cardinality.many), '*');
    expect(multiplicityOfReferringRows, '*');
  });
}
