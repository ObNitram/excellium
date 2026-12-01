import 'dart:math';
import 'dart:ui';

import 'package:excellium_app/features/schema/schema_layout.dart';
import 'package:excellium_app/features/schema/schema_model.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tableSize = Size(200, 100);

  /// A schema of tables named by one letter, in tab order, where "A>B" means
  /// that a column of A is linked to B.
  WorkbookSchema schemaOf(String names, [List<String> links = const []]) {
    final ids = {for (final name in names.split('')) name: SheetId(name)};
    return WorkbookSchema([
      for (final (position, name) in names.split('').indexed)
        SchemaTable(Sheet(id: ids[name]!, name: name, position: position), [
          for (final (index, link)
              in links.where((link) => link.startsWith('$name>')).indexed)
            ColumnDef(
              id: ColumnId(link),
              sheetId: ids[name]!,
              position: index,
              type: ColumnType.reference,
              reference: ReferenceConfig(
                targetSheetId: ids[link.split('>').last],
              ),
            ),
        ]),
    ]);
  }

  SchemaLayout layOut(
    String names, [
    List<String> links = const [],
    Map<String, Size> sizes = const {},
  ]) => layOutSchema(schemaOf(names, links), {
    for (final name in names.split('')) SheetId(name): sizes[name] ?? tableSize,
  });

  Rect frame(SchemaLayout layout, String name) => layout.tables[SheetId(name)]!;

  const margin = SchemaSpacing.margin;

  test('un classeur sans feuille donne un diagramme vide', () {
    final layout = layOutSchema(WorkbookSchema(const []), const {});

    expect(layout.tables, isEmpty);
    expect(layout.size, Size.zero);
  });

  test('une table seule est posée dans la marge', () {
    final layout = layOut('A');

    expect(frame(layout, 'A'), const Offset(margin, margin) & tableSize);
    expect(
      layout.size,
      Size(tableSize.width + 2 * margin, tableSize.height + 2 * margin),
    );
  });

  test('une table est à gauche de celle qu\'elle référence, à la distance '
      'où courent les liens', () {
    final layout = layOut('AB', ['A>B']);

    expect(frame(layout, 'A').topLeft, const Offset(margin, margin));
    expect(
      frame(layout, 'B').left,
      frame(layout, 'A').right + SchemaSpacing.betweenColumns,
    );
    expect(frame(layout, 'B').top, frame(layout, 'A').top);
  });

  test('l\'ordre des onglets ne change pas le sens du lien', () {
    final layout = layOut('BA', ['A>B']);

    expect(frame(layout, 'A').right, lessThan(frame(layout, 'B').left));
  });

  test('une chaîne de liens s\'étale en colonnes', () {
    final layout = layOut('ABC', ['A>B', 'B>C']);

    expect(frame(layout, 'A').right, lessThan(frame(layout, 'B').left));
    expect(frame(layout, 'B').right, lessThan(frame(layout, 'C').left));
  });

  test('une table prend la colonne de sa plus longue chaîne', () {
    // B is reached directly from A, and through C.
    final layout = layOut('ABC', ['A>B', 'A>C', 'C>B']);

    expect(frame(layout, 'A').right, lessThan(frame(layout, 'C').left));
    expect(frame(layout, 'C').right, lessThan(frame(layout, 'B').left));
  });

  test('les tables d\'une même colonne s\'empilent, et la colonne voisine '
      'est centrée à côté', () {
    final layout = layOut('ABC', ['A>C', 'B>C']);

    expect(frame(layout, 'A').left, frame(layout, 'B').left);
    expect(
      frame(layout, 'B').top,
      frame(layout, 'A').bottom + SchemaSpacing.betweenRows,
    );
    final stack = frame(layout, 'A').expandToInclude(frame(layout, 'B'));
    expect(frame(layout, 'C').center.dy, stack.center.dy);
  });

  test('une colonne a la largeur de sa table la plus large', () {
    final layout = layOut('ABC', ['A>C', 'B>C'], {'B': const Size(320, 100)});

    expect(
      frame(layout, 'C').left,
      frame(layout, 'B').right + SchemaSpacing.betweenColumns,
    );
  });

  test('dans une colonne, une table se range près de celles qui la '
      'référencent', () {
    // A is above B. In tab order, the second column would be Y, X, Z, and the
    // links to X and Y would cross: X goes next to A, Y next to B, and Z,
    // which both refer to, between them.
    final layout = layOut('ABYXZ', ['A>X', 'B>Y', 'A>Z', 'B>Z']);

    expect(frame(layout, 'A').top, lessThan(frame(layout, 'B').top));
    expect(frame(layout, 'X').left, frame(layout, 'Y').left);
    expect(frame(layout, 'X').top, lessThan(frame(layout, 'Z').top));
    expect(frame(layout, 'Z').top, lessThan(frame(layout, 'Y').top));
  });

  test('à égalité, les tables d\'une colonne gardent l\'ordre des '
      'onglets', () {
    final layout = layOut('AYX', ['A>X', 'A>Y']);

    expect(frame(layout, 'Y').left, frame(layout, 'X').left);
    expect(frame(layout, 'Y').top, lessThan(frame(layout, 'X').top));
  });

  test('quels que soient les liens, boucles comprises, chaque table est '
      'placée sans en chevaucher une autre', () {
    // Always the same draws: a failure can be reproduced.
    final random = Random(20261202);
    for (var draw = 0; draw < 400; draw++) {
      final names = 'ABCDEFG'.substring(0, 2 + random.nextInt(6));
      final links = <String>{
        for (var link = random.nextInt(names.length * 2); link > 0; link--)
          '${names[random.nextInt(names.length)]}>'
              '${names[random.nextInt(names.length)]}',
      }.where((link) => link[0] != link[2]).toList();

      final layout = layOut(names, links);

      expect(layout.tables, hasLength(names.length), reason: '$names $links');
      final frames = layout.tables.values.toList();
      for (final (index, first) in frames.indexed) {
        for (final second in frames.skip(index + 1)) {
          expect(first.overlaps(second), isFalse, reason: '$names $links');
        }
      }
    }
  });

  test('des tables qui se référencent en boucle sont toutes placées, sans '
      'se chevaucher', () {
    final layout = layOut('ABC', ['A>B', 'B>C', 'C>A']);

    expect(layout.tables, hasLength(3));
    final frames = layout.tables.values.toList();
    for (final (index, first) in frames.indexed) {
      for (final second in frames.skip(index + 1)) {
        expect(first.overlaps(second), isFalse);
      }
    }
  });

  test('deux tables qui se référencent l\'une l\'autre sont côte à côte', () {
    final layout = layOut('AB', ['A>B', 'B>A']);

    expect(frame(layout, 'A').overlaps(frame(layout, 'B')), isFalse);
    expect(frame(layout, 'A').top, frame(layout, 'B').top);
  });

  test('les tables sans lien se suivent dans l\'ordre des onglets', () {
    final layout = layOut('ABC');

    expect(frame(layout, 'A').topLeft, const Offset(margin, margin));
    expect(
      frame(layout, 'B').left,
      frame(layout, 'A').right + SchemaSpacing.betweenGroups,
    );
    expect(
      frame(layout, 'C').left,
      frame(layout, 'B').right + SchemaSpacing.betweenGroups,
    );
    expect(frame(layout, 'B').top, margin);
  });

  test('un groupe de tables liées reste entier, à la place de sa première '
      'table dans les onglets', () {
    // A and C are linked; B stands alone between them in the tabs.
    final layout = layOut('ABC', ['A>C']);

    expect(frame(layout, 'A').right, lessThan(frame(layout, 'C').left));
    expect(
      frame(layout, 'B').left,
      frame(layout, 'C').right + SchemaSpacing.betweenGroups,
    );
  });

  test('passé la largeur d\'une ligne, les groupes suivants vont à la '
      'ligne', () {
    final layout = layOut('ABCDEFGH');

    final firstLine = [
      for (final name in 'ABCDEFGH'.split(''))
        if (frame(layout, name).top == margin) name,
    ];
    expect(firstLine, ['A', 'B', 'C', 'D', 'E']);
    expect(frame(layout, 'F').left, margin);
    expect(
      frame(layout, 'F').top,
      margin + tableSize.height + SchemaSpacing.betweenGroups,
    );
    expect(frame(layout, 'E').right, lessThan(SchemaSpacing.widestLine));
  });

  test('un groupe plus large qu\'une ligne tient quand même sur la '
      'sienne', () {
    final layout = layOut('A', const [], {'A': const Size(2000, 100)});

    expect(frame(layout, 'A').topLeft, const Offset(margin, margin));
  });

  test('la ligne suivante commence sous la table la plus haute de la '
      'précédente', () {
    final layout = layOut('ABCDEF', const [], {'C': const Size(200, 300)});

    expect(frame(layout, 'F').top, margin + 300 + SchemaSpacing.betweenGroups);
  });

  test('le diagramme contient toutes les tables, marges comprises', () {
    final layout = layOut('ABCDEFGHIJ', [
      'A>B',
      'B>C',
      'D>C',
      'E>F',
      'G>A',
      'I>J',
      'J>I',
    ]);

    expect(layout.tables, hasLength(10));
    final inside =
        const Offset(margin, margin) &
        Size(layout.size.width - 2 * margin, layout.size.height - 2 * margin);
    final frames = layout.tables.values.toList();
    for (final (index, first) in frames.indexed) {
      expect(inside.expandToInclude(first), inside);
      for (final second in frames.skip(index + 1)) {
        expect(first.overlaps(second), isFalse);
      }
    }
  });
}
