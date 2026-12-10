import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'cell_value.dart';
import 'column.dart';
import 'ids.dart';

@immutable
final class SortSpec {
  const SortSpec(this.columnId, {this.ascending = true});

  final ColumnId columnId;
  final bool ascending;

  @override
  bool operator ==(Object other) =>
      other is SortSpec &&
      other.columnId == columnId &&
      other.ascending == ascending;

  @override
  int get hashCode => Object.hash(columnId, ascending);
}

/// Each criterion only applies to some column types.
@immutable
sealed class FilterSpec {
  const FilterSpec();

  /// An inactive filter hides no row.
  bool get isActive;

  /// Whether this criterion applies to a column of [type].
  bool fits(ColumnType type) => switch (this) {
    TextContains() => type == ColumnType.text,
    NumberRange() =>
      type == ColumnType.number ||
          type == ColumnType.percent ||
          type == ColumnType.quantity ||
          type == ColumnType.formula,
    DateRange() => type == ColumnType.date || type == ColumnType.event,
    DurationRange() => type == ColumnType.duration,
    CategoryAnyOf() =>
      type == ColumnType.singleCategory || type == ColumnType.multiCategory,
    BoolIs() => type == ColumnType.boolean,
    ReferenceAnyOf() => type == ColumnType.reference,
  };
}

/// For Text columns. Case-insensitive.
final class TextContains extends FilterSpec {
  const TextContains(this.query);

  final String query;

  @override
  bool get isActive => query.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is TextContains && other.query == query;

  @override
  int get hashCode => Object.hash(TextContains, query);
}

/// For Number, Percent, Quantity and Formula columns. Bounds are inclusive.
final class NumberRange extends FilterSpec {
  const NumberRange({this.min, this.max});

  final double? min;
  final double? max;

  @override
  bool get isActive => min != null || max != null;

  @override
  bool operator ==(Object other) =>
      other is NumberRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(NumberRange, min, max);
}

/// For Date and Event columns. Bounds are inclusive; an event is kept if it
/// overlaps the range, even partly.
final class DateRange extends FilterSpec {
  const DateRange({this.from, this.to});

  final DateValue? from;
  final DateValue? to;

  @override
  bool get isActive => from != null || to != null;

  @override
  bool operator ==(Object other) =>
      other is DateRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(DateRange, from, to);
}

/// For Duration columns. Bounds are inclusive.
final class DurationRange extends FilterSpec {
  const DurationRange({this.min, this.max});

  final Duration? min;
  final Duration? max;

  @override
  bool get isActive => min != null || max != null;

  @override
  bool operator ==(Object other) =>
      other is DurationRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(DurationRange, min, max);
}

/// For Category columns.
final class CategoryAnyOf extends FilterSpec {
  CategoryAnyOf(Iterable<String> categoryIds)
    : categoryIds = Set.unmodifiable(categoryIds);

  /// See [Category.id].
  final Set<String> categoryIds;

  @override
  bool get isActive => categoryIds.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is CategoryAnyOf &&
      const SetEquality<String>().equals(other.categoryIds, categoryIds);

  @override
  int get hashCode =>
      Object.hash(CategoryAnyOf, const SetEquality<String>().hash(categoryIds));
}

/// For Boolean columns. An empty cell counts as false.
final class BoolIs extends FilterSpec {
  // ignore: avoid_positional_boolean_parameters
  const BoolIs(this.value);

  final bool value;

  @override
  bool get isActive => true;

  @override
  bool operator ==(Object other) => other is BoolIs && other.value == value;

  @override
  int get hashCode => Object.hash(BoolIs, value);
}

/// For Reference columns.
final class ReferenceAnyOf extends FilterSpec {
  ReferenceAnyOf(Iterable<RowId> rowIds) : rowIds = Set.unmodifiable(rowIds);

  final Set<RowId> rowIds;

  @override
  bool get isActive => rowIds.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is ReferenceAnyOf &&
      const SetEquality<RowId>().equals(other.rowIds, rowIds);

  @override
  int get hashCode =>
      Object.hash(ReferenceAnyOf, const SetEquality<RowId>().hash(rowIds));
}

@immutable
final class RowQuery {
  RowQuery({this.sort, Map<ColumnId, FilterSpec> filters = const {}})
    : filters = Map.unmodifiable(filters);

  static final RowQuery none = RowQuery();

  final SortSpec? sort;
  final Map<ColumnId, FilterSpec> filters;

  Map<ColumnId, FilterSpec> get activeFilters => {
    for (final entry in filters.entries)
      if (entry.value.isActive) entry.key: entry.value,
  };

  bool get isEmpty => sort == null && activeFilters.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is RowQuery &&
      other.sort == sort &&
      const MapEquality<ColumnId, FilterSpec>().equals(other.filters, filters);

  @override
  int get hashCode => Object.hash(
    sort,
    const MapEquality<ColumnId, FilterSpec>().hash(filters),
  );
}
