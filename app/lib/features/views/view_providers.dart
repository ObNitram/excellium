import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';

/// The current view of a sheet. It lives in memory; the user can save it. The
/// sheet opens on its default view.
final viewSpecProvider =
    NotifierProvider.family<ViewSpecNotifier, ViewSpec, SheetId>(
      ViewSpecNotifier.new,
    );

class ViewSpecNotifier extends Notifier<ViewSpec> {
  ViewSpecNotifier(this.sheetId);

  final SheetId sheetId;

  @override
  ViewSpec build() {
    // The default view is only known once the saved views are read.
    var openedOnDefaultView = false;
    final savedViews = ref.listen(savedViewsProvider(sheetId), (_, next) {
      final views = next.value;
      if (openedOnDefaultView || views == null) return;
      openedOnDefaultView = true;
      // Unless the view was changed while the saved views were being read.
      if (state == ViewSpec.full) state = openingViewSpec(views);
    });
    final views = savedViews.read().value;
    if (views == null) return ViewSpec.full;
    openedOnDefaultView = true;
    return openingViewSpec(views);
  }

  void apply(ViewSpec spec) => state = spec;

  void reset() => state = ViewSpec.full;

  /// Also shows the hidden columns again, but keeps the layout.
  void clearCriteria() => state = ViewSpec(layout: state.layout);

  void setLayout(ViewLayout layout) => state = state.copyWith(layout: layout);

  /// Requesting the same sort again removes it.
  void toggleSort(ColumnId columnId, {required bool ascending}) {
    final same = state.query.sort == SortSpec(columnId, ascending: ascending);
    state = state.copyWith(
      query: RowQuery(
        sort: same ? null : SortSpec(columnId, ascending: ascending),
        filters: state.query.filters,
      ),
    );
  }

  void clearSort() =>
      state = state.copyWith(query: RowQuery(filters: state.query.filters));

  /// `null` removes the filter.
  void setFilter(ColumnId columnId, FilterSpec? filter) {
    final filters = Map<ColumnId, FilterSpec>.of(state.query.filters);
    if (filter == null) {
      filters.remove(columnId);
    } else {
      filters[columnId] = filter;
    }
    state = state.copyWith(
      query: RowQuery(sort: state.query.sort, filters: filters),
    );
  }

  void setHidden(ColumnId columnId, {required bool hidden}) {
    final ids = Set<ColumnId>.of(state.hiddenColumnIds);
    if (hidden) {
      ids.add(columnId);
    } else {
      ids.remove(columnId);
    }
    state = state.copyWith(hiddenColumnIds: ids);
  }

  void showAllColumns() => state = state.copyWith(hiddenColumnIds: const []);

  /// `null` removes the grouping.
  void setGroupBy(ColumnId? columnId) => state = columnId == null
      ? state.copyWith(clearGroupBy: true)
      : state.copyWith(groupBy: columnId);

  /// Meant for a deleted column.
  void forgetColumn(ColumnId columnId) => state = state.withoutColumn(columnId);

  /// Meant for a column whose type changed.
  void keepFilterFitting(ColumnId columnId, ColumnType type) =>
      state = state.withFilterFitting(columnId, type);

  /// Meant for a deleted category.
  void forgetCategory(ColumnId columnId, String category) =>
      state = state.withoutCategory(columnId, category);

  /// Meant for a renamed category.
  void renameCategory(ColumnId columnId, String category, String newName) =>
      state = state.withRenamedCategory(columnId, category, newName);

  /// Meant for a Quantity column whose values were converted to another unit.
  void convertQuantityFilter(
    ColumnId columnId,
    QuantityUnit from,
    QuantityUnit to,
  ) => state = state.withQuantityFilterConverted(columnId, from, to);
}

final savedViewsProvider = StreamProvider.family<List<SavedView>, SheetId>(
  (ref, sheetId) => ref.watch(storeProvider).views.watchViews(sheetId),
);

/// The saved view that matches the current view, if any.
final matchedViewProvider = Provider.family<SavedView?, SheetId>((
  ref,
  sheetId,
) {
  final current = ref.watch(viewSpecProvider(sheetId)).normalized;
  final saved = ref.watch(savedViewsProvider(sheetId)).value ?? const [];
  for (final view in saved) {
    if (view.spec.normalized == current) return view;
  }
  return null;
});

/// There is always at least one visible column.
final visibleColumnsProvider = Provider.family<List<ColumnDef>, SheetId>((
  ref,
  sheetId,
) {
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  final hidden = ref.watch(
    viewSpecProvider(sheetId).select((spec) => spec.hiddenColumnIds),
  );
  final visible = [
    for (final column in columns)
      if (!hidden.contains(column.id)) column,
  ];
  return visible.isEmpty && columns.isNotEmpty ? [columns.first] : visible;
});

