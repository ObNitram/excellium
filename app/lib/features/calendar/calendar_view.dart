import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/dates.dart';
import '../../shared/drag_data.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/segmented.dart';
import '../grid/grid_providers.dart';
import '../kanban/kanban_board.dart' show LayoutNotice;
import '../views/view_providers.dart';
import 'calendar_layout.dart';
import 'calendar_month.dart';
import 'calendar_week.dart';
import 'placed_rows.dart';

enum CalendarScale { month, week }

/// [day] lies in the displayed period: the first of the month after moving from
/// month to month, any day of the week otherwise.
typedef CalendarPeriod = ({CalendarScale scale, DateValue day});

/// Display state, only kept for the session.
final calendarPeriodProvider =
    NotifierProvider.family<CalendarPeriodState, CalendarPeriod, SheetId>(
      CalendarPeriodState.new,
    );

class CalendarPeriodState extends Notifier<CalendarPeriod> {
  CalendarPeriodState(this.sheetId);

  final SheetId sheetId;

  @override
  CalendarPeriod build() => (
    scale: CalendarScale.month,
    day: DateValue.fromDateTime(ref.watch(clockProvider)()),
  );

  /// By months or by weeks, according to the scale.
  void shift(int periods) => state = (
    scale: state.scale,
    day: switch (state.scale) {
      CalendarScale.month => DateValue(
        state.day.date.year,
        state.day.date.month + periods,
        1,
      ),
      CalendarScale.week => addDays(state.day, 7 * periods),
    },
  );

  void show(DateTime date) =>
      state = (scale: state.scale, day: DateValue.fromDateTime(date));

  void showToday() => show(ref.read(clockProvider)());

  /// From a month to a week: the week of today if it is in that month, its
  /// first week otherwise.
  void setScale(CalendarScale scale) {
    if (scale == state.scale) return;
    final today = DateValue.fromDateTime(ref.read(clockProvider)());
    final showsMonthOfToday =
        state.day.date.year == today.date.year &&
        state.day.date.month == today.date.month;
    state = (
      scale: scale,
      day: scale == CalendarScale.week && showsMonthOfToday ? today : state.day,
    );
  }
}

/// Each row is placed on the days of its Date or Event column, by month or by
/// week. Dragging a row moves it to another day, or in the hours of the week to
/// another time; dragging the end of an event lengthens or shortens it. A click
/// on an empty spot creates a row there.
class CalendarView extends ConsumerStatefulWidget {
  const CalendarView({super.key, required this.sheet});

  final Sheet sheet;

