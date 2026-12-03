import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';

/// How the model names a column type.
String columnTypeName(ColumnType type) => switch (type) {
  ColumnType.text => 'text',
  ColumnType.number => 'number',
  ColumnType.percent => 'percent',
  ColumnType.quantity => 'quantity',
  ColumnType.date => 'date',
  ColumnType.duration => 'duration',
  ColumnType.singleCategory => 'single_category',
  ColumnType.multiCategory => 'multi_category',
  ColumnType.boolean => 'boolean',
  ColumnType.reference => 'reference',
  ColumnType.formula => 'formula',
};

Map<String, Object?> columnTypeProperty(String description) =>
    ToolSchema.string(
      description,
      oneOf: [for (final type in ColumnType.values) columnTypeName(type)],
    );

ColumnType columnTypeNamed(String name) {
  for (final type in ColumnType.values) {
    if (columnTypeName(type) == name) return type;
  }
  throw ToolRejection(
    '"$name" is not a column type. Use one of: '
    '${ColumnType.values.map(columnTypeName).join(', ')}.',
  );
}
