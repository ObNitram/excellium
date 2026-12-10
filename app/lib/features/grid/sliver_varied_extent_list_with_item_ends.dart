import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A [SliverVariedExtentList] that is told where each item ends.
///
/// [SliverVariedExtentList] finds where an item lies by adding up the extents
/// of all the items before it, for each item it lays out, at each layout: in
/// the middle of 100,000 rows, every frame of a scroll added up two million
/// extents.
class SliverVariedExtentListWithItemEnds extends SliverVariedExtentList {
  SliverVariedExtentListWithItemEnds.builder({
    super.key,
    required super.itemBuilder,
    required super.itemExtentBuilder,
    required this.itemEnds,
    super.findChildIndexCallback,
    super.itemCount,
  }) : super.builder();

  /// For each item, the sum of its extent and of those of the items before
  /// it, added up in that order.
  final List<double> itemEnds;

  @override
  RenderSliverVariedExtentList createRenderObject(BuildContext context) =>
      RenderSliverVariedExtentListWithItemEnds(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: itemExtentBuilder,
        itemEnds: itemEnds,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderSliverVariedExtentListWithItemEnds renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.itemEnds = itemEnds;
  }
}

class RenderSliverVariedExtentListWithItemEnds
    extends RenderSliverVariedExtentList {
  RenderSliverVariedExtentListWithItemEnds({
    required super.childManager,
    required super.itemExtentBuilder,
    required this._itemEnds,
  });

  List<double> _itemEnds;
  set itemEnds(List<double> value) {
    if (identical(value, _itemEnds)) return;
    _itemEnds = value;
    markNeedsLayout();
  }

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      index <= 0 || _itemEnds.isEmpty
      ? 0
      : _itemEnds[math.min(index, _itemEnds.length) - 1];

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _indexOfItemAt(scrollOffset);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _indexOfItemAt(scrollOffset);

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => indexToLayoutOffset(itemExtent, _itemEnds.length);

  /// The extent of the whole list is known: no need to guess it from the items
  /// laid out.
  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => indexToLayoutOffset(-1, _itemEnds.length);

  /// As [SliverVariedExtentList] answers: the item before when [scrollOffset]
  /// falls right between two items, the last item beyond the end of the list.
  int _indexOfItemAt(double scrollOffset) {
    var firstThatEndsAtOrAfter = 0;
    var end = _itemEnds.length;
    while (firstThatEndsAtOrAfter < end) {
      final middle = (firstThatEndsAtOrAfter + end) >> 1;
      if (_itemEnds[middle] < scrollOffset) {
        firstThatEndsAtOrAfter = middle + 1;
      } else {
        end = middle;
      }
    }
    return math.min(firstThatEndsAtOrAfter, math.max(0, _itemEnds.length - 1));
  }
}
