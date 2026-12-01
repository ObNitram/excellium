import 'package:excellium_app/features/schema/schema_links.dart';
import 'package:excellium_app/features/schema/schema_model.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const tasks = SheetId('tasks');
  const team = SheetId('team');

  SchemaLink link({
    int attributeIndex = 0,
    Cardinality cardinality = Cardinality.one,
  }) => SchemaLink(
    from: tasks,
    attributeIndex: attributeIndex,
    to: team,
    cardinality: cardinality,
  );

  group('mesures d\'une table', () {
    test('la hauteur suit le nombre d\'attributs', () {
      expect(
        SchemaTableMetrics.heightFor(3) - SchemaTableMetrics.heightFor(2),
        SchemaTableMetrics.attributeHeight,
      );
      expect(
        SchemaTableMetrics.heightFor(0),
        greaterThan(SchemaTableMetrics.nameHeight),
      );
    });

    test('le milieu d\'un attribut tombe dans sa ligne, sous le nom', () {
      expect(
        SchemaTableMetrics.middleOfAttribute(0),
        greaterThan(SchemaTableMetrics.nameHeight),
      );
      expect(
        SchemaTableMetrics.middleOfAttribute(2) -
            SchemaTableMetrics.middleOfAttribute(1),
        SchemaTableMetrics.attributeHeight,
      );
      expect(
        SchemaTableMetrics.middleOfAttribute(2),
        lessThan(SchemaTableMetrics.heightFor(3)),
      );
    });
  });

  group('trajet d\'un lien', () {
    const from = Rect.fromLTWH(100, 100, 200, 150);

    test('vers une table à droite : du bord droit de l\'attribut au bord '
        'gauche du nom', () {
      const to = Rect.fromLTWH(500, 300, 200, 100);

      final route = routeOfLink(link(attributeIndex: 2), from, to);

      expect(
        route.start,
        Offset(from.right, from.top + SchemaTableMetrics.middleOfAttribute(2)),
      );
      expect(
        route.end,
        Offset(to.left, to.top + SchemaTableMetrics.nameHeight / 2),
      );
      expect((route.leaving, route.arriving), (1, 1));
    });

    test('vers une table à gauche : par les bords qui se font face', () {
      const to = Rect.fromLTWH(-300, 0, 200, 100);

      final route = routeOfLink(link(), from, to);

      expect(route.start.dx, from.left);
      expect(route.end.dx, to.right);
      expect((route.leaving, route.arriving), (-1, -1));
    });

    test('des tables qui se touchent par le côté sont reliées en face', () {
      final to = Rect.fromLTWH(from.right, 400, 200, 100);

      final route = routeOfLink(link(), from, to);

      expect(route.start.dx, from.right);
      expect(route.end.dx, to.left);
    });

    test('vers une table au-dessous, décalée à droite : le lien contourne '
        'par la droite', () {
      const to = Rect.fromLTWH(180, 400, 200, 100);

      final route = routeOfLink(link(), from, to);

      expect(route.start.dx, from.right);
      expect(route.end.dx, to.right);
      expect((route.leaving, route.arriving), (1, -1));
    });

    test('vers une table au-dessous, décalée à gauche : par la gauche', () {
      const to = Rect.fromLTWH(20, 400, 200, 100);

      final route = routeOfLink(link(), from, to);

      expect(route.start.dx, from.left);
      expect(route.end.dx, to.left);
      expect((route.leaving, route.arriving), (-1, 1));
    });

    test('porte la multiplicité du côté de la table liée', () {
      const to = Rect.fromLTWH(500, 300, 200, 100);

      expect(routeOfLink(link(), from, to).multiplicityOfLinkedRows, '0..1');
      expect(
        routeOfLink(
          link(cardinality: Cardinality.many),
          from,
          to,
        ).multiplicityOfLinkedRows,
        '*',
      );
    });
  });

  group('dessin des liens', () {
    final schema = WorkbookSchema([
      SchemaTable(const Sheet(id: team, name: 'Équipe', position: 0), const []),
      SchemaTable(const Sheet(id: tasks, name: 'Tâches', position: 1), const [
        ColumnDef(
          id: ColumnId('owner'),
          sheetId: tasks,
          position: 0,
          type: ColumnType.reference,
          reference: ReferenceConfig(targetSheetId: team),
        ),
      ]),
    ]);

    SchemaLinksPainter painter(Map<SheetId, Rect> frames) => SchemaLinksPainter(
      schema: schema,
      frames: frames,
      multiplicityStyle: const TextStyle(fontSize: 11),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    );

    const frames = {
      tasks: Rect.fromLTWH(0, 0, 200, 100),
      team: Rect.fromLTWH(400, 0, 200, 100),
    };

    test('se redessine quand une table bouge, pas autrement', () {
      final first = painter(frames);

      expect(painter(frames).shouldRepaint(first), isFalse);
      expect(
        painter({...frames, team: const Rect.fromLTWH(400, 50, 200, 100)})
            .shouldRepaint(first),
        isTrue,
      );
    });

    testWidgets('trace le trait et la flèche de chaque lien', (tester) async {
      await tester.pumpWidget(
        CustomPaint(size: const Size(800, 600), painter: painter(frames)),
      );

      // The line, its arrow, then the two multiplicities.
      expect(
        find.byType(CustomPaint),
        paints
          ..path()
          ..path()
          ..paragraph()
          ..paragraph(),
      );
    });

    WorkbookSchema twoLinksTo(Cardinality first, Cardinality second) =>
        WorkbookSchema([
          SchemaTable(
            const Sheet(id: team, name: 'Équipe', position: 0),
            const [],
          ),
          SchemaTable(const Sheet(id: tasks, name: 'Tâches', position: 1), [
            for (final (position, cardinality) in [first, second].indexed)
              ColumnDef(
                id: ColumnId('link$position'),
                sheetId: tasks,
                position: position,
                type: ColumnType.reference,
                reference: ReferenceConfig(
                  targetSheetId: team,
                  cardinality: cardinality,
                ),
              ),
          ]),
        ]);

    SchemaLinksPainter painterOf(WorkbookSchema schema) => SchemaLinksPainter(
      schema: schema,
      frames: frames,
      multiplicityStyle: const TextStyle(fontSize: 11),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    );

    /// Where each multiplicity is written, top left corner first.
    List<Offset> multiplicitiesOf(WidgetTester tester) {
      final written = <Offset>[];
      expect(
        find.byType(CustomPaint),
        paints..everything((method, arguments) {
          if (method == #drawParagraph) written.add(arguments[1] as Offset);
          return true;
        }),
      );
      return written;
    }

    testWidgets('deux liens de même multiplicité qui arrivent au même '
        'endroit ne l\'écrivent qu\'une fois', (tester) async {
      await tester.pumpWidget(
        CustomPaint(
          size: const Size(800, 600),
          painter: painterOf(twoLinksTo(Cardinality.one, Cardinality.one)),
        ),
      );

      // One per attribute the links leave, and a single one where they meet.
      expect(multiplicitiesOf(tester), hasLength(3));
    });

    testWidgets('deux multiplicités différentes au même endroit s\'écrivent '
        'l\'une au-dessus du lien, l\'autre au-dessous', (tester) async {
      await tester.pumpWidget(
        CustomPaint(
          size: const Size(800, 600),
          painter: painterOf(twoLinksTo(Cardinality.one, Cardinality.many)),
        ),
      );

      final written = multiplicitiesOf(tester);
      expect(written, hasLength(4));
      final arrival = frames[team]!.top + SchemaTableMetrics.nameHeight / 2;
      final atArrival = [
        for (final corner in written)
          if (corner.dx > frames[tasks]!.right + 60) corner.dy,
      ];
      expect(atArrival, hasLength(2));
      expect(atArrival.where((top) => top < arrival), hasLength(1));
      expect(atArrival.where((top) => top >= arrival), hasLength(1));
    });

    test('se redessine aussi quand le texte change de style ou de '
        'taille', () {
      final first = painter(frames);

      expect(
        SchemaLinksPainter(
          schema: schema,
          frames: frames,
          multiplicityStyle: const TextStyle(fontSize: 12),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.noScaling,
        ).shouldRepaint(first),
        isTrue,
      );
      expect(
        SchemaLinksPainter(
          schema: schema,
          frames: frames,
          multiplicityStyle: const TextStyle(fontSize: 11),
          textDirection: TextDirection.ltr,
          textScaler: const TextScaler.linear(1.5),
        ).shouldRepaint(first),
        isTrue,
      );
    });

    testWidgets('ne trace rien pour un lien dont une table n\'est pas '
        'placée', (tester) async {
      await tester.pumpWidget(
        CustomPaint(
          size: const Size(800, 600),
          painter: painter({tasks: frames[tasks]!}),
        ),
      );

      expect(find.byType(CustomPaint), paintsNothing);
    });
  });
}
