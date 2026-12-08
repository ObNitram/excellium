import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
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
import '../grid/sheet_grid.dart' show deleteRows;
import '../kanban/kanban_board.dart' show LayoutNotice;
import '../views/view_providers.dart';
import 'timeline_layout.dart';

/// [focus] is the day the range is built around: today, or the day of a row
/// that was shown. The horizontal wheel then moves the range from there, by
/// [scrolledColumns] columns of the axis.
typedef TimelinePeriod = ({
  TimelineScale scale,
  DateValue focus,
  int scrolledColumns,
});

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
    focus: DateValue.fromDateTime(ref.watch(clockProvider)()),
    scrolledColumns: 0,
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
    }).movedBy(period.scrolledColumns);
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
    scrolledColumns: state.scrolledColumns,
  );

  /// By days, weeks or months, according to the scale.
  void scroll(int columns) => state = (
    scale: state.scale,
    focus: state.focus,
    scrolledColumns: state.scrolledColumns + columns,
  );

  void show(DateValue day) =>
      state = (scale: state.scale, focus: day, scrolledColumns: 0);

  /// The new scale is built around the days scrolled to.
  void setScale(TimelineScale scale) =>
      state = (scale: scale, focus: _scrolledFocus, scrolledColumns: 0);

  DateValue get _scrolledFocus {
    final columns = state.scrolledColumns;
    final focus = state.focus;
    if (columns == 0) return focus;
    return switch (state.scale) {
      TimelineScale.days => addDays(focus, columns),
      TimelineScale.weeks => addDays(focus, 7 * columns),
      // On the first, like the arrows: the 31st of a shorter month would
      // fall in the next one.
      TimelineScale.months => DateValue(
        focus.date.year,
        focus.date.month + columns,
        1,
      ),
    };
  }
}

/// A line per row, its period as a bar along the days: a Date column gives
/// milestones. Grouped like the grid, by a Category or Reference column.
///
/// A bar is dragged to other days, and to another group; its edges move its
/// start and its end. A click on the empty days of a row without date gives it
/// that day, a drag across them the days it swept; the last line of the list,
/// or of each group, creates a row on the day clicked, or over the days swept,
/// and its title a row without date. Scrolling sideways moves the period, never
/// a bar.
class TimelineView extends ConsumerStatefulWidget {
  const TimelineView({super.key, required this.sheet});

  final Sheet sheet;

  static const double titleWidth = 220;
  static const double laneHeight = 36;
  static const double barHeight = 24;
  static const double shortestBarWidth = 6;
  static const double narrowestDayWidth = 1;
  static const double axisTierHeight = 24;

  @override
  ConsumerState<TimelineView> createState() => _TimelineViewState();
}

/// The bar of a row being dragged from its lane in the group [from], at the
/// period it would get. Over the lane [targetLane] of another group, [target],
/// it would join that group.
typedef _Dragged = ({
  RowId rowId,
  RowGroup? from,
  EventValue period,
  RowGroup? target,
  int? targetLane,
});

class _TimelineViewState extends ConsumerState<TimelineView> {
  _Dragged? _dragged;
  double _dragDistance = 0;

  /// Those shown, to know the group under a dragged bar.
  List<_Lane> _shownLanes = const [];
  final _lanesKey = GlobalKey();
  final _lanesScroll = ScrollController();

  @override
  void dispose() {
    _lanesScroll.dispose();
    super.dispose();
  }

  final _newRowPanel = PopoverController();

  /// [days] are shown in the lane of new rows of [group] while the panel is
  /// open; `null` for a row created without date.
  ({(DateValue, DateValue)? days, RowGroup? group})? _newRowSpot;

  _Sweep? _sweep;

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
    // Watched here rather than in the lanes: the list builds those lazily,
    // after this build.
    ref.watch(selectionProvider);
    final groupNames = {
      if (groupColumn != null && groups != null)
        for (final group in groups)
          group.key: groupName(ref, groupColumn, group),
    };
    final rows = [
      for (final row in ref.watch(visibleRowsProvider(sheet.id)))
        if (!row.isEmpty) row,
    ];

