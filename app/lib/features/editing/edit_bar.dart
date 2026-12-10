import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/controls.dart';
import '../../shared/date_dropdown.dart';
import '../../shared/drag_data.dart';
import '../../shared/name_field.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/workbook_fields.dart';
import '../../shared/segmented.dart';
import '../columns/column_buttons.dart';
import '../columns/delete_category.dart';
import '../columns/quantity_unit_editor.dart';
import '../columns/rename_category.dart';
import '../constraints/column_constraints_button.dart';
import '../constraints/constraint_mark.dart';
import '../constraints/constraint_text.dart';
import '../grid/cell_range.dart';
import '../grid/grid_providers.dart';
import '../styling/pill_color_item.dart';
import 'calc_editor.dart';
import 'cell_input_error_text.dart';
import 'cell_entry.dart';
import 'event_editor.dart';
import 'reference_picker.dart';

/// Fills the selected cell with the editor suited to the type of its column.
///
/// For a type entered with the keyboard, its field shows the same input as that
/// of the cell (see [CellEntry]): the user types in either one.
class EditBar extends ConsumerStatefulWidget {
  const EditBar({super.key});

  @override
  ConsumerState<EditBar> createState() => _EditBarState();
}

class _EditBarState extends ConsumerState<EditBar> {
  final _categoryController = TextEditingController();
  final _focusNode = FocusNode();
  final _categoryFocus = FocusNode();
  late final CellEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = ref.read(cellEntryProvider.notifier);
    WorkbookFields.register(_focusNode, pending: () => _entry.pending);
    WorkbookFields.register(
      _categoryFocus,
      pending: () => _categoryController.text.isNotEmpty,
    );
  }

  @override
  void dispose() {
    WorkbookFields.unregister(_focusNode);
    WorkbookFields.unregister(_categoryFocus);
    _categoryController.dispose();
    _focusNode.dispose();
    _categoryFocus.dispose();
    super.dispose();
  }

  /// Gives the input to the editor of the selected cell, once the screen has
  /// been rebuilt for it: the field of the cell, or that of the bar if the cell
  /// is not on screen. The whole text is selected, so that typing replaces the
  /// value, as in a spreadsheet. A category or reference cell is searched in.
  ///
  /// A boolean has no input field: the cell keeps the keyboard, to move on from
  /// it. A category or reference cell out of sight: nothing happens. Formulas
  /// and calc cells have their own field, which follows [editRequestProvider]
  /// on its own.
  void _startEditing() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The field to target depends on the type of the column displayed now,
      // not on the fields that existed for the previous cell.
      switch (ref.read(selectedCellProvider)?.column.type) {
        case ColumnType.text:
        case ColumnType.number:
        case ColumnType.percent:
        case ColumnType.quantity:
        case ColumnType.date:
        case ColumnType.event:
        case ColumnType.duration:
          (_entry.cellField ?? _focusNode).requestFocus();
          _entry.selectAll();
        case ColumnType.singleCategory:
        case ColumnType.multiCategory:
          (_entry.cellField ?? _categoryFocus).requestFocus();
        case ColumnType.reference:
        case ColumnType.boolean:
          _entry.cellField?.requestFocus();
        case ColumnType.formula:
        case null:
          break;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(editRequestProvider, (_, _) => _startEditing());
    final error = ref.watch(cellEntryProvider);
    final cell = ref.watch(selectedCellProvider);
    final selection = ref.watch(selectionProvider);
    final column = ref.watch(selectedColumnProvider);
    final calcColumn = ref.watch(calcColumnProvider);
    final row = ref.watch(selectedRowProvider);
    final selectedRows = ref.watch(selectedWholeRowsProvider);
    final selectedColumns = ref.watch(selectedWholeColumnsProvider);
    final range = ref.watch(selectedCellRangeProvider);

    final Widget content;
    if (calcColumn != null && selection != null) {
      // A calc cell: at the bottom of the grid, or on a group row.
      final bottom = selection is CalcCellSelected;
      content = _Line(
        reference: bottom
            ? 'Calcul ${selection.index + 1} · ${calcColumn.label}'
            : 'Calcul de groupe · ${calcColumn.label}',
        icon: AppIcons.formula,
        type: bottom ? 'Case de calcul' : 'Opération de groupe',
        child: CalcEditor(column: calcColumn, selection: selection),
      );
    } else if (selection is ColumnSelected &&
        column != null &&
        column.type == ColumnType.formula) {
      // A Formula column has a single formula for all its rows.
      content = _Line(
        column: column,
        child: FormulaEditor(column: column),
      );
    } else if (selection is ColumnSelected && column != null) {
      content = _Line(
        column: column,
        child: const _SelectionHint(
          'Colonne entière sélectionnée : la barre de style règle toutes ses '
          'cellules. Ctrl+clic ou Maj+clic en sélectionne d\'autres.',
        ),
      );
    } else if (selection is ColumnsSelected && selectedColumns.length > 1) {
      content = _Line(
        reference: '${selectedColumns.length} colonnes',
        child: const _SelectionHint(
          'Colonnes entières sélectionnées : un clic droit sur l\'un de leurs '
          'en-têtes ouvre leur menu, pour les supprimer d\'un coup.',
        ),
      );
    } else if (selection is RowSelected && row != null) {
      content = _Line(
        reference: 'Ligne ${row.position + 1}',
        child: const _SelectionHint(
          'Ligne entière sélectionnée : un clic droit sur son numéro ouvre '
          'son menu. Ctrl+clic ou Maj+clic en sélectionne d\'autres.',
        ),
      );
    } else if (range != null) {
      content = _Line(
        reference: '${range.rows.length * range.columns.length} cellules',
        child: const _SelectionHint(
          'Cellules sélectionnées : Suppr les vide d\'un coup. Maj+clic '
          'étend la sélection jusqu\'à la cellule cliquée.',
        ),
      );
    } else if (selection is RowsSelected && selectedRows.length > 1) {
      content = _Line(
        reference: '${selectedRows.length} lignes',
        child: const _SelectionHint(
          'Lignes entières sélectionnées : un clic droit sur l\'un de leurs '
          'numéros ouvre leur menu, pour les supprimer d\'un coup.',
        ),
      );
    } else if (cell == null) {
      content = const Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Sélectionnez une cellule pour la modifier.',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Same height from one column type to another, so that the grid does
          // not move when changing cell. Only a long list of categories, which
          // wraps, makes the bar taller.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _editorHeight),
            child: _Line(
              column: cell.column,
              row: cell.row.position + 1,
              beforeType: () => _savePendingEntry(cell),
              // The input moves to the editor of the new type.
              afterType: ref.read(editRequestProvider.notifier).request,
              trailing: cell.column.type == ColumnType.formula
                  // A computed cell cannot be emptied.
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CellConstraintStatus(
                          row: cell.row,
                          column: cell.column,
                        ),
                        IconBtn(
                          tooltip: 'Vider la cellule',
                          icon: AppIcons.close,
                          onPressed: () => ref
                              .read(pendingSavesProvider.notifier)
                              .save(cell.row, {cell.column: null}),
                        ),
                      ],
                    ),
              child: _editor(cell, error),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      // Centred on the first line, 15.6 px high.
                      padding: EdgeInsets.only(top: 1),
                      child: AppIcon(
                        AppIcons.error,
                        size: 14,
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _refusalMessage(error, cell.column.quantityUnit),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.3,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return LinedBox(
      // + 1 for the border: the bar has the same height empty or filled. 32 px
      // of field, 8 px of padding above and below, 1 px of border.
      constraints: const BoxConstraints(minHeight: AppSizes.barHeight + 1),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: AppColors.surface,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      alignment: Alignment.centerLeft,
      child: content,
    );
  }

  static const double _editorHeight = 32;

  /// Saves what is being typed in [cell], as when leaving it: changing the type
  /// of the column would lose it. A rejected input is given up.
  Future<void> _savePendingEntry(SelectedCell cell) async {
    if (!_entry.pending || !typedInCell(cell.column.type)) return;
    final typed = _entry.controller.text;
    _entry.cancel();
    await ref
        .read(pendingSavesProvider.notifier)
        .enterText(cell.row, cell.column, typed);
  }

  Widget _editor(SelectedCell cell, CellEntryRefusal? error) {
    final pendingSaves = ref.read(pendingSavesProvider.notifier);
    final value = cell.row[cell.column.id];
    switch (cell.column.type) {
      case ColumnType.formula:
        return FormulaEditor(column: cell.column);

      case ColumnType.boolean:
        return Align(
          alignment: Alignment.centerLeft,
          child: Segmented<bool>(
            selected: value is BoolValue && value.value,
            onSelected: (next) =>
                pendingSaves.save(cell.row, {cell.column: BoolValue(next)}),
            padding: 14,
            minSegmentWidth: 64,
            options: const [
              (value: true, label: 'Vrai', icon: null),
              (value: false, label: 'Faux', icon: null),
            ],
          ),
        );

      case ColumnType.reference:
        return ReferencePicker(row: cell.row, column: cell.column);

      case ColumnType.singleCategory:
      case ColumnType.multiCategory:
        return _categories(cell, value);

      case ColumnType.number:
      case ColumnType.percent:
      case ColumnType.quantity:
        final number = value is NumberValue ? value.number : 0.0;
        return Row(
          children: [
            IconBtn(
              tooltip: 'Diminuer de 1',
              icon: AppIcons.minus,
              iconSize: 14,
              bordered: true,
              onPressed: () => pendingSaves.save(cell.row, {
                cell.column: NumberValue(number - 1),
              }),
            ),
            const SizedBox(width: 4),
            SizedBox(width: 180, child: _textField(cell, error)),
            if (cell.column.type == ColumnType.percent) ...[
              const SizedBox(width: 4),
              const Padding(
                padding: EdgeInsets.only(left: 2, right: 4),
                child: Text(
                  '%',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSubtle,
                  ),
                ),
              ),
            ],
            if (cell.column.type == ColumnType.quantity) ...[
              const SizedBox(width: 4),
              QuantityUnitButton(column: cell.column),
            ],
            const SizedBox(width: 4),
            IconBtn(
              tooltip: 'Augmenter de 1',
              icon: AppIcons.plus,
              iconSize: 14,
              bordered: true,
              onPressed: () => pendingSaves.save(cell.row, {
                cell.column: NumberValue(number + 1),
              }),
            ),
          ],
        );

      case ColumnType.date:
        return Row(
          children: [
            SizedBox(
              width: _dateFieldWidth,
              child: _textField(
                cell,
                error,
                // The calendar button is inside the field, like that of a
                // browser date field.
                suffix: DateDropdown(
                  value: value is DateValue ? value : null,
                  initial: _typedDate,
                  // The calendar is aligned on the left of the field, not on
                  // its button.
                  dx: _dateButtonWidth - _dateFieldWidth,
                  onChanged: (date) => _setDate(cell, date),
                  anchorBuilder: (context, toggle, _) => IconBtn(
                    tooltip: 'Choisir une date',
                    icon: AppIcons.calendar,
                    iconSize: 14,
                    size: 28,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, _editorHeight),
              ),
              onPressed: () => pendingSaves.save(cell.row, {
                cell.column: DateValue.fromDateTime(ref.read(clockProvider)()),
              }),
              child: const Text('Aujourd\'hui'),
            ),
          ],
        );

      case ColumnType.event:
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: _eventFieldWidth,
            child: _textField(
              cell,
              error,
              suffix: EventDropdown(
                value: value is EventValue ? value : null,
                // The panel is aligned on the left of the field, not on its
                // button.
                dx: _dateButtonWidth - _eventFieldWidth,
                onChanged: (event) => _setPickedValue(cell, event),
                anchorBuilder: (context, toggle, _) => IconBtn(
                  tooltip: 'Choisir les jours et les heures',
                  icon: AppIcons.calendar,
                  iconSize: 14,
                  size: 28,
                  onPressed: toggle,
                ),
              ),
            ),
          ),
        );

      case ColumnType.duration:
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(width: 180, child: _textField(cell, error)),
        );

      case ColumnType.text:
        return _textField(cell, error);
    }
  }

  /// The button lies inside the field, on its right.
  static const double _dateFieldWidth = 180;
  static const double _eventFieldWidth = 340;
  static const double _dateButtonWidth = 32;

  DateValue? _typedDate() =>
      switch (parseCellInput(ColumnType.date, _entry.controller.text)) {
        CellInputOk(value: final DateValue date) => date,
        _ => null,
      };

  /// The date picked in the calendar replaces what was being typed.
  Future<void> _setDate(SelectedCell cell, DateValue? date) =>
      _setPickedValue(cell, date);

  /// A value picked in a panel replaces what was being typed.
  Future<void> _setPickedValue(SelectedCell cell, CellValue? value) {
    _entry.cancel();
    return ref.read(pendingSavesProvider.notifier).save(cell.row, {
      cell.column: value,
    });
  }

  Widget _textField(
    SelectedCell cell,
    CellEntryRefusal? error, {
    Widget? suffix,
  }) {
    final type = cell.column.type;
    // A date is on the left of its button, as in a browser date field.
    final alignRight =
        type != ColumnType.date &&
        defaultAlignment(type) == TextAlignment.right;
    return SizedBox(
      height: _editorHeight,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _entry.cancel,
        },
        child: TextField(
          controller: _entry.controller,
          focusNode: _focusNode,
          style: const TextStyle(fontSize: 13),
          textAlignVertical: TextAlignVertical.center,
          textAlign: alignRight ? TextAlign.right : TextAlign.left,
          // Getting focus back, after a menu, leaves the cursor where it was.
          selectAllOnFocus: false,
          decoration: InputDecoration(
            hintText: _hint(type),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 6,
            ),
            enabledBorder: error == null
                ? null
                : fieldBorder(color: AppColors.danger),
            focusedBorder: error == null
                ? null
                : OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(
                      color: AppColors.danger,
                      width: 2,
                    ),
                  ),
            suffixIcon: suffix,
            suffixIconConstraints: const BoxConstraints(minWidth: 32),
          ),
          onSubmitted: (_) => _entry.submit(cell, _focusNode),
        ),
      ),
    );
  }

  Widget _categories(SelectedCell cell, CellValue? value) {
    final service = ref.read(workbookServiceProvider);
    final column = cell.column;
    final all = column.categories;
    final currentIds = value is CategoryValue
        ? value.categoryIds
        : const <String>[];

    Future<void> add() async {
      final name = _categoryController.text.trim();
      if (name.isEmpty) return;
      _categoryController.clear();
      if (column.categoryNamesOf(value).contains(name)) return;
      await ref
          .read(pendingSavesProvider.notifier)
          .toggleCellCategory(cell.row, column, name);
    }

    void move(String categoryId, int index) {
      final ordered = [for (final category in all) category.id]
        ..remove(categoryId);
      ordered.insert(index, categoryId);
      service.reorderCategories(column, ordered);
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (all.isEmpty)
          const Text(
            'Aucune catégorie dans cette colonne pour l\'instant.',
            style: AppText.help,
          ),
        for (final category in all)
          _CategoryToggle(
            key: Key('category-${category.name}'),
            column: column,
            category: category,
            categories: all,
            selected: currentIds.contains(category.id),
            onTap: () => ref
                .read(pendingSavesProvider.notifier)
                .toggleCellCategory(cell.row, column, category.name),
            onRename: (name) =>
                renameCategory(context, column, category.id, name),
            onMove: move,
            onDelete: () => deleteCategory(context, column, category),
          ),
        SizedBox(
          width: 170,
          height: 28,
          child: TextField(
            controller: _categoryController,
            focusNode: _categoryFocus,
            selectAllOnFocus: false,
            style: const TextStyle(fontSize: 13),
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: 'Nouvelle catégorie',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              enabledBorder: _pill(AppColors.fieldBorder),
              border: _pill(AppColors.fieldBorder),
              focusedBorder: _pill(AppColors.accent, width: 2),
            ),
            onSubmitted: (_) => add(),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.only(left: 8, right: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: add,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(AppIcons.plus, size: 14, color: AppColors.accent),
              SizedBox(width: 6),
              Text('Ajouter'),
            ],
          ),
        ),
      ],
    );
  }

  static OutlineInputBorder _pill(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  static String _hint(ColumnType type) => switch (type) {
    ColumnType.text => 'Saisir un texte',
    ColumnType.number || ColumnType.percent || ColumnType.quantity => '0',
    ColumnType.date => 'JJ/MM/AAAA',
    ColumnType.event => 'JJ/MM/AAAA – JJ/MM/AAAA, ou avec les heures',
    ColumnType.duration => '1 j 2 h 30 min',
    _ => '',
  };

  static String _refusalMessage(
    CellEntryRefusal refusal,
    QuantityUnit? quantityUnit,
  ) => switch (refusal) {
    UnreadableCellInput(:final error) => cellInputErrorText(
      error,
      quantityUnit,
    ),
    RefusedByConstraint(:final violation) => constraintRefusalText(violation),
  };
}

