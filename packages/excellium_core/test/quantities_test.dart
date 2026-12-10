import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

double? accepted(String input, QuantityUnit? columnUnit) {
  final result = parseCellInput(
    ColumnType.quantity,
    input,
    quantityUnit: columnUnit,
  );
  expect(result, isA<CellInputOk>(), reason: '« $input » devrait être accepté');
  return ((result as CellInputOk).value as NumberValue?)?.number;
}

CellInputError rejected(String input, QuantityUnit? columnUnit) {
  final result = parseCellInput(
    ColumnType.quantity,
    input,
    quantityUnit: columnUnit,
  );
  expect(
    result,
    isA<CellInputRejected>(),
    reason: '« $input » devrait être refusé',
  );
  return (result as CellInputRejected).error;
}

void main() {
  group('unités', () {
    test('chaque symbole désigne son unité, et elle seule', () {
      for (final unit in QuantityUnit.values) {
        for (final symbol in [unit.symbol, ...unit.otherSymbols]) {
          expect(quantityUnitWithSymbol(symbol), unit, reason: symbol);
        }
      }
    });

    test('chaque grandeur a ses unités, dans l\'ordre du catalogue', () {
      expect(QuantityDimension.count.units, [
        QuantityUnit.piece,
        QuantityUnit.bag,
        QuantityUnit.lot,
      ]);
      for (final dimension in QuantityDimension.values) {
        expect(dimension.units, isNotEmpty, reason: dimension.name);
        expect(
          dimension.units.every((unit) => unit.dimension == dimension),
          isTrue,
        );
      }
    });

    test('la casse est ignorée, sauf un M initial', () {
      expect(quantityUnitWithSymbol('KM'), QuantityUnit.kilometer);
      expect(quantityUnitWithSymbol('Kg'), QuantityUnit.kilogram);
      expect(quantityUnitWithSymbol('go'), QuantityUnit.gigabyte);
      expect(quantityUnitWithSymbol('MW'), QuantityUnit.megawatt);
      expect(quantityUnitWithSymbol('Mo'), QuantityUnit.megabyte);
      // A milliwatt and a milli-octet: not a megawatt and a megaoctet.
      expect(quantityUnitWithSymbol('mW'), isNull);
      expect(quantityUnitWithSymbol('mo'), isNull);
    });

    test('m2, m^2 et cm3 valent m², m² et cm³ ; les espaces sont ignorés', () {
      expect(quantityUnitWithSymbol('m2'), QuantityUnit.squareMeter);
      expect(quantityUnitWithSymbol('m^2'), QuantityUnit.squareMeter);
      expect(quantityUnitWithSymbol('cm3'), QuantityUnit.cubicCentimeter);
      expect(quantityUnitWithSymbol('km / h'), QuantityUnit.kilometerPerHour);
      expect(quantityUnitWithSymbol('ºC'), QuantityUnit.celsius);
    });

    test('un symbole inconnu ou vide ne désigne rien', () {
      expect(quantityUnitWithSymbol(''), isNull);
      expect(quantityUnitWithSymbol('parsec'), isNull);
      expect(quantityUnitWithSymbol('%'), isNull);
    });

    test('conversions dans chaque grandeur qui se convertit', () {
      expect(QuantityUnit.kilometer.convert(3, QuantityUnit.meter), 3000);
      expect(QuantityUnit.meter.convert(250, QuantityUnit.kilometer), 0.25);
      expect(QuantityUnit.hectare.convert(1, QuantityUnit.squareMeter), 10000);
      expect(QuantityUnit.cubicMeter.convert(1, QuantityUnit.liter), 1000);
      expect(QuantityUnit.tonne.convert(1.5, QuantityUnit.kilogram), 1500);
      expect(QuantityUnit.celsius.convert(100, QuantityUnit.fahrenheit), 212);
      expect(QuantityUnit.celsius.convert(0, QuantityUnit.kelvin), 273.15);
      expect(
        QuantityUnit.kilometerPerHour.convert(36, QuantityUnit.meterPerSecond),
        10,
      );
      expect(QuantityUnit.kilowattHour.convert(1, QuantityUnit.megajoule), 3.6);
      expect(QuantityUnit.kilowatt.convert(1.5, QuantityUnit.watt), 1500);
      expect(QuantityUnit.bar.convert(1, QuantityUnit.hectopascal), 1000);
      expect(
        QuantityUnit.gibibyte.convert(1, QuantityUnit.megabyte),
        1073.741824,
      );
    });

    test('le résultat est arrondi à 12 chiffres significatifs', () {
      expect(QuantityUnit.kilometer.convert(1.1, QuantityUnit.meter), 1100);
      expect(QuantityUnit.meter.convert(0.3, QuantityUnit.millimeter), 300);
      expect(
        QuantityUnit.kilometerPerHour.convert(100, QuantityUnit.meterPerSecond),
        27.7777777778,
      );
    });

    test('une température qui revient à son unité retrouve sa valeur', () {
      // The noise of the offset of °F is relative to that offset, not to the
      // result.
      final inCelsius = QuantityUnit.fahrenheit.convert(
        0,
        QuantityUnit.celsius,
      );
      expect(inCelsius, -17.777777778);
      final back = QuantityUnit.celsius.convert(
        inCelsius,
        QuantityUnit.fahrenheit,
      );
      expect(back, 0);
      expect(back.isNegative, isFalse);
      expect(QuantityUnit.fahrenheit.convert(32, QuantityUnit.celsius), 0);
    });

    test('ce qui se convertit : une même grandeur, hors comptage', () {
      expect(QuantityUnit.kilometer.convertsTo(QuantityUnit.meter), isTrue);
      expect(QuantityUnit.kilogram.convertsTo(QuantityUnit.meter), isFalse);
      expect(QuantityUnit.piece.convertsTo(QuantityUnit.piece), isTrue);
      expect(QuantityUnit.piece.convertsTo(QuantityUnit.bag), isFalse);
      expect(QuantityUnit.piece.convert(4, QuantityUnit.piece), 4);
      expect(
        () => QuantityUnit.bag.convert(1, QuantityUnit.piece),
        throwsArgumentError,
      );
      expect(
        () => QuantityUnit.kilogram.convert(1, QuantityUnit.meter),
        throwsArgumentError,
      );
    });
  });

  group('saisie d\'une quantité', () {
    test('un nombre seul est dans l\'unité de la colonne', () {
      expect(accepted('12,5', QuantityUnit.meter), 12.5);
      expect(accepted('1 200', QuantityUnit.meter), 1200);
      expect(accepted('-3', QuantityUnit.celsius), -3);
    });

    test('sans unité choisie, un nombre seul est accepté', () {
      expect(accepted('3', null), 3);
    });

    test('un nombre suivi d\'une unité est converti dans celle de la '
        'colonne', () {
      expect(accepted('3 km', QuantityUnit.meter), 3000);
      expect(accepted('3km', QuantityUnit.meter), 3000);
      expect(accepted('1,1 km', QuantityUnit.meter), 1100);
      expect(accepted('25 cm', QuantityUnit.meter), 0.25);
      expect(accepted('2 m', QuantityUnit.meter), 2);
      expect(accepted('2,5 m2', QuantityUnit.squareMeter), 2.5);
      expect(accepted('100 °C', QuantityUnit.fahrenheit), 212);
      expect(accepted('12 pièces', QuantityUnit.piece), 12);
    });

    test('refuse ce qui n\'est pas un nombre, ou une unité inconnue', () {
      expect(
        rejected('douze', QuantityUnit.meter),
        CellInputError.notAQuantity,
      );
      expect(rejected('km', QuantityUnit.meter), CellInputError.notAQuantity);
      expect(
        rejected('3 parsecs', QuantityUnit.meter),
        CellInputError.notAQuantity,
      );
    });

    test('refuse une unité d\'une autre grandeur', () {
      expect(
        rejected('5 kg', QuantityUnit.meter),
        CellInputError.unitOfAnotherDimension,
      );
    });

    test('refuse une unité de comptage qui n\'est pas celle de la colonne', () {
      expect(
        rejected('3 sacs', QuantityUnit.piece),
        CellInputError.unconvertibleUnit,
      );
    });

    test('refuse une unité tant que la colonne n\'a pas la sienne', () {
      expect(rejected('3 km', null), CellInputError.quantityUnitNotChosen);
    });
  });

  group('changement de type', () {
    const columnId = ColumnId('c1');
    const sheetId = SheetId('s1');

    test('un nombre reste le même nombre', () {
      expect(
        convertCellValue(
          const NumberValue(3),
          ColumnType.quantity,
          targetUnit: QuantityUnit.kilometer,
        ),
        const NumberValue(3),
      );
      expect(
        convertCellValue(
          const NumberValue(3000),
          ColumnType.number,
          sourceUnit: QuantityUnit.meter,
        ),
        const NumberValue(3000),
      );
    });

    test('un texte avec une unité est converti dans celle de la colonne', () {
      expect(
        convertCellValue(
          const TextValue('500 m'),
          ColumnType.quantity,
          targetUnit: QuantityUnit.kilometer,
        ),
        const NumberValue(0.5),
      );
      expect(
        convertCellValue(
          const TextValue('5 kg'),
          ColumnType.quantity,
          targetUnit: QuantityUnit.kilometer,
        ),
        isNull,
      );
    });

    test('une quantité devient un texte avec son unité', () {
      expect(
        convertCellValue(
          const NumberValue(3000),
          ColumnType.text,
          sourceUnit: QuantityUnit.meter,
        ),
        const TextValue('3000 m'),
      );
      expect(
        convertCellValue(
          const NumberValue(2.5),
          ColumnType.singleCategory,
          sourceUnit: QuantityUnit.kilogram,
        ),
        CategoryValue.ofNewCategories(['2,5 kg']),
      );
    });

    test('l\'unité vient de la première valeur écrite avec une unité', () {
      const column = ColumnDef(id: columnId, sheetId: sheetId, position: 0);
      expect(
        unitOnBecomingQuantity(column, const [
          NumberValue(3),
          TextValue('Maquette'),
          TextValue('3 parsecs'),
          null,
          TextValue('3 km'),
          TextValue('5 m'),
        ]),
        QuantityUnit.kilometer,
      );
    });

    test('sans valeur écrite avec une unité, la colonne reprend la '
        'sienne', () {
      const remembering = ColumnDef(
        id: columnId,
        sheetId: sheetId,
        position: 0,
        quantityUnit: QuantityUnit.liter,
      );
      expect(
        unitOnBecomingQuantity(remembering, const [NumberValue(3)]),
        QuantityUnit.liter,
      );
      const never = ColumnDef(id: columnId, sheetId: sheetId, position: 0);
      expect(
        unitOnBecomingQuantity(never, const [TextValue('Maquette')]),
        isNull,
      );
    });
  });

  group('filtre d\'une vue', () {
    const quantity = ColumnId('c1');
    const other = ColumnId('c2');

    ViewSpec filtered(FilterSpec filter) => ViewSpec(
      query: RowQuery(
        filters: {quantity: filter, other: const NumberRange(min: 1)},
      ),
    );

    test('ses bornes suivent l\'unité de la colonne', () {
      final converted = filtered(const NumberRange(min: 1, max: 2.5))
          .withQuantityFilterConverted(
            quantity,
            QuantityUnit.kilometer,
            QuantityUnit.meter,
          );

      expect(converted.query.filters, {
        quantity: const NumberRange(min: 1000, max: 2500),
        other: const NumberRange(min: 1),
      });
    });

    test('une borne absente le reste', () {
      final converted = filtered(const NumberRange(max: 2))
          .withQuantityFilterConverted(
            quantity,
            QuantityUnit.kilometer,
            QuantityUnit.meter,
          );

      expect(converted.query.filters[quantity], const NumberRange(max: 2000));
    });

    test('rien ne change quand les unités ne se convertissent pas', () {
      final spec = filtered(const NumberRange(min: 3));

      expect(
        spec.withQuantityFilterConverted(
          quantity,
          QuantityUnit.kilometer,
          QuantityUnit.kilogram,
        ),
        spec,
      );
      expect(
        spec.withQuantityFilterConverted(
          quantity,
          QuantityUnit.piece,
          QuantityUnit.bag,
        ),
        spec,
      );
    });
  });

  group('colonne Quantité', () {
    late InMemoryStore store;
    late WorkbookService service;
    late Sheet sheet;

    setUp(() async {
      store = InMemoryStore();
      service = WorkbookService(store);
      sheet = await service.createSheet(columnCount: 1, rowCount: 3);
    });

    tearDown(() => store.close());

    Future<ColumnDef> column() async =>
        (await store.columns.getColumns(sheet.id)).single;

    Future<List<SheetRow>> rows() => store.rows.getRows(sheet.id);

    Future<List<CellValue?>> cells() async {
      final id = (await column()).id;
      return [for (final row in await rows()) row[id]];
    }

    Future<void> fill(List<CellValue?> values) async {
      final id = (await column()).id;
      for (final (index, row) in (await rows()).indexed) {
        await store.rows.setCell(row.id, id, values[index]);
      }
    }

    Future<void> makeQuantity(QuantityUnit unit, List<double> numbers) async {
      await service.changeColumnType(await column(), ColumnType.quantity);
      await service.setQuantityUnit(await column(), unit);
      await fill([for (final number in numbers) NumberValue(number)]);
    }

    test('une colonne de textes prend l\'unité de ses valeurs', () async {
      await fill(const [
        TextValue('3 km'),
        TextValue('500 m'),
        TextValue('Maquette'),
      ]);

      await service.changeColumnType(await column(), ColumnType.quantity);

      expect((await column()).quantityUnit, QuantityUnit.kilometer);
      expect(await cells(), const [NumberValue(3), NumberValue(0.5), null]);
    });

    test('une colonne Nombre garde ses nombres, sans unité', () async {
      await service.changeColumnType(await column(), ColumnType.number);
      await fill(const [NumberValue(1200), null, NumberValue(-3)]);

      await service.changeColumnType(await column(), ColumnType.quantity);

      expect((await column()).quantityUnit, isNull);
      expect(await cells(), const [NumberValue(1200), null, NumberValue(-3)]);
    });

    test('changer d\'unité convertit les valeurs et les filtres des vues '
        'enregistrées', () async {
      await makeQuantity(QuantityUnit.kilometer, [3, 0.25, 1]);
      final id = (await column()).id;
      await service.saveView(
        sheet.id,
        ViewSpec(query: RowQuery(filters: {id: const NumberRange(min: 1)})),
        name: 'Longs trajets',
      );

      final previous = await service.setQuantityUnit(
        await column(),
        QuantityUnit.meter,
      );

      expect(previous, QuantityUnit.kilometer);
      expect((await column()).quantityUnit, QuantityUnit.meter);
      expect(await cells(), const [
        NumberValue(3000),
        NumberValue(250),
        NumberValue(1000),
      ]);
      final view = (await store.views.getViews(sheet.id)).single;
      expect(view.spec.query.filters[id], const NumberRange(min: 1000));
    });

    test('vers une autre grandeur, les nombres restent tels quels', () async {
      await makeQuantity(QuantityUnit.kilometer, [3, 0.25, 1]);

      final previous = await service.setQuantityUnit(
        await column(),
        QuantityUnit.kilogram,
      );

      expect(previous, QuantityUnit.kilometer);
      expect((await column()).quantityUnit, QuantityUnit.kilogram);
      expect(await cells(), const [
        NumberValue(3),
        NumberValue(0.25),
        NumberValue(1),
      ]);
    });

    test('entre unités de comptage, les nombres restent tels quels', () async {
      await makeQuantity(QuantityUnit.piece, [12, 1, 4]);

      await service.setQuantityUnit(await column(), QuantityUnit.bag);

      expect(await cells(), const [
        NumberValue(12),
        NumberValue(1),
        NumberValue(4),
      ]);
    });

    test('la première unité choisie ne change aucun nombre', () async {
      await service.changeColumnType(await column(), ColumnType.number);
      await fill(const [NumberValue(3), null, null]);
      await service.changeColumnType(await column(), ColumnType.quantity);

      final previous = await service.setQuantityUnit(
        await column(),
        QuantityUnit.meter,
      );

      expect(previous, isNull);
      expect(await cells(), const [NumberValue(3), null, null]);
    });

    test('un changement d\'unité s\'annule d\'un coup', () async {
      await makeQuantity(QuantityUnit.kilometer, [3, 0.25, 1]);

      await service.setQuantityUnit(await column(), QuantityUnit.meter);
      expect(await service.undo(), isTrue);

      expect((await column()).quantityUnit, QuantityUnit.kilometer);
      expect(await cells(), const [
        NumberValue(3),
        NumberValue(0.25),
        NumberValue(1),
      ]);
    });

    test('choisir l\'unité déjà choisie ne laisse rien à annuler', () async {
      await makeQuantity(QuantityUnit.kilometer, [3, 0.25, 1]);
      await service.setQuantityUnit(await column(), QuantityUnit.meter);

      await service.setQuantityUnit(await column(), QuantityUnit.meter);
      expect(await service.undo(), isTrue);

      expect((await column()).quantityUnit, QuantityUnit.kilometer);
    });

    test('redevenue texte, une quantité s\'écrit avec son unité, et la '
        'retrouve ensuite', () async {
      await makeQuantity(QuantityUnit.meter, [3000, 2.5, 0]);

      await service.changeColumnType(await column(), ColumnType.text);
      expect(await cells(), const [
        TextValue('3000 m'),
        TextValue('2,5 m'),
        TextValue('0 m'),
      ]);

      await service.changeColumnType(await column(), ColumnType.quantity);
      expect((await column()).quantityUnit, QuantityUnit.meter);
      expect(await cells(), const [
        NumberValue(3000),
        NumberValue(2.5),
        NumberValue(0),
      ]);
    });

    test('une colonne qui change de type retient son unité', () async {
      await makeQuantity(QuantityUnit.kilometer, [3, 0.25, 1]);

      await service.changeColumnType(await column(), ColumnType.number);
      await service.changeColumnType(await column(), ColumnType.quantity);

      expect((await column()).quantityUnit, QuantityUnit.kilometer);
      expect(await cells(), const [
        NumberValue(3),
        NumberValue(0.25),
        NumberValue(1),
      ]);
    });

    test('une saisie est convertie dans l\'unité de la colonne', () async {
      await makeQuantity(QuantityUnit.meter, [1, 1, 1]);
      final first = (await rows()).first;

      expect(await service.enterText(first, await column(), '2 km'), isNull);
      expect((await cells()).first, const NumberValue(2000));

      expect(
        await service.enterText(first, await column(), '5 kg'),
        const UnreadableCellInput(CellInputError.unitOfAnotherDimension),
      );
      expect((await cells()).first, const NumberValue(2000));
    });

    test('la saisie suit l\'unité enregistrée, même si la colonne donnée est '
        'ancienne', () async {
      await makeQuantity(QuantityUnit.kilometer, [1, 1, 1]);
      final stale = await column();
      await service.setQuantityUnit(stale, QuantityUnit.meter);

      await service.enterText((await rows()).first, stale, '2 km');

      expect((await cells()).first, const NumberValue(2000));
    });
  });
}
