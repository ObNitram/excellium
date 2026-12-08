import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'column.dart';
import 'ids.dart';
import 'quantity_unit.dart';
import 'query.dart';

enum LayoutKind { grid, kanban, calendar, timeline }

/// [keyColumnId] is the step column of a kanban and the date column of a
/// calendar or a timeline. `null` lets the application pick the first
/// suitable column.
@immutable
final class ViewLayout {
  const ViewLayout.grid() : kind = LayoutKind.grid, keyColumnId = null;

  const ViewLayout.kanban([this.keyColumnId]) : kind = LayoutKind.kanban;

  const ViewLayout.calendar([this.keyColumnId]) : kind = LayoutKind.calendar;

  const ViewLayout.timeline([this.keyColumnId]) : kind = LayoutKind.timeline;

  const ViewLayout(this.kind, [this.keyColumnId]);

  final LayoutKind kind;
  final ColumnId? keyColumnId;

  @override
  bool operator ==(Object other) =>
      other is ViewLayout &&
      other.kind == kind &&
      other.keyColumnId == keyColumnId;

  @override
  int get hashCode => Object.hash(kind, keyColumnId);
}

@immutable
final class ViewSpec {
  ViewSpec({
    this.layout = const ViewLayout.grid(),
    RowQuery? query,
    Iterable<ColumnId> hiddenColumnIds = const [],
    this.groupBy,
  }) : query = query ?? RowQuery.none,
       hiddenColumnIds = Set.unmodifiable(hiddenColumnIds);

  /// Grid layout, without sort or filter, all columns visible.
  static final ViewSpec full = ViewSpec();

  final ViewLayout layout;
  final RowQuery query;
  final Set<ColumnId> hiddenColumnIds;

  /// Category or Reference column, which groups the rows of the grid and of
  /// the timeline; `null` without grouping.
  final ColumnId? groupBy;

  bool get isFull =>
      layout.kind == LayoutKind.grid &&
      query.isEmpty &&
      hiddenColumnIds.isEmpty &&
      groupBy == null;

  ViewSpec copyWith({
    ViewLayout? layout,
    RowQuery? query,
    Iterable<ColumnId>? hiddenColumnIds,
    ColumnId? groupBy,
    bool clearGroupBy = false,
  }) => ViewSpec(
    layout: layout ?? this.layout,
    query: query ?? this.query,
    hiddenColumnIds: hiddenColumnIds ?? this.hiddenColumnIds,
    groupBy: clearGroupBy ? null : (groupBy ?? this.groupBy),
  );

  ViewSpec withoutColumn(ColumnId columnId) => ViewSpec(
    layout: layout.keyColumnId == columnId ? ViewLayout(layout.kind) : layout,
    query: RowQuery(
      sort: query.sort?.columnId == columnId ? null : query.sort,
      filters: {
        for (final entry in query.filters.entries)
          if (entry.key != columnId) entry.key: entry.value,
      },
    ),
    hiddenColumnIds: hiddenColumnIds.where((id) => id != columnId),
    groupBy: groupBy == columnId ? null : groupBy,
  );

  /// For a column whose type became [type]: its filter goes away if it does not
  /// apply to that type.
  ViewSpec withFilterFitting(ColumnId columnId, ColumnType type) {
    final filter = query.filters[columnId];
    if (filter == null || filter.fits(type)) return this;
    return copyWith(
      query: RowQuery(
        sort: query.sort,
        filters: {
          for (final entry in query.filters.entries)
            if (entry.key != columnId) entry.key: entry.value,
        },
      ),
    );
  }

  /// For a deleted category: the filter of [columnId] no longer cites it, and
  /// goes away with the last category it cited.
  ViewSpec withoutCategory(ColumnId columnId, String category) {
    final filter = query.filters[columnId];
    if (filter is! CategoryAnyOf || !filter.categories.contains(category)) {
      return this;
    }
    final remaining = filter.categories.where((other) => other != category);
    return copyWith(
      query: RowQuery(
        sort: query.sort,
        filters: {
          for (final entry in query.filters.entries)
            if (entry.key != columnId)
              entry.key: entry.value
            else if (remaining.isNotEmpty)
              columnId: CategoryAnyOf(remaining),
        },
      ),
    );
  }

  /// For a Quantity column whose values were converted from [from] to [to]:
  /// the bounds of its filter are converted too, and keep the same rows.
  ViewSpec withQuantityFilterConverted(
    ColumnId columnId,
    QuantityUnit from,
    QuantityUnit to,
  ) {
    final filter = query.filters[columnId];
    if (filter is! NumberRange || from == to || !from.convertsTo(to)) {
      return this;
    }
    return copyWith(
      query: RowQuery(
        sort: query.sort,
        filters: {
          ...query.filters,
          columnId: NumberRange(
            min: filter.min == null ? null : from.convert(filter.min!, to),
            max: filter.max == null ? null : from.convert(filter.max!, to),
          ),
        },
      ),
    );
  }

  /// For a renamed category: the filter of [columnId] cites it by [newName].
  ViewSpec withRenamedCategory(
    ColumnId columnId,
    String category,
    String newName,
  ) {
    final filter = query.filters[columnId];
    if (filter is! CategoryAnyOf || !filter.categories.contains(category)) {
      return this;
    }
    return copyWith(
      query: RowQuery(
        sort: query.sort,
        filters: {
          ...query.filters,
          columnId: CategoryAnyOf([
            for (final other in filter.categories)
              other == category ? newName : other,
          ]),
        },
      ),
    );
  }

  /// Comparable form: two views that display the same thing are equal, even if
  /// one of them keeps an inactive filter.
  ViewSpec get normalized => ViewSpec(
    layout: layout,
    query: RowQuery(sort: query.sort, filters: query.activeFilters),
    hiddenColumnIds: hiddenColumnIds,
    groupBy: groupBy,
  );

  @override
  bool operator ==(Object other) =>
      other is ViewSpec &&
      other.layout == layout &&
      other.query == query &&
      other.groupBy == groupBy &&
      const SetEquality<ColumnId>().equals(
        other.hiddenColumnIds,
        hiddenColumnIds,
      );

  @override
  int get hashCode => Object.hash(
    layout,
    query,
    groupBy,
    const SetEquality<ColumnId>().hash(hiddenColumnIds),
  );
}

@immutable
final class SavedView {
  const SavedView({
    required this.id,
    required this.sheetId,
    required this.name,
    required this.position,
    required this.spec,
    this.isDefault = false,
  });

  final ViewId id;
  final SheetId sheetId;
  final String name;
  final int position;
  final ViewSpec spec;

  /// The sheet opens on this view. At most one view of a sheet is the default;
  /// without one, the sheet opens on the full view.
  final bool isDefault;

  SavedView copyWith({
    String? name,
    int? position,
    ViewSpec? spec,
    bool? isDefault,
  }) => SavedView(
    id: id,
    sheetId: sheetId,
    name: name ?? this.name,
    position: position ?? this.position,
    spec: spec ?? this.spec,
    isDefault: isDefault ?? this.isDefault,
  );

  @override
  bool operator ==(Object other) =>
      other is SavedView &&
      other.id == id &&
      other.sheetId == sheetId &&
      other.name == name &&
      other.position == position &&
      other.spec == spec &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(id, sheetId, name, position, spec, isDefault);
}

/// The view a sheet opens on: its default view among [savedViews], or the full
/// view.
ViewSpec openingViewSpec(Iterable<SavedView> savedViews) {
  for (final view in savedViews) {
    if (view.isDefault) return view.spec;
  }
  return ViewSpec.full;
}