  @override
  ConsumerState<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<CalendarView> {
  final _hover = ValueNotifier<CalendarHover?>(null);
  final _newRowPanel = PopoverController();

  /// Where the panel of a new row creates it.
  ({DateValue day, Duration? time})? _newRowSpot;

  /// A click that closes the panel of a new row only closes it, rather than
  /// opening it again elsewhere.
  bool _newRowPanelOpen = false;
  bool _pointerDownClosedPanel = false;

  Sheet get sheet => widget.sheet;

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyColumn = ref.watch(layoutKeyColumnProvider(sheet.id));
    if (keyColumn == null) {
      return const LayoutNotice(
        'Aucune colonne de type « Date » ou « Événement » dans cette feuille. '
        'Donnez l\'un de ces types à une colonne pour placer les lignes sur le '
        'calendrier.',
      );
    }
    final period = ref.watch(calendarPeriodProvider(sheet.id));
    final today = DateValue.fromDateTime(ref.watch(clockProvider)());
    final periodState = ref.read(calendarPeriodProvider(sheet.id).notifier);
    final columns = ref.watch(visibleColumnsProvider(sheet.id));
    final selection = ref.watch(selectionProvider);
    final titleColumn = titleColumnOf(columns, keyColumn);

    final items = <CalendarItem>[];
    var undated = 0;
    for (final row in ref.watch(visibleRowsProvider(sheet.id))) {
      if (row.isEmpty) continue;
      final placed = placedPeriod(row[keyColumn.id]);
      if (placed == null) {
        undated++;
      } else {
        items.add(
          CalendarItem(
            row: row,
            title: rowTitle(row, titleColumn),
            period: placed,
          ),
        );
      }
    }
    final allRows = ref.watch(rowsProvider(sheet.id)).value ?? const [];
    final hiddenByFilters =
        allRows
            .where(
              (row) => !row.isEmpty && placedPeriod(row[keyColumn.id]) != null,
            )
            .length -
        items.length;

    late final CalendarContent calendar;
    calendar = CalendarContent(
      items: items,
      hover: _hover,
      endsCanMove: keyColumn.type == ColumnType.event,
      isSelected: (row) =>
          selection is CellSelected && selection.rowId == row.id,
      onTap: titleColumn == null
          ? null
          : (row) => ref
                .read(selectionProvider.notifier)
                .select(row.id, titleColumn.id),
      onDrop: (drag, day, {minute}) {
        final item = calendar.itemOf(drag.rowId);
        final moved = calendar.periodAfter(drag, day, minute: minute);
        if (item == null || moved == null || moved == item.period) return;
        ref.read(pendingSavesProvider.notifier).save(item.row, {
          keyColumn: keyColumn.type == ColumnType.date ? moved.firstDay : moved,
        });
      },
      onPointerDownOnEmptySpot: () =>
          _pointerDownClosedPanel = _newRowPanelOpen,
      onEmptySpotTapped: (day, time, globalPosition) {
        if (_pointerDownClosedPanel) {
          _pointerDownClosedPanel = false;
          return;
        }
        setState(() => _newRowSpot = (day: day, time: time));
        _newRowPanelOpen = true;
        _newRowPanel.openAt(globalPosition);
      },
    );

    Future<void> createRow(String title) async {
      final spot = _newRowSpot;
      if (spot == null) return;
      final typedTitle = titleColumn?.type == ColumnType.text;
      final text = title.trim();
      final created = await ref.read(pendingSavesProvider.notifier).addRowWith(
        sheet.id,
        {
          keyColumn.id: newRowValue(keyColumn, spot.day, spot.time),
          if (typedTitle && text.isNotEmpty) titleColumn!.id: TextValue(text),
        },
      );
      if (created == null) return;
      // As a new card of the kanban: its other values can be completed in the
      // edit bar.
      ref
          .read(selectionProvider.notifier)
          .select(created.id, (titleColumn ?? keyColumn).id);
    }

    final isMonth = period.scale == CalendarScale.month;
    final notes = [
      if (undated > 0) '$undated ${undated > 1 ? 'lignes' : 'ligne'} sans date',
      if (hiddenByFilters > 0)
        hiddenByFilters > 1
            ? '$hiddenByFilters lignes masquées par les filtres'
            : '1 ligne masquée par les filtres',
    ];
    return Container(
      color: AppColors.header,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The notes stay on the right while they fit beside the controls, and
          // go below them otherwise; the controls wrap rather than overflow.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            spacing: 12,
            overflowSpacing: 8,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconBtn(
                        tooltip: isMonth
                            ? 'Mois précédent'
                            : 'Semaine précédente',
                        icon: AppIcons.chevronLeft,
                        iconSize: 10,
                        size: 28,
                        bordered: true,
                        color: AppColors.text,
                        onPressed: () => periodState.shift(-1),
                      ),
                      const SizedBox(width: 8),
                      IconBtn(
                        tooltip: isMonth ? 'Mois suivant' : 'Semaine suivante',
                        icon: AppIcons.chevronRight,
                        iconSize: 10,
                        size: 28,
                        bordered: true,
                        color: AppColors.text,
                        onPressed: () => periodState.shift(1),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 220),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            isMonth
                                ? monthLabel(period.day.date)
                                : weekLabel(mondayOf(period.day).date),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BarButton(
                        label: 'Aujourd\'hui',
                        dropdown: false,
                        onPressed: periodState.showToday,
                      ),
                      const SizedBox(width: 12),
                      Segmented<CalendarScale>(
                        selected: period.scale,
                        onSelected: periodState.setScale,
                        options: const [
                          (
                            value: CalendarScale.month,
                            label: 'Mois',
                            icon: null,
                          ),
                          (
                            value: CalendarScale.week,
                            label: 'Semaine',
                            icon: null,
                          ),
                        ],
                      ),
                      // Opened where the empty spot was clicked, not below
                      // itself.
                      Popover(
                        controller: _newRowPanel,
                        width: 300,
                        anchorBuilder: (context, toggle, isOpen) =>
                            const SizedBox.shrink(),
                        panelBuilder: (context, close) => NewRowPanel(
                          value: switch (_newRowSpot) {
                            null => null,
                            final spot => newRowValue(
                              keyColumn,
                              spot.day,
                              spot.time,
                            ),
                          },
                          typesTitle: titleColumn?.type == ColumnType.text,
                          onClosed: () => _newRowPanelOpen = false,
                          onCreate: (title) {
                            close();
                            createRow(title);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (notes.isNotEmpty)
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    for (final note in notes)
                      Text(
                        note,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSubtle,
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: isMonth
                ? CalendarMonth(
                    firstOfMonth: DateValue(
                      period.day.date.year,
                      period.day.date.month,
                      1,
                    ),
                    today: today,
                    content: calendar,
                  )
                : CalendarWeek(
                    monday: mondayOf(period.day),
                    today: today,
                    content: calendar,
                  ),
          ),
        ],
      ),
    );
  }
}

/// A row being dragged over a day, or over the hours of a day at [minute].
typedef CalendarHover = ({
  CalendarDrag drag,
  DateValue day,
  int? minute,
  bool inHours,
});

/// What the month and the week display, and what they do.
final class CalendarContent {
  CalendarContent({
    required this.items,
    required this.hover,
    required this.endsCanMove,
    required this.isSelected,
    required this.onTap,
    required this.onDrop,
    required this.onPointerDownOnEmptySpot,
    required this.onEmptySpotTapped,
  });

