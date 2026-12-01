import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/pixel_lines.dart';

/// Shows [child] with a scrollbar that is always there, in a strip of its own:
/// on the right of [child] for a vertical bar, below it for a horizontal one.
/// The bar never covers the cells.
///
/// The bar follows [controller] rather than scroll notifications: the rows of
/// the table scroll inside a horizontal scroll view, where a [Scrollbar] could
/// not start below the column headers. The scroll view of [controller] turns
/// off its automatic scrollbar with [GridScrollbar.withoutAutomaticScrollbar].
class GridScrollbar extends StatefulWidget {
  const GridScrollbar({
    super.key,
    required this.axis,
    required this.controller,
    required this.child,
    this.beforeTrack,
    this.afterTrack,
  });

  /// Width of a vertical strip, height of a horizontal one, in points.
  static const double thickness = 11;

  /// On desktop, a vertical scroll view shows a scrollbar of its own, which
  /// would double this one.
  static ScrollBehavior withoutAutomaticScrollbar(BuildContext context) =>
      ScrollConfiguration.of(context).copyWith(scrollbars: false);

  final Axis axis;
  final ScrollController controller;
  final Widget child;

  /// Fills the start of the strip, where there is nothing to scroll along: next
  /// to the column headers, for example.
  final Widget? beforeTrack;

  /// Fills the end of the strip: the corner where two strips meet.
  final Widget? afterTrack;

  @override
  State<GridScrollbar> createState() => _GridScrollbarState();
}

class _GridScrollbarState extends State<GridScrollbar> {
  /// The offset of [GridScrollbar.controller] tells when it moves, not when the
  /// extent of what scrolls changes (rows added, window resized).
  final _scrollExtentChanges = ValueNotifier<int>(0);

  @override
  void dispose() {
    _scrollExtentChanges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vertical = widget.axis == Axis.vertical;
    final thickness = PixelScale.snap(context, GridScrollbar.thickness);
    const edgeLine = Line(AppColors.headerLine, _Track.edgeLineWidth);

    final stripContent = [
      ?widget.beforeTrack,
      Expanded(
        child: _Track(
          axis: widget.axis,
          controller: widget.controller,
          scrollExtentChanges: _scrollExtentChanges,
        ),
      ),
      ?widget.afterTrack,
    ];
    final strip = SizedBox(
      width: vertical ? thickness : null,
      height: vertical ? null : thickness,
      child: Lined(
        color: AppColors.header,
        edges: [
          vertical ? const Edges(left: edgeLine) : const Edges(top: edgeLine),
        ],
        child: Flex(
          direction: widget.axis,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: stripContent,
        ),
      ),
    );

    return Flex(
      direction: vertical ? Axis.horizontal : Axis.vertical,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (_) {
              _scrollExtentChanges.value++;
              return false;
            },
            child: widget.child,
          ),
        ),
        strip,
      ],
    );
  }
}

/// Where the thumb lies along its track, from the start of the track.
typedef _Thumb = ({double start, double length});

/// Null when there is nothing to scroll: the track is then empty.
_Thumb? _thumbAlong(ScrollController controller, double trackLength) {
  if (controller.positions.length != 1) return null;
  final position = controller.position;
  if (!position.hasContentDimensions || !position.hasPixels) return null;
  final scrollable = position.maxScrollExtent - position.minScrollExtent;
  final travel = trackLength - 2 * _Track.thumbInset;
  if (scrollable <= precisionErrorTolerance || travel <= 0) return null;

  final viewport = position.viewportDimension;
  final length = math.max(
    math.min(_Track.minThumbLength, travel),
    travel * viewport / (viewport + scrollable),
  );
  final scrolled = ((position.pixels - position.minScrollExtent) / scrollable)
      .clamp(0.0, 1.0);
  return (
    start: _Track.thumbInset + scrolled * (travel - length),
    length: length,
  );
}

class _Track extends StatefulWidget {
  const _Track({
    required this.axis,
    required this.controller,
    required this.scrollExtentChanges,
  });

