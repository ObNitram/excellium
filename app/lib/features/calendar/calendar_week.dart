import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/drag_data.dart';
import '../../shared/pixel_lines.dart';
import '../grid/cell_format.dart';
import 'calendar_items.dart';
import 'calendar_layout.dart';
import 'calendar_month.dart' show abbreviatedWeekdays;
import 'calendar_view.dart';
import 'calendar_week_row.dart';

/// The seven days of a week. The rows over whole days, and those that last
/// over several days, are bars in a band at the top; the others are placed at
/// their time in the hours below, side by side when they overlap.
///
/// A block dropped in the hours starts at the quarter of an hour where its top
/// lands; a bar dropped there only changes day.
class CalendarWeek extends StatefulWidget {
  const CalendarWeek({
    super.key,
    required this.monday,
    required this.today,
    required this.content,
  });

  final DateValue monday;
  final DateValue today;
  final CalendarContent content;

  /// Lanes of the band at most: beyond, "+ N autres".
  static const int maxBandLanes = 3;

  static const double hourHeight = 48;
  static const double gutterWidth = 56;

  /// Short rows are shown at least this long, to fit their title.
  static const int minimumMinutes = 30;

  static const int dropStepMinutes = 15;

  @override
  State<CalendarWeek> createState() => _CalendarWeekState();
}

class _CalendarWeekState extends State<CalendarWeek> {
  late final ScrollController _hours;

