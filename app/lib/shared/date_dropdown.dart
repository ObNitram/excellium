import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'app_icons.dart';
import 'app_ink_well.dart';
import 'controls.dart';
import 'dates.dart';
import 'pixel_lines.dart';
import 'popover.dart';
import 'providers.dart';

/// Drops down a calendar below its button, like the date field of a browser
/// (that of the mockup). Picking a day closes it.
class DateDropdown extends StatelessWidget {
  const DateDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    required this.anchorBuilder,
    this.initial,
    this.dx = 0,
  });

  final DateValue? value;

  /// Receives `null` for "Effacer".
  final ValueChanged<DateValue?> onChanged;

  /// `toggle` opens or closes the calendar.
  final Widget Function(BuildContext context, VoidCallback toggle, bool isOpen)
  anchorBuilder;

  /// Defaults to [value], then today. Requested on opening: a date being typed,
  /// for example.
  final DateValue? Function()? initial;

  /// See [Popover.dx].
  final double dx;

  @override
  Widget build(BuildContext context) => Popover(
    width: DateCalendar.width + 2 * Popover.padding,
    height: DateCalendar.height + 2 * Popover.padding,
    dx: dx,
    anchorBuilder: anchorBuilder,
    panelBuilder: (context, close) => DateCalendar(
      value: value,
      initial: initial?.call(),
      onChanged: (date) {
        close();
        onChanged(date);
      },
    ),
  );
}

/// Follows the layout of Chrome's date field: the month at the top, which opens
/// the list of years and their months, arrows to the previous and next month,
/// six weeks starting on Monday, "Effacer" and "Aujourd'hui".
///
/// Keyboard: arrows move by a day or a week, Page Up and Page Down by a month
/// (by a year with Shift), Home and End within the month, Enter or Space picks
/// the day.
class DateCalendar extends ConsumerStatefulWidget {
  const DateCalendar({
    super.key,
    required this.value,
    required this.onChanged,
    this.initial,
  });

  final DateValue? value;

  /// Defaults to [value], then today.
  final DateValue? initial;
  final ValueChanged<DateValue?> onChanged;

  static const double _dayWidth = 30;
  static const double _dayHeight = 28;
  static const double _headerHeight = 32;

  /// With the six weeks, the exact height of four years and the months of one
  /// of them: the last year is not cut off.
  static const double _weekdaysHeight = 28;
  static const double _bodyHeight = _weekdaysHeight + 6 * _dayHeight;
  static const double _footerHeight = 28;
  static const double _gap = 4;
  static const double _margin = 4;

  static const double width = 7 * _dayWidth + 2 * _margin;

  /// The same whatever the month, so that the calendar does not move when the
  /// month changes.
  static const double height =
      _headerHeight + _bodyHeight + _footerHeight + 2 * _gap;

  @override
  ConsumerState<DateCalendar> createState() => _DateCalendarState();
}

class _DateCalendarState extends ConsumerState<DateCalendar> {
  // Days are at midnight UTC, like those of DateValue, so that adding a day
  // does not depend on daylight saving time changes.
  late final DateTime _today = DateValue.fromDateTime(ref.read(clockProvider)())
      .date;

  late DateTime _keyboardDay = (widget.initial ?? widget.value)?.date ?? _today;

  late DateTime _firstDayOfDisplayedMonth = DateTime.utc(
    _keyboardDay.year,
    _keyboardDay.month,
  );

  /// Once true, the targeted day is framed.
  bool _movedWithKeyboard = false;

  /// `null` while the month is displayed instead of the list of years.
  int? _unfoldedYear;

  late final int _firstYear = _keyboardDay.year < 1900
      ? _keyboardDay.year
      : 1900;
  late final int _lastYear = _keyboardDay.year > 2200
      ? _keyboardDay.year
      : 2200;

  ScrollController? _years;

  static const double _yearHeight = 28;
  static const double _yearMonthsHeight = 3 * 28;

  @override
  void dispose() {
    _years?.dispose();
    super.dispose();
  }

  /// Falls back to the last day of a month that is too short: one month after
  /// January 31 is February 28.
  DateTime _shifted(DateTime day, int months) {
    final last = DateTime.utc(day.year, day.month + months + 1, 0);
    return DateTime.utc(
      last.year,
      last.month,
      day.day > last.day ? last.day : day.day,
    );
  }

  bool _inRange(DateTime day) =>
      day.year >= _firstYear && day.year <= _lastYear;