  /// Between the thumb and the edges of the strip.
  static const double thumbInset = 1;

  /// The line that edges the strip is drawn over the first pixels of the
  /// track: the thumb keeps its distance from the line, not from the edge.
  static const double edgeLineWidth = 1;

  /// A thumb stays easy to grab however long the table is.
  static const double minThumbLength = 32;

  /// Of the height of what is visible: one click keeps a few rows in sight.
  static const double pageFraction = 0.9;

  final Axis axis;
  final ScrollController controller;
  final Listenable scrollExtentChanges;

  @override
  State<_Track> createState() => _TrackState();
}

class _TrackState extends State<_Track> {
  bool _hovered = false;

  /// Where the pointer and the scrolling were when the thumb was grabbed: the
  /// thumb then follows the pointer from there, without adding up rounded
  /// moves.
  ({double pointer, double pixels})? _grab;

  double _along(Offset localPosition) =>
      widget.axis == Axis.vertical ? localPosition.dy : localPosition.dx;

  double get _trackLength {
    final size = context.size ?? Size.zero;
    return widget.axis == Axis.vertical ? size.height : size.width;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    final thumb = _thumbAlong(widget.controller, _trackLength);
    if (thumb == null) return;
    final position = widget.controller.position;
    final pointer = _along(event.localPosition);
    if (pointer < thumb.start) {
      _scrollByPages(position, -1);
    } else if (pointer > thumb.start + thumb.length) {
      _scrollByPages(position, 1);
    } else {
      setState(() => _grab = (pointer: pointer, pixels: position.pixels));
    }
  }

  void _scrollByPages(ScrollPosition position, int pages) {
    final target =
        position.pixels +
        pages * position.viewportDimension * _Track.pageFraction;
    position.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _onPointerMove(PointerMoveEvent event) {
    final grab = _grab;
    if (grab == null) return;
    final thumb = _thumbAlong(widget.controller, _trackLength);
    if (thumb == null) return;
    final thumbTravel = _trackLength - 2 * _Track.thumbInset - thumb.length;
    if (thumbTravel <= 0) return;
    final position = widget.controller.position;
    final scrollable = position.maxScrollExtent - position.minScrollExtent;
    final target =
        grab.pixels +
        (_along(event.localPosition) - grab.pointer) * scrollable / thumbTravel;
    position.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _release() {
    if (_grab != null) setState(() => _grab = null);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.basic,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    // Scrolling with the bar, like scrolling with the wheel, leaves the cell
    // being typed in as it is: on desktop, a click anywhere else would take
    // the focus away from its field.
    child: TextFieldTapRegion(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: CustomPaint(
          painter: _ThumbPainter(
            axis: widget.axis,
            controller: widget.controller,
            color: _hovered || _grab != null
                ? AppColors.fieldBorder
                : AppColors.scrollbarThumb,
            repaint: Listenable.merge([
              widget.controller,
              widget.scrollExtentChanges,
            ]),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _ThumbPainter extends CustomPainter {
  _ThumbPainter({
    required this.axis,
    required this.controller,
    required this.color,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Axis axis;
  final ScrollController controller;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final vertical = axis == Axis.vertical;
    final thumb = _thumbAlong(controller, vertical ? size.height : size.width);
    if (thumb == null) return;
    const inset = _Track.thumbInset;
    const insetFromEdgeLine = _Track.edgeLineWidth + inset;
    final rect = vertical
        ? Rect.fromLTWH(
            insetFromEdgeLine,
            thumb.start,
            size.width - insetFromEdgeLine - inset,
            thumb.length,
          )
        : Rect.fromLTWH(
            thumb.start,
            insetFromEdgeLine,
            thumb.length,
            size.height - insetFromEdgeLine - inset,
          );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2)),
      Paint()..color = color,
    );
  }

  /// Always: the extent of what scrolls may have changed with the rebuild that
  /// made this painter.
  @override
  bool shouldRepaint(_ThumbPainter oldDelegate) => true;
}
