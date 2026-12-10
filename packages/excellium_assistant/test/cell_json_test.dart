import 'package:excellium_assistant/src/tools/cell_json.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

void main() {
  group('cellValueToJson', () {
    test('un nombre entier s\'écrit sans décimale, un autre les garde', () {
      expect(
        cellValueToJson(const NumberValue(1200), ColumnType.number),
        allOf(isA<int>(), 1200),
      );
      expect(cellValueToJson(const NumberValue(12.5), ColumnType.number), 12.5);
      expect(cellValueToJson(const NumberValue(-3), ColumnType.percent), -3);
    });

    test('un très grand nombre reste un nombre à virgule', () {
      expect(
        cellValueToJson(const NumberValue(1e18), ColumnType.number),
        isA<double>(),
      );
    });

    test('une catégorie unique est un texte, une multiple une liste, même '
        'd\'un seul élément', () {
      final single = CategoryValue.single('urgent');
      const categories = [Category(id: 'urgent', name: 'Urgent')];

      expect(
        cellValueToJson(
          single,
          ColumnType.singleCategory,
          categories: categories,
        ),
        'Urgent',
      );
      expect(
        cellValueToJson(
          single,
          ColumnType.multiCategory,
          categories: categories,
        ),
        ['Urgent'],
      );
    });

    test('date, durée, booléen, texte et cellule vide', () {
      expect(
        cellValueToJson(DateValue(2026, 1, 9), ColumnType.date),
        '2026-01-09',
      );
      expect(
        cellValueToJson(
          const DurationValue(Duration(hours: 26, minutes: 5)),
          ColumnType.duration,
        ),
        '1 j 2 h 5 min',
      );
      expect(
        cellValueToJson(const BoolValue(false), ColumnType.boolean),
        isFalse,
      );
      expect(cellValueToJson(const TextValue('Abc'), ColumnType.text), 'Abc');
      expect(cellValueToJson(null, ColumnType.text), isNull);
    });

    test('une référence n\'a pas de forme à elle : la lecture d\'une feuille '
        'la remplace par ses libellés', () {
      expect(
        cellValueToJson(
          ReferenceValue(const [RowId('r1')]),
          ColumnType.reference,
        ),
        isNull,
      );
    });
  });

  test('une valeur refusée est citée telle que le modèle l\'a envoyée', () {
    expect(jsonEncodable('abc'), '"abc"');
    expect(jsonEncodable(12), '12');
    expect(jsonEncodable(true), 'true');
  });
}
