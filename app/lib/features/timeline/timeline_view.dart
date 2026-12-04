import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/segmented.dart';
import '../calendar/calendar_layout.dart';
import '../calendar/placed_rows.dart';
import '../grid/cell_format.dart';
import '../grid/grid_providers.dart';
import '../grid/group_rows.dart' show groupName;
import '../kanban/kanban_board.dart' show LayoutNotice;
import '../views/view_providers.dart';
import 'timeline_layout.dart';

/// [focus] is the day the range is built around: today, or the day of a row
/// that was shown.
typedef TimelinePeriod = ({TimelineScale scale, DateValue focus});

/// Display state, only kept for the session.
final timelinePeriodProvider =
    NotifierProvider.family<TimelinePeriodState, TimelinePeriod, SheetId>(
      TimelinePeriodState.new,
    );

class TimelinePeriodState extends Notifier<TimelinePeriod> {
  TimelinePeriodState(this.sheetId);

  final SheetId sheetId;

  @override
  TimelinePeriod build() => (
    scale: TimelineScale.weeks,
    focus: DateValue.fromDateTime(DateTime.now()),
  );

  /// The range shows a little of what comes before [TimelinePeriod.focus]: its
  /// week by day, two weeks before by week, two months before by month.
  static TimelineRange rangeOf(TimelinePeriod period) {
    final focus = period.focus;
    return TimelineRange.from(period.scale, switch (period.scale) {
      TimelineScale.days => focus,
      TimelineScale.weeks => addDays(focus, -14),
      TimelineScale.months => DateValue(
        focus.date.year,
        focus.date.month - 2,
        1,
      ),
    });
  }

  /// By a week, four weeks or three months, according to the scale.
  void shift(int steps) => state = (
    scale: state.scale,
    focus: switch (state.scale) {
      TimelineScale.days => addDays(state.focus, 7 * steps),
      TimelineScale.weeks => addDays(state.focus, 28 * steps),
      TimelineScale.months => DateValue(
        state.focus.date.year,
        state.focus.date.month + 3 * steps,
        1,
      ),
    },
  );

  void show(DateValue day) => state = (scale: state.scale, focus: day);

  void setScale(TimelineScale scale) =>
      state = (scale: scale, focus: state.focus);
}

/// A line per row, its period as a bar along the days: a Date column gives
/// milestones. Grouped like the grid, by a Category or Reference column.
///
/// A bar is dragged to other days, and its right edge moves its end; a click on
/// the empty days of a row without date gives it that day; the last line of the
/// list, or of each group, creates a row on the day clicked.
class TimelineView extends ConsumerStatefulWidget {
  const TimelineView({super.key, required this.sheet});

  final Sheet sheet;

  static const double titleWidth = 220;
  static const double laneHeight = 36;
  static const double barHeight = 24;
  static const double axisTierHeight = 24;

  @override
  ConsumerState<TimelineView> createState() => _TimelineViewState();
}

/// The bar of a row being dragged, at the period it would get.
typedef _Dragged = ({RowId rowId, EventValue period});

class _TimelineViewState extends ConsumerState<TimelineView> {
  _Dragged? _dragged;
  double _dragDistance = 0;

  final _newRowPanel = PopoverController();
  ({DateValue day, RowGroup? group})? _newRowSpot;

  /// A click that closes the panel of a new row only closes it, rather than
  /// opening it again elsewhere.
  bool _newRowPanelOpen = false;
  bool _pointerDownClosedPanel = false;

  Sheet get sheet => widget.sheet;

