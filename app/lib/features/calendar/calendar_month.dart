import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/dates.dart';
import '../../shared/pixel_lines.dart';
import '../grid/cell_format.dart';
import 'calendar_items.dart';
import 'calendar_layout.dart';
import 'calendar_view.dart';
import 'calendar_week_row.dart';

/// "lun.", "mar."…
final abbreviatedWeekdays = [
  for (final name in weekdayNames) '${name.substring(0, 3)}.',
];

/// The weeks of a month, from Monday to Sunday, with the days of the
/// neighboring months that complete them.
class CalendarMonth extends StatelessWidget {
  const CalendarMonth({
    super.key,
    required this.firstOfMonth,
    required this.content,
  });

  final DateValue firstOfMonth;
  final CalendarContent content;

  /// Lanes of a day at most; fewer if the window is too low.
  static const int maxPerDay = 4;

  static const double _dayNumberHeight = 22;

  @override
  Widget build(BuildContext context) {
    final firstMonday = mondayOf(firstOfMonth);
    final lastOfMonth = DateValue.fromDateTime(
      DateTime.utc(firstOfMonth.date.year, firstOfMonth.date.month + 1, 0),
    );
    final weeks = lastOfMonth.date.difference(firstMonday.date).inDays ~/ 7 + 1;
    final today = DateValue.fromDateTime(DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinedBox(
          color: AppColors.header,
          edges: const [
            Edges(
              top: Line(AppColors.headerLine),
              left: Line(AppColors.headerLine),
            ),
          ],
          child: Row(
            children: [
              for (final (index, day) in abbreviatedWeekdays.indexed)
                Expanded(
                  child: LinedBox(
                    // 1 more point above and below, for the lines.
                    padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
                    edges: [
                      Edges(
                        // Light lines between the days, dark at the edge.
                        right: Line(
                          index == abbreviatedWeekdays.length - 1
                              ? AppColors.headerLine
                              : AppColors.gridLine,
                        ),
                        bottom: const Line(AppColors.headerLine),
                      ),
                    ],
                    child: Text(
                      day,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSubtle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: LinedBox(
            edges: const [Edges(left: Line(AppColors.headerLine))],
            child: Column(
              children: [
                for (var week = 0; week < weeks; week++)
                  Expanded(
                    child: CalendarWeekRow(
                      monday: addDays(firstMonday, 7 * week),
                      bars: weekBars(
                        content.items,
                        addDays(firstMonday, 7 * week),
                      ),
                      content: content,
                      maxSlots: maxPerDay,
                      dayHeaderHeight: _dayNumberHeight,
                      dayColor: (day) =>
                          day.date.month == firstOfMonth.date.month
                          ? AppColors.surface
                          : AppColors.header,
                      dayHeader: (day, hiddenWithoutRoom) => _DayNumber(
                        day: day,
                        inMonth: day.date.month == firstOfMonth.date.month,
                        isToday: day == today,
                        hiddenWithoutRoom: hiddenWithoutRoom,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DayNumber extends StatelessWidget {
  const _DayNumber({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.hiddenWithoutRoom,
  });

  final DateValue day;
  final bool inMonth;
  final bool isToday;

  /// A cell too low for even one bar announces its rows next to the number.
  final int hiddenWithoutRoom;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        constraints: const BoxConstraints(minWidth: 22),
        height: CalendarMonth._dayNumberHeight,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: isToday ? AppColors.accent : null,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(
          '${day.date.day}',
          semanticsLabel: formatCell(day, ColumnType.date),
          style: TextStyle(
            fontSize: 12,
            fontWeight: isToday ? FontWeight.w600 : FontWeight.w500,
            color: isToday
                ? Colors.white
                : (inMonth ? AppColors.text : AppColors.textMuted),
          ),
        ),
      ),
      if (hiddenWithoutRoom > 0) ...[
        const SizedBox(width: 6),
        Flexible(child: MoreLabel(hiddenWithoutRoom)),
      ],
    ],
  );
}
