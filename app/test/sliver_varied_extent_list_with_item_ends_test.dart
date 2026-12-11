import 'package:excellium_app/features/grid/sliver_varied_extent_list_with_item_ends.dart';
import 'package:flutter/rendering.dart' show SliverLayoutDimensions;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The list must lay out its items where [SliverVariedExtentList], which adds
/// up their extents itself, lays them out.
void main() {
  /// Varied, with one item far taller than the others.
  List<double> variedHeights(int count) => [
    for (var index = 0; index < count; index++)
      20.0 + (index * 7) % 23 + (index == 40 ? 150 : 0),
  ];

  List<double> endsOf(List<double> heights) {
    var end = 0.0;
    return [for (final height in heights) end += height];
  }

  Widget listOf(
    List<double> heights,
    ScrollController controller, {
    required bool withItemEnds,
  }) {
    Widget item(BuildContext context, int index) =>
        SizedBox(key: ValueKey(index));
    double extentOf(int index, SliverLayoutDimensions _) => heights[index];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: CustomScrollView(
        key: ValueKey(withItemEnds),
        controller: controller,
        slivers: [
          if (withItemEnds)
            SliverVariedExtentListWithItemEnds.builder(
              itemCount: heights.length,
              itemExtentBuilder: extentOf,
              itemEnds: endsOf(heights),
              itemBuilder: item,
            )
          else
            SliverVariedExtentList.builder(
              itemCount: heights.length,
              itemExtentBuilder: extentOf,
              itemBuilder: item,
            ),
        ],
      ),
    );
  }

  /// Each item laid out, by index, with its top in the viewport.
  Map<int, double> laidOutItems(WidgetTester tester) => {
    for (final element in find.byType(SizedBox).evaluate())
      (element.widget.key! as ValueKey<int>).value: tester
          .getTopLeft(find.byWidget(element.widget))
          .dy,
  };

  /// For each of [offsets]: the items laid out, then the scroll extent.
  Future<List<Object>> layoutsAt(
    WidgetTester tester,
    List<double> heights,
    List<double> offsets, {
    required bool withItemEnds,
  }) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      listOf(heights, controller, withItemEnds: withItemEnds),
    );
    final layouts = <Object>[];
    for (final offset in offsets) {
      controller.jumpTo(offset);
      await tester.pump();
      layouts.add(laidOutItems(tester));
    }
    layouts.add(controller.position.maxScrollExtent);
    return layouts;
  }

  testWidgets('les éléments sont placés comme les place la liste qui '
      'additionne leurs hauteurs, où que l\'on soit', (tester) async {
    final heights = variedHeights(200);
    final ends = endsOf(heights);
    final offsets = [
      0.0,
      57.5,
      // Right between two items, then just before.
      ends[9],
      ends[120] - 0.25,
      // Within the tall item.
      ends[39] + 75,
      ends.last - 600,
      // Past the end: the list stops at its last item.
      ends.last * 2,
    ];

    final withItemEnds = await layoutsAt(
      tester,
      heights,
      offsets,
      withItemEnds: true,
    );
    final adding = await layoutsAt(
      tester,
      heights,
      offsets,
      withItemEnds: false,
    );

    expect(withItemEnds, adding);
  });

  testWidgets('au milieu de 100 000 éléments, chacun est à sa place', (
    tester,
  ) async {
    final heights = variedHeights(100000);
    final ends = endsOf(heights);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(listOf(heights, controller, withItemEnds: true));

    controller.jumpTo(ends[49999]);
    await tester.pump();

    final items = laidOutItems(tester);
    expect(items[50000], 0);
    expect(items[50001], heights[50000]);
    expect(controller.position.maxScrollExtent, ends.last - 600);
  });

  testWidgets('une hauteur changée déplace les éléments qui suivent', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final heights = variedHeights(50);
    await tester.pumpWidget(listOf(heights, controller, withItemEnds: true));

    heights[2] += 100;
    await tester.pumpWidget(listOf(heights, controller, withItemEnds: true));

    final ends = endsOf(heights);
    final items = laidOutItems(tester);
    expect(items[3], ends[2]);
    expect(items[10], ends[9]);
    expect(controller.position.maxScrollExtent, ends.last - 600);
  });

  testWidgets('une liste vide ne défile pas', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(listOf(const [], controller, withItemEnds: true));

    expect(laidOutItems(tester), isEmpty);
    expect(controller.position.maxScrollExtent, 0);
  });
}
