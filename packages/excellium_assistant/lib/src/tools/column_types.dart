import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';

/// How the model names a column type.
String columnTypeName(ColumnType type) => switch (type) {
  ColumnType.text => 'text',
  ColumnType.number => 'number',
  ColumnType.percent => 'percent',
  ColumnType.date => 'date',
  ColumnType.duration => 'duration',
  ColumnType.singleCategory => 'single_category',
  ColumnType.multiCategory => 'multi_category',
  ColumnType.boolean => 'boolean',
  ColumnType.reference => 'reference',
  ColumnType.formula => 'formula',
};

/// A Reference or Formula column is useless until it is configured (a linked
/// sheet, a formula), which no tool does yet: the model cannot create one.
const List<ColumnType> columnTypesTheModelCanChoose = [
  ColumnType.text,
  ColumnType.number,
  ColumnType.percent,
  ColumnType.date,
  ColumnType.duration,
  ColumnType.singleCategory,
  ColumnType.multiCategory,
  ColumnType.boolean,
];

Map<String, Object?> columnTypeProperty(String description) =>
    ToolSchema.string(
      description,
      oneOf: [
        for (final type in columnTypesTheModelCanChoose) columnTypeName(type),
      ],
    );

ColumnType columnTypeTheModelChose(String name) {
  for (final type in columnTypesTheModelCanChoose) {
    if (columnTypeName(type) == name) return type;
  }
  throw ToolRejection(
    '"$name" is not a column type this tool can set. Use one of: '
    '${columnTypesTheModelCanChoose.map(columnTypeName).join(', ')}.',
  );
}
