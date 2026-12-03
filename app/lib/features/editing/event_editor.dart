import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/date_dropdown.dart';
import '../../shared/popover.dart';
import '../grid/cell_format.dart';

/// Drops down, below its button, the panel that sets the days and the times of
/// an event one by one. Unlike the calendar of a date, it stays open while it
/// is used: each change applies at once.
class EventDropdown extends StatelessWidget {
  const EventDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    required this.anchorBuilder,
    this.dx = 0,
  });

  final EventValue? value;

  /// Receives `null` when the event is cleared.
  final ValueChanged<EventValue?> onChanged;

  /// `toggle` opens or closes the panel.
  final Widget Function(BuildContext context, VoidCallback toggle, bool isOpen)
  anchorBuilder;

  /// See [Popover.dx].
  final double dx;

  @override
  Widget build(BuildContext context) => Popover(
    width: EventPanel.width + 2 * Popover.padding,
    dx: dx,
    anchorBuilder: anchorBuilder,
    panelBuilder: (context, close) =>
        EventPanel(value: value, onChanged: onChanged),
  );
}

/// "Toute la journée", then the day and, with times, the time of the start and
/// of the end.
///
/// Changing the start moves the whole event, which keeps its length. Changing
/// the end changes its length; an end placed before the start moves the event
/// so that it ends there instead.
class EventPanel extends StatelessWidget {
  const EventPanel({super.key, required this.value, required this.onChanged});

  static const double width = 300;

  final EventValue? value;
  final ValueChanged<EventValue?> onChanged;

  /// The times given to an event that stops lasting all day.
  static const Duration _defaultStartTime = Duration(hours: 9);
  static const Duration _defaultEndTime = Duration(hours: 10);

  @override
  Widget build(BuildContext context) {
    final event = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Événement'),
        if (event == null)
          const PanelNote('Choisissez le premier jour de l\'événement.')
        else
          CheckRow(
            checked: !event.hasTime,
            label: 'Toute la journée',
            height: 30,
            padding: 6,
            onChanged: (allDay) => onChanged(
              allDay
                  ? EventValue.allDay(event.firstDay, event.lastDay)
                  : EventValue.timed(
                      event.firstDay.date.add(_defaultStartTime),
                      event.lastDay.date.add(_defaultEndTime),
                    ),
            ),
          ),
        const SizedBox(height: 4),
        _BoundRow(
          label: 'Début',
          day: event?.firstDay,
          time: event != null && event.hasTime ? event.start : null,
          onDay: (day) => onChanged(day == null ? null : _withFirstDay(day)),
          onTime: (time) => onChanged(_withStartTime(event!, time)),
        ),
        const SizedBox(height: 6),
        if (event != null)
          _BoundRow(
            label: 'Fin',
            day: DateValue.fromDateTime(event.end),
            time: event.hasTime ? event.end : null,
            // Only the times after the start, on its day.
            earliestTime:
                event.hasTime &&
                    DateValue.fromDateTime(event.end) == event.firstDay
                ? _timeOfDay(event.start)
                : null,
            onDay: (day) =>
                onChanged(_withEndDay(event, day ?? event.firstDay)),
            onTime: (time) => onChanged(_withEndTime(event, time)),
          ),
        const SizedBox(height: 4),
      ],
    );
  }

  EventValue _withFirstDay(DateValue day) {
    final event = value;
    if (event == null) return EventValue.allDay(day, day);
    return event.shiftedBy(day.date.difference(event.firstDay.date));
  }

  static EventValue _withStartTime(EventValue event, Duration time) =>
      event.shiftedBy(event.firstDay.date.add(time).difference(event.start));

  static EventValue _withEndDay(EventValue event, DateValue day) {
    final end = event.hasTime ? day.date.add(_timeOfDay(event.end)) : day.date;
    if (end.isBefore(event.start)) {
      return event.shiftedBy(end.difference(event.end));
    }
    return event.hasTime
        ? EventValue.timed(event.start, end)
        : EventValue.allDay(event.firstDay, day);
  }

  static EventValue _withEndTime(EventValue event, Duration time) {
    final end = DateValue.fromDateTime(event.end).date.add(time);
    if (end.isBefore(event.start)) {
      return event.shiftedBy(end.difference(event.end));
    }
    return EventValue.timed(event.start, end);
  }

  static Duration _timeOfDay(DateTime moment) =>
      Duration(hours: moment.hour, minutes: moment.minute);
}

class _BoundRow extends StatelessWidget {
  const _BoundRow({
    required this.label,
    required this.day,
    required this.time,
    required this.onDay,
    required this.onTime,
    this.earliestTime,
  });