  final List<CalendarItem> items;

  /// Shows, while a row is dragged, where it would land.
  final ValueNotifier<CalendarHover?> hover;

  /// An Event column, rather than a Date column, whose rows only last a day.
  final bool endsCanMove;

  final bool Function(SheetRow row) isSelected;

  /// `null` when the sheet has no other column to select.
  final void Function(SheetRow row)? onTap;

  /// [minute] is given when the row is dropped in the hours of the week.
  final void Function(CalendarDrag drag, DateValue day, {int? minute}) onDrop;

  final VoidCallback onPointerDownOnEmptySpot;

  /// [time] is given in the hours of the week.
  final void Function(DateValue day, Duration? time, Offset globalPosition)
  onEmptySpotTapped;

  late final Map<RowId, CalendarItem> _byRowId = {
    for (final item in items) item.row.id: item,
  };

  CalendarItem? itemOf(RowId rowId) => _byRowId[rowId];

  /// The period the row of [drag] gets once dropped on [day], or at [minute]
  /// in its hours: what is shown while it is dragged, and what is saved.
  ///
  /// A moved row keeps its length. A moved end stays after the start: on the
  /// days, it ends on [day]; in the hours, at [minute] of its own day, at least
  /// a quarter of an hour after its start.
  EventValue? periodAfter(CalendarDrag drag, DateValue day, {int? minute}) {
    final period = itemOf(drag.rowId)?.period;
    if (period == null) return null;
    if (!drag.movesEnd) {
      if (minute != null && drag.placedAtItsTime) {
        final start = day.date.add(Duration(minutes: minute));
        return period.shiftedBy(start.difference(period.start));
      }
      final firstDay = addDays(day, -drag.grabbedDayOffset);
      return period.shiftedBy(firstDay.date.difference(period.firstDay.date));
    }
    if (minute != null && drag.placedAtItsTime) {
      final end = period.firstDay.date.add(Duration(minutes: minute));
      final earliest = period.start.add(shortestTimedPeriod);
      return EventValue.timed(
        period.start,
        end.isBefore(earliest) ? earliest : end,
      );
    }
    return endingOn(period, day);
  }

  /// [hover] once dropped, `null` without hover.
  EventValue? hoveredPeriod() {
    final hovered = hover.value;
    return hovered == null
        ? null
        : periodAfter(hovered.drag, hovered.day, minute: hovered.minute);
  }
}