    final lanes = <_Lane>[
      if (groupColumn == null || groups == null) ...[
        for (final row in rows) _RowLane(row, null),
        const _NewRowLane(null),
      ] else
        for (final group in groups) ...[
          _GroupLane(group),
          if (!collapsed.contains(
            CollapsedGroups.idOf(groupColumn, group),
          )) ...[
            for (final row in group.rows) _RowLane(row, group),
            _NewRowLane(group),
          ],
        ],
    ];

    _shownLanes = lanes;

    void openNewRowPanel(
      (DateValue, DateValue)? days,
      RowGroup? group,
      Rect openedFrom,
    ) {
      if (_pointerDownClosedPanel) {
        _pointerDownClosedPanel = false;
        return;
      }
      setState(() => _newRowSpot = (days: days, group: group));
      _newRowPanelOpen = true;
      _newRowPanel.openBelow(openedFrom);
    }

    Map<ColumnId, CellValue> cellsOfNewRow(String title) {
      final spot = _newRowSpot;
      if (spot == null) return const {};
      final text = title.trim();
      return {
        if (spot.days case (final first, final last))
          keyColumn.id: _newRowValue(keyColumn, first, last),
        if (titleColumn?.type == ColumnType.text && text.isNotEmpty)
          titleColumn!.id: TextValue(text),
        // A row created in a group joins it.
        if (groupColumn != null)
          groupColumn.id: ?spot.group?.valueFor(groupColumn),
      };
    }

    Future<void> createRow(String title) async {
      final cells = cellsOfNewRow(title);
      // An empty row would not be shown.
      if (cells.isEmpty) return;
      final created = await ref
          .read(pendingSavesProvider.notifier)
          .addRowWith(sheet.id, cells);
      if (created == null) return;
      ref
          .read(selectionProvider.notifier)
          .select(created.id, (titleColumn ?? keyColumn).id);
    }

    final today = DateValue.fromDateTime(ref.watch(clockProvider)());
    final laneContext = _LaneContext(
      range: range,
      keyColumn: keyColumn,
      titleColumn: titleColumn,
      groupColumn: groupColumn,
      groupNames: groupNames,
      today: today,
    );

