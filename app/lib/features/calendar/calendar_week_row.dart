import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/drag_data.dart';
import '../../shared/pixel_lines.dart';
import 'calendar_items.dart';
import 'calendar_layout.dart';
import 'calendar_view.dart';

/// The seven days of a week, the bars of its rows above them. A row dropped on
/// a day moves there, and so does the end of a row; a click on an empty spot of
/// a day creates a row on it.
///
/// The bars that do not fit in the height of the row are announced by "+ N
/// autres" on their days (see [fitWeek]).
class CalendarWeekRow extends StatelessWidget {
  const CalendarWeekRow({
    super.key,
    required this.monday,
    required this.bars,
    required this.content,
    required this.maxSlots,
    required this.dayColor,
    this.dayHeaderHeight = 0,
    this.dayHeader,
  });

  final DateValue monday;
  final List<WeekBar> bars;
  final CalendarContent content;

  /// Lanes shown at most, whatever the height.
  final int maxSlots;
  final Color Function(DateValue day) dayColor;

  /// Above the bars of each day: its number, in the month.
  final double dayHeaderHeight;

  /// Receives the rows left out of the day when not even one bar fits.
  final Widget Function(DateValue day, int hiddenWithoutRoom)? dayHeader;

  /// Between the lines of a day and its content.
  static const double padding = 6;

  /// The height that shows [slots] lanes.
  static double heightFor(int slots, {double dayHeaderHeight = 0}) =>
      2 * padding + dayHeaderHeight + slots * calendarSlotHeight;

  @override
  Widget build(BuildContext context) {
    const padding = CalendarWeekRow.padding;
    return LayoutBuilder(
      builder: (context, box) {
        final dayWidth = box.maxWidth / 7;
        final slots =
            ((box.maxHeight - 2 * padding - dayHeaderHeight) /
                    calendarSlotHeight)
                .floor()
                .clamp(0, maxSlots);
        final fitted = fitWeek(bars, slots);
        double laneTop(int lane) =>
            padding +
            dayHeaderHeight +
            calendarBarGap +
            lane * calendarSlotHeight;

        return Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < 7; column++)
                  Expanded(
                    child: _DayBackground(
                      day: addDays(monday, column),
                      color: dayColor(addDays(monday, column)),
                      content: content,
                      header: dayHeader?.call(
                        addDays(monday, column),
                        slots == 0 ? fitted.hiddenByColumn[column] : 0,
                      ),
                    ),
                  ),
              ],
            ),
            for (final bar in fitted.shown)
              Positioned(
                left: bar.firstColumn * dayWidth + padding,
                width:
                    (bar.lastColumn - bar.firstColumn + 1) * dayWidth -
                    2 * padding,
                top: laneTop(bar.lane),
                height: calendarBarHeight,
                child: CalendarBar(
                  bar: bar,
                  content: content,
                  dayWidth: dayWidth,
                ),
              ),
            if (slots > 0)
              for (var column = 0; column < 7; column++)
                if (fitted.hiddenByColumn[column] > 0)
                  Positioned(
                    left: column * dayWidth + padding + 2,
                    width: dayWidth - 2 * padding - 2,
                    top: laneTop(slots - 1),
                    height: calendarBarHeight,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: MoreLabel(fitted.hiddenByColumn[column]),
                    ),
                  ),
            // On top of the bars, so that a row can be dropped on them; they
            // do not catch the clicks, which reach the bars.
            Positioned.fill(
              child: Row(
                children: [
                  for (var column = 0; column < 7; column++)
                    Expanded(
                      child: _DayDropTarget(
                        day: addDays(monday, column),
                        content: content,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Takes a row, or the end of a bar; the end of a block only moves in the
/// hours.
class _DayDropTarget extends StatelessWidget {
  const _DayDropTarget({required this.day, required this.content});

  final DateValue day;
  final CalendarContent content;

  bool _isThisDay(CalendarHover? hover) =>
      hover != null && hover.day == day && !hover.inHours;

  @override
  Widget build(BuildContext context) => DragTarget<CalendarDrag>(
    onWillAcceptWithDetails: (details) {
      final drag = details.data;
      if (drag.movesEnd && drag.placedAtItsTime) return false;
      content.hover.value = (
        drag: drag,
        day: day,
        minute: null,
        inHours: false,
      );
      return true;
    },
    onLeave: (_) {
      if (_isThisDay(content.hover.value)) content.hover.value = null;
    },
    onAcceptWithDetails: (details) {
      content.hover.value = null;
      content.onDrop(details.data, day);
    },
    builder: (context, candidates, rejected) => const SizedBox.expand(),
  );
}

/// Tinted over the days where a dragged row would land, framed under the
/// pointer.
class _DayBackground extends StatelessWidget {
  const _DayBackground({
    required this.day,
    required this.color,
    required this.content,
    required this.header,
  });

  final DateValue day;
  final Color color;
  final CalendarContent content;
  final Widget? header;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => content.onPointerDownOnEmptySpot(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) =>
          content.onEmptySpotTapped(day, null, details.globalPosition),
      child: ValueListenableBuilder<CalendarHover?>(
        valueListenable: content.hover,
        builder: (context, hover, child) {
          final landing = content.hoveredPeriod();
          final landsHere =
              hover != null &&
              landing != null &&
              !(hover.inHours && isPlacedAtItsTime(landing)) &&
              landing.occupies(day);
          final underPointer =
              hover != null && !hover.inHours && hover.day == day;
          return LinedBox(
            padding: const EdgeInsets.all(CalendarWeekRow.padding),
            color: landsHere ? AppColors.accentTint12 : color,
            // The drop frame is drawn on top, without shifting the content.
            edges: [headerEdges, if (underPointer) selectionFrame],
            child: child,
          );
        },
        // A cell lower than its header clips it rather than overflowing.
        child: header == null
            ? null
            : ClipRect(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: header,
                ),
              ),
      ),
    ),
  );
}