class _Reference extends StatelessWidget {
  const _Reference(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('edit-reference'),
      constraints: const BoxConstraints(minWidth: 56),
      height: 32,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.accentTint,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.accent,
        ),
      ),
    );
  }
}

/// Colored box, type, separator, editor and possible action on the right.
///
/// For a cell or a column, pressing the colored box renames the column and
/// pressing the type changes it. A calc cell displays [reference], [icon] and
/// [type], which cannot be changed here.
/// In place of an editor, when whole columns or rows are selected.
class _SelectionHint extends StatelessWidget {
  const _SelectionHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppColors.textSubtle,
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    this.column,
    this.row,
    this.beforeType,
    this.afterType,
    this.reference,
    this.icon,
    this.type,
    required this.child,
    this.trailing,
  });

  final ColumnDef? column;

  /// See [ColumnNameButton].
  final int? row;

  /// See [ColumnTypeButton].
  final Future<void> Function()? beforeType;
  final VoidCallback? afterType;
  final String? reference;
  final AppIconData? icon;
  final String? type;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final column = this.column;
    // A Formula column has no constraint: its values are computed.
    final showsConstraints = column?.type.acceptsConstraints ?? false;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          if (column != null) ...[
            KeyedSubtree(
              key: const Key('edit-reference'),
              child: ColumnNameButton(
                key: ValueKey(column.id),
                column: column,
                row: row,
                // In a narrow window, it leaves room for the editor, and for
                // the constraints button.
                maxWidth:
                    (box.maxWidth / 3.5 -
                            (showsConstraints ? AppSizes.control : 0))
                        .clamp(96, 240),
              ),
            ),
            // 8 px less than the intended gap: the button has its own padding.
            const SizedBox(width: 2),
            ConstrainedBox(
              // In a narrow window, the name of the linked sheet is cut
              // rather than the editor of references, which keeps a minimum
              // width.
              constraints: BoxConstraints(
                maxWidth: column.type == ColumnType.reference
                    ? (box.maxWidth / 4.5).clamp(120, 240)
                    : double.infinity,
              ),
              child: ColumnTypeButton(
                key: const Key('edit-type'),
                column: column,
                before: beforeType,
                after: afterType,
              ),
            ),
            if (showsConstraints) ColumnConstraintsButton(column: column),
            const SizedBox(width: 2),
          ] else ...[
            _Reference(reference!),
            const SizedBox(width: 10),
            if (icon case final icon?) ...[
              AppIcon(icon, size: 14, color: AppColors.textMuted),
              const SizedBox(width: 6),
            ],
            if (type case final type?) ...[
              Text(
                type,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(width: 10),
            ],
          ],
          const VSeparator(),
          const SizedBox(width: 10),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
          if (trailing case final action?) ...[
            const SizedBox(width: 10),
            action,
          ],
        ],
      ),
    );
  }
}

