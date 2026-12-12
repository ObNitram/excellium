import 'package:excellium_core/excellium_core.dart';
import 'package:meta/meta.dart';

/// What a participant selected in the sheet they look at, as the others see
/// it: their cursor (the active cell) and the cells, rows or columns around
/// it. Only what can be drawn on the grid of the others travels.
@immutable
sealed class SharedSelection {
  const SharedSelection();

  Map<String, Object?> toJson();

  /// `null` for a selection this version cannot draw.
  static SharedSelection? fromJson(Object? source) {
    if (source is! Map<String, Object?>) return null;
    return switch (source) {
      {'cell': final cell} => switch (_cellAt(cell)) {
        (:final rowId, :final columnId)? => SharedCell(rowId, columnId),
        null => null,
      },
      {'range': {'anchor': final anchor, 'extent': final extent}} => switch ((
        _cellAt(anchor),
        _cellAt(extent),
      )) {
        (final anchor?, final extent?) => SharedCellRange(anchor, extent),
        _ => null,
      },
      {'rows': final List<Object?> ids} => SharedRows({
        for (final id in ids.whereType<String>()) RowId(id),
      }),
      {'columns': final List<Object?> ids} => SharedColumns({
        for (final id in ids.whereType<String>()) ColumnId(id),
      }),
      _ => null,
    };
  }
}

typedef SharedCellAt = ({RowId rowId, ColumnId columnId});

SharedCellAt? _cellAt(Object? source) => switch (source) {
  {'row': final String row, 'column': final String column} => (
    rowId: RowId(row),
    columnId: ColumnId(column),
  ),
  _ => null,
};

Map<String, Object?> _cellJson(SharedCellAt cell) => {
  'row': cell.rowId.value,
  'column': cell.columnId.value,
};

final class SharedCell extends SharedSelection {
  const SharedCell(this.rowId, this.columnId);

  final RowId rowId;
  final ColumnId columnId;

  @override
  Map<String, Object?> toJson() => {
    'cell': _cellJson((rowId: rowId, columnId: columnId)),
  };

  @override
  bool operator ==(Object other) =>
      other is SharedCell && other.rowId == rowId && other.columnId == columnId;

  @override
  int get hashCode => Object.hash(SharedCell, rowId, columnId);
}

/// [anchor] is the active cell; the rectangle runs to [extent] in the display
/// order of whoever draws it.
final class SharedCellRange extends SharedSelection {
  const SharedCellRange(this.anchor, this.extent);

  final SharedCellAt anchor;
  final SharedCellAt extent;

  @override
  Map<String, Object?> toJson() => {
    'range': {'anchor': _cellJson(anchor), 'extent': _cellJson(extent)},
  };

  @override
  bool operator ==(Object other) =>
      other is SharedCellRange &&
      other.anchor == anchor &&
      other.extent == extent;

  @override
  int get hashCode => Object.hash(SharedCellRange, anchor, extent);
}

final class SharedRows extends SharedSelection {
  SharedRows(Iterable<RowId> rowIds) : rowIds = Set.unmodifiable(rowIds);

  final Set<RowId> rowIds;

  @override
  Map<String, Object?> toJson() => {
    'rows': [for (final id in rowIds) id.value],
  };

  @override
  bool operator ==(Object other) =>
      other is SharedRows &&
      other.rowIds.length == rowIds.length &&
      other.rowIds.containsAll(rowIds);

  @override
  int get hashCode => Object.hash(SharedRows, Object.hashAllUnordered(rowIds));
}

final class SharedColumns extends SharedSelection {
  SharedColumns(Iterable<ColumnId> columnIds)
    : columnIds = Set.unmodifiable(columnIds);

  final Set<ColumnId> columnIds;

  @override
  Map<String, Object?> toJson() => {
    'columns': [for (final id in columnIds) id.value],
  };

  @override
  bool operator ==(Object other) =>
      other is SharedColumns &&
      other.columnIds.length == columnIds.length &&
      other.columnIds.containsAll(columnIds);

  @override
  int get hashCode =>
      Object.hash(SharedColumns, Object.hashAllUnordered(columnIds));
}

/// Someone in the room, this device included.
@immutable
final class Participant {
  const Participant({
    required this.peerId,
    required this.name,
    required this.isHost,
    this.sheetId,
    this.selection,
  });

  /// Given by the relay: "p1", "p2"… in the order of arrival in the room.
  final String peerId;

  /// Empty until their first message.
  final String name;

  final bool isHost;

  /// The sheet they look at; `null` when unknown.
  final SheetId? sheetId;

  final SharedSelection? selection;

  /// Their rank of arrival in the room, which picks their color: two people
  /// in the room never have the same one, until the colors run out.
  int get arrivalNumber => int.tryParse(peerId.substring(1)) ?? 0;

  Participant copyWith({
    String? name,
    bool? isHost,
    SheetId? sheetId,
    SharedSelection? selection,
    bool clearPosition = false,
  }) => Participant(
    peerId: peerId,
    name: name ?? this.name,
    isHost: isHost ?? this.isHost,
    sheetId: clearPosition ? null : (sheetId ?? this.sheetId),
    selection: clearPosition ? null : (selection ?? this.selection),
  );

  @override
  bool operator ==(Object other) =>
      other is Participant &&
      other.peerId == peerId &&
      other.name == name &&
      other.isHost == isHost &&
      other.sheetId == sheetId &&
      other.selection == selection;

  @override
  int get hashCode => Object.hash(peerId, name, isHost, sheetId, selection);
}
