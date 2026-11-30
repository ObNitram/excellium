import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:test/test.dart';

void main() {
  Matcher rejects(String message) => throwsA(
    isA<ToolRejection>().having((e) => e.message, 'message', message),
  );

  group('ToolInput', () {
    final input = ToolInput({
      'name': 'Budget',
      'count': 3,
      'ratio': 2.5,
      'whole': 4.0,
      'done': true,
      'tags': ['a', 'b'],
      'numbers': [1, 2.0, 3],
      'mixed': ['a', 1],
      'items': [
        {'id': 'x'},
        {'id': 'y'},
      ],
    });

    test('lit chaque propriété dans son type', () {
      expect(input.string('name'), 'Budget');
      expect(input.optionalString('name'), 'Budget');
      expect(input.integer('count'), 3);
      expect(input.optionalBoolean('done'), isTrue);
      expect(input.list('tags'), ['a', 'b']);
      expect(input.strings('tags'), ['a', 'b']);
      expect(input['ratio'], 2.5);
      expect(
        [for (final item in input.objects('items')) item.string('id')],
        ['x', 'y'],
      );
    });

    test('un nombre entier écrit avec une décimale nulle est accepté', () {
      expect(input.integer('whole'), 4);
      expect(input.integers('numbers'), [1, 2, 3]);
    });

    test('une propriété absente vaut null, ou une liste vide d\'objets', () {
      expect(input['missing'], isNull);
      expect(input.optionalString('missing'), isNull);
      expect(input.optionalInteger('missing'), isNull);
      expect(input.optionalBoolean('missing'), isNull);
      expect(input.optionalList('missing'), isNull);
      expect(input.objects('missing'), isEmpty);
    });

    test('une propriété obligatoire absente est refusée en la nommant', () {
      expect(() => input.string('missing'), rejects('"missing" is required.'));
      expect(() => input.integer('missing'), rejects('"missing" is required.'));
      expect(() => input.list('missing'), rejects('"missing" is required.'));
    });

    test('une propriété du mauvais type est refusée en la nommant', () {
      expect(() => input.string('count'), rejects('"count" must be a string.'));
      expect(
        () => input.integer('ratio'),
        rejects('"ratio" must be a whole number.'),
      );
      expect(
        () => input.optionalBoolean('name'),
        rejects('"name" must be true or false.'),
      );
      expect(() => input.list('name'), rejects('"name" must be a list.'));
      expect(
        () => input.strings('mixed'),
        rejects('"mixed" must be a list of strings.'),
      );
      expect(
        () => input.integers('tags'),
        rejects('"tags" must be a list of whole numbers.'),
      );
      expect(
        () => input.objects('tags'),
        rejects('"tags" must be a list of objects.'),
      );
    });
  });

  group('ToolSchema', () {
    test('un objet refuse les propriétés inconnues et liste les '
        'obligatoires', () {
      expect(
        ToolSchema.object(
          description: 'Une cellule',
          properties: {
            'row': ToolSchema.integer('Numéro', minimum: 1),
            'kind': ToolSchema.string('Genre', oneOf: ['a', 'b']),
            'done': ToolSchema.boolean('Fait'),
            'tags': ToolSchema.array('Étiquettes', items: {'type': 'string'}),
          },
          required: ['row'],
        ),
        {
          'type': 'object',
          'description': 'Une cellule',
          'properties': {
            'row': {'type': 'integer', 'description': 'Numéro', 'minimum': 1},
            'kind': {
              'type': 'string',
              'description': 'Genre',
              'enum': ['a', 'b'],
            },
            'done': {'type': 'boolean', 'description': 'Fait'},
            'tags': {
              'type': 'array',
              'description': 'Étiquettes',
              'items': {'type': 'string'},
            },
          },
          'required': ['row'],
          'additionalProperties': false,
        },
      );
    });

    test('sans propriété, un objet vide', () {
      expect(ToolSchema.object(), {
        'type': 'object',
        'properties': <String, Object?>{},
        'required': <String>[],
        'additionalProperties': false,
      });
    });
  });
}
