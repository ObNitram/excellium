import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// Type, unit and relation given to several columns at once, as the menu of a
/// selection of columns does.
void main() {
  late InMemoryStore store;
  late WorkbookService service;
  late Sheet team;
  late Sheet tasks;

  Future<List<ColumnDef>> columns(Sheet sheet) =>
      store.columns.getColumns(sheet.id);
  Future<List<SheetRow>> rows(Sheet sheet) => store.rows.getRows(sheet.id);
  Future<List<CellValue?>> valuesOf(ColumnDef column) async => [
    for (final row in await rows(tasks)) row[column.id],
  ];

  /// "Tâches": a Text column ("12", "Maquette") and a Number column (3, 5);
  /// "Équipe", one column.
  setUp(() async {
    store = InMemoryStore();
    service = WorkbookService(store);
    team = await service.createSheet(
      name: 'Équipe',
      columnCount: 1,
      rowCount: 1,
    );
    tasks = await service.createSheet(
      name: 'Tâches',
      columnCount: 3,
      rowCount: 2,
    );
    var cols = await columns(tasks);
    await service.changeColumnType(cols[1], ColumnType.number);
    cols = await columns(tasks);
    final taskRows = await rows(tasks);
    for (final (row, text, number) in [
      (taskRows[0], '12', 3),
      (taskRows[1], 'Maquette', 5),
    ]) {
      await store.rows.setCell(row.id, cols[0].id, TextValue(text));
      await store.rows.setCell(
        row.id,
        cols[1].id,
        NumberValue(number.toDouble()),
      );
    }
    service.history.clear();
  });

  tearDown(() => store.close());

  group('changer le type', () {
    test('un filtre de vue enregistrée qui ne s\'applique plus au nouveau type '
        'part ; celui qui s\'applique encore reste', () async {
      final [text, number, _] = await columns(tasks);
      await store.views.createView(
        tasks.id,
        name: 'Filtrée',
        spec: ViewSpec(
          query: RowQuery(
            filters: {
              text.id: const TextContains('Maq'),
              number.id: const NumberRange(min: 4),
            },
          ),
        ),
      );

      await service.changeColumnsType([text, number], ColumnType.percent);

      final spec = (await store.views.getViews(tasks.id)).single.spec;
      expect(spec.query.filters, {number.id: const NumberRange(min: 4)});
      final [percentText, percentNumber, _] = await columns(tasks);
      expect(
        applyRowQuery(await rows(tasks), [
          percentText,
          percentNumber,
        ], spec.query).map((row) => row[percentNumber.id]),
        [const NumberValue(5)],
      );

      await service.history.undo();
      expect(
        (await store.views.getViews(tasks.id)).single.spec.query.filters,
        hasLength(2),
      );
    });

    test('chaque colonne convertit ses valeurs, et le tout s\'annule d\'un '
        'coup', () async {
      final [text, number, _] = await columns(tasks);

      await service.changeColumnsType([text, number], ColumnType.text);
      await service.changeColumnsType([
        (await columns(tasks))[0],
        (await columns(tasks))[1],
      ], ColumnType.number);

      final [textAfter, numberAfter, other] = await columns(tasks);
      expect(textAfter.type, ColumnType.number);
      expect(numberAfter.type, ColumnType.number);
      expect(other.type, ColumnType.text);
      expect(await valuesOf(textAfter), [const NumberValue(12), null]);
      expect(await valuesOf(numberAfter), [
        const NumberValue(3),
        const NumberValue(5),
      ]);

      await service.undo();
      expect((await columns(tasks)).map((c) => c.type), [
        ColumnType.text,
        ColumnType.text,
        ColumnType.text,
      ]);
      expect(await valuesOf((await columns(tasks))[0]), [
        const TextValue('12'),
        const TextValue('Maquette'),
      ]);
      await service.undo();
      expect((await columns(tasks))[1].type, ColumnType.number);
      expect(service.history.canUndo, isFalse);
    });
  });

  group('passer en Quantité dans une unité choisie', () {
    test('les textes s\'y convertissent, plutôt que dans l\'unité qu\'ils '
        'écrivent ; une colonne déjà Quantité y convertit ses nombres ; le '
        'tout s\'annule d\'un coup', () async {
      final [text, number, _] = await columns(tasks);
      await store.rows.setCell(
        (await rows(tasks))[0].id,
        text.id,
        const TextValue('3 km'),
      );
      await service.changeColumnType(number, ColumnType.quantity);
      await service.setQuantityUnit(
        (await columns(tasks))[1],
        QuantityUnit.kilometer,
      );
      service.history.clear();

      await service.changeColumnsType(
        [text, (await columns(tasks))[1]],
        ColumnType.quantity,
        quantityUnit: QuantityUnit.meter,
      );

      final [fromText, fromKilometers, _] = await columns(tasks);
      expect(fromText.type, ColumnType.quantity);
      expect(fromText.quantityUnit, QuantityUnit.meter);
      expect(await valuesOf(fromText), [const NumberValue(3000), null]);
      expect(fromKilometers.quantityUnit, QuantityUnit.meter);
      expect(await valuesOf(fromKilometers), [
        const NumberValue(3000),
        const NumberValue(5000),
      ]);

      await service.undo();
      final [text2, kilometers, _] = await columns(tasks);
      expect(text2.type, ColumnType.text);
      expect(await valuesOf(text2), [
        const TextValue('3 km'),
        const TextValue('Maquette'),
      ]);
      expect(kilometers.quantityUnit, QuantityUnit.kilometer);
      expect(await valuesOf(kilometers), [
        const NumberValue(3),
        const NumberValue(5),
      ]);
      expect(service.history.canUndo, isFalse);
    });
  });

  group('choisir l\'unité', () {
    test('chaque colonne convertit ses valeurs depuis son unité, et le tout '
        's\'annule d\'un coup', () async {
      final [_, number, other] = await columns(tasks);
      await service.changeColumnsType([number, other], ColumnType.quantity);
      final [_, inKilometers, withoutUnit] = await columns(tasks);
      await service.setQuantityUnit(inKilometers, QuantityUnit.kilometer);
      service.history.clear();

      final previousUnits = await service.setColumnsQuantityUnit([
        (await columns(tasks))[1],
        withoutUnit,
      ], QuantityUnit.meter);

      expect(previousUnits, {
        inKilometers.id: QuantityUnit.kilometer,
        withoutUnit.id: null,
      });
      final [_, inMeters, nowInMeters] = await columns(tasks);
      expect(inMeters.quantityUnit, QuantityUnit.meter);
      expect(nowInMeters.quantityUnit, QuantityUnit.meter);
      expect(await valuesOf(inMeters), [
        const NumberValue(3000),
        const NumberValue(5000),
      ]);

      await service.undo();
      expect((await columns(tasks))[1].quantityUnit, QuantityUnit.kilometer);
      expect((await columns(tasks))[2].quantityUnit, isNull);
      expect(await valuesOf((await columns(tasks))[1]), [
        const NumberValue(3),
        const NumberValue(5),
      ]);
      expect(service.history.canUndo, isFalse);
    });

    test('une unité que les colonnes ont déjà n\'entre pas dans '
        'l\'historique', () async {
      final [_, number, other] = await columns(tasks);
      await service.changeColumnsType([number, other], ColumnType.quantity);
      await service.setColumnsQuantityUnit([
        (await columns(tasks))[1],
        (await columns(tasks))[2],
      ], QuantityUnit.meter);
      service.history.clear();

      await service.setColumnsQuantityUnit([
        (await columns(tasks))[1],
        (await columns(tasks))[2],
      ], QuantityUnit.meter);

      expect(service.history.canUndo, isFalse);
    });
  });

  group('paramétrer la relation', () {
    test('chaque colonne garde sa feuille liée quand seule la relation '
        'change, et le tout s\'annule d\'un coup', () async {
      final [text, _, other] = await columns(tasks);
      await service.changeColumnsType([text, other], ColumnType.reference);
      await service.configureReference(
        (await columns(tasks))[0],
        ReferenceConfig(targetSheetId: team.id),
      );
      service.history.clear();

      await service.configureColumnsReference([
        (await columns(tasks))[0],
        (await columns(tasks))[2],
      ], (current) => current.copyWith(cardinality: Cardinality.many));

      final [linked, _, unlinked] = await columns(tasks);
      expect(linked.reference?.targetSheetId, team.id);
      expect(linked.reference?.cardinality, Cardinality.many);
      expect(unlinked.reference?.targetSheetId, isNull);
      expect(unlinked.reference?.cardinality, Cardinality.many);

      await service.undo();
      expect((await columns(tasks))[0].reference?.cardinality, Cardinality.one);
      expect((await columns(tasks))[2].reference?.cardinality, Cardinality.one);
      expect(service.history.canUndo, isFalse);
    });
  });
}
