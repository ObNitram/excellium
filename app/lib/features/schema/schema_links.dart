import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'schema_model.dart';

/// The sizes the box of a table is drawn with, which the links need to start
/// from the middle of an attribute.
abstract final class SchemaTableMetrics {
  static const double nameHeight = 34;
  static const double lineUnderName = 1;
  static const double spaceAboveAttributes = 4;
  static const double attributeHeight = 26;
  static const double spaceBelowAttributes = 6;

  static const double sidePadding = 12;
  static const double iconSize = 14;
  static const double spaceAfterIcon = 8;

  /// On each side of the type of an attribute, which is a button.
  static const double typePadding = 4;

  static const double narrowestWidth = 180;
  static const double widestWidth = 360;

  /// Of the type of an attribute, its padding included: in the widest table,
  /// it leaves the name about as much room.
  static const double widestType = 180;

  static double heightFor(int attributeCount) =>
      nameHeight +
      lineUnderName +
      spaceAboveAttributes +
      attributeCount * attributeHeight +
      spaceBelowAttributes;

  /// From the top of the box.
  static double middleOfAttribute(int index) =>
      nameHeight +
      lineUnderName +
      spaceAboveAttributes +
      index * attributeHeight +
      attributeHeight / 2;
}

/// The two ends of a link. [leaving] and [arriving] are +1 when the link
/// leaves its attribute, or reaches the linked table, heading right, and -1
/// heading left.
typedef SchemaLinkRoute = ({
  Offset start,
  Offset end,
  double leaving,
  double arriving,
  String multiplicityOfLinkedRows,
});

/// From the middle of the attribute, on the frame of [from], to the middle of
/// the name of the linked table, on the frame of [to], by the sides that face
/// each other.
SchemaLinkRoute routeOfLink(SchemaLink link, Rect from, Rect to) {
  final startHeight =
      from.top + SchemaTableMetrics.middleOfAttribute(link.attributeIndex);
  final endHeight = to.top + SchemaTableMetrics.nameHeight / 2;
  final multiplicity = multiplicityOfLinkedRows(link.cardinality);
  if (to.left >= from.right) {
    return (
      start: Offset(from.right, startHeight),
      end: Offset(to.left, endHeight),
      leaving: 1,
      arriving: 1,
      multiplicityOfLinkedRows: multiplicity,
    );
  }
  if (to.right <= from.left) {
    return (
      start: Offset(from.left, startHeight),
      end: Offset(to.right, endHeight),
      leaving: -1,
      arriving: -1,
      multiplicityOfLinkedRows: multiplicity,
    );
  }
  // One above the other: the link goes around them, by the side the linked
  // table leans to.
  if (to.center.dx >= from.center.dx) {
    return (
      start: Offset(from.right, startHeight),
      end: Offset(to.right, endHeight),
      leaving: 1,
      arriving: -1,
      multiplicityOfLinkedRows: multiplicity,
    );
  }
  return (
    start: Offset(from.left, startHeight),
    end: Offset(to.left, endHeight),
    leaving: -1,
    arriving: 1,
    multiplicityOfLinkedRows: multiplicity,
  );
}

/// One UML association per Reference column: a line from the attribute to the
/// name of the linked table, with an open arrow on that side and the
/// multiplicity at each end.
class SchemaLinksPainter extends CustomPainter {
  SchemaLinksPainter({
    required this.schema,
    required this.frames,
    required this.multiplicityStyle,
    required this.textDirection,
    required this.textScaler,
  });

  final WorkbookSchema schema;

  /// Where each table is drawn.
  final Map<SheetId, Rect> frames;
  final TextStyle multiplicityStyle;
  final TextDirection textDirection;
  final TextScaler textScaler;

  static const double _arrowLength = 9;
  static const double _arrowHalfWidth = 4.5;

  /// A link runs straight next to each table, long enough for the
  /// multiplicity written above it, and curves in between.
  static const double _straightOutOfAttribute = 18;
  static const double _straightIntoTable = 42;
  static const double _shortestBend = 36;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.fieldBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final routes = [
      for (final link in schema.links)
        if ((frames[link.from], frames[link.to]) case (final from?, final to?))
          routeOfLink(link, from, to),
    ];
    // Links that reach a table by the same side end at the same point. When
    // both multiplicities meet there, one goes above the line and the other
    // below; alike, they are written once.
    final multiplicitiesAtEnd = <Offset, Set<String>>{};
    for (final route in routes) {
      multiplicitiesAtEnd
          .putIfAbsent(route.end, () => {})
          .add(route.multiplicityOfLinkedRows);
    }
    final written = <(Offset, String)>{};

    for (final route in routes) {
      final curveStart = route.start.translate(
        route.leaving * _straightOutOfAttribute,
        0,
      );
      final curveEnd = route.end.translate(
        -route.arriving * _straightIntoTable,
        0,
      );
      final bend = math.max(
        _shortestBend,
        (curveEnd.dx - curveStart.dx).abs() / 2,
      );
      canvas.drawPath(
        Path()
          ..moveTo(route.start.dx, route.start.dy)
          ..lineTo(curveStart.dx, curveStart.dy)
          ..cubicTo(
            curveStart.dx + route.leaving * bend,
            curveStart.dy,
            curveEnd.dx - route.arriving * bend,
            curveEnd.dy,
            curveEnd.dx,
            curveEnd.dy,
          )
          ..lineTo(route.end.dx, route.end.dy),
        line,
      );
      canvas.drawPath(
        Path()
          ..moveTo(
            route.end.dx - route.arriving * _arrowLength,
            route.end.dy - _arrowHalfWidth,
          )
          ..lineTo(route.end.dx, route.end.dy)
          ..lineTo(
            route.end.dx - route.arriving * _arrowLength,
            route.end.dy + _arrowHalfWidth,
          ),
        line,
      );

      _paintMultiplicity(
        canvas,
        multiplicityOfReferringRows,
        besideTable: route.start,
        awayFromTable: route.leaving,
        above: true,
      );
      final multiplicity = route.multiplicityOfLinkedRows;
      if (written.add((route.end, multiplicity))) {
        _paintMultiplicity(
          canvas,
          multiplicity,
          // Past the arrow, on the side the link comes from.
          besideTable: route.end.translate(-route.arriving * _arrowLength, 0),
          awayFromTable: -route.arriving,
          above:
              multiplicitiesAtEnd[route.end]!.length == 1 ||
              multiplicity == multiplicityOfLinkedRows(Cardinality.one),
        );
      }
    }
  }

  /// Next to the table the link touches, just above or below the link.
  void _paintMultiplicity(
    Canvas canvas,
    String text, {
    required Offset besideTable,
    required double awayFromTable,
    required bool above,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: multiplicityStyle),
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    const gapBesideTable = 5.0;
    const gapAlongLink = 2.0;
    painter.paint(
      canvas,
      Offset(
        awayFromTable > 0
            ? besideTable.dx + gapBesideTable
            : besideTable.dx - gapBesideTable - painter.width,
        above
            ? besideTable.dy - painter.height - gapAlongLink
            : besideTable.dy + gapAlongLink,
      ),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(SchemaLinksPainter old) =>
      old.schema != schema ||
      old.frames != frames ||
      old.multiplicityStyle != multiplicityStyle ||
      old.textScaler != textScaler;
}
