import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  test('les outils offerts au modèle', () {
    expect(book.tools.map((tool) => tool.name), [
      'get_workbook_structure',
      'read_rows',
      'create_sheet',
      'rename_sheet',
      'delete_sheet',
      'add_column',
      'rename_column',
      'change_column_type',
      'set_column_reference',
      'set_column_unit',
      'set_column_constraints',
      'delete_column',
      'add_rows',
      'set_cells',
      'delete_rows',
      'set_style',
      'add_categories',
      'rename_category',
      'reorder_categories',
      'delete_category',
      'list_formula_functions',
      'set_column_formula',
      'set_calc_cell',
      'sort_rows',
      'filter_rows',
      'group_rows',
      'clear_view',
      'save_view',
    ]);
  });

  test('chaque outil a un nom que le modèle peut appeler, une description et '
      'un libellé pour l\'utilisateur', () {
    final names = <String>{};
    for (final tool in book.tools) {
      expect(tool.name, matches(RegExp(r'^[a-z]+(_[a-z]+)*$')));
      expect(names.add(tool.name), isTrue, reason: '${tool.name} en double');
      expect(tool.description.length, greaterThan(30), reason: tool.name);
      expect(tool.activityLabel, isNotEmpty, reason: tool.name);
      expect(tool.activityLabel, isNot(endsWith('.')), reason: tool.name);
    }
  });

  test('chaque schéma décrit un objet fermé dont les propriétés '
      'obligatoires existent', () {
    for (final tool in book.tools) {
      final schema = tool.inputSchema;
      expect(schema['type'], 'object', reason: tool.name);
      expect(schema['additionalProperties'], isFalse, reason: tool.name);
      final properties = schema['properties']! as Map<String, Object?>;
      for (final required in schema['required']! as List) {
        expect(properties, contains(required), reason: tool.name);
      }
      for (final MapEntry(key: name, value: property) in properties.entries) {
        expect(
          (property! as Map)['description'],
          isA<String>(),
          reason: '${tool.name}.$name',
        );
      }
    }
  });

  test('seuls les outils qui suppriment demandent l\'accord de '
      'l\'utilisateur', () {
    expect(
      [
        for (final tool in book.tools)
          if (tool.confirmation != null) tool.name,
      ],
      ['delete_sheet', 'delete_column', 'delete_rows', 'delete_category'],
    );
  });

  test('les consignes présentent le bloc user_view et les outils à part', () {
    expect(
      assistantInstructions,
      allOf(
        contains('<user_view>'),
        contains('list_formula_functions'),
        contains('Ctrl+Z'),
      ),
    );
  });
}