    return Container(
      color: AppColors.header,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Wraps onto a second line rather than overflowing a narrow pane.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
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
                  Flexible(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        range.label,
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
                    onPressed: () => periodState.show(today),
                  ),
                  const SizedBox(width: 12),
                  Segmented<TimelineScale>(
                    selected: period.scale,
                    onSelected: periodState.setScale,
                    options: const [
                      (value: TimelineScale.days, label: 'Jours', icon: null),
                      (
                        value: TimelineScale.weeks,
                        label: 'Semaines',
                        icon: null,
                      ),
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
                      value: switch (_newRowSpot?.days) {
                        null => null,
                        (final first, final last) => _newRowValue(
                          keyColumn,
                          first,
                          last,
                        ),
                      },
                      typesTitle: titleColumn?.type == ColumnType.text,
                      needsTitle: cellsOfNewRow('').isEmpty,
                      onClosed: () {
                        _newRowPanelOpen = false;
                        // Closed while the panel is taken down, when the view
                        // cannot be rebuilt yet: its days stop being shown
                        // just after.
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) setState(() {});
                        });
                      },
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
                  // Positive even when the titles take all the room: drags
                  // divide by it, and widths are multiples of it.
                  final dayWidth = math.max(
                    (box.maxWidth - TimelineView.titleWidth) / range.dayCount,
                    TimelineView.narrowestDayWidth,
                  );
                  return _SidewaysScroll(
                    // On average: months are not all as long.
                    columnWidth: dayWidth * range.dayCount / range.units.length,
                    onColumnsScrolled: periodState.scroll,
                    child: Column(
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
                            onNewRowSpot: openNewRowPanel,
                          ),
                        ),
                      ],
                    ),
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
    required _NewRowSpotCallback onNewRowSpot,
  }) {
    final range = lane.range;
    final todayCenter = range.contains(lane.today)
        ? TimelineView.titleWidth +
              (range.daysTo(lane.today.date) + 0.5) * dayWidth
        : null;
    // The background and the line of today are the same all the way down: they
    // stay put while the lanes scroll, and only the lanes on screen are built.
    return Stack(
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
        ListView.builder(
          key: _lanesKey,
          controller: _lanesScroll,
          itemExtent: TimelineView.laneHeight,
          // Otherwise each lane is a single node, where the bar and the title
          // of its row merge into one label.
          addSemanticIndexes: false,
          itemCount: lanes.length,
          itemBuilder: (context, index) => switch (lanes[index]) {
            _GroupLane(:final group) => _groupLane(lane, group),
            _RowLane(:final row, :final group) => _rowLane(
              lane,
              row,
              group,
              dayWidth: dayWidth,
            ),
            _NewRowLane(:final group) => _newRowLane(
              lane,
              group,
              dayWidth: dayWidth,
              onNewRowSpot: onNewRowSpot,
            ),
          },
        ),
        ?_ghost(lane, dayWidth),
      ],
    );
  }

  /// The bar of a row dragged over another group, on the lane under the
  /// pointer.
  Widget? _ghost(_LaneContext lane, double dayWidth) {
    final dragged = _dragged;
    final targetLane = dragged?.targetLane;
    if (dragged == null || targetLane == null || !_changesGroup(dragged)) {
      return null;
    }
    final milestone = lane.keyColumn.type == ColumnType.date;
    final place = draggedPlaceOf(
      dragged.period,
      lane.range,
      milestone: milestone,
    );
    final (left, width) = switch (place) {
      TimelineBar(:final start, :final end) => (
        math.min(
          start * dayWidth,
          lane.range.dayCount * dayWidth - TimelineView.shortestBarWidth,
        ),
        math.max((end - start) * dayWidth, TimelineView.shortestBarWidth),
      ),
      TimelineMilestone(:final center) => (
        center * dayWidth - TimelineView.barHeight / 2,
        TimelineView.barHeight,
      ),
      _ => (null, null),
    };
    if (left == null || width == null) return null;
    return Positioned(
      key: const Key('timeline-dragged-bar'),
      left: TimelineView.titleWidth + left,
      width: width,
      top:
          targetLane * TimelineView.laneHeight -
          _scrolledBy +
          (TimelineView.laneHeight - TimelineView.barHeight) / 2,
      height: TimelineView.barHeight,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.accentTint18,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(width: 2, color: AppColors.accent),
          ),
        ),
      ),
    );
  }

  static bool _changesGroup(_Dragged dragged) {
    final target = dragged.target;
    return target != null && target.key != dragged.from?.key;
  }

  double get _scrolledBy => _lanesScroll.hasClients ? _lanesScroll.offset : 0;

  /// The lane under [globalPosition], kept within the list.
  int? _laneAt(Offset globalPosition) {
    final box = _lanesKey.currentContext?.findRenderObject();
    if (box is! RenderBox || _shownLanes.isEmpty) return null;
    final y = box.globalToLocal(globalPosition).dy + _scrolledBy;
    return (y / TimelineView.laneHeight).floor().clamp(
      0,
      _shownLanes.length - 1,
    );
  }

  Widget _groupLane(_LaneContext lane, RowGroup group) {
    final column = lane.groupColumn!;
    final name = lane.groupNames[group.key]!;
    final count = group.rows.length;
    final countText = count == 0
        ? 'Aucune ligne'
        : '$count ${count > 1 ? 'lignes' : 'ligne'}';
    final collapsed = ref
        .read(collapsedGroupsProvider)
        .contains(CollapsedGroups.idOf(column, group));
    final dragged = _dragged;
    final targeted =
        dragged != null &&
        _changesGroup(dragged) &&
        dragged.target?.key == group.key;
    return LinedBox(
      key: targeted ? const Key('timeline-target-group') : null,
      height: TimelineView.laneHeight,
      color: targeted ? AppColors.accentTint12 : AppColors.header,
      // The frame is drawn on top, without shifting the content.
      edges: [
        const Edges(bottom: Line(AppColors.headerLine)),
        if (targeted) selectionFrame,
      ],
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
                  CategoryPill(name, color: column.pillColors[group.pillKey]),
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
    SheetRow row,
    RowGroup? group, {
    required double dayWidth,
  }) {
    final range = lane.range;
    final keyColumn = lane.keyColumn;
    final titleColumn = lane.titleColumn;
    final selection = ref.read(selectionProvider);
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

    /// The period, and the group when it changes, in one step.
    void save(_Dragged dragged) {
      final moved = dragged.period;
      final keyValue = keyColumn.type == ColumnType.date
          ? moved.firstDay
          : moved;
      final groupColumn = lane.groupColumn;
      final from = dragged.from;
      final target = dragged.target;
      ref.read(pendingSavesProvider.notifier).save(row, {
        keyColumn: keyValue,
        if (groupColumn != null &&
            from != null &&
            target != null &&
            _changesGroup(dragged))
          groupColumn: valueInGroup(
            row[groupColumn.id],
            groupColumn,
            from: from,
            to: target,
          ),
      });
    }

    /// A drag moves by whole days: [change] gives the period for a number of
    /// days. With [joinsGroups], the bar also goes to the group of the lane
    /// under the pointer.
    GestureDragUpdateCallback dragBy(
      EventValue Function(int days) change, {
      bool joinsGroups = false,
    }) => (details) {
      final dragged = _dragged;
      if (dragged == null) return;
      _dragDistance += details.delta.dx;
      final next = change((_dragDistance / dayWidth).round());
      final targetLane = joinsGroups && lane.groupColumn != null
          ? _laneAt(details.globalPosition)
          : null;
      final target = targetLane == null ? null : _shownLanes[targetLane].group;
      if (next != dragged.period ||
          target?.key != dragged.target?.key ||
          targetLane != dragged.targetLane) {
        setState(
          () => _dragged = (
            rowId: row.id,
            from: group,
            period: next,
            target: target,
            targetLane: targetLane,
          ),
        );
      }
    };
    void startDrag(DragStartDetails _) {
      _dragDistance = 0;
      setState(
        () => _dragged = (
          rowId: row.id,
          from: group,
          period: saved!,
          target: null,
          targetLane: null,
        ),
      );
    }

    void endDrag(DragEndDetails _) {
      final dragged = _dragged;
      setState(() => _dragged = null);
      if (dragged != null) save(dragged);
    }

    void cancelDrag() => setState(() => _dragged = null);

    final isDragged = dragged != null && dragged.rowId == row.id;
    final place = period == null
        ? null
        : isDragged
        ? draggedPlaceOf(period, range, milestone: milestone)
        : placeOf(period, range, milestone: milestone);
    // From the saved period, not the dragged one: a handle that disappeared
    // during its own drag would end it, or hand it to the other handle.
    final savedPlace = saved == null
        ? null
        : placeOf(saved, range, milestone: milestone);
    final boundsCanMove =
        keyColumn.type == ColumnType.event && savedPlace is TimelineBar;
    final startCanMove = boundsCanMove && !savedPlace.cutBefore;
    final endCanMove = boundsCanMove && !savedPlace.cutAfter;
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
          // A bar widened to its shortest width stays within the lane.
          left: math.min(
            start * dayWidth + (cutBefore ? 0 : 2),
            range.dayCount * dayWidth - TimelineView.shortestBarWidth,
          ),
          width: math.max(
            (end - start) * dayWidth - (cutBefore ? 0 : 2) - (cutAfter ? 0 : 2),
            TimelineView.shortestBarWidth,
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
              joinsGroups: true,
            ),
            onDragEnd: endDrag,
            onDragCancel: cancelDrag,
            onStartDragStart: startCanMove ? startDrag : null,
            onStartDragUpdate: dragBy(
              (days) => startingOn(saved!, addDays(saved.firstDay, days)),
            ),
            onEndDragStart: endCanMove ? startDrag : null,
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
            joinsGroups: true,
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
          _TitleCell(
            title: title,
            rowNumber: row.position + 1,
            selected: selected,
            onTap: select,
            onDelete: () => deleteRows(context, [row]),
          ),
          Expanded(
            child: LinedBox(
              edges: const [Edges(bottom: Line(AppColors.gridLine))],
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: _emptyDays(
                      lane,
                      dayWidth: dayWidth,
                      sweptLane: (rowId: row.id, newRowsGroupKey: null),
                      onDays: saved != null
                          ? null
                          : (
                              first,
                              last,
                              _,
                            ) => ref.read(pendingSavesProvider.notifier).save(
                              row,
                              {keyColumn: _newRowValue(keyColumn, first, last)},
                            ),
                    ),
                  ),
                  ?_sweptDaysIn(
                    (rowId: row.id, newRowsGroupKey: null),
                    lane.range,
                    dayWidth,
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
    required _NewRowSpotCallback onNewRowSpot,
  }) {
    final range = lane.range;
    final sweptLane = (rowId: null, newRowsGroupKey: group?.key);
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
                      null,
                      group,
                      // From the icon rather than the edge of the cell.
                      Rect.fromPoints(
                        box.localToGlobal(const Offset(12, 0)),
                        box.localToGlobal(box.size.bottomRight(Offset.zero)),
                      ),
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
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: _emptyDays(
                        lane,
                        key: Key('timeline-new-row-${group?.key ?? ''}'),
                        dayWidth: dayWidth,
                        sweptLane: sweptLane,
                        onDays: (first, last, globalPosition) => onNewRowSpot(
                          (first, last),
                          group,
                          globalPosition & Size.zero,
                        ),
                      ),
                    ),
                    ?_sweptDaysIn(sweptLane, range, dayWidth),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A click gives [onDays] the day under it. On an Event column, a drag across
  /// the days gives it those swept, shown meanwhile by [_sweptDaysIn].
  Widget _emptyDays(
    _LaneContext lane, {
    Key? key,
    required double dayWidth,
    required _SweptLane sweptLane,
    required void Function(
      DateValue first,
      DateValue last,
      Offset globalPosition,
    )?
    onDays,
  }) {
    if (onDays == null) return const SizedBox.expand();
    DateValue dayUnder(Offset localPosition) =>
        dayAt(lane.range, localPosition.dx / dayWidth);
    final sweeps = lane.keyColumn.type == ColumnType.event;
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      supportedDevices: _devicesThatDrag,
      dragStartBehavior: DragStartBehavior.down,
      onTapUp: (details) {
        final day = dayUnder(details.localPosition);
        onDays(day, day, details.globalPosition);
      },
      onHorizontalDragStart: !sweeps
          ? null
          : (details) {
              // A drag that closes the panel of a new row opens another.
              _pointerDownClosedPanel = false;
              final day = dayUnder(details.localPosition);
              setState(() => _sweep = (lane: sweptLane, from: day, to: day));
            },
      onHorizontalDragUpdate: !sweeps
          ? null
          : (details) {
              final sweep = _sweep;
              final day = dayUnder(details.localPosition);
              if (sweep == null || day == sweep.to) return;
              setState(
                () => _sweep = (lane: sweep.lane, from: sweep.from, to: day),
              );
            },
      onHorizontalDragEnd: !sweeps
          ? null
          : (details) {
              final sweep = _sweep;
              if (sweep == null) return;
              setState(() => _sweep = null);
              final (first, last) = _inOrder(sweep.from, sweep.to);
              onDays(first, last, details.globalPosition);
            },
      onHorizontalDragCancel: !sweeps
          ? null
          : () => setState(() => _sweep = null),
    );
  }

  /// The days being swept in [sweptLane], or those of the new row of its
  /// group while its panel is open.
  Widget? _sweptDaysIn(
    _SweptLane sweptLane,
    TimelineRange range,
    double dayWidth,
  ) {
    final sweep = _sweep;
    final spot = _newRowSpot;
    final (DateValue, DateValue)? days =
        sweep != null && sweep.lane == sweptLane
        ? _inOrder(sweep.from, sweep.to)
        : _newRowPanelOpen &&
              spot != null &&
              sweptLane.rowId == null &&
              spot.group?.key == sweptLane.newRowsGroupKey
        ? spot.days
        : null;
    if (days == null) return null;
    final period = EventValue.allDay(days.$1, days.$2);
    final place = placeOf(period, range, milestone: false);
    if (place is! TimelineBar) return null;
    return Positioned(
      key: const Key('timeline-swept-days'),
      left: place.start * dayWidth + 2,
      width: math.max(
        (place.end - place.start) * dayWidth - 4,
        TimelineView.shortestBarWidth,
      ),
      top: (TimelineView.laneHeight - TimelineView.barHeight) / 2,
      height: TimelineView.barHeight,
      child: IgnorePointer(
        child: _SweptDays(
          label: shortPeriodLabel(period, year: range.first.date.year),
        ),
      ),
    );
  }
}

