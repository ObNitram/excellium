import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/drag_data.dart';
import 'calendar_layout.dart';
import 'calendar_view.dart';

/// Height of a bar, and of the "+ N autres" that replaces those that do not
/// fit: the calendar computes how many fit per day. 4 px of padding above and
/// below, one line of 12 px × 1.3.
const double calendarBarHeight = 24;
const double calendarBarGap = 4;
const double calendarSlotHeight = calendarBarHeight + calendarBarGap;

const TextStyle _moreStyle = TextStyle(
  fontSize: 11,
  color: AppColors.textSubtle,
);

/// "+ 3 autres"
class MoreLabel extends StatelessWidget {
  const MoreLabel(this.hidden, {super.key});

  final int hidden;

  @override
  Widget build(BuildContext context) => Text(
    '+ $hidden ${hidden > 1 ? 'autres' : 'autre'}',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _moreStyle,
  );
}

/// A row over one or several days of a week. Its corners are square where it
/// continues in the previous or the next week. A row with a time shows it
/// before its title, on its first day. The right edge of its last day moves
/// its end.
class CalendarBar extends StatelessWidget {
  const CalendarBar({
    super.key,
    required this.bar,
    required this.content,
    required this.dayWidth,
  });

  final WeekBar bar;
  final CalendarContent content;

  /// To know which day of the bar is grabbed.
  final double dayWidth;

  @override
  Widget build(BuildContext context) {
    final item = bar.item;
    final selected = content.isSelected(item.row);
    final radius = BorderRadius.horizontal(
      left: Radius.circular(bar.continuesBefore ? 0 : 4),
      right: Radius.circular(bar.continuesAfter ? 0 : 4),
    );
    final time = item.period.hasTime && !bar.continuesBefore
        ? eventTimeText(item.period.start)
        : null;
    final label = Container(
      height: calendarBarHeight,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.accentTint18,
        borderRadius: radius,
      ),
      foregroundDecoration: selected
          ? BoxDecoration(
              borderRadius: radius,
              border: Border.all(width: 2, color: AppColors.accent),
            )
          : null,
      child: Text.rich(
        TextSpan(
          children: [
            if (time != null)
              TextSpan(
                text: '$time ',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSubtle,
                ),
              ),
            TextSpan(text: item.title),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          height: 1.3,
          color: AppColors.text,
        ),
      ),
    );
    final drag = CalendarDrag.move(item.row.id, placedAtItsTime: false);
    return _withEndHandle(
      row: _draggableRow(
        drag: drag,
        label: label,
        content: content,
        row: item.row,
        onGrabbed: (local) => drag.grabbedDayOffset =
            bar.daysBeforeThisWeek +
            (local.dx / dayWidth).floor().clamp(
              0,
              bar.lastColumn - bar.firstColumn,
            ),
      ),
      handle: content.endsCanMove && !bar.continuesAfter
          ? Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: _handleThickness,
              child: _EndHandle(
                drag: CalendarDrag.end(item.row.id, placedAtItsTime: false),
                title: item.title,
                cursor: SystemMouseCursors.resizeLeftRight,
              ),
            )
          : null,
    );
  }
}

const double _handleThickness = 6;

Widget _withEndHandle({required Widget row, required Widget? handle}) =>
    handle == null
    ? row
    : Stack(
        children: [
          Positioned.fill(child: row),
          handle,
        ],
      );

/// Dragged to a day, or to a time in the hours, to move the end of a row
/// there. It lies over the row rather than in it, so that the row does not
/// compete for the drag.
class _EndHandle extends StatelessWidget {
  const _EndHandle({
    required this.drag,
    required this.title,
    required this.cursor,
  });

  final CalendarDrag drag;
  final String title;
  final MouseCursor cursor;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Fin de $title',
    child: MouseRegion(
      cursor: cursor,
      child: Draggable<CalendarDrag>(
        data: drag,
        // The position of the pointer tells where the end goes; what is
        // dragged is shown by the calendar itself.
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: const SizedBox.shrink(),
        // Transparent, but catches the pointer.
        child: const ColoredBox(
          color: Color(0x00000000),
          child: SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// A row placed at its time in a day of the week: its title, and its hours
/// when it is tall enough. Its bottom edge moves its end.
class CalendarBlock extends StatelessWidget {
  const CalendarBlock({
    super.key,
    required this.item,
    required this.content,
    required this.size,
  });

  final CalendarItem item;
  final CalendarContent content;

  /// The feedback of a drag has the size of the block, so that its top tells
  /// where it is dropped.
  final Size size;

  @override
  Widget build(BuildContext context) {
    final selected = content.isSelected(item.row);
    final period = item.period;
    final hours = period.end == period.start
        ? eventTimeText(period.start)
        : '${eventTimeText(period.start)} – ${eventTimeText(period.end)}';
    final label = Container(
      width: size.width,
      height: size.height,
      padding: const EdgeInsets.fromLTRB(6, 3, 4, 3),
      decoration: BoxDecoration(
        color: AppColors.accentTint18,
        borderRadius: BorderRadius.circular(4),
        border: const Border(
          left: BorderSide(color: AppColors.accent, width: 3),
        ),
      ),
      foregroundDecoration: selected
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(width: 2, color: AppColors.accent),
            )
          : null,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          maxHeight: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.title,
                maxLines: size.height >= 44 ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              if (size.height >= 36)
                Text(
                  hours,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    color: AppColors.textSubtle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return _withEndHandle(
      row: _draggableRow(
        drag: CalendarDrag.move(item.row.id, placedAtItsTime: true),
        label: label,
        content: content,
        row: item.row,
        semanticsLabel: '${item.title}, $hours',
      ),
      handle: content.endsCanMove
          ? Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _handleThickness,
              child: _EndHandle(
                drag: CalendarDrag.end(item.row.id, placedAtItsTime: true),
                title: item.title,
                cursor: SystemMouseCursors.resizeUpDown,
              ),
            )
          : null,
    );
  }
}

Widget _draggableRow({
  required CalendarDrag drag,
  required Widget label,
  required CalendarContent content,
  required SheetRow row,
  ValueChanged<Offset>? onGrabbed,
  String? semanticsLabel,
}) {
  final onTap = content.onTap;
  return LayoutBuilder(
    builder: (context, box) => Draggable<CalendarDrag>(
      data: drag,
      // Same anchor as by default, the grabbed point of the label under the
      // pointer; it also tells which day of a bar is grabbed.
      dragAnchorStrategy: (draggable, context, position) {
        final local = (context.findRenderObject()! as RenderBox).globalToLocal(
          position,
        );
        onGrabbed?.call(local);
        return local;
      },
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: box.maxWidth.isFinite ? box.maxWidth : 180,
          child: label,
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: label),
      child: Semantics(
        button: true,
        selected: content.isSelected(row),
        label: semanticsLabel,
        child: AppInkWell(
          onTap: onTap == null ? null : () => onTap(row),
          child: label,
        ),
      ),
    ),
  );
}