  @override
  void initState() {
    super.initState();
    // Opens on the morning, or earlier when a row of the week starts earlier.
    final earliest = [for (final item in _timedItems()) item.startMinute]
        .fold(8 * 60, math.min);
    final target = math.max(0, earliest - 30) / 60 * CalendarWeek.hourHeight;
    _hours = ScrollController(initialScrollOffset: target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_hours.hasClients) return;
      final end = _hours.position.maxScrollExtent;
      if (_hours.offset > end) _hours.jumpTo(end);
    });
  }

  @override
  void dispose() {
    _hours.dispose();
    super.dispose();
  }

  Iterable<CalendarItem> _timedItems() {
    final sunday = addDays(widget.monday, 6);
    return widget.content.items.where(
      (item) =>
          item.placedAtItsTime &&
          !item.period.firstDay.date.isBefore(widget.monday.date) &&
          !item.period.firstDay.date.isAfter(sunday.date),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bandBars = weekBars(
      widget.content.items.where((item) => !item.placedAtItsTime),
      widget.monday,
    );
    final lanesNeeded = bandBars.fold(
      0,
      (most, bar) => math.max(most, bar.lane + 1),
    );
    final bandSlots = lanesNeeded.clamp(1, CalendarWeek.maxBandLanes);
    final timedByColumn = List.generate(7, (_) => <CalendarItem>[]);
    for (final item in _timedItems()) {
      timedByColumn[item.period.firstDay.date
              .difference(widget.monday.date)
              .inDays]
          .add(item);
    }

    return LinedBox(
      edges: const [
        Edges(
          top: Line(AppColors.headerLine),
          left: Line(AppColors.headerLine),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(widget.today),
          SizedBox(
            height: CalendarWeekRow.heightFor(bandSlots),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Gutter(label: 'Journée'),
                Expanded(
                  child: CalendarWeekRow(
                    monday: widget.monday,
                    bars: bandBars,
                    content: widget.content,
                    maxSlots: bandSlots,
                    dayColor: (day) => AppColors.surface,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _hours,
              child: SizedBox(
                height: 24 * CalendarWeek.hourHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _HourLabels(),
                    Expanded(child: _hoursOfTheDays(timedByColumn)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(DateValue today) => Row(
    children: [
      const LinedBox(
        width: CalendarWeek.gutterWidth,
        height: _headerHeight,
        edges: [headerEdges],
      ),
      for (var column = 0; column < 7; column++)
        Expanded(
          child: _DayHeader(
            day: addDays(widget.monday, column),
            weekday: abbreviatedWeekdays[column],
            isToday: addDays(widget.monday, column) == today,
            isLast: column == 6,
          ),
        ),
    ],
  );

  static const double _headerHeight = 34;

  Widget _hoursOfTheDays(List<List<CalendarItem>> timedByColumn) =>
      LayoutBuilder(
        builder: (context, box) {
          final dayWidth = box.maxWidth / 7;
          const minuteHeight = CalendarWeek.hourHeight / 60;
          return Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var column = 0; column < 7; column++)
                    Expanded(
                      child: _HourCells(
                        day: addDays(widget.monday, column),
                        content: widget.content,
                      ),
                    ),
                ],
              ),
              for (var column = 0; column < 7; column++)
                for (final block in timedBlocks(
                  timedByColumn[column],
                  minimumMinutes: CalendarWeek.minimumMinutes,
                ))
                  _positionedBlock(block, column, dayWidth, minuteHeight),
              ValueListenableBuilder<CalendarHover?>(
                valueListenable: widget.content.hover,
                builder: (context, hover, _) =>
                    _landing(hover, dayWidth, box.maxHeight),
              ),
              // On top of the blocks, so that a row can be dropped on them;
              // they do not catch the clicks, which reach the blocks.
              Positioned.fill(
                child: Row(
                  children: [
                    for (var column = 0; column < 7; column++)
                      Expanded(child: _dropTarget(column)),
                  ],
                ),
              ),
            ],
          );
        },
      );

  /// Where a row dragged in the hours would land: at its new hours, or over
  /// the whole day for a row that is not placed at its time.
  Widget _landing(CalendarHover? hover, double dayWidth, double height) {
    final landing = widget.content.hoveredPeriod();
    if (hover == null || !hover.inHours || landing == null) {
      return const SizedBox.shrink();
    }
    final atItsTime = isPlacedAtItsTime(landing);
    final column = (atItsTime ? landing.firstDay : hover.day).date
        .difference(widget.monday.date)
        .inDays;
    if (column < 0 || column > 6) return const SizedBox.shrink();
    const minuteHeight = CalendarWeek.hourHeight / 60;
    final minutes = minutesOfDay(landing);
    return Positioned(
      left: column * dayWidth,
      width: dayWidth,
      top: atItsTime ? minutes.start * minuteHeight : 0,
      height: atItsTime
          ? math.max(minutes.end - minutes.start, CalendarWeek.minimumMinutes) *
                minuteHeight
          : height,
      child: IgnorePointer(
        child: LinedBox(
          color: AppColors.accentTint12,
          edges: const [selectionFrame],
          padding: const EdgeInsets.fromLTRB(8, 4, 6, 0),
          alignment: Alignment.topLeft,
          child: atItsTime
              ? Text(
                  '${eventTimeText(landing.start)} – '
                  '${eventTimeText(landing.end)}',
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                )
              : null,
        ),
      ),
    );
  }

  Widget _positionedBlock(
    TimedBlock block,
    int column,
    double dayWidth,
    double minuteHeight,
  ) {
    const margin = 2.0;
    final item = block.item;
    final sideWidth = (dayWidth - 2 * margin) / block.sides;
    final size = Size(
      math.max(0, sideWidth - margin),
      math.max(item.endMinute - item.startMinute, CalendarWeek.minimumMinutes) *
              minuteHeight -
          1,
    );
    return Positioned(
      left: column * dayWidth + margin + block.side * sideWidth,
      top: item.startMinute * minuteHeight,
      width: size.width,
      height: size.height,
      child: CalendarBlock(item: item, content: widget.content, size: size),
    );
  }

  /// Takes every row: a block lands at the quarter of an hour where its top
  /// is, its end where the pointer is, on its own day; a bar only changes day.
  Widget _dropTarget(int column) {
    final day = addDays(widget.monday, column);
    final hover = widget.content.hover;
    return Builder(
      builder: (context) {
        CalendarHover hoverOf(DragTargetDetails<CalendarDrag> details) {
          final drag = details.data;
          if (!drag.placedAtItsTime) {
            return (drag: drag, day: day, minute: null, inHours: true);
          }
          final box = context.findRenderObject()! as RenderBox;
          final minutes =
              box.globalToLocal(details.offset).dy /
              CalendarWeek.hourHeight *
              60;
          const step = CalendarWeek.dropStepMinutes;
          final latest = drag.movesEnd ? 24 * 60 : 24 * 60 - step;
          return (
            drag: drag,
            day: day,
            minute: ((minutes / step).round() * step).clamp(0, latest),
            inHours: true,
          );
        }

        return DragTarget<CalendarDrag>(
          onWillAcceptWithDetails: (details) {
            hover.value = hoverOf(details);
            return true;
          },
          onMove: (details) => hover.value = hoverOf(details),
          onLeave: (_) {
            final current = hover.value;
            if (current != null && current.inHours && current.day == day) {
              hover.value = null;
            }
          },
          onAcceptWithDetails: (details) {
            final dropped = hoverOf(details);
            hover.value = null;
            widget.content.onDrop(details.data, day, minute: dropped.minute);
          },
          builder: (context, candidates, rejected) => const SizedBox.expand(),
        );
      },
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.day,
    required this.weekday,
    required this.isToday,
    required this.isLast,
  });

  final DateValue day;

  /// "lun."
  final String weekday;
  final bool isToday;
  final bool isLast;

  /// Below it, the name of the day gives way to its number.
  static const double _narrowestWithItsName = 56;

  @override
  Widget build(BuildContext context) {
    final number = Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: isToday ? AppColors.accent : null,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        '${day.date.day}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: isToday ? Colors.white : AppColors.text,
        ),
      ),
    );
    return LinedBox(
      height: _CalendarWeekState._headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.centerLeft,
      edges: [
        Edges(
          // Light lines between the days, dark at the edge.
          right: Line(isLast ? AppColors.headerLine : AppColors.gridLine),
          bottom: const Line(AppColors.headerLine),
        ),
      ],
      child: Semantics(
        label: formatCell(day, ColumnType.date),
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth < _narrowestWithItsName
              ? FittedBox(fit: BoxFit.scaleDown, child: number)
              : Row(
                  children: [
                    Flexible(
                      child: Text(
                        weekday,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSubtle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    number,
                  ],
                ),
        ),
      ),
    );
  }
}

/// The left column, in front of the band of the whole days.
class _Gutter extends StatelessWidget {
  const _Gutter({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => LinedBox(
    width: CalendarWeek.gutterWidth,
    padding: const EdgeInsets.fromLTRB(2, 10, 8, 0),
    alignment: Alignment.topRight,
    edges: const [headerEdges],
    child: Text(
      label,
      maxLines: 1,
      softWrap: false,
      style: const TextStyle(fontSize: 11, color: AppColors.textSubtle),
    ),
  );
}

/// "01:00" to "23:00", each on the line where its hour starts.
class _HourLabels extends StatelessWidget {
  const _HourLabels();

  @override
  Widget build(BuildContext context) => LinedBox(
    width: CalendarWeek.gutterWidth,
    edges: const [Edges(right: Line(AppColors.headerLine))],
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        for (var hour = 1; hour < 24; hour++)
          Positioned(
            right: 8,
            // Centered on the line.
            top: hour * CalendarWeek.hourHeight - 7,
            child: Text(
              '${hour.toString().padLeft(2, '0')}:00',
              style: const TextStyle(
                fontSize: 11,
                height: 1.2,
                color: AppColors.textSubtle,
              ),
            ),
          ),
      ],
    ),
  );
}

/// The hours of a day. A click creates a row there, at the half hour clicked.
class _HourCells extends StatelessWidget {
  const _HourCells({required this.day, required this.content});

  final DateValue day;
  final CalendarContent content;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => content.onPointerDownOnEmptySpot(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        final halfHours =
            (details.localPosition.dy / (CalendarWeek.hourHeight / 2))
                .floor()
                .clamp(0, 47);
        content.onEmptySpotTapped(
          day,
          Duration(minutes: 30 * halfHours),
          details.globalPosition,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var hour = 0; hour < 24; hour++)
            LinedBox(
              height: CalendarWeek.hourHeight,
              color: AppColors.surface,
              edges: [
                Edges(
                  right: const Line(AppColors.headerLine),
                  bottom: Line(
                    hour == 23 ? AppColors.headerLine : AppColors.gridLine,
                  ),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