(DateValue, DateValue) _inOrder(DateValue one, DateValue other) =>
    other.date.isBefore(one.date) ? (other, one) : (one, other);

/// Whole days from [first] to [last]; a Date column keeps [first] only.
CellValue _newRowValue(ColumnDef keyColumn, DateValue first, DateValue last) =>
    keyColumn.type == ColumnType.date ? first : EventValue.allDay(first, last);

/// [days] are `null` for a row created without date. [openedFrom] is what was
/// clicked, in the coordinates of the window, empty for a day: the panel of
/// the new row opens below it, or above it when the window has no room below.
typedef _NewRowSpotCallback = void Function(
  (DateValue, DateValue)? days,
  RowGroup? group,
  Rect openedFrom,
);

/// A row without date, or the lane of the new rows of a group (of all rows,
/// without grouping).
typedef _SweptLane = ({RowId? rowId, String? newRowsGroupKey});

/// Days swept by a drag across the empty days of a lane, from the one it
/// started on.
typedef _Sweep = ({_SweptLane lane, DateValue from, DateValue to});

/// What every lane needs to know.
final class _LaneContext {
  const _LaneContext({
    required this.range,
    required this.keyColumn,
    required this.titleColumn,
    required this.groupColumn,
    required this.groupNames,
    required this.today,
  });

