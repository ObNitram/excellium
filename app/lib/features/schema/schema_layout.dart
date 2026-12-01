import 'dart:math' as math;
import 'dart:ui';

import 'package:excellium_core/excellium_core.dart';

import 'schema_model.dart';

/// Where the tables of the diagram go.
final class SchemaLayout {
  const SchemaLayout({required this.tables, required this.size});

  static const empty = SchemaLayout(tables: {}, size: Size.zero);

  /// The frame of each table.
  final Map<SheetId, Rect> tables;

  /// Of the whole diagram, margins included.
  final Size size;
}

abstract final class SchemaSpacing {
  /// Around the diagram.
  static const double margin = 48;

  /// Between two tables one above the other.
  static const double betweenRows = 28;

  /// Between two columns of linked tables: the room where their links run.
  static const double betweenColumns = 112;

  /// Between two groups of tables that have no link with each other.
  static const double betweenGroups = 64;

  /// Past this width, the next group of tables starts a new line.
  static const double widestLine = 1500;
}

/// Lays the tables out from left to right, following their links: a table is
/// placed to the left of the tables it refers to. Tables linked together form
/// a group; the groups follow each other in tab order and wrap like words.
///
/// [tableSizes] must hold every table of [schema].
SchemaLayout layOutSchema(
  WorkbookSchema schema,
  Map<SheetId, Size> tableSizes,
) {
  if (schema.tables.isEmpty) return SchemaLayout.empty;
  final tabOrder = {
    for (final (index, table) in schema.tables.indexed) table.sheet.id: index,
  };
  final referredTo = <SheetId, Set<SheetId>>{};
  final referringTo = <SheetId, Set<SheetId>>{};
  for (final link in schema.links) {
    referredTo.putIfAbsent(link.from, () => {}).add(link.to);
    referringTo.putIfAbsent(link.to, () => {}).add(link.from);
  }

  final frames = <SheetId, Rect>{};
  var lineLeft = SchemaSpacing.margin;
  var lineTop = SchemaSpacing.margin;
  var lineHeight = 0.0;
  var diagramRight = 0.0;
  for (final group in _groupsOfLinkedTables(
    tabOrder,
    referredTo,
    referringTo,
  )) {
    final placed = _layOutGroup(group, tabOrder, referringTo, tableSizes);
    final startsNewLine =
        lineLeft > SchemaSpacing.margin &&
        lineLeft + placed.size.width > SchemaSpacing.widestLine;
    if (startsNewLine) {
      lineLeft = SchemaSpacing.margin;
      lineTop += lineHeight + SchemaSpacing.betweenGroups;
      lineHeight = 0;
    }
    for (final MapEntry(key: sheetId, value: frame) in placed.tables.entries) {
      frames[sheetId] = frame.shift(Offset(lineLeft, lineTop));
    }
    diagramRight = math.max(diagramRight, lineLeft + placed.size.width);
    lineLeft += placed.size.width + SchemaSpacing.betweenGroups;
    lineHeight = math.max(lineHeight, placed.size.height);
  }
  return SchemaLayout(
    tables: frames,
    size: Size(
      diagramRight + SchemaSpacing.margin,
      lineTop + lineHeight + SchemaSpacing.margin,
    ),
  );
}

/// Each group is in tab order, and so are the groups, by their first table.
List<List<SheetId>> _groupsOfLinkedTables(
  Map<SheetId, int> tabOrder,
  Map<SheetId, Set<SheetId>> referredTo,
  Map<SheetId, Set<SheetId>> referringTo,
) {
  final groups = <List<SheetId>>[];
  final grouped = <SheetId>{};
  for (final first in tabOrder.keys) {
    if (!grouped.add(first)) continue;
    final group = [first];
    for (var index = 0; index < group.length; index++) {
      final neighbors = {
        ...?referredTo[group[index]],
        ...?referringTo[group[index]],
      };
      for (final neighbor in neighbors) {
        if (grouped.add(neighbor)) group.add(neighbor);
      }
    }
    groups.add(group..sort((a, b) => tabOrder[a]!.compareTo(tabOrder[b]!)));
  }
  return groups;
}

/// Places the tables of one group in columns, from the origin.
SchemaLayout _layOutGroup(
  List<SheetId> group,
  Map<SheetId, int> tabOrder,
  Map<SheetId, Set<SheetId>> referringTo,
  Map<SheetId, Size> tableSizes,
) {
  // The column of a table is the length of the longest chain of links that
  // leads to it. Tables that refer to each other in a loop would chase one
  // another forever: a table met again along its own chain counts for nothing.
  final columnOf = <SheetId, int>{};
  final onTheChain = <SheetId>{};
  int column(SheetId sheetId) {
    final known = columnOf[sheetId];
    if (known != null) return known;
    if (!onTheChain.add(sheetId)) return -1;
    var result = 0;
    for (final referrer in referringTo[sheetId] ?? const <SheetId>{}) {
      result = math.max(result, column(referrer) + 1);
    }
    onTheChain.remove(sheetId);
    return columnOf[sheetId] = result;
  }

  final columns = <int, List<SheetId>>{};
  for (final sheetId in group) {
    columns.putIfAbsent(column(sheetId), () => []).add(sheetId);
  }

  // Within a column, a table goes next to those that refer to it, which keeps
  // links from crossing more than they have to.
  final rowOf = <SheetId, int>{};
  final columnNumbers = columns.keys.toList()..sort();
  for (final number in columnNumbers) {
    final tables = columns[number]!;
    // Never empty: a table is in a column past the first because one of its
    // referrers is in the column just before, which is already placed.
    double averageRowOfReferrers(SheetId sheetId) {
      final rows = [
        for (final referrer in referringTo[sheetId] ?? const <SheetId>{})
          ?rowOf[referrer],
      ];
      return rows.reduce((a, b) => a + b) / rows.length;
    }

    if (number > columnNumbers.first) {
      final order = {
        for (final sheetId in tables) sheetId: averageRowOfReferrers(sheetId),
      };
      tables.sort((a, b) {
        final byReferrers = order[a]!.compareTo(order[b]!);
        return byReferrers != 0
            ? byReferrers
            : tabOrder[a]!.compareTo(tabOrder[b]!);
      });
    }
    for (final (row, sheetId) in tables.indexed) {
      rowOf[sheetId] = row;
    }
  }

  double heightOf(List<SheetId> tables) =>
      tables.fold(0.0, (height, id) => height + tableSizes[id]!.height) +
      SchemaSpacing.betweenRows * (tables.length - 1);
  final groupHeight = columns.values.map(heightOf).reduce(math.max);

  final frames = <SheetId, Rect>{};
  var left = 0.0;
  for (final number in columnNumbers) {
    final tables = columns[number]!;
    final width = tables
        .map((sheetId) => tableSizes[sheetId]!.width)
        .reduce(math.max);
    // A shorter column is centered next to the taller ones.
    var top = (groupHeight - heightOf(tables)) / 2;
    for (final sheetId in tables) {
      final size = tableSizes[sheetId]!;
      frames[sheetId] = Offset(left, top) & size;
      top += size.height + SchemaSpacing.betweenRows;
    }
    left += width + SchemaSpacing.betweenColumns;
  }
  return SchemaLayout(
    tables: frames,
    size: Size(left - SchemaSpacing.betweenColumns, groupHeight),
  );
}
