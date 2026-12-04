import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/drag_data.dart';
import '../../shared/linked_text.dart';
import '../../shared/name_field.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../columns/delete_category.dart';
import '../columns/rename_category.dart';
import '../formulas/formula_text.dart';
import '../grid/cell_format.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import '../grid/grid_scrollbar.dart';
import '../grid/sheet_grid.dart';
import '../views/view_providers.dart';

/// A single-category column provides the steps, and each row becomes a card in
/// the step of its category. Dragging a card to another step changes the
/// category of the row. A card (a row) can be created in a step, and so can a
/// step (a category), which is renamed in place with a double-click on its
/// name.
class KanbanBoard extends ConsumerWidget {
  const KanbanBoard({super.key, required this.sheet});

  final Sheet sheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyColumn = ref.watch(layoutKeyColumnProvider(sheet.id));
    if (keyColumn == null) {
      return const LayoutNotice(
        'Aucune colonne de type « Catégorie unique » dans cette feuille. '
        'Donnez ce type à une colonne pour l\'utiliser comme étapes du kanban.',
      );
    }
    final allRows = ref.watch(rowsProvider(sheet.id)).value ?? const [];
    final rows = [
      for (final row in ref.watch(visibleRowsProvider(sheet.id)))
        if (!row.isEmpty) row,
    ];
    final columns = ref.watch(visibleColumnsProvider(sheet.id));
    final selection = ref.watch(selectionProvider);
    final service = ref.read(workbookServiceProvider);

    final steps = keyColumn.options;
    String stepOf(SheetRow row) => switch (row[keyColumn.id]) {
      CategoryValue(:final categories) => categories.first,
      _ => '',
    };
    final hasUnassigned = allRows.any(
      (row) => !row.isEmpty && stepOf(row).isEmpty,
    );

    // The title of a card comes from the first displayed Text column.
    final others = [
      for (final column in columns)
        if (column.id != keyColumn.id) column,
    ];
    ColumnDef? titleColumn;
    for (final column in others) {
      if (column.type == ColumnType.text) {
        titleColumn = column;
        break;
      }
    }
    titleColumn ??= others.isEmpty ? null : others.first;
    final fieldColumns = [
      for (final column in others)
        if (column.id != titleColumn?.id) column,
    ];

    // The title of a new card is typed when the title column is a Text column;
    // otherwise the card is created with its step alone.
    final typedTitle = titleColumn?.type == ColumnType.text;
    final selectionNotifier = ref.read(selectionProvider.notifier);

    Future<void> addCard(String step, String title) async {
      final text = title.trim();
      final values = <ColumnId, CellValue>{
        if (step.isNotEmpty) keyColumn.id: CategoryValue.single(step),
        if (typedTitle && text.isNotEmpty) titleColumn!.id: TextValue(text),
      };
      if (values.isEmpty) return;
      final created = await service.addRowWith(sheet.id, values);
      // The created card gets selected: its other values can be completed in
      // the edit bar.
      if (titleColumn != null) {
        selectionNotifier.select(created.id, titleColumn.id);
      }
    }

    // The row of the card, selected in the grid layout of this sheet.
    void showInGrid(SheetRow row) {
      ref
          .read(viewSpecProvider(sheet.id).notifier)
          .setLayout(const ViewLayout.grid());
      final shownColumn = titleColumn ?? columns.firstOrNull;
      if (shownColumn != null) {
        selectionNotifier.select(row.id, shownColumn.id);
      }
      ref.read(rowToRevealProvider.notifier).reveal(row.id);
    }

    int hiddenIn(String step) =>
        allRows.where((row) => !row.isEmpty && stepOf(row) == step).length -
        rows.where((row) => stepOf(row) == step).length;

    void move(RowId rowId, String step) {
      for (final row in allRows) {
        if (row.id != rowId) continue;
        service.setValue(
          row,
          keyColumn,
          step.isEmpty ? null : CategoryValue.single(step),
        );
      }
    }

    void shift(int index, int delta) {
      final target = index + delta;
      if (target < 0 || target >= steps.length) return;
      final next = List<String>.of(steps);
      final moved = next.removeAt(index);
      next.insert(target, moved);
      service.reorderCategories(keyColumn, next);
    }