  final TimelineRange range;
  final ColumnDef keyColumn;
  final ColumnDef? titleColumn;
  final ColumnDef? groupColumn;

  /// By [RowGroup.key].
  final Map<String, String> groupNames;
  final DateValue today;
}

/// [group] is the one the lane belongs to, `null` without grouping.
sealed class _Lane {
  const _Lane();

  RowGroup? get group;
}

final class _GroupLane extends _Lane {
  const _GroupLane(this.group);

  @override
  final RowGroup group;
}

final class _RowLane extends _Lane {
  const _RowLane(this.row, this.group);

  final SheetRow row;

  @override
  final RowGroup? group;
}

/// At the end of the list, or of each group.
final class _NewRowLane extends _Lane {
  const _NewRowLane(this.group);

  @override
  final RowGroup? group;
}

/// The horizontal wheel of a mouse, or the vertical one with Shift, moves the
/// period by a column a notch; a sideways swipe on a touchpad, by as many
/// columns as the fingers went.
class _SidewaysScroll extends StatefulWidget {
  const _SidewaysScroll({
    required this.columnWidth,
    required this.onColumnsScrolled,
    required this.child,
  });

  final double columnWidth;

  /// Positive towards later days.
  final void Function(int columns) onColumnsScrolled;
  final Widget child;

