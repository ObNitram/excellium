import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import '../grid/column_type_ui.dart';
import 'schema_layout.dart';
import 'schema_model.dart';
import 'schema_providers.dart';

/// The workbook drawn as a UML class diagram, in place of the sheets: one box
/// per sheet with its columns and their types, and one line per Reference
/// column, from the column to the sheet it is linked to.
///
/// The workbook cannot be changed from here, but the diagram can be arranged:
/// a table is moved by dragging it, the whole diagram by dragging its
/// background, and the zoom follows the wheel, a pinch, the buttons, the
/// Affichage menu and its shortcuts.
class SchemaDiagram extends ConsumerStatefulWidget {
  const SchemaDiagram({super.key});

  @override
  ConsumerState<SchemaDiagram> createState() => _SchemaDiagramState();
}

class _SchemaDiagramState extends ConsumerState<SchemaDiagram> {
  static const double _smallestScale = 0.2;
  static const double _largestScale = 2.5;
  static const double _zoomStep = 1.25;

  /// The viewer multiplies the zoom by e^(distance / this) when the wheel
  /// turns. With its default of 200, one notch of a mouse wheel, about 100
  /// points, nearly doubles the zoom; with this value it zooms by a step close
  /// to that of the buttons.
  static const double _wheelDistanceForZoomByE = 500;

  /// The surface the tables can be moved on. The automatic layout starts well
  /// inside it, so that there is room on every side.
  static const Size _surface = Size(20000, 20000);
  static const Offset _automaticLayoutCorner = Offset(8000, 8000);

  final _view = TransformationController();

  /// True until the diagram has been fitted to the window once: after that,
  /// the user is the one who moves it.
  bool _awaitsFirstFit = true;
  Size _viewport = Size.zero;