/// A click gives the category to the cell, or takes it away from it. The pill
/// is moved by dragging it onto another, and a right click opens its menu:
/// rename, move, delete.
class _CategoryToggle extends StatefulWidget {
  const _CategoryToggle({
    super.key,
    required this.column,
    required this.category,
    required this.categories,
    required this.selected,
    required this.onTap,
    required this.onRename,
    required this.onMove,
    required this.onDelete,
  });

  final ColumnDef column;
  final Category category;

  /// Every category of the column, in their order.
  final List<Category> categories;
  final bool selected;
  final VoidCallback onTap;

  /// See [NameBox.onSave].
  final Future<void> Function(String name) onRename;

  /// Moves a category of the column to [index], where it takes the place of
  /// the category found there.
  final void Function(String categoryId, int index) onMove;

  /// Removes the category from the column, not only from the cell.
  final VoidCallback onDelete;

  @override
  State<_CategoryToggle> createState() => _CategoryToggleState();
}

class _CategoryToggleState extends State<_CategoryToggle> {
  final _menu = PopoverController();
  bool _renaming = false;

  static const double _radius = 14;

  /// The spacing of the pills, in the middle of which the place of a drop is
  /// shown.
  static const double _gap = 6;

  int get _index => widget.categories.indexOf(widget.category);