  @override
  State<_SidewaysScroll> createState() => _SidewaysScrollState();
}

class _SidewaysScrollState extends State<_SidewaysScroll> {
  /// A notch is 40 pixels on macOS, 53 on Linux, 100 on Windows; a smooth
  /// wheel sends it in smaller steps.
  static const _smallestWheelNotch = 40.0;

  /// Towards later days, not yet turned into columns.
  double _pendingPixels = 0;

  /// Whatever the width of the columns.
  void _scrollByWheel(double pixels) {
    // The first notch of a turn back counts in full.
    if (_pendingPixels * pixels < 0) _pendingPixels = 0;
    _pendingPixels += pixels;
    if (_pendingPixels.abs() < _smallestWheelNotch) return;
    _pendingPixels = 0;
    widget.onColumnsScrolled(pixels.sign.toInt());
  }

  void _scrollBySwipe(double pixels) {
    _pendingPixels += pixels;
    final columns = (_pendingPixels / widget.columnWidth).round();
    if (columns == 0) return;
    _pendingPixels -= columns * widget.columnWidth;
    widget.onColumnsScrolled(columns);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final isWheel = event.kind != PointerDeviceKind.trackpad;
    // Shift turns the wheel of a mouse sideways, as in every Flutter list.
    final turnedSideways =
        event.kind == PointerDeviceKind.mouse &&
        HardwareKeyboard.instance.logicalKeysPressed.any(
          ScrollConfiguration.of(context).pointerAxisModifiers.contains,
        );
    final pixels = turnedSideways ? event.scrollDelta.dy : event.scrollDelta.dx;
    if (pixels == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => isWheel ? _scrollByWheel(pixels) : _scrollBySwipe(pixels),
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerSignal: _onPointerSignal,
    // The swipe of a touchpad wins over the scrolling of the rows only when it
    // goes sideways.
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      supportedDevices: const {PointerDeviceKind.trackpad},
      onHorizontalDragStart: (_) => _pendingPixels = 0,
      // A swipe to the left brings later days.
      onHorizontalDragUpdate: (details) => _scrollBySwipe(-details.delta.dx),
      child: widget.child,
    ),
  );
}

