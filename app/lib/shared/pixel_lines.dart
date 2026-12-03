import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Sharp lines, aligned on the pixels of the screen.
///
/// On a screen set to 125 % or 150 %, a 1-point line is 1.25 or 1.5 pixels
/// wide: Flutter then spreads it over two pixels, one of them paler. A browser
/// rounds the thickness of a border to a whole number of pixels. These lines do
/// the same: 1 point gives 1 pixel, of a single color, whatever the screen
/// scale or the zoom.
///
/// Thickness is not enough: a one-pixel line laid between two pixels is spread
/// over both. Impeller, the rendering engine of Flutter, always smooths edges,
/// even with `isAntiAlias = false`. The position is therefore aligned too, at
/// two moments:
///
/// - when painting ([Lined]): each edge is moved to the nearest pixel;
/// - during layout ([PixelScale.snap], [PixelHeight], [PixelScrollController]):
///   what is in a list keeps its image when it moves, without being repainted.
///   Sizes and scrolling must therefore be a whole number of pixels, otherwise
///   the image aligned when painting would end up between two pixels.

/// Smooths lines and backgrounds even under Skia, so that tests can see a
/// misaligned edge: without smoothing, Skia would draw it sharp anyway, whereas
/// Impeller spreads it.
@visibleForTesting
bool debugSmoothLines = false;

/// Halfway between two pixels, a floating-point residue must not make a
/// one-pixel difference between a header and its column.
double _roundPixels(double pixels) => (pixels + 0.5 + 1e-4).floorToDouble();

/// In screen pixels per point, including the zoom of the sheet.
class PixelScale extends InheritedWidget {
  const PixelScale({super.key, required this.scale, required super.child});

  final double scale;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PixelScale>()?.scale ??
      MediaQuery.devicePixelRatioOf(context);

  /// Rounds to a whole number of screen pixels.
  static double snap(BuildContext context, double points) =>
      snapTo(of(context), points);

  /// Like [snap], for an already known scale.
  static double snapTo(double scale, double points) =>
      _roundPixels(points * scale) / scale;

  @override
  bool updateShouldNotify(PixelScale old) => old.scale != scale;
}

/// [width] is in points.
@immutable
final class Line {
  const Line(this.color, [this.width = 1]);

  final Color color;
  final double width;

  /// In points, rounded to a whole number of pixels (at least one), like a
  /// browser border.
  double snapped(double scale) {
    final pixels = (width * scale + 0.001).floor();
    return (pixels < 1 ? 1 : pixels) / scale;
  }

  @override
  bool operator ==(Object other) =>
      other is Line && other.color == color && other.width == width;

  @override
  int get hashCode => Object.hash(color, width);
}

/// Drawn inside the rectangle.
@immutable
final class Edges {
  const Edges({this.top, this.right, this.bottom, this.left});

  const Edges.all(Line line)
    : top = line,
      right = line,
      bottom = line,
      left = line;

  final Line? top;
  final Line? right;
  final Line? bottom;
  final Line? left;

  @override
  bool operator ==(Object other) =>
      other is Edges &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left;

  @override
  int get hashCode => Object.hash(top, right, bottom, left);
}

const gridCellEdges = Edges(
  right: Line(AppColors.gridLine),
  bottom: Line(AppColors.gridLine),
);

const headerEdges = Edges(
  right: Line(AppColors.headerLine),
  bottom: Line(AppColors.headerLine),
);

const _selectionLine = Line(AppColors.accent, 2);

const selectionFrame = Edges.all(_selectionLine);

/// [selectionFrame] of a header selected along with its neighbors: the sides
/// shared with a selected neighbor stay open, so that the block of headers has
/// a single frame rather than doubled lines inside it.
Edges selectionFrameOpenOn({
  bool top = false,
  bool right = false,
  bool bottom = false,
  bool left = false,
}) => Edges(
  top: top ? null : _selectionLine,
  right: right ? null : _selectionLine,
  bottom: bottom ? null : _selectionLine,
  left: left ? null : _selectionLine,
);

/// Frame of the cell whose input has just been rejected.
const refusedFrame = Edges.all(Line(AppColors.danger, 2));