  @override
  Widget build(BuildContext context) {
    final keyColumn = ref.watch(layoutKeyColumnProvider(sheet.id));
    if (keyColumn == null) {
      return const LayoutNotice(
        'Aucune colonne de type « Date » ou « Événement » dans cette feuille. '
        'Donnez l\'un de ces types à une colonne pour placer les lignes sur la '
        'chronologie.',
      );
    }
    final period = ref.watch(timelinePeriodProvider(sheet.id));
    final periodState = ref.read(timelinePeriodProvider(sheet.id).notifier);
    final range = TimelinePeriodState.rangeOf(period);
    final columns = ref.watch(visibleColumnsProvider(sheet.id));
    final titleColumn = titleColumnOf(columns, keyColumn);
    final groupColumn = ref.watch(groupColumnProvider(sheet.id));
    final groups = ref.watch(rowGroupsProvider(sheet.id));
    final collapsed = ref.watch(collapsedGroupsProvider);
    final service = ref.read(workbookServiceProvider);
    final rows = [
      for (final row in ref.watch(visibleRowsProvider(sheet.id)))
        if (!row.isEmpty) row,
    ];

    final lanes = <_Lane>[
      if (groupColumn == null || groups == null) ...[
        for (final row in rows) _RowLane(row),
        const _NewRowLane(null),
      ] else
        for (final group in groups) ...[
          _GroupLane(group),
          if (!collapsed.contains(
            CollapsedGroups.idOf(groupColumn, group),
          )) ...[
            for (final row in group.rows) _RowLane(row),
            _NewRowLane(group),
          ],
        ],
    ];

    void openNewRowPanel(DateValue day, RowGroup? group, Offset position) {
      if (_pointerDownClosedPanel) {
        _pointerDownClosedPanel = false;
        return;
      }
      setState(() => _newRowSpot = (day: day, group: group));
      _newRowPanelOpen = true;
      _newRowPanel.openAt(position);
    }

    Future<void> createRow(String title) async {
      final spot = _newRowSpot;
      if (spot == null) return;
      final text = title.trim();
      final created = await service.addRowWith(sheet.id, {
        keyColumn.id: newRowValue(keyColumn, spot.day),
        if (titleColumn?.type == ColumnType.text && text.isNotEmpty)
          titleColumn!.id: TextValue(text),
        // A row created in a group joins it.
        if (groupColumn != null)
          groupColumn.id: ?spot.group?.valueFor(groupColumn),
      });
      ref
          .read(selectionProvider.notifier)
          .select(created.id, (titleColumn ?? keyColumn).id);
    }

    final today = DateValue.fromDateTime(DateTime.now());
    final laneContext = _LaneContext(
      range: range,
      keyColumn: keyColumn,
      titleColumn: titleColumn,
      groupColumn: groupColumn,
      today: today,
    );

    return Container(
      color: AppColors.header,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBtn(
                tooltip: 'Période précédente',
                icon: AppIcons.chevronLeft,
                iconSize: 10,
                size: 28,
                bordered: true,
                color: AppColors.text,
                onPressed: () => periodState.shift(-1),
              ),
              const SizedBox(width: 8),
              IconBtn(
                tooltip: 'Période suivante',
                icon: AppIcons.chevronRight,
                iconSize: 10,
                size: 28,
                bordered: true,
                color: AppColors.text,
                onPressed: () => periodState.shift(1),
              ),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 220),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  range.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              BarButton(
                label: 'Aujourd\'hui',
                dropdown: false,
                onPressed: () => periodState.show(today),
              ),
              const SizedBox(width: 12),
              Segmented<TimelineScale>(
                selected: period.scale,
                onSelected: periodState.setScale,
                options: const [
                  (value: TimelineScale.days, label: 'Jours', icon: null),
                  (value: TimelineScale.weeks, label: 'Semaines', icon: null),
                  (value: TimelineScale.months, label: 'Mois', icon: null),
                ],
              ),
              // Opened where the day was clicked, not below itself.
              Popover(
                controller: _newRowPanel,
                width: 300,
                anchorBuilder: (context, toggle, isOpen) =>
                    const SizedBox.shrink(),
                panelBuilder: (context, close) => NewRowPanel(
                  value: switch (_newRowSpot) {
                    null => null,
                    final spot => newRowValue(keyColumn, spot.day),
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
          const SizedBox(height: 10),
          Expanded(
            child: LinedBox(
              edges: const [
                Edges(
                  top: Line(AppColors.headerLine),
                  left: Line(AppColors.headerLine),
                ),
              ],
              child: LayoutBuilder(
                builder: (_, box) {
                  final dayWidth =
                      (box.maxWidth - TimelineView.titleWidth) / range.dayCount;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Axis(
                        range: range,
                        dayWidth: dayWidth,
                        today: today,
                        title: titleColumn == null
                            ? 'Ligne'
                            : titleColumn.label,
                      ),
                      Expanded(
                        child: _lanes(
                          lanes,
                          laneContext,
                          dayWidth: dayWidth,
                          service: service,
                          onNewRowSpot: openNewRowPanel,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lanes(
    List<_Lane> lanes,
    _LaneContext lane, {
    required double dayWidth,
    required WorkbookService service,
    required void Function(DateValue day, RowGroup? group, Offset position)
    onNewRowSpot,
  }) {
    final range = lane.range;
    return LayoutBuilder(
      builder: (context, box) {
        final contentHeight = lanes.length * TimelineView.laneHeight;
        final todayCenter = range.contains(lane.today)
            ? TimelineView.titleWidth +
                  (range.daysTo(lane.today.date) + 0.5) * dayWidth
            : null;
        return SingleChildScrollView(
          child: SizedBox(
            height: math.max(contentHeight, box.maxHeight),
            child: Stack(
              children: [
                Positioned.fill(
                  child: _Background(range: range, dayWidth: dayWidth),
                ),
                // Behind the bars, which stay readable.
                if (todayCenter != null)
                  Positioned(
                    left: todayCenter - 1,
                    width: 2,
                    top: 0,
                    bottom: 0,
                    child: const IgnorePointer(
                      child: ColoredBox(color: AppColors.accent),
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in lanes)
                      switch (entry) {
                        _GroupLane(:final group) => _groupLane(lane, group),
                        _RowLane(:final row) => _rowLane(
                          lane,
                          row,
                          dayWidth: dayWidth,
                          service: service,
                        ),
                        _NewRowLane(:final group) => _newRowLane(
                          lane,
                          group,
                          dayWidth: dayWidth,
                          onNewRowSpot: onNewRowSpot,
                        ),
                      },
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _groupLane(_LaneContext lane, RowGroup group) {
    final column = lane.groupColumn!;
    final name = groupName(ref, column, group);
    final count = group.rows.length;
    final countText = count == 0
        ? 'Aucune ligne'
        : '$count ${count > 1 ? 'lignes' : 'ligne'}';
    final collapsed = ref.watch(
      collapsedGroupsProvider.select(
        (ids) => ids.contains(CollapsedGroups.idOf(column, group)),
      ),
    );
    return LinedBox(
      height: TimelineView.laneHeight,
      color: AppColors.header,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      child: Semantics(
        button: true,
        expanded: !collapsed,
        label: 'Groupe $name, $countText',
        excludeSemantics: true,
        child: AppInkWell(
          onTap: () =>
              ref.read(collapsedGroupsProvider.notifier).toggle(column, group),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.chevronDown,
                  size: 10,
                  color: AppColors.text,
                  turns: collapsed ? 3 : 0,
                ),
                const SizedBox(width: 12),
                Text(
                  column.label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 8),
                if (group.hasNoValue)
                  Text(
                    name,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSubtle,
                    ),
                  )
                else
                  CategoryPill(name),
                const SizedBox(width: 8),
                Text(
                  countText,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowLane(
    _LaneContext lane,
    SheetRow row, {
    required double dayWidth,
    required WorkbookService service,
  }) {
    final range = lane.range;
    final keyColumn = lane.keyColumn;
    final titleColumn = lane.titleColumn;
    final selection = ref.watch(selectionProvider);
    final selected = selection is CellSelected && selection.rowId == row.id;
    final title = rowTitle(row, titleColumn);
    final saved = placedPeriod(row[keyColumn.id]);
    final dragged = _dragged;
    final period = dragged != null && dragged.rowId == row.id
        ? dragged.period
        : saved;
    final milestone = keyColumn.type == ColumnType.date;
    void select() {
      if (titleColumn != null) {
        ref.read(selectionProvider.notifier).select(row.id, titleColumn.id);
      }
    }

    void save(EventValue moved) {
      if (moved == saved) return;
      service.setValue(
        row,
        keyColumn,
        keyColumn.type == ColumnType.date ? moved.firstDay : moved,
      );
    }

    /// A drag moves by whole days: [change] gives the period for a number of
    /// days.
    GestureDragUpdateCallback dragBy(EventValue Function(int days) change) =>
        (details) {
          _dragDistance += details.delta.dx;
          final next = change((_dragDistance / dayWidth).round());
          if (next != _dragged?.period) {
            setState(() => _dragged = (rowId: row.id, period: next));
          }
        };
    void startDrag(DragStartDetails _) {
      _dragDistance = 0;
      setState(() => _dragged = (rowId: row.id, period: saved!));
    }

    void endDrag(DragEndDetails _) {
      final moved = _dragged?.period;
      setState(() => _dragged = null);
      if (moved != null) save(moved);
    }

    void cancelDrag() => setState(() => _dragged = null);

    final place = period == null
        ? null
        : placeOf(period, range, milestone: milestone);
    final shownLabel = period == null
        ? ''
        : shortPeriodLabel(period, year: range.first.date.year);

    final Widget? mark = switch (place) {
      null => null,
      TimelineBar(
        :final start,
        :final end,
        :final cutBefore,
        :final cutAfter,
      ) =>
        Positioned(
          left: start * dayWidth + (cutBefore ? 0 : 2),
          width: math.max(
            (end - start) * dayWidth - (cutBefore ? 0 : 2) - (cutAfter ? 0 : 2),
            6,
          ),
          top: (TimelineView.laneHeight - TimelineView.barHeight) / 2,
          height: TimelineView.barHeight,
          child: _Bar(
            label: shownLabel,
            semanticsLabel: '$title, $shownLabel',
            selected: selected,
            cutBefore: cutBefore,
            cutAfter: cutAfter,
            onTap: select,
            onDragStart: startDrag,
            onDragUpdate: dragBy(
              (days) => saved!.shiftedBy(Duration(days: days)),
            ),
            onDragEnd: endDrag,
            onDragCancel: cancelDrag,
            // The end lies beyond the range when the bar is cut after.
            onEndDragStart: cutAfter || keyColumn.type != ColumnType.event
                ? null
                : startDrag,
            onEndDragUpdate: dragBy(
              (days) => endingOn(saved!, addDays(saved.lastDay, days)),
            ),
          ),
        ),
      TimelineMilestone(:final center) => Positioned(
        left: center * dayWidth - TimelineView.barHeight / 2,
        width: TimelineView.barHeight,
        top: (TimelineView.laneHeight - TimelineView.barHeight) / 2,
        height: TimelineView.barHeight,
        child: _Milestone(
          semanticsLabel: '$title, $shownLabel',
          selected: selected,
          onTap: select,
          onDragStart: startDrag,
          onDragUpdate: dragBy(
            (days) => saved!.shiftedBy(Duration(days: days)),
          ),
          onDragEnd: endDrag,
          onDragCancel: cancelDrag,
        ),
      ),
      TimelineBefore() || TimelineAfter() => Positioned(
        left: place is TimelineBefore ? 2 : null,
        right: place is TimelineAfter ? 2 : null,
        top: (TimelineView.laneHeight - 28) / 2,
        child: IconBtn(
          tooltip: 'Aller au ${formatCell(period!.firstDay, ColumnType.date)}',
          icon: place is TimelineBefore
              ? AppIcons.chevronLeft
              : AppIcons.chevronRight,
          iconSize: 10,
          size: 28,
          color: AppColors.accent,
          onPressed: () => ref
              .read(timelinePeriodProvider(sheet.id).notifier)
              .show(period.firstDay),
        ),
      ),
    };

    return SizedBox(
      height: TimelineView.laneHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TitleCell(title: title, selected: selected, onTap: select),
          Expanded(
            child: LinedBox(
              edges: const [Edges(bottom: Line(AppColors.gridLine))],
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  // A row without date gets the day clicked.
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: saved != null
                          ? null
                          : (details) => service.setValue(
                              row,
                              keyColumn,
                              newRowValue(
                                keyColumn,
                                dayAt(
                                  range,
                                  details.localPosition.dx / dayWidth,
                                ),
                              ),
                            ),
                    ),
                  ),
                  ?mark,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _newRowLane(
    _LaneContext lane,
    RowGroup? group, {
    required double dayWidth,
    required void Function(DateValue day, RowGroup? group, Offset position)
    onNewRowSpot,
  }) {
    final range = lane.range;
    final todayOrFirst = range.contains(lane.today) ? lane.today : range.first;
    return SizedBox(
      height: TimelineView.laneHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinedBox(
            width: TimelineView.titleWidth,
            edges: const [
              Edges(
                right: Line(AppColors.headerLine),
                bottom: Line(AppColors.gridLine),
              ),
            ],
            child: Listener(
              onPointerDown: (_) => _pointerDownClosedPanel = _newRowPanelOpen,
              child: Builder(
                builder: (context) => AppInkWell(
                  onTap: () {
                    final box = context.findRenderObject()! as RenderBox;
                    onNewRowSpot(
                      todayOrFirst,
                      group,
                      box.localToGlobal(Offset(12, box.size.height)),
                    );
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        AppIcon(
                          AppIcons.plus,
                          size: 12,
                          color: AppColors.textSubtle,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Nouvelle ligne',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: LinedBox(
              edges: const [Edges(bottom: Line(AppColors.gridLine))],
              child: Listener(
                onPointerDown: (_) =>
                    _pointerDownClosedPanel = _newRowPanelOpen,
                child: GestureDetector(
                  key: Key('timeline-new-row-${group?.key ?? ''}'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => onNewRowSpot(
                    dayAt(range, details.localPosition.dx / dayWidth),
                    group,
                    details.globalPosition,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What every lane needs to know.
final class _LaneContext {
  const _LaneContext({
    required this.range,
    required this.keyColumn,
    required this.titleColumn,
    required this.groupColumn,
    required this.today,
  });

  final TimelineRange range;
  final ColumnDef keyColumn;
  final ColumnDef? titleColumn;
  final ColumnDef? groupColumn;
  final DateValue today;
}

sealed class _Lane {
  const _Lane();
}

final class _GroupLane extends _Lane {
  const _GroupLane(this.group);

  final RowGroup group;
}

final class _RowLane extends _Lane {
  const _RowLane(this.row);

  final SheetRow row;
}

/// At the end of the list, or of each group.
final class _NewRowLane extends _Lane {
  const _NewRowLane(this.group);

  final RowGroup? group;
}

class _TitleCell extends StatelessWidget {
  const _TitleCell({
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LinedBox(
    width: TimelineView.titleWidth,
    color: selected ? AppColors.accentTint : AppColors.surface,
    edges: const [
      Edges(
        right: Line(AppColors.headerLine),
        bottom: Line(AppColors.gridLine),
      ),
    ],
    child: AppInkWell(
      onTap: onTap,
      child: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: AppColors.text,
          ),
        ),
      ),
    ),
  );
}

/// The period of the row, dragged to other days; its right edge moves its end.
/// Its corners are square where it continues out of the range.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.semanticsLabel,
    required this.selected,
    required this.cutBefore,
    required this.cutAfter,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
    required this.onEndDragStart,
    required this.onEndDragUpdate,
  });

  final String label;
  final String semanticsLabel;
  final bool selected;
  final bool cutBefore;
  final bool cutAfter;
  final VoidCallback onTap;
  final GestureDragStartCallback onDragStart;
  final GestureDragUpdateCallback onDragUpdate;
  final GestureDragEndCallback onDragEnd;
  final VoidCallback onDragCancel;

  /// `null` when the end cannot move: a Date column, or an end out of range.
  final GestureDragStartCallback? onEndDragStart;
  final GestureDragUpdateCallback onEndDragUpdate;

  static const double _handleWidth = 6;

  /// Of text, inside its padding.
  static const double _shortestLabel = 24;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.horizontal(
      left: Radius.circular(cutBefore ? 0 : 4),
      right: Radius.circular(cutAfter ? 0 : 4),
    );
    final endDragStart = onEndDragStart;
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            selected: selected,
            label: semanticsLabel,
            excludeSemantics: true,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onTap,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: onDragStart,
                onHorizontalDragUpdate: onDragUpdate,
                onHorizontalDragEnd: onDragEnd,
                onHorizontalDragCancel: onDragCancel,
                child: Container(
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
                  // Too narrow, it shows no text rather than a cut one.
                  child: LayoutBuilder(
                    builder: (context, box) => box.maxWidth < _shortestLabel
                        ? const SizedBox.shrink()
                        : Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.3,
                              color: AppColors.text,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Over the bar rather than in it, so that the bar does not compete for
        // the drag.
        if (endDragStart != null)
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: _handleWidth,
            child: Semantics(
              label: 'Fin de $semanticsLabel',
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: endDragStart,
                  onHorizontalDragUpdate: onEndDragUpdate,
                  onHorizontalDragEnd: onDragEnd,
                  onHorizontalDragCancel: onDragCancel,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The day of a Date column, as a diamond dragged to other days.
class _Milestone extends StatelessWidget {
  const _Milestone({
    required this.semanticsLabel,
    required this.selected,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
  });

  final String semanticsLabel;
  final bool selected;
  final VoidCallback onTap;
  final GestureDragStartCallback onDragStart;
  final GestureDragUpdateCallback onDragUpdate;
  final GestureDragEndCallback onDragEnd;
  final VoidCallback onDragCancel;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: semanticsLabel,
    excludeSemantics: true,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: onDragStart,
        onHorizontalDragUpdate: onDragUpdate,
        onHorizontalDragEnd: onDragEnd,
        onHorizontalDragCancel: onDragCancel,
        child: Center(
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 13,
              height: 13,
              decoration: BoxDecoration(
                color: selected ? AppColors.accent : AppColors.accentTint18,
                border: Border.all(color: AppColors.accent, width: 1.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The months (or years) above the days, weeks (or months), and the title of
/// the list on their left.
class _Axis extends StatelessWidget {
  const _Axis({
    required this.range,
    required this.dayWidth,
    required this.today,
    required this.title,
  });

  final TimelineRange range;
  final double dayWidth;
  final DateValue today;
  final String title;

  @override
  Widget build(BuildContext context) {
    const tier = TimelineView.axisTierHeight;
    bool holdsToday(TimelineUnit unit) =>
        !today.date.isBefore(unit.first.date) &&
        today.date.isBefore(unit.first.date.add(Duration(days: unit.days)));
    Widget unitsOf(List<TimelineUnit> units, {required bool upper}) => Stack(
      children: [
        for (final unit in units)
          Positioned(
            left: range.daysTo(unit.first.date) * dayWidth,
            width: unit.days * dayWidth,
            top: 0,
            bottom: 0,
            child: LinedBox(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.centerLeft,
              edges: [
                Edges(
                  right: Line(
                    upper ? AppColors.headerLine : AppColors.gridLine,
                  ),
                  bottom: Line(
                    upper ? AppColors.gridLine : AppColors.headerLine,
                  ),
                ),
              ],
              child: Text(
                unit.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: upper || (!upper && holdsToday(unit))
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: !upper && holdsToday(unit)
                      ? AppColors.accent
                      : AppColors.textSubtle,
                ),
              ),
            ),
          ),
      ],
    );
    return SizedBox(
      height: 2 * tier,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinedBox(
            width: TimelineView.titleWidth,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.bottomLeft,
            edges: const [headerEdges],
            child: Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSubtle,
                ),
              ),
            ),
          ),
          Expanded(
            child: ClipRect(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: tier,
                    child: unitsOf(range.groups, upper: true),
                  ),
                  SizedBox(
                    height: tier,
                    child: unitsOf(range.units, upper: false),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Behind the rows: a light line at the end of each unit, and the weekends
/// shaded when the unit is a day.
class _Background extends StatelessWidget {
  const _Background({required this.range, required this.dayWidth});

  final TimelineRange range;
  final double dayWidth;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LinedBox(
        width: TimelineView.titleWidth,
        color: AppColors.surface,
        edges: [Edges(right: Line(AppColors.headerLine))],
      ),
      Expanded(
        child: Stack(
          children: [
            for (final unit in range.units)
              Positioned(
                left: range.daysTo(unit.first.date) * dayWidth,
                width: unit.days * dayWidth,
                top: 0,
                bottom: 0,
                child: LinedBox(
                  color:
                      range.scale == TimelineScale.days &&
                          unit.first.date.weekday >= DateTime.saturday
                      ? AppColors.header
                      : AppColors.surface,
                  edges: const [Edges(right: Line(AppColors.gridLine))],
                ),
              ),
          ],
        ),
      ),
    ],
  );
}