  void _showMonth(int offset) {
    final month = DateTime.utc(
      _firstDayOfDisplayedMonth.year,
      _firstDayOfDisplayedMonth.month + offset,
    );
    if (!_inRange(month)) return;
    setState(() {
      _firstDayOfDisplayedMonth = month;
      _keyboardDay = _shifted(_keyboardDay, offset);
      _movedWithKeyboard = false;
    });
  }

  void _moveTo(DateTime day) {
    if (!_inRange(day)) return;
    setState(() {
      _keyboardDay = day;
      _firstDayOfDisplayedMonth = DateTime.utc(day.year, day.month);
      _movedWithKeyboard = true;
    });
  }

  void _pick(DateTime day) => widget.onChanged(DateValue.fromDateTime(day));

  void _openYears() {
    _years?.dispose();
    // The displayed year is at the top of the list.
    _years = ScrollController(
      initialScrollOffset:
          (_firstDayOfDisplayedMonth.year - _firstYear) * _yearHeight,
    );
    setState(() => _unfoldedYear = _firstDayOfDisplayedMonth.year);
  }

  void _pickMonth(int year, int month) => setState(() {
    _keyboardDay = _shifted(
      _keyboardDay,
      (year - _keyboardDay.year) * 12 + month - _keyboardDay.month,
    );
    _firstDayOfDisplayedMonth = DateTime.utc(year, month);
    _movedWithKeyboard = false;
    _unfoldedYear = null;
  });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_unfoldedYear != null) {
      // Escape first goes back to the month.
      if (key != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      setState(() => _unfoldedYear = null);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      _pick(_keyboardDay);
      return KeyEventResult.handled;
    }
    final page = HardwareKeyboard.instance.isShiftPressed ? 12 : 1;
    final day = _keyboardDay.day;
    final next = switch (key) {
      LogicalKeyboardKey.arrowLeft => _keyboardDay.add(
        const Duration(days: -1),
      ),
      LogicalKeyboardKey.arrowRight => _keyboardDay.add(
        const Duration(days: 1),
      ),
      LogicalKeyboardKey.arrowUp => _keyboardDay.add(const Duration(days: -7)),
      LogicalKeyboardKey.arrowDown => _keyboardDay.add(const Duration(days: 7)),
      LogicalKeyboardKey.pageUp => _shifted(_keyboardDay, -page),
      LogicalKeyboardKey.pageDown => _shifted(_keyboardDay, page),
      LogicalKeyboardKey.home => _keyboardDay.add(Duration(days: 1 - day)),
      LogicalKeyboardKey.end => DateTime.utc(
        _keyboardDay.year,
        _keyboardDay.month + 1,
        0,
      ),
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    _moveTo(next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final choosing = _unfoldedYear != null;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      // The keyboard goes through the calendar as a whole: Tab must not step
      // through the days one by one.
      descendantsAreFocusable: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DateCalendar._margin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: DateCalendar._headerHeight,
              child: Row(
                children: [
                  _MonthButton(
                    label: monthLabel(_firstDayOfDisplayedMonth),
                    open: choosing,
                    onTap: choosing
                        ? () => setState(() => _unfoldedYear = null)
                        : _openYears,
                  ),
                  const Spacer(),
                  if (!choosing) ...[
                    _arrow('Mois précédent', AppIcons.arrowUp, -1),
                    const SizedBox(width: 2),
                    _arrow('Mois suivant', AppIcons.arrowDown, 1),
                  ],
                ],
              ),
            ),
            const SizedBox(height: DateCalendar._gap),
            SizedBox(
              height: DateCalendar._bodyHeight,
              child: choosing ? _yearList() : _days(),
            ),
            const SizedBox(height: DateCalendar._gap),
            SizedBox(
              height: DateCalendar._footerHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  PanelAction(
                    label: 'Effacer',
                    onPressed: () => widget.onChanged(null),
                  ),
                  PanelAction(
                    label: 'Aujourd\'hui',
                    onPressed: () => _pick(_today),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _arrow(String tooltip, AppIconData icon, int offset) => IconBtn(
    tooltip: tooltip,
    icon: icon,
    iconSize: 14,
    size: 28,
    onPressed:
        _inRange(
          DateTime.utc(
            _firstDayOfDisplayedMonth.year,
            _firstDayOfDisplayedMonth.month + offset,
          ),
        )
        ? () => _showMonth(offset)
        : null,
  );

  Widget _days() {
    // Starts on the Monday on or before the first day of the month.
    final first = _firstDayOfDisplayedMonth.add(
      Duration(days: 1 - _firstDayOfDisplayedMonth.weekday),
    );
    return Column(
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: DateCalendar._weekdaysHeight,
            child: Row(
              children: [
                for (final name in weekdayNames)
                  SizedBox(
                    width: DateCalendar._dayWidth,
                    child: Text(
                      name[0].toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        for (var week = 0; week < 6; week++)
          Row(
            children: [
              for (var day = 0; day < 7; day++)
                _day(first.add(Duration(days: week * 7 + day))),
            ],
          ),
      ],
    );
  }

  Widget _day(DateTime day) {
    final selected = day == widget.value?.date;
    final aimed = _movedWithKeyboard && day == _keyboardDay;
    final today = day == _today;
    return _Choice(
      key: ValueKey(day),
      width: DateCalendar._dayWidth,
      height: DateCalendar._dayHeight,
      label: '${day.day}',
      semanticLabel: longDate(day),
      selected: selected,
      color: day.month == _firstDayOfDisplayedMonth.month
          ? AppColors.text
          : AppColors.fieldBorder,
      // The day targeted with the keyboard, or else today, is framed.
      border: aimed
          ? const BorderSide(color: AppColors.accent, width: 2)
          : (today
                ? const BorderSide(color: AppColors.fieldBorder)
                : BorderSide.none),
      onTap: () => _pick(day),
    );
  }

  Widget _yearList() {
    final open = _unfoldedYear!;
    return ListView.builder(
      controller: _years,
      itemCount: _lastYear - _firstYear + 1,
      itemExtentBuilder: (index, _) =>
          _yearHeight + (_firstYear + index == open ? _yearMonthsHeight : 0),
      itemBuilder: (context, index) {
        final year = _firstYear + index;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _YearRow(
              year: year,
              open: year == open,
              onTap: () {
                setState(() => _unfoldedYear = year);
                // The unfolded year goes to the top, so that its months are
                // visible.
                _years!.jumpTo(index * _yearHeight);
              },
            ),
            if (year == open)
              for (var row = 0; row < 3; row++)
                Row(
                  children: [
                    for (var month = row * 4 + 1; month <= row * 4 + 4; month++)
                      Expanded(
                        child: _Choice(
                          height: _yearMonthsHeight / 3,
                          label: shortMonthNames[month - 1],
                          semanticLabel: '${monthNames[month - 1]} $year',
                          selected:
                              year == _firstDayOfDisplayedMonth.year &&
                              month == _firstDayOfDisplayedMonth.month,
                          onTap: () => _pickMonth(year, month),
                        ),
                      ),
                  ],
                ),
          ],
        );
      },
    );
  }
}

/// "Décembre 2026 ▾", which opens the list of years.
class _MonthButton extends StatelessWidget {
  const _MonthButton({
    required this.label,
    required this.open,
    required this.onTap,
  });

  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    child: AppInkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            AppIcon(
              AppIcons.chevronDown,
              size: 10,
              color: AppColors.text,
              turns: open ? 2 : 0,
            ),
          ],
        ),
      ),
    ),
  );
}

