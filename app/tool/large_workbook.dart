// Writes a large `.excellium` workbook, to measure the application on it:
//
//   cd app && dart run tool/large_workbook.dart 100000 /tmp/taches-100k.excellium
//
// "Équipe" has 200 people; "Tâches" has the given number of rows over 13
// columns of every type, with a formula, a reference to "Équipe", calculation
// cells and saved views (filter and sort, kanban, calendar, timeline). The
// content only depends on the number of rows.
import 'dart:io';
import 'dart:math';

import 'package:excellium_core/excellium_core.dart';

void main(List<String> arguments) {
  if (arguments.length != 2) {
    stderr.writeln(
      'Usage : dart run tool/large_workbook.dart <lignes> <fichier>',
    );
    exit(64);
  }
  final rowCount = int.parse(arguments[0]);
  final file = File(arguments[1]);
  file.writeAsBytesSync(encodeWorkbookFile(largeWorkbook(rowCount)));
  stdout.writeln(
    '${file.path} : $rowCount lignes, ${file.lengthSync()} octets',
  );
}

WorkbookContent largeWorkbook(int rowCount) {
  final random = Random(rowCount);
  T pick<T>(List<T> values) => values[random.nextInt(values.length)];

  const team = Sheet(id: SheetId('equipe'), name: 'Équipe', position: 0);
  const name = ColumnId('equipe-nom');
  const pole = ColumnId('equipe-pole');
  const poles = ['Design', 'Développement', 'Produit', 'Ventes'];
  const firstNames = ['Camille', 'Hugo', 'Inès', 'Léo', 'Manon', 'Nathan'];
  const lastNames = ['Martin', 'Petit', 'Moreau', 'Laurent', 'Garnier'];
  final people = [
    for (var index = 0; index < 200; index++)
      SheetRow(
        id: RowId('personne-$index'),
        sheetId: team.id,
        position: index,
        cells: {
          name: TextValue('${pick(firstNames)} ${pick(lastNames)} $index'),
          pole: CategoryValue.single(pick(poles)),
        },
      ),
  ];

  const tasks = Sheet(id: SheetId('taches'), name: 'Tâches', position: 1);
  ColumnId id(String name) => ColumnId('taches-$name');
  const statuses = ['À faire', 'En cours', 'En revue', 'Terminé'];
  const labels = ['Design', 'Urgent', 'Technique', 'Client', 'Interne'];
  final columns = <ColumnDef>[
    ColumnDef(id: id('tache'), sheetId: tasks.id, position: 0, name: 'Tâche'),
    ColumnDef(
      id: id('montant'),
      sheetId: tasks.id,
      position: 1,
      name: 'Montant',
      type: ColumnType.number,
      groupCalc: '=Somme(Montant)',
    ),
    ColumnDef(
      id: id('statut'),
      sheetId: tasks.id,
      position: 2,
      name: 'Statut',
      type: ColumnType.singleCategory,
      categories: [
        for (final name in statuses) Category.identifiedByItsName(name),
      ],
    ),
    ColumnDef(
      id: id('etiquettes'),
      sheetId: tasks.id,
      position: 3,
      name: 'Étiquettes',
      type: ColumnType.multiCategory,
      categories: [
        for (final name in labels) Category.identifiedByItsName(name),
      ],
    ),
    ColumnDef(
      id: id('fait'),
      sheetId: tasks.id,
      position: 4,
      name: 'Fait',
      type: ColumnType.boolean,
    ),
    ColumnDef(
      id: id('echeance'),
      sheetId: tasks.id,
      position: 5,
      name: 'Échéance',
      type: ColumnType.date,
    ),
    ColumnDef(
      id: id('periode'),
      sheetId: tasks.id,
      position: 6,
      name: 'Période',
      type: ColumnType.event,
    ),
    ColumnDef(
      id: id('duree'),
      sheetId: tasks.id,
      position: 7,
      name: 'Durée',
      type: ColumnType.duration,
    ),
    ColumnDef(
      id: id('avancement'),
      sheetId: tasks.id,
      position: 8,
      name: 'Avancement',
      type: ColumnType.percent,
    ),
    ColumnDef(
      id: id('distance'),
      sheetId: tasks.id,
      position: 9,
      name: 'Distance',
      type: ColumnType.quantity,
      quantityUnit: QuantityUnit.kilometer,
    ),
    ColumnDef(
      id: id('responsable'),
      sheetId: tasks.id,
      position: 10,
      name: 'Responsable',
      type: ColumnType.reference,
      reference: ReferenceConfig(
        targetSheetId: team.id,
        searchColumnIds: [name],
      ),
    ),
    ColumnDef(
      id: id('total'),
      sheetId: tasks.id,
      position: 11,
      name: 'Total',
      type: ColumnType.formula,
      formula: 'Montant × 2',
      calcCells: const {0: '=Somme(Total)', 1: '=Moyenne(Total)'},
    ),
    ColumnDef(id: id('notes'), sheetId: tasks.id, position: 12, name: 'Notes'),
  ];

  final firstDay = DateTime.utc(2026, 1, 1);
  const words = ['maquette', 'import', 'atelier', 'revue', 'export', 'test'];
  final rows = [
    for (var index = 0; index < rowCount; index++)
      () {
        final day = firstDay.add(Duration(days: random.nextInt(730)));
        final length = random.nextInt(5);
        return SheetRow(
          id: RowId('tache-$index'),
          sheetId: tasks.id,
          position: index,
          cells: {
            id('tache'): TextValue('${pick(words)} ${index + 1}'),
            id('montant'): NumberValue(random.nextInt(100000) / 100),
            id('statut'): CategoryValue.single(pick(statuses)),
            id('etiquettes'): CategoryValue({pick(labels), pick(labels)}),
            if (random.nextBool()) id('fait'): const BoolValue(true),
            id('echeance'): DateValue.fromDateTime(day),
            id('periode'): random.nextBool()
                ? EventValue.allDay(
                    DateValue.fromDateTime(day),
                    DateValue.fromDateTime(day.add(Duration(days: length))),
                  )
                : EventValue.timed(
                    day.add(Duration(hours: 8 + length)),
                    day.add(Duration(hours: 10 + length, minutes: 30)),
                  ),
            id('duree'): DurationValue(
              Duration(minutes: 15 * (1 + random.nextInt(32))),
            ),
            id('avancement'): NumberValue(random.nextInt(101).toDouble()),
            id('distance'): NumberValue(random.nextInt(50000) / 10),
            id('responsable'): ReferenceValue([pick(people).id]),
            if (random.nextInt(4) == 0)
              id('notes'): TextValue(
                'À revoir avec le client avant la livraison ${index + 1}.',
              ),
          },
        );
      }(),
  ];

  ViewSpec spec({
    ViewLayout layout = const ViewLayout.grid(),
    RowQuery? query,
    ColumnId? groupBy,
  }) => ViewSpec(layout: layout, query: query, groupBy: groupBy);
  final views = [
    SavedView(
      id: const ViewId('vue-en-cours'),
      sheetId: tasks.id,
      name: 'En cours, par échéance',
      position: 0,
      spec: spec(
        query: RowQuery(
          sort: SortSpec(id('echeance')),
          filters: {
            id('statut'): CategoryAnyOf(['En cours']),
          },
        ),
      ),
    ),
    SavedView(
      id: const ViewId('vue-statut'),
      sheetId: tasks.id,
      name: 'Par statut',
      position: 1,
      spec: spec(groupBy: id('statut')),
    ),
    SavedView(
      id: const ViewId('vue-kanban'),
      sheetId: tasks.id,
      name: 'Kanban',
      position: 2,
      spec: spec(layout: ViewLayout.kanban(id('statut'))),
    ),
    SavedView(
      id: const ViewId('vue-calendrier'),
      sheetId: tasks.id,
      name: 'Calendrier',
      position: 3,
      spec: spec(layout: ViewLayout.calendar(id('periode'))),
    ),
    SavedView(
      id: const ViewId('vue-chronologie'),
      sheetId: tasks.id,
      name: 'Chronologie',
      position: 4,
      spec: spec(
        layout: ViewLayout.timeline(id('periode')),
        groupBy: id('statut'),
      ),
    ),
  ];

  return WorkbookContent([
    SheetContent(
      sheet: team,
      columns: [
        ColumnDef(id: name, sheetId: team.id, position: 0, name: 'Nom'),
        ColumnDef(
          id: pole,
          sheetId: team.id,
          position: 1,
          name: 'Pôle',
          type: ColumnType.singleCategory,
          categories: [
            for (final name in poles) Category.identifiedByItsName(name),
          ],
        ),
      ],
      rows: people,
    ),
    SheetContent(sheet: tasks, columns: columns, rows: rows, views: views),
  ]);
}
