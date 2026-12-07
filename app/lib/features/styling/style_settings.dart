import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../grid/column_type_ui.dart';

/// The style of a column, or of one of its cells, and the settings that make
/// sense for it. They only depend on the type its values are displayed as: a
/// Formula column offers exactly those of a column of the type of its result.
/// The style bar and the Format menu both read them.
final class StyleSettings {
  const StyleSettings._(this.displayedType, this.style);

  /// For the cell of [row] in [column], or the whole column without [row].
  factory StyleSettings.watch(WidgetRef ref, ColumnDef column, SheetRow? row) {
    final displayedType = watchedDisplayedColumnType(ref, column);
    return StyleSettings._(
      displayedType,
      resolveStyle(column, row, displayedType),
    );
  }

  final ColumnType displayedType;
  final ResolvedStyle style;

  bool get choosesPercentDisplay => displayedType == ColumnType.percent;

  bool get choosesBoolDisplay => displayedType == ColumnType.boolean;

  bool get choosesDurationParts => displayedType == ColumnType.duration;

  /// The currency and the number formats.
  bool get choosesNumberFormat => displayedType == ColumnType.number;

  bool get choosesDecimals =>
      displayedType == ColumnType.number ||
      displayedType == ColumnType.percent ||
      displayedType == ColumnType.quantity;

  /// Font, size, bold, italic, underline and color: a checkbox or a switch
  /// has no text.
  bool get choosesTextStyle =>
      displayedType.hasTextStyle ||
      (choosesBoolDisplay && style.boolDisplay == BoolDisplay.text);

  bool get choosesWrap =>
      displayedType == ColumnType.text ||
      displayedType == ColumnType.event ||
      displayedType == ColumnType.multiCategory ||
      displayedType == ColumnType.reference;
}