/// Draws sharp lines on top of [child], without taking any room, and optionally
/// a [color] background underneath.
///
/// The layers of [edges] are drawn in order: the last one (the selection frame,
/// for example) covers the previous ones. The background is aligned like the
/// lines: otherwise, that of a cell would overflow halfway onto the line of its
/// neighbor and make it paler.
class Lined extends SingleChildRenderObjectWidget {
  const Lined({super.key, required this.edges, super.child, this.color});

  final List<Edges> edges;
  final Color? color;

  @override
  RenderLined createRenderObject(BuildContext context) =>
      RenderLined(edges: edges, color: color, scale: PixelScale.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderLined renderObject) =>
      renderObject
        ..edges = edges
        ..color = color
        ..scale = PixelScale.of(context);
}

class RenderLined extends RenderProxyBox {
  RenderLined({
    required this._edges,
    required this._color,
    required this._scale,
  });

  List<Edges> _edges;
  set edges(List<Edges> value) {
    if (listEquals(value, _edges)) return;
    _edges = value;
    markNeedsPaint();
  }

  Color? _color;
  set color(Color? value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  // The painting depends on the scale: when it changes, it has to be redone
  // even if nothing else has moved.
  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsPaint();
  }

  // A background receives clicks, like that of a Container.
  @override
  bool hitTestSelf(Offset position) => _color != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final (box, scaleX, scaleY) = _onPixels(offset);
    if (_color case final color?) _fill(context.canvas, box, color);
    super.paint(context, offset);
    for (final layer in _edges) {
      void draw(Line? line, double scale, Rect Function(double width) rect) {
        if (line == null) return;
        _fill(context.canvas, rect(line.snapped(scale)), line.color);
      }

      draw(
        layer.top,
        scaleY,
        (w) => Rect.fromLTRB(box.left, box.top, box.right, box.top + w),
      );
      draw(
        layer.bottom,
        scaleY,
        (w) => Rect.fromLTRB(box.left, box.bottom - w, box.right, box.bottom),
      );
      draw(
        layer.left,
        scaleX,
        (w) => Rect.fromLTRB(box.left, box.top, box.left + w, box.bottom),
      );
      draw(
        layer.right,
        scaleX,
        (w) => Rect.fromLTRB(box.right - w, box.top, box.right, box.bottom),
      );
    }
  }

  /// The rectangle to paint at [offset], with each edge moved to the nearest
  /// screen pixel, and the number of pixels per point horizontally and
  /// vertically. Two neighboring boxes share an edge: it is rounded the same
  /// way on both sides, without gap or overlap.
  (Rect, double, double) _onPixels(Offset offset) {
    final rect = offset & size;
    // From this box to the screen pixels: everything that moves or enlarges it
    // (scrolling, zoom, animation), then the screen scale, held by the root.
    final root = owner!.rootNode;
    final toRoot = getTransformTo(null);
    final toScreen =
        (root is RenderView
                ? (root.configuration.toMatrix()..multiply(toRoot))
                : toRoot)
            .storage;
    final scaleX = toScreen[0];
    final scaleY = toScreen[5];
    // Rotated or flattened box: nothing to align.
    if (toScreen[1] != 0 || toScreen[4] != 0 || scaleX <= 0 || scaleY <= 0) {
      return (rect, _scale, _scale);
    }
    double snap(double start, double origin, double scale, double points) =>
        start + (_roundPixels(origin + points * scale) - origin) / scale;
    return (
      Rect.fromLTRB(
        snap(offset.dx, toScreen[12], scaleX, 0),
        snap(offset.dy, toScreen[13], scaleY, 0),
        snap(offset.dx, toScreen[12], scaleX, size.width),
        snap(offset.dy, toScreen[13], scaleY, size.height),
      ),
      scaleX,
      scaleY,
    );
  }

  static void _fill(Canvas canvas, Rect rect, Color color) => canvas.drawRect(
    rect,
    Paint()
      ..color = color
      ..isAntiAlias = debugSmoothLines,
  );
}

class VLine extends StatelessWidget {
  const VLine({super.key, required this.color, required this.height});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Lined(
    edges: [Edges(left: Line(color))],
    child: SizedBox(
      width: Line(color).snapped(PixelScale.of(context)),
      height: height,
    ),
  );
}

/// Rounds the height of [child] up to a whole number of pixels, so that what is
/// below starts on a whole pixel.
class PixelHeight extends SingleChildRenderObjectWidget {
  const PixelHeight({super.key, required Widget super.child});