  @override
  Widget build(BuildContext context) {
    final label = widget.category.name;
    if (_renaming) {
      return NameBox(
        name: label,
        semanticLabel: 'Nom de la catégorie',
        radius: _radius,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: AppColors.text,
        ),
        onSave: widget.onRename,
        onDone: () {
          if (mounted) setState(() => _renaming = false);
        },
      );
    }
    final index = _index;
    return DragTarget<CategoryDrag>(
      onWillAcceptWithDetails: (details) =>
          details.data.columnId == widget.column.id &&
          details.data.categoryId != widget.category.id,
      onAcceptWithDetails: (details) =>
          widget.onMove(details.data.categoryId, index),
      builder: (context, candidates, _) {
        final dropped = candidates.firstOrNull;
        // The dropped pill takes the place of this one: it lands after it when
        // it comes from before it.
        final landsAfter =
            dropped != null &&
            widget.categories.indexWhere(
                  (category) => category.id == dropped.categoryId,
                ) <
                index;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // The menu opens below the pill. Its button is nothing: the pill
            // lies above it, so that a click on the pill closes the menu like
            // a click anywhere else, as for a column header.
            Positioned.fill(
              child: Popover(
                controller: _menu,
                width: 240,
                anchorBuilder: (context, toggle, isOpen) =>
                    const SizedBox.expand(),
                panelBuilder: _menuPanel,
              ),
            ),
            Draggable<CategoryDrag>(
              data: CategoryDrag(widget.column.id, widget.category.id),
              feedback: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(_radius),
                child: _pill(floating: true),
              ),
              childWhenDragging: Opacity(
                opacity: 0.4,
                child: _pill(floating: false),
              ),
              child: _pill(floating: false),
            ),
            if (dropped != null)
              Positioned(
                top: 2,
                bottom: 2,
                left: landsAfter ? null : -(_gap + 2) / 2,
                right: landsAfter ? -(_gap + 2) / 2 : null,
                width: 2,
                child: const ColoredBox(color: AppColors.accent),
              ),
          ],
        );
      },
    );
  }

  /// The [floating] pill follows the pointer during a drag.
  Widget _pill({required bool floating}) {
    final selected = widget.selected;
    final pillColor = widget.column.pillColors[widget.category.id];
    final background = pillColor != null
        ? Color(pillColor)
        : (selected ? AppColors.accentTint : AppColors.surface);
    final color = pillColor != null
        ? textColorOn(background)
        : (selected ? AppColors.accent : AppColors.text);
    final content = Container(
      height: AppSizes.smallControl,
      padding: EdgeInsets.only(left: selected ? 8 : 12, right: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) ...[
            AppIcon(AppIcons.check, size: 14, color: color),
            const SizedBox(width: 6),
          ],
          Text(
            widget.category.name,
            style: TextStyle(
              fontSize: 13,
              color: color,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_radius),
          side: BorderSide(
            color: selected ? AppColors.accent : AppColors.fieldBorder,
          ),
        ),
        child: floating
            ? content
            : AppInkWell(
                onTap: widget.onTap,
                onSecondaryTap: _menu.toggle,
                borderRadius: BorderRadius.circular(_radius),
                child: content,
              ),
      ),
    );
  }

  Widget _menuPanel(BuildContext context, VoidCallback close) {
    final id = widget.category.id;
    final index = _index;
    final lastIndex = widget.categories.length - 1;
    VoidCallback closingFirst(VoidCallback action) => () {
      close();
      action();
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PanelItem(
          icon: AppIcons.rename,
          label: 'Renommer',
          onTap: closingFirst(() => setState(() => _renaming = true)),
        ),
        PillColorItem(column: widget.column, pillKey: id, closeMenu: close),
        PanelItem(
          icon: AppIcons.moveLeft,
          label: 'Déplacer vers la gauche',
          onTap: index > 0
              ? closingFirst(() => widget.onMove(id, index - 1))
              : null,
        ),
        PanelItem(
          icon: AppIcons.moveRight,
          label: 'Déplacer vers la droite',
          onTap: index < lastIndex
              ? closingFirst(() => widget.onMove(id, index + 1))
              : null,
        ),
        const PanelDivider(),
        PanelItem(
          icon: AppIcons.delete,
          label: 'Supprimer la catégorie',
          danger: true,
          onTap: closingFirst(widget.onDelete),
        ),
      ],
    );
  }
}
