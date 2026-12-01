import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/name_field.dart';
import '../../shared/providers.dart';
import '../grid/column_type_ui.dart';
import 'schema_column_type_dialog.dart';
import 'schema_links.dart';
import 'schema_model.dart';

const _tableNameStyle = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: AppColors.text,
);

const _attributeStyle = TextStyle(fontSize: 13, color: AppColors.text);

const _typeStyle = TextStyle(fontSize: 13, color: AppColors.textMuted);

/// The padding of the type, which is a button, makes the space after it.
const String _betweenNameAndType = ' :';

/// A UML class: the name of the sheet, then one attribute per column, written
/// "name : type".
///
/// The names are typed over right where they are; the diagram decides when,
/// since it tells a double-click from the start of a drag. A click on a type
/// opens the choice of types.
class SchemaTableBox extends ConsumerWidget {
  const SchemaTableBox({
    super.key,
    required this.schema,
    required this.table,
    required this.renamesSheet,
    required this.renamedColumnId,
    required this.onSheetNameTap,
    required this.onColumnNameTap,
    required this.onRenamingDone,
  });

  final WorkbookSchema schema;
  final SchemaTable table;

  /// Whether the name of the sheet is being typed.
  final bool renamesSheet;

  /// The column whose name is being typed, when it is one of this table.
  final ColumnId? renamedColumnId;

  final VoidCallback onSheetNameTap;
  final void Function(ColumnDef column) onColumnNameTap;

  /// The name was saved or given up.
  final VoidCallback onRenamingDone;

  /// Wide enough for its longest line, within limits; a longer line is cut.
  static Size sizeOf(
    BuildContext context,
    WorkbookSchema schema,
    SchemaTable table,
  ) {
    final defaultStyle = DefaultTextStyle.of(context).style;
    double widthOf(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: defaultStyle.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    // The three pieces of an attribute are laid out one after the other: a
    // point of slack keeps the last one from being cut by a rounding.
    const slack = 1.0;
    var width = widthOf(table.sheet.name, _tableNameStyle);
    for (final column in table.columns) {
      width = math.max(
        width,
        SchemaTableMetrics.iconSize +
            SchemaTableMetrics.spaceAfterIcon +
            widthOf(column.label, _attributeStyle) +
            widthOf(_betweenNameAndType, _typeStyle) +
            widthOf(schema.typeLabel(column), _typeStyle) +
            2 * SchemaTableMetrics.typePadding +
            slack,
      );
    }
    return Size(
      (width + 2 * SchemaTableMetrics.sidePadding)
          .clamp(
            SchemaTableMetrics.narrowestWidth,
            SchemaTableMetrics.widestWidth,
          )
          .ceilToDouble(),
      SchemaTableMetrics.heightFor(table.columns.length),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.read(workbookServiceProvider);
    return Semantics(
      container: true,
      label: 'Table ${table.sheet.name}',
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          boxShadow: AppShadows.card,
        ),
        // Drawn on top, so that the frame takes no room from the lines.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.headerLine),
        ),
        // The types are buttons, which need a Material to show the hover.
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: SchemaTableMetrics.nameHeight,
                color: AppColors.accentTint8,
                alignment: Alignment.centerLeft,
                // The text of the field starts where the name was.
                padding: EdgeInsets.symmetric(
                  horizontal: renamesSheet
                      ? SchemaTableMetrics.sidePadding - NameField.margin
                      : SchemaTableMetrics.sidePadding,
                ),
                child: renamesSheet
                    ? LayoutBuilder(
                        builder: (context, room) => NameBox(
                          name: table.sheet.name,
                          semanticLabel: 'Nom de la feuille',
                          style: _tableNameStyle,
                          height: 26,
                          maxWidth: room.maxWidth,
                          // An empty name is rejected: the sheet keeps its
                          // own.
                          onSave: (name) =>
                              service.renameSheet(table.sheet, name),
                          onDone: onRenamingDone,
                        ),
                      )
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onSheetNameTap,
                        child: Text(
                          table.sheet.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _tableNameStyle,
                        ),
                      ),
              ),
              const SizedBox(
                height: SchemaTableMetrics.lineUnderName,
                child: ColoredBox(color: AppColors.headerLine),
              ),
              const SizedBox(height: SchemaTableMetrics.spaceAboveAttributes),
              for (final column in table.columns)
                _Attribute(
                  column: column,
                  typeLabel: schema.typeLabel(column),
                  isRenamed: column.id == renamedColumnId,
                  onNameTap: () => onColumnNameTap(column),
                  // An empty name gives the column its letter back.
                  onRename: (name) => service.renameColumn(column, name),
                  onRenamingDone: onRenamingDone,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Attribute extends StatelessWidget {
  const _Attribute({
    required this.column,
    required this.typeLabel,
    required this.isRenamed,
    required this.onNameTap,
    required this.onRename,
    required this.onRenamingDone,
  });

  final ColumnDef column;
  final String typeLabel;
  final bool isRenamed;
  final VoidCallback onNameTap;
  final Future<void> Function(String name) onRename;
  final VoidCallback onRenamingDone;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SchemaTableMetrics.attributeHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SchemaTableMetrics.sidePadding,
        ),
        child: Row(
          children: [
            AppIcon(
              column.type.icon,
              size: SchemaTableMetrics.iconSize,
              color: AppColors.textMuted,
            ),
            if (isRenamed)
              // The field takes the rest of the line, type included, and its
              // text starts where the name was.
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: SchemaTableMetrics.spaceAfterIcon - NameField.margin,
                  ),
                  child: LayoutBuilder(
                    builder: (context, room) => Align(
                      alignment: Alignment.centerLeft,
                      child: NameBox(
                        name: column.name,
                        semanticLabel: 'Nom de la colonne ${column.letter}',
                        hint: column.letter,
                        style: _attributeStyle,
                        height: 22,
                        maxWidth: room.maxWidth,
                        onSave: onRename,
                        onDone: onRenamingDone,
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              const SizedBox(width: SchemaTableMetrics.spaceAfterIcon),
              Flexible(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onNameTap,
                  child: Text(
                    column.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _attributeStyle,
                  ),
                ),
              ),
              const Text(_betweenNameAndType, style: _typeStyle),
              // The type takes the room it needs, within a limit, and the
              // name what is left: two flexible pieces would each be cut at
              // half of the line, even when both fit.
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: SchemaTableMetrics.widestType,
                ),
                child: Tooltip(
                  message: 'Changer le type de la colonne ${column.label}',
                  child: AppInkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => showColumnTypeDialog(context, column),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SchemaTableMetrics.typePadding,
                        vertical: 2,
                      ),
                      child: Text(
                        typeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _typeStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
