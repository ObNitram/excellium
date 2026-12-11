import 'package:excellium_core/excellium_core.dart';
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
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../columns/delete_category.dart';
import '../constraints/constraint_text.dart';
import '../editing/cell_input_error_text.dart';
import '../columns/rename_category.dart';
import '../grid/cell_format.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import '../grid/grid_scrollbar.dart';
import '../grid/sheet_grid.dart';
import '../views/view_providers.dart';

/// A Single category column provides the steps, and each row becomes a card in
/// the step of its category. Dragging a card to another step changes the
/// category of the row. A card (a row) can be created in a step, and so can a
/// step (a category), which is renamed in place with a double-click on its
/// name.
///
/// A 1 – n Reference column provides the steps too: the rows of the sheet it
/// links to, in their order, and each card is in the step of the row it links
/// to. Those steps belong to the other sheet: a step added here is a row added
/// there, but they are neither renamed, moved nor deleted here.
class KanbanBoard extends ConsumerWidget {
  const KanbanBoard({super.key, required this.sheet});

  final Sheet sheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyColumn = ref.watch(layoutKeyColumnProvider(sheet.id));
    if (keyColumn == null) {
      return LayoutNotice(
        'Aucune colonne de type « ${ColumnType.singleCategory.label} », ni '
        'de référence 1 – n, dans cette feuille. Donnez ce type, ou une '
        'référence 1 – n, à une colonne pour l\'utiliser comme étapes du '
        'kanban.',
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

    final linkedSheetId = keyColumn.type == ColumnType.reference
        ? keyColumn.reference?.targetSheetId
        : null;
    final stepsAreCategories = linkedSheetId == null;
    final linkedRowLabels = stepsAreCategories
        ? const <RowId, String>{}
        : ref.watch(rowLabelsProvider(linkedSheetId));
    // A step is known by the identifier of its category, or by the id of the
    // row it links to.
    final List<String> steps;
    if (stepsAreCategories) {
      steps = [for (final category in keyColumn.categories) category.id];
    } else {
      final linkedRowIds = {
        for (final row in allRows)
          if (row[keyColumn.id] case ReferenceValue(:final rowIds)) ...rowIds,
      };
      // The empty rows of the linked sheet are left out, unless a card links
      // to one of them.
      steps = [
        for (final linkedRow
            in ref.watch(rowsProvider(linkedSheetId)).value ??
                const <SheetRow>[])
          if (!linkedRow.isEmpty || linkedRowIds.contains(linkedRow.id))
            linkedRow.id.value,
      ];
    }
    final knownSteps = steps.toSet();
    final linkedRowPositions = stepsAreCategories
        ? const <RowId, int>{}
        : ref.watch(rowPositionsProvider(linkedSheetId));
    // A card that holds several steps goes in the first one its cell shows.
    String stepOf(SheetRow row) => switch (row[keyColumn.id]) {
      // A card that only holds what a deleted category left goes without a
      // step.
      final CategoryValue value =>
        keyColumn.categoriesOf(value).firstOrNull?.id ?? '',
      // So does a card that links to a deleted row.
      ReferenceValue(:final rowIds) => switch (rowIdsInSheetOrder(
        rowIds,
        linkedRowPositions,
      ).firstOrNull?.value) {
        final step? when knownSteps.contains(step) => step,
        _ => '',
      },
      _ => '',
    };
    CellValue valueOfStep(String step) => stepsAreCategories
        ? CategoryValue.single(step)
        : ReferenceValue([RowId(step)]);
    String nameOfStep(String step) => switch (step) {
      '' => 'Sans étape',
      _ when stepsAreCategories => keyColumn.categoryOfId(step)?.name ?? '',
      _ => linkedRowLabels[RowId(step)] ?? 'Ligne supprimée',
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

    // Watched here rather than in the cards: the steps build those lazily,
    // after this build.
    final formulas =
        fieldColumns.any((column) => column.type == ColumnType.formula)
        ? ref.watch(sheetFormulasProvider(sheet.id))
        : null;
    final linkedSheets = {
      for (final column in fieldColumns) ?column.reference?.targetSheetId,
    };
    final labels = {
      for (final sheetId in linkedSheets)
        sheetId: ref.watch(rowLabelsProvider(sheetId)),
    };
    final positions = {
      for (final sheetId in linkedSheets)
        sheetId: ref.watch(rowPositionsProvider(sheetId)),
    };
    final rowsByStep = <String, List<SheetRow>>{};
    for (final row in rows) {
      (rowsByStep[stepOf(row)] ??= []).add(row);
    }
    final filledByStep = <String, int>{};
    for (final row in allRows) {
      if (row.isEmpty) continue;
      filledByStep.update(stepOf(row), (count) => count + 1, ifAbsent: () => 1);
    }

    // The title of a new card is typed when the title column is a Text column;
    // otherwise the card is created with its step alone.
    final typedTitle = titleColumn?.type == ColumnType.text;
    final selectionNotifier = ref.read(selectionProvider.notifier);

    Future<void> addCard(String step, String title) async {
      final text = title.trim();
      final values = <ColumnId, CellValue>{
        if (step.isNotEmpty) keyColumn.id: valueOfStep(step),
        if (typedTitle && text.isNotEmpty) titleColumn!.id: TextValue(text),
      };
      if (values.isEmpty) return;
      final created = await ref
          .read(pendingSavesProvider.notifier)
          .addRowWith(sheet.id, values);
      if (created == null) return;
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

    /// Why [name] could not be added as a step, or `null` once it is.
    Future<String?> addStep(String name) async {
      if (stepsAreCategories) {
        return await service.addCategory(keyColumn, name)
            ? null
            : 'L\'étape « $name » existe déjà.';
      }
      // The first column names the rows of the linked sheet, as in a
      // reference cell.
      final labelColumn = ref
          .read(columnsProvider(linkedSheetId))
          .value
          ?.firstOrNull;
      if (labelColumn == null) return null;
      final CellValue label;
      switch (parseCellInput(
        labelColumn.type,
        name,
        quantityUnit: labelColumn.quantityUnit,
        categories: labelColumn.categories,
      )) {
        case CellInputRejected(error: CellInputError.notTypable):
          return 'La colonne « ${labelColumn.label} », qui donne leur nom aux '
              'étapes, ne se saisit pas au clavier.';
        case CellInputRejected(:final error):
          return cellInputErrorText(error, labelColumn.quantityUnit);
        case CellInputOk(value: null):
          return null;
        case CellInputOk(:final value?):
          label = value;
      }
      final labelText = plainText(label, labelColumn);
      if (steps.any((step) => nameOfStep(step) == labelText)) {
        return 'L\'étape « $labelText » existe déjà.';
      }
      try {
        await service.addRowWith(linkedSheetId, {labelColumn.id: label});
        return null;
      } on ConstraintRefusalException catch (refusal) {
        return constraintRefusalText(refusal.violation);
      }
    }

    int hiddenIn(String step) =>
        (filledByStep[step] ?? 0) - (rowsByStep[step]?.length ?? 0);

    void move(RowId rowId, String step) {
      for (final row in allRows) {
        if (row.id != rowId) continue;
        ref.read(pendingSavesProvider.notifier).save(row, {
          keyColumn: step.isEmpty ? null : valueOfStep(step),
        });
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
        // receives the cards, and scrolls its own cards.
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  name: nameOfStep(step),
                  pillColor: keyColumn.pillColors[step],
                  canMoveLeft:
                      stepsAreCategories && step.isNotEmpty && index > 0,
                  canMoveRight:
                      stepsAreCategories &&
                      step.isNotEmpty &&
                      index < steps.length - 1,
                  onMoveLeft: () => shift(index, -1),
                  onMoveRight: () => shift(index, 1),
                  onDrop: (rowId) => move(rowId, step),
                  // "Sans étape" is not a category: there is nothing to
                  // delete.
                  onDelete: !stepsAreCategories || step.isEmpty
                      ? null
                      : () => deleteCategory(
                          context,
                          keyColumn,
                          keyColumn.categoryOfId(step)!,
                        ),
                  onRename: !stepsAreCategories || step.isEmpty
                      ? null
                      : (name) =>
                            renameCategory(context, keyColumn, step, name),
                  rows: rowsByStep[step] ?? const [],
                  cardOf: (row) => _Card(
                    row: row,
                    title: _title(row, titleColumn),
                    titleColumnId: titleColumn?.id,
                    fields: [
                      for (final column in fieldColumns)
                        _cardValue(
                          column,
                          _valueText(row, column, formulas, labels, positions),
                        ),
                    ],
                    selectedColumnId:
                        selection is CellSelected && selection.rowId == row.id
                        ? selection.columnId
                        : null,
                    // The edit bar takes the input: a card has no field of its
                    // own to type in.
                    onValueTap: (columnId) =>
                        selectionNotifier.select(row.id, columnId, edit: true),
                    onShowInGrid: () => showInGrid(row),
                    onDelete: () => deleteRows(context, [row]),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.topCenter,
              child: _AddStep(onAdd: addStep),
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
            categories: titleColumn.categories,
          );
    return text.isEmpty ? 'Ligne ${row.position + 1}' : text;
  }

  /// One line per displayed column, the hidden ones left out: every value of
  /// the row can be read on its card, and clicked to change it. A value is
  /// preceded by the name of its column when it has one; an empty one shows
  /// which column it would fill.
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
  /// [labels] and [positions] are those of the rows of each linked sheet.
  static String _valueText(
    SheetRow row,
    ColumnDef column,
    SheetFormulas? formulas,
    Map<SheetId, Map<RowId, String>> labels,
    Map<SheetId, Map<RowId, int>> positions,
  ) {
    final style = resolveStyle(column);
    if (column.type == ColumnType.formula) {
      final computed = computedCell(formulas!, column, row);
      return computed == null
          ? ''
          : formatCell(
              computed.value,
              computed.type,
              durationDisplay: style.durationDisplay,
            );
    }
    final value = row[column.id];
    if (value is ReferenceValue) {
      final target = column.reference?.targetSheetId;
      final ofTarget = labels[target] ?? const {};
      return rowIdsInSheetOrder(
        value.rowIds,
        positions[target] ?? const {},
      ).map((id) => ofTarget[id] ?? 'Ligne supprimée').join(', ');
    }
    return formatCell(
      value,
      column.type,
      quantityUnit: column.quantityUnit,
      durationDisplay: style.durationDisplay,
      categories: column.categories,
    );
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

/// The steps side by side, with the horizontal scrollbar of the grid; each step
/// scrolls its own cards.
class _ScrollingBoard extends StatefulWidget {
  const _ScrollingBoard({required this.child});

  final Widget child;

  @override
  State<_ScrollingBoard> createState() => _ScrollingBoardState();
}

class _ScrollingBoardState extends State<_ScrollingBoard> {
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GridScrollbar(
      axis: Axis.horizontal,
      controller: _horizontal,
      child: ScrollConfiguration(
        behavior: GridScrollbar.withoutAutomaticScrollbar(context),
        child: SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(16),
          child: widget.child,
        ),
      ),
    );
  }
}

class _Lane extends StatefulWidget {
  const _Lane({
    required this.step,
    required this.name,
    required this.pillColor,
    required this.rows,
    required this.cardOf,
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

  /// The category of the step, or the id of the linked row it stands for;
  /// empty for "Sans étape".
  final String step;
  final String name;

  /// That of the pills of the category, shown by a dot before [name]; `null`
  /// for the default one, without a dot.
  final int? pillColor;

  /// Those of the step, in the order of the view.
  final List<SheetRow> rows;

  /// Called for the cards in view only.
  final Widget Function(SheetRow row) cardOf;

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

  /// `null` for the cards without a step, which are not a category, and for
  /// the rows of a linked sheet.
  final VoidCallback? onDelete;

  /// See [NameBox.onSave]. `null` for the cards without a step, and for the
  /// rows of a linked sheet.
  final Future<void> Function(String name)? onRename;

  @override
  State<_Lane> createState() => _LaneState();
}

class _LaneState extends State<_Lane> {
  final _title = TextEditingController();
  final _focus = FocusNode();
  final _cards = ScrollController();
  bool _adding = false;

  /// Set when a card typed here is on its way: the list shows it on arrival.
  bool _awaitingNewCard = false;
  bool _renaming = false;

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    _cards.dispose();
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
    _awaitingNewCard = true;
    // At the end already: a list that is not there when its count grows keeps
    // its previous length (Flutter skips its layout), and could not reach the
    // new card.
    _showLastCards();
    await widget.onAddCard!(text);
  }

  void _showLastCards() {
    if (_cards.hasClients) _cards.jumpTo(_cards.position.maxScrollExtent);
  }

  @override
  void didUpdateWidget(_Lane old) {
    super.didUpdateWidget(old);
    if (_awaitingNewCard && widget.rows.length > old.rows.length) {
      _awaitingNewCard = false;
      // A new card usually goes last: the list goes there once it is laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showLastCards();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    final rows = widget.rows;
    final hidden = widget.hiddenCount;
    Widget cardAt(int index) => Padding(
      key: ValueKey(rows[index].id),
      padding: const EdgeInsets.only(bottom: 8),
      child: widget.cardOf(rows[index]),
    );
    // Below the cards, always in view: the list of a long step scrolls between
    // its header and them.
    final belowTheCards = [
      if (hidden > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 2),
          child: Text(
            hidden > 1
                ? '$hidden cartes masquées par les filtres'
                : '1 carte masquée par les filtres',
            style: const TextStyle(fontSize: 12, color: AppColors.textSubtle),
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
    ];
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
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 28),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  children: [
                    if (widget.pillColor case final color?) ...[
                      ColorDot(Color(color)),
                      const SizedBox(width: 8),
                    ],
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
                        '${rows.length}',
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
              if (rows.isEmpty && !_adding)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text(
                    'Aucune carte',
                    style: TextStyle(fontSize: 12, color: AppColors.textSubtle),
                  ),
                ),
              // As tall as its cards, up to the room left: only the cards in
              // view are built. The cards are all as tall as the first one, so
              // that the list knows its length and goes anywhere at once (a
              // dragged scrollbar). The board turns automatic scrollbars off
              // for its own scrolling; the step has its own.
              Flexible(
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: true),
                  child: ListView.builder(
                    controller: _cards,
                    shrinkWrap: true,
                    itemCount: rows.length,
                    prototypeItem: rows.isEmpty ? null : cardAt(0),
                    itemBuilder: (context, index) => cardAt(index),
                  ),
                ),
              ),
              ...belowTheCards,
            ],
          ),
        ),
      ),
    );
  }
}

/// After the last step. The new step is a category added to the column, or a
/// row added to the linked sheet.
class _AddStep extends StatefulWidget {
  const _AddStep({required this.onAdd});

  /// Returns why the step could not be added (name already taken), shown under
  /// the field, or `null` once it is.
  final Future<String?> Function(String name) onAdd;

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
    final refusal = await widget.onAdd(text);
    if (!mounted) return;
    if (refusal == null) {
      _close();
    } else {
      setState(() => _error = refusal);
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
            // On one line, as every value: all the cards are as tall, which the
            // list of a long step relies on to go anywhere at once.
            child: Text(
              title,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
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