/// The trackpad kind only carries the swipes of a touchpad, which move the
/// period: its clicks and its drags come as a mouse, and still move the bars
/// and sweep days.
final _devicesThatDrag = {
  for (final kind in PointerDeviceKind.values)
    if (kind != PointerDeviceKind.trackpad) kind,
};

/// A right click opens the menu of the row, as on the number of a row in the
/// grid.
class _TitleCell extends StatefulWidget {
  const _TitleCell({
    required this.title,
    required this.rowNumber,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final String title;

  /// From 1, as in the grid.
  final int rowNumber;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// One entry and the padding of the panel: known in advance, so that the
  /// menu opens above the last lanes at the bottom of the window.
  static const double _menuHeight = 36 + 2 * Popover.padding + 2;

  @override
  State<_TitleCell> createState() => _TitleCellState();
}

class _TitleCellState extends State<_TitleCell> {
  final _menu = PopoverController();

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return LinedBox(
      width: TimelineView.titleWidth,
      color: selected ? AppColors.accentTint : AppColors.surface,
      edges: const [
        Edges(
          right: Line(AppColors.headerLine),
          bottom: Line(AppColors.gridLine),
        ),
      ],
      child: Stack(
        children: [
          // The menu opens below the cell. Its button is nothing: the title
          // lies above it, so that a click on the title closes the menu like a
          // click anywhere else, as in the grid.
          Positioned.fill(
            child: Popover(
              controller: _menu,
              width: 220,
              height: _TitleCell._menuHeight,
              anchorBuilder: (context, toggle, isOpen) =>
                  const SizedBox.expand(),
              panelBuilder: (context, close) => PanelItem(
                icon: AppIcons.delete,
                label: 'Supprimer la ligne ${widget.rowNumber}',
                danger: true,
                onTap: () {
                  close();
                  widget.onDelete();
                },
              ),
            ),
          ),
          Positioned.fill(
            child: AppInkWell(
              onTap: widget.onTap,
              onSecondaryTap: _menu.toggle,
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  widget.title,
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
          ),
        ],
      ),
    );
  }
}

/// The period of the row, dragged to other days and other groups; its left and
/// right edges move its start and its end. Its corners are square where it
/// continues out of the range.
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
    required this.onStartDragStart,
    required this.onStartDragUpdate,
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

  /// `null` when the start cannot move: a Date column, or a saved start out
  /// of range.
  final GestureDragStartCallback? onStartDragStart;
  final GestureDragUpdateCallback onStartDragUpdate;

  /// `null` when the end cannot move: a Date column, or a saved end out of
  /// range.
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
    final startDragStart = onStartDragStart;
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
                supportedDevices: _devicesThatDrag,
                onTap: onTap,
                // Across too: the bar may go to another group.
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: onDragStart,
                onPanUpdate: onDragUpdate,
                onPanEnd: onDragEnd,
                onPanCancel: onDragCancel,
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
        if (startDragStart != null)
          Positioned(
            key: const ValueKey('start-handle'),
            top: 0,
            bottom: 0,
            left: 0,
            width: _handleWidth,
            child: Semantics(
              label: 'Début de $semanticsLabel',
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  supportedDevices: _devicesThatDrag,
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: startDragStart,
                  onHorizontalDragUpdate: onStartDragUpdate,
                  onHorizontalDragEnd: onDragEnd,
                  onHorizontalDragCancel: onDragCancel,
                ),
              ),
            ),
          ),
        if (endDragStart != null)
          Positioned(
            key: const ValueKey('end-handle'),
            top: 0,
            bottom: 0,
            right: 0,
            width: _handleWidth,
            child: Semantics(
              label: 'Fin de $semanticsLabel',
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  supportedDevices: _devicesThatDrag,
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

/// The period of a new row, like a bar.
class _SweptDays extends StatelessWidget {
  const _SweptDays({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    decoration: BoxDecoration(
      color: AppColors.accentTint18,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(width: 2, color: AppColors.accent),
    ),
    child: LayoutBuilder(
      builder: (context, box) => box.maxWidth < _Bar._shortestLabel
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
  );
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
        supportedDevices: _devicesThatDrag,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: onDragStart,
        onPanUpdate: onDragUpdate,
        onPanEnd: onDragEnd,
        onPanCancel: onDragCancel,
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