/// Filtered and sorted by the view.
final visibleRowsProvider = Provider.family<List<SheetRow>, SheetId>((
  ref,
  sheetId,
) {
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  final rows = ref.watch(rowsProvider(sheetId)).value ?? const [];
  final query = ref.watch(
    viewSpecProvider(sheetId).select((spec) => spec.query),
  );
  if (query.isEmpty) return rows;

  // A sort on a Reference column uses the displayed labels.
  ReferenceLabel? label;
  final sortId = query.sort?.columnId;
  for (final column in columns) {
    final target = column.reference?.targetSheetId;
    if (column.id == sortId && target != null) {
      final labels = ref.watch(rowLabelsProvider(target));
      label = (id) => labels[id] ?? '';
    }
  }
  // A Formula column is sorted and filtered on its computed values.
  final formulas = ref.watch(sheetFormulasProvider(sheetId));
  return applyRowQuery(
    rows,
    columns,
    query,
    referenceLabel: label,
    computed: (row, column) => formulas.cellAt(column, row),
  );
});

/// `null` unless the view groups by a suitable column (Category or Reference,
/// Grid or Timeline layout).
final groupColumnProvider = Provider.family<ColumnDef?, SheetId>((
  ref,
  sheetId,
) {
  final spec = ref.watch(viewSpecProvider(sheetId));
  final groups =
      spec.layout.kind == LayoutKind.grid ||
      spec.layout.kind == LayoutKind.timeline;
  if (!groups || spec.groupBy == null) return null;
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  for (final column in columns) {
    if (column.id == spec.groupBy && canGroupBy(column.type)) return column;
  }
  return null;
});

/// `null` without grouping.
final rowGroupsProvider = Provider.family<List<RowGroup>?, SheetId>((
  ref,
  sheetId,
) {
  final column = ref.watch(groupColumnProvider(sheetId));
  if (column == null) return null;
  final target = column.reference?.targetSheetId;
  return groupRows(
    column: column,
    shown: ref.watch(visibleRowsProvider(sheetId)),
    all: ref.watch(rowsProvider(sheetId)).value ?? const [],
    // The groups of a reference follow the order of the linked sheet.
    referenceOrder: target == null
        ? const []
        : [
            for (final row
                in ref.watch(rowsProvider(target)).value ?? const <SheetRow>[])
              row.id,
          ],
    hideEmpty: ref.watch(
      viewSpecProvider(sheetId)
          .select((spec) => spec.query.activeFilters.isNotEmpty),
    ),
  );
});

/// The rows in the order the grid shows them: by group, without those of the
/// collapsed groups, when the view groups them.
final displayedRowsProvider = Provider.family<List<SheetRow>, SheetId>((
  ref,
  sheetId,
) {
  final column = ref.watch(groupColumnProvider(sheetId));
  final groups = ref.watch(rowGroupsProvider(sheetId));
  if (column == null || groups == null) {
    return ref.watch(visibleRowsProvider(sheetId));
  }
  final collapsed = ref.watch(collapsedGroupsProvider);
  return [
    for (final group in groups)
      if (!collapsed.contains(CollapsedGroups.idOf(column, group)))
        ...group.rows,
  ];
});

/// Identified by column and group key. Display state, only kept for the
/// session.
final collapsedGroupsProvider = NotifierProvider<CollapsedGroups, Set<String>>(
  CollapsedGroups.new,
);

class CollapsedGroups extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  static String idOf(ColumnDef column, RowGroup group) =>
      '${column.id.value}|${group.key}';

  void toggle(ColumnDef column, RowGroup group) {
    final id = idOf(column, group);
    state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};
  }

  void unfold(ColumnDef column, RowGroup group) =>
      state = {...state}..remove(idOf(column, group));

  /// A folded group stays folded once its category is renamed.
  void renameCategory(ColumnDef column, String category, String newName) {
    final oldId = idOf(column, RowGroup(category: category, rows: const []));
    if (!state.contains(oldId)) return;
    final newId = idOf(column, RowGroup(category: newName, rows: const []));
    state = {...state}
      ..remove(oldId)
      ..add(newId);
  }
}

bool isLayoutKeyCandidate(LayoutKind kind, ColumnDef column) => switch (kind) {
  LayoutKind.grid => false,
  LayoutKind.kanban => switch (column) {
    ColumnDef(type: ColumnType.singleCategory) => true,
    // Each card has a single step: the row it links to.
    ColumnDef(
      type: ColumnType.reference,
      reference: ReferenceConfig(
        cardinality: Cardinality.one,
        targetSheetId: _?,
      ),
    ) =>
      true,
    _ => false,
  },
  LayoutKind.calendar ||
  LayoutKind.timeline => column.type.placesRowsOnCalendar,
};

/// Steps of a kanban, or Date or Event column of a calendar or a timeline.
/// Without a valid choice, the first suitable column.
final layoutKeyColumnProvider = Provider.family<ColumnDef?, SheetId>((
  ref,
  sheetId,
) {
  final layout = ref.watch(
    viewSpecProvider(sheetId).select((spec) => spec.layout),
  );
  if (layout.kind == LayoutKind.grid) return null;
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  final candidates = [
    for (final column in columns)
      if (isLayoutKeyCandidate(layout.kind, column)) column,
  ];
  for (final column in candidates) {
    if (column.id == layout.keyColumnId) return column;
  }
  return candidates.isEmpty ? null : candidates.first;
});