  /// Frame of all the tables, without margin.
  Rect _tablesBounds = Rect.zero;

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  /// Every table in view, centered, never larger than life.
  void _fitToWindow() {
    if (_viewport.isEmpty || _tablesBounds.isEmpty) return;
    final framed = _tablesBounds.inflate(SchemaSpacing.margin);
    final scale = math
        .min(
          1.0,
          math.min(
            _viewport.width / framed.width,
            _viewport.height / framed.height,
          ),
        )
        .clamp(_smallestScale, _largestScale);
    final middle = _viewport.center(Offset.zero);
    _view.value = Matrix4.identity()
      ..translateByDouble(
        middle.dx - framed.center.dx * scale,
        middle.dy - framed.center.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
  }

  /// Around the middle of the window, which stays where it is.
  ///
  /// The depth is scaled like the width and the height: the viewer reads the
  /// zoom as the largest of the three scales.
  void _zoomTo(double scale) {
    final current = _view.value.getMaxScaleOnAxis();
    final change = scale.clamp(_smallestScale, _largestScale) / current;
    final middle = _viewport.center(Offset.zero);
    _view.value =
        (Matrix4.identity()
              ..translateByDouble(middle.dx, middle.dy, 0, 1)
              ..scaleByDouble(change, change, change, 1)
              ..translateByDouble(-middle.dx, -middle.dy, 0, 1))
            .multiplied(_view.value);
  }

  void _run(SchemaZoomCommand command) {
    final scale = _view.value.getMaxScaleOnAxis();
    switch (command) {
      case SchemaZoomCommand.zoomIn:
        _zoomTo(scale * _zoomStep);
      case SchemaZoomCommand.zoomOut:
        _zoomTo(scale / _zoomStep);
      case SchemaZoomCommand.actualSize:
        _zoomTo(1);
      case SchemaZoomCommand.fitToWindow:
        _fitToWindow();
    }
  }

  void _fitAfterThisFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitToWindow();
      });

  @override
  Widget build(BuildContext context) {
    ref.listen(schemaZoomRequestProvider, (_, request) {
      if (request != null) _run(request.command);
    });
    // The automatic layout puts the tables back where the diagram started:
    // the view follows them there.
    ref.listen(schemaTablePositionsProvider, (previous, positions) {
      if (positions.isEmpty && (previous?.isNotEmpty ?? false)) {
        _fitAfterThisFrame();
      }
    });

    final schema = ref.watch(workbookSchemaProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PixelHeight(child: _SchemaBar(schema: schema)),
        Expanded(
          child: ColoredBox(
            color: AppColors.calcSurface,
            child: schema == null
                ? const SizedBox.shrink()
                : LayoutBuilder(
                    builder: (context, constraints) =>
                        _buildDiagram(context, schema, constraints.biggest),
                  ),
          ),
        ),
      ],
    );
  }

  /// Where each table is drawn: where the user put it, or where the automatic
  /// layout puts it as long as no table was moved.
  Map<SheetId, Rect> _frames(WorkbookSchema schema, Map<SheetId, Size> sizes) {
    final kept = ref.watch(schemaTablePositionsProvider);
    if (kept.isEmpty) {
      return {
        for (final MapEntry(key: sheetId, value: frame) in layOutSchema(
          schema,
          sizes,
        ).tables.entries)
          sheetId: frame.shift(_automaticLayoutCorner),
      };
    }

    final frames = <SheetId, Rect>{
      for (final table in schema.tables)
        if (kept[table.sheet.id] case final position?)
          table.sheet.id: position & sizes[table.sheet.id]!,
    };
    // A sheet added since the tables were arranged goes to the right of them,
    // and stays there in turn.
    final added = <SheetId, Offset>{};
    var corner = frames.isEmpty
        ? _automaticLayoutCorner
        : _boundsOf(frames.values).topRight
              .translate(SchemaSpacing.betweenGroups, 0);
    for (final table in schema.tables) {
      final sheetId = table.sheet.id;
      if (frames.containsKey(sheetId)) continue;
      frames[sheetId] = corner & sizes[sheetId]!;
      added[sheetId] = corner;
      corner = corner.translate(
        0,
        sizes[sheetId]!.height + SchemaSpacing.betweenRows,
      );
    }
    if (added.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(schemaTablePositionsProvider.notifier).keep(added);
        }
      });
    }
    return frames;
  }

  static Rect _boundsOf(Iterable<Rect> frames) =>
      frames.reduce((bounds, frame) => bounds.expandToInclude(frame));

  /// The first table moved freezes all the others where they are.
  void _startMoving(Map<SheetId, Rect> frames) {
    if (ref.read(schemaTablePositionsProvider).isNotEmpty) return;
    ref.read(schemaTablePositionsProvider.notifier).keep({
      for (final MapEntry(key: sheetId, value: frame) in frames.entries)
        sheetId: frame.topLeft,
    });
  }

  /// Several moves of the pointer may come between two frames: each one
  /// starts from where the previous one left the table, not from where the
  /// table was last drawn.
  void _move(SheetId sheetId, Size size, Offset delta) {
    final position = ref.read(schemaTablePositionsProvider)[sheetId];
    if (position == null) return;
    final moved = position + delta;
    ref
        .read(schemaTablePositionsProvider.notifier)
        .moveTo(
          sheetId,
          Offset(
            moved.dx.clamp(0, _surface.width - size.width),
            moved.dy.clamp(0, _surface.height - size.height),
          ),
        );
  }

  Widget _buildDiagram(
    BuildContext context,
    WorkbookSchema schema,
    Size viewport,
  ) {
    final frames = _frames(schema, {
      for (final table in schema.tables)
        table.sheet.id: _TableBox.sizeOf(context, schema, table),
    });
    _viewport = viewport;
    _tablesBounds = frames.isEmpty ? Rect.zero : _boundsOf(frames.values);
    if (_awaitsFirstFit && frames.isNotEmpty) {
      _awaitsFirstFit = false;
      _fitAfterThisFrame();
    }

    return Stack(
      children: [
        Positioned.fill(
          child: InteractiveViewer(
            transformationController: _view,
            constrained: false,
            minScale: _smallestScale,
            maxScale: _largestScale,
            scaleFactor: _wheelDistanceForZoomByE,
            child: SizedBox.fromSize(
              size: _surface,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _LinksPainter(
                        schema: schema,
                        frames: frames,
                        multiplicityStyle: DefaultTextStyle.of(context).style
                            .merge(_multiplicityStyle),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                    ),
                  ),
                  for (final table in schema.tables)
                    if (frames[table.sheet.id] case final frame?)
                      Positioned.fromRect(
                        rect: frame,
                        // A drag that starts on a table moves the table; one
                        // that starts on the background moves the diagram.
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: GestureDetector(
                            // The table follows the pointer from where it was
                            // pressed, not from where the drag was recognized.
                            dragStartBehavior: DragStartBehavior.down,
                            onPanStart: (_) => _startMoving(frames),
                            onPanUpdate: (drag) =>
                                _move(table.sheet.id, frame.size, drag.delta),
                            child: _TableBox(schema: schema, table: table),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: _ZoomButtons(view: _view, onCommand: _run),
        ),
      ],
    );
  }
}

class _SchemaBar extends ConsumerWidget {
  const _SchemaBar({required this.schema});

  final WorkbookSchema? schema;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tableCount = schema?.tables.length ?? 0;
    final linkCount = schema?.links.length ?? 0;
    return LinedBox(
      height: AppSizes.viewBarHeight,
      color: AppColors.header,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      child: Row(
        children: [
          const AppIcon(AppIcons.schema, color: AppColors.textMuted),
          const SizedBox(width: 8),
          const Text(
            'Schéma du classeur',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$tableCount ${tableCount > 1 ? 'feuilles' : 'feuille'} · '
              '$linkCount ${linkCount > 1 ? 'liens' : 'lien'} · lecture seule',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(width: 12),
          if (ref.watch(schemaTablePositionsProvider).isNotEmpty) ...[
            Tooltip(
              message: 'Replacer toutes les tables automatiquement',
              child: BarButton(
                label: 'Disposition automatique',
                dropdown: false,
                onPressed: ref
                    .read(schemaTablePositionsProvider.notifier)
                    .reset,
              ),
            ),
            const SizedBox(width: 6),
          ],
          BarButton(
            label: 'Revenir aux feuilles',
            dropdown: false,
            onPressed: ref.read(schemaDiagramOpenProvider.notifier).close,
          ),
        ],
      ),
    );
  }
}

/// The sizes the box of a table is drawn with, which the links need to start
/// from the middle of an attribute.
abstract final class _TableMetrics {
  static const double nameHeight = 34;
  static const double lineUnderName = 1;
  static const double spaceAboveAttributes = 4;
  static const double attributeHeight = 26;
  static const double spaceBelowAttributes = 6;

  static const double sidePadding = 12;
  static const double iconSize = 14;
  static const double spaceAfterIcon = 8;

  static const double narrowestWidth = 180;
  static const double widestWidth = 360;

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

const _tableNameStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: AppColors.text,
);

const _attributeStyle = TextStyle(fontSize: 13, color: AppColors.text);

const _multiplicityStyle = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w500,
  color: AppColors.textMuted,
);

/// A UML class: the name of the sheet, then one attribute per column, written
/// "name : type".
class _TableBox extends StatelessWidget {
  const _TableBox({required this.schema, required this.table});

  final WorkbookSchema schema;
  final SchemaTable table;

  static String _attributeText(WorkbookSchema schema, ColumnDef column) =>
      '${column.label} : ${schema.typeLabel(column)}';

  /// Wide enough for its longest line, within limits; a longer line is cut.
  static Size sizeOf(
    BuildContext context,
    WorkbookSchema schema,
    SchemaTable table,
  ) {
    final defaultStyle = DefaultTextStyle.of(context).style;
    double widthOf(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: defaultStyle.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var width = widthOf(table.sheet.name, _tableNameStyle);
    for (final column in table.columns) {
      width = math.max(
        width,
        _TableMetrics.iconSize +
            _TableMetrics.spaceAfterIcon +
            widthOf(_attributeText(schema, column), _attributeStyle),
      );
    }
    return Size(
      (width + 2 * _TableMetrics.sidePadding)
          .clamp(_TableMetrics.narrowestWidth, _TableMetrics.widestWidth)
          .ceilToDouble(),
      _TableMetrics.heightFor(table.columns.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Table ${table.sheet.name}',
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          boxShadow: AppShadows.card,
        ),
        // Drawn on top, so that the frame takes no room from the lines.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.headerLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: _TableMetrics.nameHeight,
              color: AppColors.accentTint8,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(
                horizontal: _TableMetrics.sidePadding,
              ),
              child: Text(
                table.sheet.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _tableNameStyle,
              ),
            ),
            const SizedBox(
              height: _TableMetrics.lineUnderName,
              child: ColoredBox(color: AppColors.headerLine),
            ),
            const SizedBox(height: _TableMetrics.spaceAboveAttributes),
            for (final column in table.columns)
              SizedBox(
                height: _TableMetrics.attributeHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _TableMetrics.sidePadding,
                  ),
                  child: Row(
                    children: [
                      AppIcon(
                        column.type.icon,
                        size: _TableMetrics.iconSize,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: _TableMetrics.spaceAfterIcon),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: column.label),
                              TextSpan(
                                text: ' : ${schema.typeLabel(column)}',
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _attributeStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One UML association per Reference column: a line from the attribute to the
/// name of the linked table, with an open arrow on that side and the
/// multiplicity at each end.
class _LinksPainter extends CustomPainter {
  _LinksPainter({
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
          _route(link, from, to),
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

  /// From the middle of the attribute to the middle of the name of the linked
  /// table, by the sides that face each other.
  _LinkRoute _route(SchemaLink link, Rect from, Rect to) {
    final startHeight =
        from.top + _TableMetrics.middleOfAttribute(link.attributeIndex);
    final endHeight = to.top + _TableMetrics.nameHeight / 2;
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
  bool shouldRepaint(_LinksPainter old) =>
      old.schema != schema ||
      old.frames != frames ||
      old.multiplicityStyle != multiplicityStyle ||
      old.textScaler != textScaler;
}

/// [leaving] and [arriving] are +1 when the link leaves its attribute, or
/// reaches the linked table, heading right, and -1 heading left.
typedef _LinkRoute = ({
  Offset start,
  Offset end,
  double leaving,
  double arriving,
  String multiplicityOfLinkedRows,
});

class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons({required this.view, required this.onCommand});

  /// Read to show the current zoom.
  final TransformationController view;
  final void Function(SchemaZoomCommand command) onCommand;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.headerLine),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBtn(
            tooltip: 'Réduire le schéma',
            icon: AppIcons.minus,
            size: AppSizes.smallControl,
            onPressed: () => onCommand(SchemaZoomCommand.zoomOut),
          ),
          SizedBox(
            width: 48,
            child: ValueListenableBuilder(
              valueListenable: view,
              builder: (context, transform, _) => Text(
                '${(transform.getMaxScaleOnAxis() * 100).round()} %',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSubtle,
                ),
              ),
            ),
          ),
          IconBtn(
            tooltip: 'Agrandir le schéma',
            icon: AppIcons.plus,
            size: AppSizes.smallControl,
            onPressed: () => onCommand(SchemaZoomCommand.zoomIn),
          ),
          IconBtn(
            tooltip: 'Ajuster le schéma à la fenêtre',
            icon: AppIcons.fitToWindow,
            size: AppSizes.smallControl,
            onPressed: () => onCommand(SchemaZoomCommand.fitToWindow),
          ),
        ],
      ),
    );
  }
}