  final String label;
  final DateValue? day;

  /// `null` for an event without time.
  final DateTime? time;

  /// Receives `null` for "Effacer".
  final ValueChanged<DateValue?> onDay;
  final ValueChanged<Duration> onTime;
  final Duration? earliestTime;

  @override
  Widget build(BuildContext context) {
    final time = this.time;
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textSubtle),
          ),
        ),
        Expanded(
          child: DateDropdown(
            key: Key('event-day-$label'),
            value: day,
            onChanged: onDay,
            anchorBuilder: (context, toggle, isOpen) => _FieldFrame(
              isOpen: isOpen,
              onTap: toggle,
              text: day == null
                  ? 'jj/mm/aaaa'
                  : formatCell(day, ColumnType.date),
              placeholder: day == null,
              icon: AppIcons.calendar,
            ),
          ),
        ),
        if (time != null) ...[
          const SizedBox(width: 6),
          SizedBox(
            width: 92,
            child: _TimeDropdown(
              key: Key('event-time-$label'),
              value: Duration(hours: time.hour, minutes: time.minute),
              earliest: earliestTime,
              onChanged: onTime,
            ),
          ),
        ],
      ],
    );
  }
}

/// Looks like an input field: a 30 px frame with the value and an icon, which
/// opens its list when clicked.
class _FieldFrame extends StatelessWidget {
  const _FieldFrame({
    required this.isOpen,
    required this.onTap,
    required this.text,
    required this.icon,
    this.placeholder = false,
  });

  final bool isOpen;
  final VoidCallback onTap;
  final String text;
  final AppIconData icon;
  final bool placeholder;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
      side: isOpen
          ? const BorderSide(color: AppColors.accent, width: 2)
          : const BorderSide(color: AppColors.fieldBorder),
    ),
    child: AppInkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  color: placeholder ? AppColors.textMuted : AppColors.text,
                ),
              ),
            ),
            AppIcon(icon, size: 12, color: AppColors.textSubtle),
          ],
        ),
      ),
    ),
  );
}

/// The times of the day every quarter of an hour, plus [value] when it falls
/// between two of them.
class _TimeDropdown extends StatelessWidget {
  const _TimeDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.earliest,
  });

  final Duration value;
  final ValueChanged<Duration> onChanged;

  /// The times before it are left out.
  final Duration? earliest;

  static const double _itemHeight = 30;
  static const int _shownItems = 8;
  static const Duration _step = Duration(minutes: 15);

  @override
  Widget build(BuildContext context) {
    final times = <Duration>{
      for (
        var time = Duration.zero;
        time < const Duration(days: 1);
        time += _step
      )
        if (earliest == null || time >= earliest!) time,
      value,
    }.toList()..sort();
    return Popover(
      width: 92 + 2 * Popover.padding,
      height: _shownItems * _itemHeight + 2 * Popover.padding,
      anchorBuilder: (context, toggle, isOpen) => _FieldFrame(
        isOpen: isOpen,
        onTap: toggle,
        text: _text(value),
        icon: AppIcons.chevronDown,
      ),
      panelBuilder: (context, close) => _TimeList(
        times: times,
        value: value,
        onPicked: (time) {
          close();
          onChanged(time);
        },
      ),
    );
  }

  static String _text(Duration time) =>
      eventTimeText(DateTime.utc(2000).add(time));
}

class _TimeList extends StatefulWidget {
  const _TimeList({
    required this.times,
    required this.value,
    required this.onPicked,
  });

  final List<Duration> times;
  final Duration value;
  final ValueChanged<Duration> onPicked;

  @override
  State<_TimeList> createState() => _TimeListState();
}

class _TimeListState extends State<_TimeList> {
  static const double _itemHeight = _TimeDropdown._itemHeight;
  static const int _shownItems = _TimeDropdown._shownItems;

  // The current time is shown in the middle of the list.
  late final _scroll = ScrollController(
    initialScrollOffset:
        ((widget.times.indexOf(widget.value) - _shownItems ~/ 2) * _itemHeight)
            .clamp(0, (widget.times.length - _shownItems) * _itemHeight)
            .toDouble(),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _shownItems * _itemHeight,
    child: ListView(
      controller: _scroll,
      itemExtent: _itemHeight,
      children: [
        for (final time in widget.times)
          PanelItem(
            label: _TimeDropdown._text(time),
            height: _itemHeight,
            selected: time == widget.value,
            onTap: () => widget.onPicked(time),
          ),
      ],
    ),
  );
}