/// The gray background sets it apart from its months; the arrow points down
/// when they are unfolded.
class _YearRow extends StatelessWidget {
  const _YearRow({required this.year, required this.open, required this.onTap});

  final int year;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    child: Lined(
      color: AppColors.track,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      // Without this Material, the hover would be painted under the gray
      // background.
      child: Material(
        type: MaterialType.transparency,
        child: AppInkWell(
          onTap: onTap,
          hoverColor: AppColors.hoverOnTint,
          child: Container(
            height: _DateCalendarState._yearHeight,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.chevronDown,
                  size: 10,
                  color: AppColors.textMuted,
                  turns: open ? 0 : 3,
                ),
                const SizedBox(width: 8),
                Text(
                  '$year',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: open ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A day or a month to pick.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    this.width,
    required this.height,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
    this.color = AppColors.text,
    this.border = BorderSide.none,
  });

  final double? width;
  final double height;
  final String label;
  final String semanticLabel;
  final bool selected;
  final Color color;
  final BorderSide border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: Padding(
      padding: const EdgeInsets.all(1),
      child: Semantics(
        button: true,
        selected: selected,
        label: semanticLabel,
        excludeSemantics: true,
        child: Material(
          color: selected ? AppColors.accent : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: border,
          ),
          child: AppInkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            hoverColor: selected ? AppColors.hoverOnTint : null,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.surface : color,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
