import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/name_field.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../grid/column_type_ui.dart';
import 'column_menu.dart';

/// The colored box at the start of the edit bar: "Budget:1" for a cell,
/// "Budget" for the whole column. Pressing it renames the column in place. An
/// empty name restores its letter.
///
/// Must be keyed by column, so that changing column closes the field.
class ColumnNameButton extends ConsumerStatefulWidget {
  const ColumnNameButton({
    super.key,
    required this.column,
    this.row,
    this.maxWidth = 240,
  });

  final ColumnDef column;

  /// Row number of the cell; `null` for the whole column.
  final int? row;
  final double maxWidth;

  @override
  ConsumerState<ColumnNameButton> createState() => _ColumnNameButtonState();
}

class _ColumnNameButtonState extends ConsumerState<ColumnNameButton> {
  static const double _padding = 10;

  bool _renaming = false;

  @override
  Widget build(BuildContext context) {
    final column = widget.column;
    final row = widget.row;
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: _renaming ? AppColors.text : AppColors.accent,
    );
    if (_renaming) {
      return Padding(
        // The name does not move when it turns into an input field.
        padding: const EdgeInsets.only(left: _padding - NameField.margin),
        child: NameBox(
          name: column.name,
          semanticLabel: 'Nom de la colonne ${column.letter}',
          hint: column.letter,
          style: style,
          height: AppSizes.control,
          maxWidth: widget.maxWidth - (_padding - NameField.margin),
          onSave: (name) =>
              ref.read(workbookServiceProvider).renameColumn(column, name),
          onDone: () {
            if (mounted) setState(() => _renaming = false);
          },
        ),
      );
    }
    // Pressing here does not take the cursor away from the cell before the
    // field takes it, so that the field can give it back.
    return TextFieldTapRegion(
      child: Tooltip(
        message: 'Renommer la colonne',
        child: Semantics(
          button: true,
          label: 'Renommer la colonne',
          child: Material(
            color: AppColors.accentTint,
            borderRadius: BorderRadius.circular(6),
            child: AppInkWell(
              onTap: () => setState(() => _renaming = true),
              borderRadius: BorderRadius.circular(6),
              hoverColor: AppColors.hoverOnTint,
              child: Container(
                height: AppSizes.control,
                constraints: BoxConstraints(
                  minWidth: 56,
                  maxWidth: widget.maxWidth,
                ),
                padding: const EdgeInsets.symmetric(horizontal: _padding),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        row == null ? columnTitle(column) : column.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    // A name that is too long is clipped, but not the row
                    // number.
                    if (row != null) Text(':$row', style: style),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ColumnTypeButton extends ConsumerWidget {
  const ColumnTypeButton({
    super.key,
    required this.column,
    this.before,
    this.after,
  });

  final ColumnDef column;

  /// See [ColumnTypeList].
  final Future<void> Function()? before;
  final VoidCallback? after;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Popover(
    width: 288,
    anchorBuilder: (context, toggle, _) => DropButton(
      tooltip: 'Changer le type de la colonne',
      icon: column.type.icon,
      label: watchedColumnTypeLabel(ref, column),
      color: AppColors.textMuted,
      onPressed: toggle,
    ),
    panelBuilder: (context, close) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Type de la colonne'),
        ColumnTypeList(
          columns: [column],
          close: close,
          before: before,
          after: after,
        ),
      ],
    ),
  );
}