  @override
  RenderPixelHeight createRenderObject(BuildContext context) =>
      RenderPixelHeight(PixelScale.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPixelHeight renderObject,
  ) => renderObject.scale = PixelScale.of(context);
}

class RenderPixelHeight extends RenderProxyBox {
  RenderPixelHeight(this._scale);

  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsLayout();
  }

  double _ceil(double height) =>
      (height * _scale - 1e-3).ceilToDouble() / _scale;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _ceil(super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _ceil(super.computeMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final size = super.computeDryLayout(constraints);
    return constraints.constrain(Size(size.width, _ceil(size.height)));
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    final height = _ceil(child.size.height);
    if (height != child.size.height && height <= constraints.maxHeight) {
      // The rounded height is given as a minimum, not as a tight size: with a
      // tight size, the child would no longer notify when its content changes
      // height, and the bar would no longer grow.
      child.layout(
        constraints.copyWith(minHeight: height),
        parentUsesSize: true,
      );
    }
    size = constraints.constrain(
      Size(child.size.width, _ceil(child.size.height)),
    );
  }
}

/// Scrolling always stops on a whole number of pixels.
class PixelScrollController extends ScrollController {
  PixelScrollController({super.initialScrollOffset, super.onAttach});

  /// In screen pixels per point. Must be kept up to date with
  /// `PixelScale.of(context)`.
  double scale = 1;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _PixelScrollPosition(
    controller: this,
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
  );
}

class _PixelScrollPosition extends ScrollPositionWithSingleContext {
  _PixelScrollPosition({
    required this.controller,
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
  });

  final PixelScrollController controller;

  /// What rounding took off the last move. A trackpad sends moves of less than
  /// half a pixel: without carrying them over, they would all be rounded to
  /// zero and nothing would scroll.
  double _roundingRemainder = 0;

  double _snap(double value) {
    final snapped = PixelScale.snapTo(controller.scale, value);
    // Rounding alone must not go out of bounds.
    if (value >= minScrollExtent && value <= maxScrollExtent) {
      return snapped.clamp(minScrollExtent, maxScrollExtent);
    }
    return snapped;
  }

  @override
  double setPixels(double newPixels) {
    if (!hasContentDimensions) return super.setPixels(newPixels);
    final snapped = _snap(newPixels);
    _roundingRemainder = newPixels - snapped;
    return super.setPixels(snapped);
  }

  @override
  void forcePixels(double value) {
    if (!hasContentDimensions) return super.forcePixels(value);
    final snapped = _snap(value);
    _roundingRemainder = value - snapped;
    super.forcePixels(snapped);
  }

  @override
  void applyUserOffset(double delta) =>
      super.applyUserOffset(delta - _roundingRemainder);

  @override
  void pointerScroll(double delta) {
    final total = delta + _roundingRemainder;
    if (delta != 0 && total.abs() < precisionErrorTolerance) {
      // The move just compensates for the previous rounding: the position is
      // already right. Passing zero on would request the scrolling to stop.
      _roundingRemainder = 0;
      return;
    }
    super.pointerScroll(delta == 0 ? 0 : total);
  }

  // The scale or the content has changed: the previous position may no longer
  // be on a whole pixel.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final accepted = super.applyContentDimensions(
      minScrollExtent,
      maxScrollExtent,
    );
    final snapped = _snap(pixels);
    if ((snapped - pixels).abs() < precisionErrorTolerance) return accepted;
    correctPixels(snapped);
    return false;
  }
}

/// Like a [Container] with a background and borders, but with sharp lines (see
/// [Lined]). [width] and [height] are rounded to the pixel.
class LinedBox extends StatelessWidget {
  const LinedBox({
    super.key,
    this.width,
    this.height,
    this.constraints,
    this.padding,
    this.alignment,
    this.color,
    this.edges = const [],
    this.child,
  });

  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry? alignment;
  final Color? color;
  final List<Edges> edges;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Lined(
    color: color,
    edges: edges,
    child: Container(
      width: _snap(context, width),
      height: _snap(context, height),
      constraints: constraints,
      padding: padding,
      alignment: alignment,
      child: child,
    ),
  );

  static double? _snap(BuildContext context, double? points) =>
      points == null ? null : PixelScale.snap(context, points);
}
