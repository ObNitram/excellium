import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/pixel_lines.dart';

/// Stands in for the sheet while the workbook loads: an empty grid whose
/// headers and cells hold gray bars, across which a band of light sweeps.
class GridShimmer extends StatefulWidget {
  const GridShimmer({super.key});

  @override
  State<GridShimmer> createState() => _GridShimmerState();
}

class _GridShimmerState extends State<GridShimmer>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      // At rest, the band lies before the grid: the bars stay plain gray.
      _sweep.value = 0;
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = PixelScale.of(context);
    double snap(double points) => PixelScale.snapTo(scale, points);
    final rowHeaderWidth = snap(AppSizes.rowHeaderWidth);
    final columnWidth = snap(ColumnDef.defaultWidth);
    final rowHeight = snap(SheetRow.defaultHeight);

    return LayoutBuilder(
      builder: (context, constraints) {
        final columnCount = math.max(
          1,
          ((constraints.maxWidth - rowHeaderWidth) / columnWidth).ceil(),
        );
        final rowCount = math.max(
          1,
          ((constraints.maxHeight - rowHeight) / rowHeight).ceil(),
        );

        Widget headerCell(double width) => LinedBox(
          width: width,
          height: rowHeight,
          color: AppColors.header,
          edges: const [headerEdges],
        );

        return ClipRect(
          // The last row and column are cut by the edge of the room.
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: 0,
            maxWidth: double.infinity,
            minHeight: 0,
            maxHeight: double.infinity,
            child: CustomPaint(
              foregroundPainter: _PlaceholderBarsPainter(
                sweep: _sweep,
                columnCount: columnCount,
                rowCount: rowCount,
                rowHeaderWidth: rowHeaderWidth,
                columnWidth: columnWidth,
                rowHeight: rowHeight,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      headerCell(rowHeaderWidth),
                      for (var column = 0; column < columnCount; column++)
                        headerCell(columnWidth),
                    ],
                  ),
                  for (var row = 0; row < rowCount; row++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        headerCell(rowHeaderWidth),
                        for (var column = 0; column < columnCount; column++)
                          LinedBox(
                            width: columnWidth,
                            height: rowHeight,
                            edges: const [gridCellEdges],
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlaceholderBarsPainter extends CustomPainter {
  _PlaceholderBarsPainter({
    required this.sweep,
    required this.columnCount,
    required this.rowCount,
    required this.rowHeaderWidth,
    required this.columnWidth,
    required this.rowHeight,
  }) : super(repaint: sweep);

  final Animation<double> sweep;
  final int columnCount;
  final int rowCount;
  final double rowHeaderWidth;
  final double columnWidth;
  final double rowHeight;

  static const _barHeight = 8.0;
  static const _barRadius = Radius.circular(_barHeight / 2);
  static const _cellPadding = 8.0;
  static const _rowNumberBarWidth = 16.0;
  static const _bandWidth = 360.0;

  /// The band leans: the rows below light up a little after those above.
  static const _bandLean = 0.35;

  /// Shares of the column width filled by a bar, so that the cells do not all
  /// look alike. Their count, 7, shares no factor with the steps of 3 and 5
  /// that pick one for a cell: otherwise the same bars would line up in
  /// stripes.
  static const _headerBarShares = [0.5, 0.38, 0.62, 0.44, 0.55, 0.32, 0.48];
  static const _cellBarShares = [0.72, 0.4, 0.58, 0.82, 0.3, 0.64, 0.5];

  @override
  void paint(Canvas canvas, Size size) {
    final bars = Paint()..shader = _bandShader(size);

    void bar(double left, double top, double width) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          left,
          top + (rowHeight - _barHeight) / 2,
          width,
          _barHeight,
        ),
        _barRadius,
      ),
      bars,
    );

    double columnLeft(int column) => rowHeaderWidth + column * columnWidth;
    final textWidth = columnWidth - 2 * _cellPadding;

    for (var column = 0; column < columnCount; column++) {
      final share = _headerBarShares[column % _headerBarShares.length];
      bar(columnLeft(column) + _cellPadding, 0, textWidth * share);
    }
    for (var row = 0; row < rowCount; row++) {
      final top = (row + 1) * rowHeight;
      bar((rowHeaderWidth - _rowNumberBarWidth) / 2, top, _rowNumberBarWidth);
      for (var column = 0; column < columnCount; column++) {
        final share =
            _cellBarShares[(row * 3 + column * 5) % _cellBarShares.length];
        bar(columnLeft(column) + _cellPadding, top, textWidth * share);
      }
    }
  }

  /// Gray, with a lighter band that crosses the whole grid at each turn of
  /// [sweep]: before the grid at 0, past it at 1.
  Shader _bandShader(Size size) {
    final direction =
        const Offset(1, _bandLean) / math.sqrt(1 + _bandLean * _bandLean);
    final gridLength = size.width * direction.dx + size.height * direction.dy;
    final bandStart = -_bandWidth + (gridLength + _bandWidth) * sweep.value;
    return ui.Gradient.linear(
      direction * bandStart,
      direction * (bandStart + _bandWidth),
      const [AppColors.track, AppColors.calcSurface, AppColors.track],
      const [0, 0.5, 1],
    );
  }

  @override
  bool shouldRepaint(_PlaceholderBarsPainter old) =>
      old.sweep != sweep ||
      old.columnCount != columnCount ||
      old.rowCount != rowCount ||
      old.rowHeaderWidth != rowHeaderWidth ||
      old.columnWidth != columnWidth ||
      old.rowHeight != rowHeight;
}