    return Container(
      color: AppColors.header,
      child: _ScrollingBoard(
        // Every step reaches down to the bottom of the board, where it still
        // receives the cards: a card from far down a long step is dropped
        // beside it, without scrolling back up to a short step.
        child: _EqualHeightRow(
          children: [
            for (final (index, step) in [
              ...steps,
              if (hasUnassigned) '',
            ].indexed)
              Padding(
                // The key keeps the state of the step (a card being typed) when
                // the steps change around it.
                key: ValueKey('lane-$step'),
                padding: const EdgeInsets.only(right: 12),
                child: _Lane(
                  step: step,
                  hiddenCount: hiddenIn(step),
                  typedTitle: typedTitle,
                  // Without a title to type, a card "without step" would be an
                  // empty row: there is nothing to create.
                  onAddCard: step.isEmpty && !typedTitle
                      ? null
                      : (title) => addCard(step, title),
                  name: step.isEmpty ? 'Sans étape' : step,
                  canMoveLeft: step.isNotEmpty && index > 0,
                  canMoveRight: step.isNotEmpty && index < steps.length - 1,
                  onMoveLeft: () => shift(index, -1),
                  onMoveRight: () => shift(index, 1),
                  onDrop: (rowId) => move(rowId, step),
                  // "Sans étape" is not a category: there is nothing to
                  // delete.
                  onDelete: step.isEmpty
                      ? null
                      : () => deleteCategory(context, keyColumn, step),
                  onRename: step.isEmpty
                      ? null
                      : (name) =>
                            renameCategory(context, keyColumn, step, name),
                  cards: [
                    for (final row in rows)
                      if (stepOf(row) == step)
                        _Card(
                          row: row,
                          title: _title(row, titleColumn),
                          titleColumnId: titleColumn?.id,
                          fields: _otherValues(ref, row, fieldColumns),
                          selectedColumnId:
                              selection is CellSelected &&
                                  selection.rowId == row.id
                              ? selection.columnId
                              : null,
                          // The edit bar takes the input: a card has no field
                          // of its own to type in.
                          onValueTap: (columnId) => selectionNotifier.select(
                            row.id,
                            columnId,
                            edit: true,
                          ),
                          onShowInGrid: () => showInGrid(row),
                          onDelete: () => deleteRows(context, [row]),
                        ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.topCenter,
              child: _AddStep(
                onAdd: (name) => service.addCategory(keyColumn, name),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _title(SheetRow row, ColumnDef? titleColumn) {
    final text = titleColumn == null
        ? ''
        : formatCell(
            row[titleColumn.id],
            titleColumn.type,
            quantityUnit: titleColumn.quantityUnit,
          );
    return text.isEmpty ? 'Ligne ${row.position + 1}' : text;
  }

  /// One line per displayed column, the hidden ones left out: every value of
  /// the row can be read on its card, and clicked to change it. A value is
  /// preceded by the name of its column when it has one; an empty one shows
  /// which column it would fill.
  static List<_CardValue> _otherValues(
    WidgetRef ref,
    SheetRow row,
    List<ColumnDef> columns,
  ) => [
    for (final column in columns)
      _cardValue(column, _valueText(ref, row, column)),
  ];

  static _CardValue _cardValue(ColumnDef column, String text) {
    final name = column.name.trim();
    return (
      columnId: column.id,
      icon: column.type.icon,
      columnName: text.isEmpty
          ? '${column.label} : '
          : (name.isEmpty ? '' : '$name : '),
      text: text.isEmpty ? '—' : text,
      isEmpty: text.isEmpty,
      opensLinks: column.type == ColumnType.text,
    );
  }

  /// Empty for a cell without a value, and for a formula without a result.
  static String _valueText(WidgetRef ref, SheetRow row, ColumnDef column) {
    if (column.type == ColumnType.formula) {
      final computed = ref
          .watch(sheetFormulasProvider(row.sheetId))
          .column(column.id);
      final number = computed.values[row.id];
      return number == null ? '' : formulaValueText(number, computed.unit);
    }
    final value = row[column.id];
    if (value is ReferenceValue) {
      final target = column.reference?.targetSheetId;
      final labels = target == null
          ? const <RowId, String>{}
          : ref.watch(rowLabelsProvider(target));
      return value.rowIds
          .map((id) => labels[id] ?? 'Ligne supprimée')
          .join(', ');
    }
    return formatCell(value, column.type, quantityUnit: column.quantityUnit);
  }
}

/// One value of a row on its card, after the name of its column. With
/// [opensLinks], the web addresses, email addresses and phone numbers of the
/// value are links.
typedef _CardValue = ({
  ColumnId columnId,
  AppIconData icon,
  String columnName,
  String text,
  bool isEmpty,
  bool opensLinks,
});

/// The steps on a board that scrolls both ways, with the scrollbars of the
/// grid: a step may hold more cards, and a card more values, than the window
/// is tall.
class _ScrollingBoard extends StatefulWidget {
  const _ScrollingBoard({required this.child});

  static const double _padding = 16;

  final Widget child;

  @override
  State<_ScrollingBoard> createState() => _ScrollingBoardState();
}

class _ScrollingBoardState extends State<_ScrollingBoard> {
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GridScrollbar(
      axis: Axis.horizontal,
      controller: _horizontal,
      // The corner below the vertical bar: the track is as wide as what it
      // scrolls.
      afterTrack: SizedBox(
        width: PixelScale.snap(context, GridScrollbar.thickness),
      ),
      child: GridScrollbar(
        axis: Axis.vertical,
        controller: _vertical,
        child: ScrollConfiguration(
          behavior: GridScrollbar.withoutAutomaticScrollbar(context),
          child: LayoutBuilder(
            builder: (context, window) => SingleChildScrollView(
              controller: _vertical,
              child: SingleChildScrollView(
                controller: _horizontal,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(_ScrollingBoard._padding),
                // At least as tall as the window, so that the board scrolls
                // sideways from anywhere, below the steps included.
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(
                      0,
                      window.maxHeight - 2 * _ScrollingBoard._padding,
                    ),
                  ),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Lane extends StatefulWidget {
  const _Lane({
    required this.step,
    required this.name,
    required this.cards,
    required this.hiddenCount,
    required this.typedTitle,
    required this.onAddCard,
    required this.canMoveLeft,
    required this.canMoveRight,
    required this.onMoveLeft,
    required this.onMoveRight,
    required this.onDrop,
    required this.onDelete,
    required this.onRename,
  });

  /// The category of the step; empty for "Sans étape".
  final String step;
  final String name;
  final List<_Card> cards;

  /// Cards of the step hidden by the filters of the view.
  final int hiddenCount;

  /// Whether a new card is created by typing its title.
  final bool typedTitle;

  /// `null` if no card can be created in the step.
  final Future<void> Function(String title)? onAddCard;
  final bool canMoveLeft;
  final bool canMoveRight;
  final VoidCallback onMoveLeft;
  final VoidCallback onMoveRight;
  final ValueChanged<RowId> onDrop;

  /// `null` for the cards without a step, which are not a category.
  final VoidCallback? onDelete;

  /// See [NameBox.onSave]. `null` for the cards without a step.
  final Future<void> Function(String name)? onRename;

  @override
  State<_Lane> createState() => _LaneState();
}

class _LaneState extends State<_Lane> {
  final _title = TextEditingController();
  final _focus = FocusNode();
  bool _adding = false;
  bool _renaming = false;

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  static const _nameStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.text,
  );

  void _close() {
    _title.clear();
    setState(() => _adding = false);
  }

  /// The field stays open to type the next card.
  Future<void> _submit() async {
    final text = _title.text.trim();
    if (text.isEmpty) return _close();
    _title.clear();
    _focus.requestFocus();
    await widget.onAddCard!(text);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    final cards = widget.cards;
    final hidden = widget.hiddenCount;
    // The step receives the cards over the whole height of the board, below
    // its own cards included. A card held over it lights up that whole
    // height, so that the step it will join stays visible wherever the board
    // is scrolled.
    return DragTarget<RowDrag>(
      onAcceptWithDetails: (details) => widget.onDrop(details.data.id),
      // The decorations are always there, only their colors change: a
      // decoration that comes and goes changes the shape of the tree, and
      // every card of the step would be built again.
      builder: (context, candidates, _) => Container(
        width: 272,
        alignment: Alignment.topCenter,
        decoration: BoxDecoration(
          color: candidates.isEmpty ? null : AppColors.accentTint12,
          borderRadius: BorderRadius.circular(10),
        ),
        // The drop frame is drawn on top, like the inner shadow of the mockup.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            width: 2,
            color: candidates.isEmpty ? Colors.transparent : AppColors.accent,
          ),
        ),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: candidates.isEmpty ? AppColors.track : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 28),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: switch (widget.onRename) {
                        final onRename? when _renaming => NameBox(
                          name: name,
                          semanticLabel: 'Nom de l\'étape',
                          style: _nameStyle,
                          onSave: onRename,
                          onDone: () {
                            if (mounted) setState(() => _renaming = false);
                          },
                        ),
                        final onRename => GestureDetector(
                          onDoubleTap: onRename == null
                              ? null
                              : () => setState(() => _renaming = true),
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _nameStyle,
                          ),
                        ),
                      },
                    ),
                    const SizedBox(width: 4),
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      child: Text(
                        '${cards.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSubtle,
                        ),
                      ),
                    ),
                    // All the named steps have the arrows, as in the mockup; the
                    // one that leads nowhere is disabled.
                    if (widget.canMoveLeft || widget.canMoveRight) ...[
                      const SizedBox(width: 4),
                      _LaneArrow(
                        tooltip: 'Déplacer l\'étape $name vers la gauche',
                        icon: AppIcons.chevronLeft,
                        onPressed: widget.canMoveLeft
                            ? widget.onMoveLeft
                            : null,
                      ),
                      const SizedBox(width: 4),
                      _LaneArrow(
                        tooltip: 'Déplacer l\'étape $name vers la droite',
                        icon: AppIcons.chevronRight,
                        onPressed: widget.canMoveRight
                            ? widget.onMoveRight
                            : null,
                      ),
                    ],
                    if (widget.onDelete case final onDelete?) ...[
                      const SizedBox(width: 4),
                      IconBtn(
                        tooltip: 'Supprimer l\'étape $name',
                        icon: AppIcons.delete,
                        iconSize: 12,
                        size: 24,
                        hoverColor: AppColors.hoverOnTint,
                        color: AppColors.textSubtle,
                        onPressed: onDelete,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              if (cards.isEmpty && !_adding)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text(
                    'Aucune carte',
                    style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
                  ),
                ),
              for (final card in cards)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: card),
              if (hidden > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8, left: 2),
                  child: Text(
                    hidden > 1
                        ? '$hidden cartes masquées par les filtres'
                        : '1 carte masquée par les filtres',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSubtle,
                    ),
                  ),
                ),
              if (widget.onAddCard != null && _adding)
                _InlineField(
                  fieldKey: Key('new-card-${widget.step}'),
                  controller: _title,
                  focusNode: _focus,
                  hint: 'Titre de la carte',
                  onSubmit: _submit,
                  onCancel: _close,
                )
              else if (widget.onAddCard != null)
                _GhostButton(
                  key: Key('add-card-${widget.step}'),
                  label: 'Ajouter une carte',
                  onPressed: widget.typedTitle
                      ? () {
                          setState(() => _adding = true);
                          _focus.requestFocus();
                        }
                      : () => widget.onAddCard!(''),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays its children side by side, all as tall as the tallest one and at least
/// as tall as the minimum height it is given.
///
/// Unlike an [IntrinsicHeight] around a stretched [Row], it measures the
/// children with an ordinary layout: no intrinsic pass over every card, and no
/// restriction on the widgets a card may contain.
class _EqualHeightRow extends MultiChildRenderObjectWidget {
  const _EqualHeightRow({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEqualHeightRow();
}

class _EqualHeightRowParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderEqualHeightRow extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _EqualHeightRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _EqualHeightRowParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _EqualHeightRowParentData) {
      child.parentData = _EqualHeightRowParentData();
    }
  }

  @override
  void performLayout() {
    // Each child is laid out twice: at its own height to find the tallest,
    // then at least at the common height.
    final ownHeightConstraints = BoxConstraints(
      maxHeight: constraints.maxHeight,
    );
    var commonHeight = constraints.minHeight;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(ownHeightConstraints, parentUsesSize: true);
      commonHeight = math.max(commonHeight, child.size.height);
    }
    // A minimum, not a tight height: a child given a tight height becomes a
    // relayout boundary, and would then grow (a card added to the tallest
    // step) without this row measuring the children again, overflowing the
    // common height.
    final atLeastCommonHeight = BoxConstraints(minHeight: commonHeight);
    var left = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(atLeastCommonHeight, parentUsesSize: true);
      (child.parentData! as _EqualHeightRowParentData).offset = Offset(left, 0);
      left += child.size.width;
    }
    size = constraints.constrain(Size(left, commonHeight));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// After the last step. The new step is added to the categories of the column.
class _AddStep extends StatefulWidget {
  const _AddStep({required this.onAdd});

  /// Returns `false` if the step could not be added (name already taken).
  final Future<bool> Function(String name) onAdd;

  @override
  State<_AddStep> createState() => _AddStepState();
}

class _AddStepState extends State<_AddStep> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _adding = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _close() {
    _name.clear();
    setState(() {
      _adding = false;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final text = _name.text.trim();
    if (text.isEmpty) return _close();
    final added = await widget.onAdd(text);
    if (!mounted) return;
    if (added) {
      _close();
    } else {
      setState(() => _error = 'L\'étape « $text » existe déjà.');
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 272,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.fieldBorder),
      ),
      child: _adding
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _InlineField(
                  fieldKey: const Key('new-step'),
                  controller: _name,
                  focusNode: _focus,
                  hint: 'Nom de l\'étape',
                  onSubmit: _submit,
                  onCancel: _close,
                ),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 2),
                    child: Text(
                      error,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
              ],
            )
          : _GhostButton(
              key: const Key('add-step'),
              label: 'Ajouter une étape',
              onPressed: () {
                setState(() => _adding = true);
                _focus.requestFocus();
              },
            ),
    );
  }
}

/// Low-key "+ …" button at the bottom of a step.
class _GhostButton extends StatelessWidget {
  const _GhostButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: AppInkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              const AppIcon(
                AppIcons.plus,
                size: 14,
                color: AppColors.textSubtle,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSubtle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Enter confirms, Escape or the cross cancel.
class _InlineField extends StatelessWidget {
  const _InlineField({
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onSubmit,
    required this.onCancel,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onCancel},
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 32,
              child: TextField(
                key: fieldKey,
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                textAlignVertical: TextAlignVertical.center,
                // Enter must not take the focus away, so that inputs can be
                // chained.
                onEditingComplete: () {},
                onSubmitted: (_) => onSubmit(),
                decoration: InputDecoration(
                  hintText: hint,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconBtn(
            tooltip: 'Annuler',
            icon: AppIcons.close,
            iconSize: 14,
            size: 28,
            hoverColor: AppColors.hoverOnTint,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

/// A right click opens its menu, where the pointer is: show the row in the
/// grid, or delete it.
class _Card extends StatefulWidget {
  const _Card({
    required this.row,
    required this.title,
    required this.titleColumnId,
    required this.fields,
    required this.selectedColumnId,
    required this.onValueTap,
    required this.onShowInGrid,
    required this.onDelete,
  });

  final SheetRow row;
  final String title;

  /// `null` when the sheet shows no column but that of the steps.
  final ColumnId? titleColumnId;
  final List<_CardValue> fields;

  /// The column of the selected cell when it belongs to this row: the card is
  /// then the selected one, and the value of that column is highlighted.
  final ColumnId? selectedColumnId;

  /// A click on a value selects its cell. A click elsewhere on the card
  /// selects that of the title.
  final ValueChanged<ColumnId> onValueTap;
  final VoidCallback onShowInGrid;
  final VoidCallback onDelete;

  /// Two entries and the padding of the panel: known in advance, so that the
  /// menu opens above the pointer at the bottom of the window.
  static const double _menuHeight = 2 * 36 + 2 * Popover.padding + 2;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  final _menu = PopoverController();

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final title = widget.title;
    final fields = widget.fields;
    final selectedColumnId = widget.selectedColumnId;
    final selected = selectedColumnId != null;
    final titleColumnId = widget.titleColumnId;
    final onTitleTap = titleColumnId == null
        ? null
        : () => widget.onValueTap(titleColumnId);

    // Each value is a line that can be clicked, highlighted when its cell is
    // the selected one.
    Widget line({
      required ColumnId? columnId,
      required VoidCallback? onTap,
      required Widget child,
    }) => Material(
      // A transparent Material, unlike a colored one, is not an implicit
      // animation: with one per line of every card, the tickers of the others
      // made leaving the board take a time growing with the square of the
      // cards.
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          color: columnId != null && columnId == selectedColumnId
              ? AppColors.accentTint12
              : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Padding(padding: const EdgeInsets.all(4), child: child),
        ),
      ),
    );
    Widget fieldText(_CardValue field) {
      final style = TextStyle(
        fontSize: 12,
        height: 1.3,
        color: field.isEmpty ? AppColors.textMuted : AppColors.textSubtle,
      );
      if (field.opensLinks) {
        return LinkedText(
          field.text,
          leadingText: field.columnName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
      }
      return Text(
        '${field.columnName}${field.text}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    // The selected card is surrounded by a 2 px ring, drawn around it without
    // changing its size; the others have a light shadow.
    final card = Container(
      width: 252,
      // With the padding of the lines, the text stays 12 px from the sides.
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.headerLine),
        boxShadow: selected
            ? const [BoxShadow(color: AppColors.accent, spreadRadius: 2)]
            : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          line(
            columnId: titleColumnId,
            onTap: onTitleTap,
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
          ),
          for (final field in fields)
            line(
              columnId: field.columnId,
              onTap: () => widget.onValueTap(field.columnId),
              child: Row(
                children: [
                  AppIcon(field.icon, size: 12, color: AppColors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(child: fieldText(field)),
                ],
              ),
            ),
        ],
      ),
    );
    return Stack(
      children: [
        Draggable<RowDrag>(
          data: RowDrag(row.id),
          feedback: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(8),
            child: card,
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: card),
          child: Semantics(
            button: true,
            selected: selected,
            label: 'Carte $title',
            child: AppInkWell(
              onTap: onTitleTap,
              onSecondaryTapUp: (details) =>
                  _menu.openAt(details.globalPosition),
              child: card,
            ),
          ),
        ),
        // The menu opens where the pointer is. Its button is nothing: the
        // card is not part of the menu, and a click on it closes the menu like
        // a click anywhere else.
        Positioned(
          left: 0,
          top: 0,
          child: Popover(
            controller: _menu,
            width: 220,
            height: _Card._menuHeight,
            anchorBuilder: (context, toggle, isOpen) => const SizedBox.shrink(),
            panelBuilder: (context, close) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                PanelItem(
                  icon: AppIcons.grid,
                  label: 'Afficher dans la grille',
                  onTap: () {
                    close();
                    widget.onShowInGrid();
                  },
                ),
                PanelItem(
                  icon: AppIcons.delete,
                  label: 'Supprimer la carte',
                  danger: true,
                  onTap: () {
                    close();
                    widget.onDelete();
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown in place of a layout that cannot be built.
class LayoutNotice extends StatelessWidget {
  const LayoutNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.header,
      alignment: Alignment.topLeft,
      padding: const EdgeInsets.all(16),
      child: DashedBox(
        maxWidth: 440,
        child: Text(
          message,
          style: const TextStyle(
            fontSize: 13,
            height: 1.5,
            color: AppColors.textSubtle,
          ),
        ),
      ),
    );
  }
}

class _LaneArrow extends StatelessWidget {
  const _LaneArrow({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final AppIconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconBtn(
    tooltip: tooltip,
    icon: icon,
    iconSize: 10,
    size: 24,
    hoverColor: AppColors.hoverOnTint,
    color: onPressed == null ? AppColors.headerLine : AppColors.textSubtle,
    onPressed: onPressed,
  );
}
