import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../app/theme.dart';

/// How often the grid scrolls while the pointer stays near or past an edge.
const gridAutoScrollPeriod = Duration(milliseconds: 16);

/// Points scrolled at each period, at most.
const double _maxAutoScrollStep = 40;

/// Negative before [start], positive after [end], zero between.
double distancePastEdge(double position, double start, double end) =>
    position < start ? position - start : (position > end ? position - end : 0);

/// Scrolls [scroll] by one period towards the edge the pointer is [pastEdge]
/// from: negative towards the start, positive towards the end. Farther,
/// faster. Returns whether it scrolled.
bool autoScrollTowardsEdge(ScrollController scroll, double pastEdge) {
  if (pastEdge == 0 || !scroll.hasClients) return false;
  final position = scroll.position;
  final pixelsBefore = position.pixels;
  final step =
      pastEdge.sign * (pastEdge.abs() / 3).clamp(2, _maxAutoScrollStep);
  position.jumpTo(
    (pixelsBefore + step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    ),
  );
  return position.pixels != pixelsBefore;
}

/// Scrolls the grid while a row is dragged by its number, or a column by its
/// header, and the pointer nears the edge it is dragged towards, or goes past
/// it: the top or the bottom of the rows for a row, the left or the right of
/// the grid for a column. Nearer the edge, and farther past it, faster.
///
/// [child] shows the column headers and, [rowsTop] below them, the rows, which
/// [horizontalScroll] and [verticalScroll] scroll.
class GridDragAutoScroll extends StatefulWidget {
  const GridDragAutoScroll({
    super.key,
    required this.horizontalScroll,
    required this.verticalScroll,
    required this.rowsTop,
    required this.child,
  });

  final ScrollController horizontalScroll;
  final ScrollController verticalScroll;
  final double rowsTop;
  final Widget child;

  /// For the [Draggable.onDragStarted] of a row or a column of the grid: the
  /// grid scrolls along [axis] towards the pointer until it is released.
  static void follow(BuildContext context, Axis axis) => context
      .findAncestorStateOfType<_GridDragAutoScrollState>()
      ?._follow(axis);

  @override
  State<GridDragAutoScroll> createState() => _GridDragAutoScrollState();
}

class _GridDragAutoScrollState extends State<GridDragAutoScroll> {
  /// About a row: the last one shown is in it.
  static const double _edgeZone = AppSizes.rowHeight;

  /// Untransformed, as the pointer router dispatches it.
  PointerMoveEvent? _lastMove;

  /// That of the dragged row or column; `null` without a drag.
  Axis? _dragAxis;

  Timer? _autoScroll;

  /// A zone the drag starts in only scrolls once the pointer goes deeper into
  /// it: otherwise the grid would run away under a row grabbed near an edge
  /// to be moved away from it. Zero once the zone scrolls.
  double _depthAtDragStartNearStart = 0;
  double _depthAtDragStartNearEnd = 0;

  bool _scrolledSinceTargetLookup = false;

  @override
  void dispose() {
    _autoScroll?.cancel();
    super.dispose();
  }

  void _follow(Axis axis) {
    final move = _lastMove;
    if (move == null) return;
    _dragAxis = axis;
    final depths = _depthsIntoEdgeZones(move.position, axis);
    _depthAtDragStartNearStart = depths?.nearStart ?? 0;
    _depthAtDragStartNearEnd = depths?.nearEnd ?? 0;
    _autoScroll?.cancel();
    _autoScroll = Timer.periodic(
      gridAutoScrollPeriod,
      (_) => _scrollTowardsPointer(),
    );
  }

  void _onPointerMove(PointerMoveEvent event) {
    final untransformed = (event.original ?? event) as PointerMoveEvent;
    if (_dragAxis != null && untransformed.pointer != _lastMove?.pointer) {
      return;
    }
    _lastMove = untransformed;
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _lastMove?.pointer) return;
    _autoScroll?.cancel();
    _autoScroll = null;
    _dragAxis = null;
    _lastMove = null;
    _scrolledSinceTargetLookup = false;
  }

  void _scrollTowardsPointer() {
    final move = _lastMove;
    final axis = _dragAxis;
    if (!mounted || move == null || axis == null) return;
    // Laid out since the previous period.
    if (_scrolledSinceTargetLookup) _lookAgainForTheTargetUnder(move);
    _scrolledSinceTargetLookup = autoScrollTowardsEdge(
      axis == Axis.vertical ? widget.verticalScroll : widget.horizontalScroll,
      _scrollDepth(move.position, axis),
    );
  }

  /// A [Draggable] looks for the target under the pointer only when the
  /// pointer moves: once the grid has scrolled under a still pointer, a move
  /// by nothing makes it look again, for the drop marker to follow the rows
  /// or the columns and the drop to land where it shows.
  static void _lookAgainForTheTargetUnder(PointerMoveEvent lastMove) =>
      GestureBinding.instance.pointerRouter.route(
        lastMove.copyWith(delta: Offset.zero, synthesized: true),
      );

  /// Negative towards the start of [axis], positive towards its end, zero
  /// when the grid is not to scroll.
  double _scrollDepth(Offset globalPosition, Axis axis) {
    final depths = _depthsIntoEdgeZones(globalPosition, axis);
    if (depths == null) return 0;
    final (:nearStart, :nearEnd) = depths;
    if (nearStart > _depthAtDragStartNearStart) _depthAtDragStartNearStart = 0;
    if (nearEnd > _depthAtDragStartNearEnd) _depthAtDragStartNearEnd = 0;
    final towardsStart = _depthAtDragStartNearStart == 0 ? nearStart : 0.0;
    final towardsEnd = _depthAtDragStartNearEnd == 0 ? nearEnd : 0.0;
    return towardsEnd >= towardsStart ? towardsEnd : -towardsStart;
  }

  /// How deep the pointer at [globalPosition] is into the zone along the
  /// edge at the start of [axis], and into the one at its end: zero out of
  /// it, [_edgeZone] on the edge, more past it.
  ({double nearStart, double nearEnd})? _depthsIntoEdgeZones(
    Offset globalPosition,
    Axis axis,
  ) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final local = box.globalToLocal(globalPosition);
    final (start, end, pointer) = switch (axis) {
      Axis.vertical => (widget.rowsTop, box.size.height, local.dy),
      Axis.horizontal => (0.0, box.size.width, local.dx),
    };
    return (
      nearStart: math.max(0, start + _edgeZone - pointer),
      nearEnd: math.max(0, pointer - (end - _edgeZone)),
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerMove: _onPointerMove,
    onPointerUp: _onPointerEnd,
    onPointerCancel: _onPointerEnd,
    child: widget.child,
  );
}
