import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/panel_below.dart';
import '../../shared/workbook_fields.dart';
import '../grid/cell_keys.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import 'cell_entry.dart';

/// Whether the cells of [type] are searched in, and have the arrow that lists
/// their choices.
bool hasCellChoices(ColumnType type) =>
    type.isCategory || type == ColumnType.reference;

/// The cell whose arrow was clicked before it was selected: its
/// [CellChoiceField] opens its choices as soon as it is on screen.
final cellChoicesToOpenProvider =
    NotifierProvider<CellChoicesToOpen, (RowId, ColumnId)?>(
      CellChoicesToOpen.new,
    );

class CellChoicesToOpen extends Notifier<(RowId, ColumnId)?> {
  @override
  (RowId, ColumnId)? build() => null;

  void request(RowId rowId, ColumnId columnId) => state = (rowId, columnId);

  void clear() => state = null;
}

/// The selected category or reference cell is a search field, as in a
/// spreadsheet: it shows its pills until something is typed. The first
/// character opens, below the cell, the categories or the rows of the linked
/// sheet that match what is typed; the arrow opens them all.
///
/// The focus stays in the cell: ↑ and ↓ move through the choices, Enter picks
/// the highlighted one, Escape gives up. A click on a choice picks it too. In a
/// single-choice column, picking closes the list, and with Enter moves to the
/// cell below; otherwise the list stays open for the next choice. A category
/// that the column does not have is offered to be added.
///
/// As in the other cells, Enter, Tab and the arrows move to the neighbour cell
/// when nothing is being chosen; Tab, Shift+Tab and Shift+Enter pick what is
/// searched first. Alt+↓ opens the whole list.
class CellChoiceField extends ConsumerStatefulWidget {
  const CellChoiceField({
    super.key,
    required this.cell,
    required this.textStyle,
    required this.value,
    required this.cellBuilder,
  });

  final SelectedCell cell;

  /// That of the text of the cell.
  final TextStyle textStyle;

  /// The pills of the value of the cell.
  final Widget value;

  /// The cell around [content]: the choices open below it.
  final Widget Function(Widget content) cellBuilder;

  /// The choices are at least this wide, and as wide as their cell beyond.
  static const double minimumWidth = 240;

  @override
  ConsumerState<CellChoiceField> createState() => _CellChoiceFieldState();
}

/// `ref.watch` while building, `ref.read` outside.
typedef _ProviderReader = T Function<T>(ProviderListenable<T> provider);

typedef _Choice = ({
  String label,

  /// That of its pills, in 32-bit ARGB; `null` for the default one.
  int? pillColor,
  bool checked,
  bool addsCategory,
  Future<void> Function() save,
});

class _CellChoiceFieldState extends ConsumerState<CellChoiceField> {
  final _query = TextEditingController();
  late final _focus = FocusNode(onKeyEvent: _steer);
  final _choicesPanel = OverlayPortalController();
  late final CellEntry _entry;

  int _highlighted = 0;
  final _highlightedKey = GlobalKey();

  /// As displayed: what the keys act on.
  List<_Choice> _shownChoices = const [];

  SheetRow get _row => widget.cell.row;
  ColumnDef get _column => widget.cell.column;

  bool get _multiple => switch (_column.type) {
    ColumnType.multiCategory => true,
    ColumnType.reference => _column.reference?.cardinality == Cardinality.many,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    // The edit bar gives this field the focus when the cell is clicked.
    _entry = ref.read(cellEntryProvider.notifier);
    _entry.cellField = _focus;
    // Ctrl+Z undoes the workbook, unless a search is being typed.
    WorkbookFields.register(_focus, pending: () => _query.text.isNotEmpty);
    _focus.addListener(_closeWithoutFocus);
    if (ref.read(cellChoicesToOpenProvider) == (_row.id, _column.id)) {
      _choicesPanel.show();
      // Not while the grid is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focus.requestFocus();
        ref.read(cellChoicesToOpenProvider.notifier).clear();
      });
    }
  }

  @override
  void dispose() {
    // The next cell may have registered its field already.
    if (identical(_entry.cellField, _focus)) _entry.cellField = null;
    WorkbookFields.unregister(_focus);
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _open() {
    if (_choicesPanel.isShowing) return;
    setState(() {
      _highlighted = 0;
      _choicesPanel.show();
    });
  }

  /// What was typed is given up: the cell shows its pills again.
  void _close() {
    if (!mounted) return;
    setState(() {
      _choicesPanel.hide();
      _query.clear();
    });
  }

  void _closeWithoutFocus() {
    if (!_focus.hasFocus && _choicesPanel.isShowing) _close();
  }

  void _toggleFromArrow() {
    if (_choicesPanel.isShowing) {
      _close();
    } else {
      _open();
      _focus.requestFocus();
    }
  }

  void _onTyped(String text) {
    setState(() {
      _highlighted = 0;
      if (text.isNotEmpty) _choicesPanel.show();
    });
  }

  KeyEventResult _steer(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final listShown = _choicesPanel.isShowing;
    final searching = _query.text.isNotEmpty;
    final keyboard = HardwareKeyboard.instance;
    final modified =
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown when keyboard.isAltPressed:
        _open();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown when listShown && !modified:
        _moveHighlight(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp when listShown && !modified:
        _moveHighlight(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape when listShown:
        _close();
        return KeyEventResult.handled;
    }
    switch (cellMoveOf(event)) {
      case null:
      // Enter alone is the action of the field: see onSubmitted.
      case (key: CellMoveKey.enter, direction: AxisDirection.down):
      // ← and → move the cursor in what is searched.
      case (key: CellMoveKey.arrow, direction: _) when searching:
        return KeyEventResult.ignored;
      case (key: CellMoveKey.arrow, :final direction):
        _entry.selectNeighbour(widget.cell, direction);
      case (key: _, :final direction):
        if (searching) _chooseHighlighted();
        _entry.selectNeighbour(widget.cell, direction);
    }
    return KeyEventResult.handled;
  }

  void _moveHighlight(int step) {
    final count = _shownChoices.length;
    if (count == 0) return;
    final current = _highlighted.clamp(0, count - 1);
    final next = (current + step + count) % count;
    final policy = next > current
        ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
        : ScrollPositionAlignmentPolicy.keepVisibleAtStart;
    setState(() => _highlighted = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final highlighted = _highlightedKey.currentContext;
      if (highlighted == null || !highlighted.mounted) return;
      Scrollable.ensureVisible(highlighted, alignmentPolicy: policy);
    });
  }

  /// Enter picks the highlighted choice; with the list closed, it moves to the
  /// cell below.
  void _submit() {
    if (!_choicesPanel.isShowing) {
      _entry.selectNeighbour(widget.cell, AxisDirection.down);
      return;
    }
    if (_chooseHighlighted() && !_multiple) {
      _entry.selectNeighbour(widget.cell, AxisDirection.down);
    }
  }

  /// Returns false when there is nothing to choose.
  bool _chooseHighlighted() {
    // The key can come before the frame that lists what was just typed.
    final (choices, _) = _choicesMatchingQuery(ref.read);
    if (choices.isEmpty) return false;
    _choose(choices[_highlighted.clamp(0, choices.length - 1)]);
    return true;
  }

  void _choose(_Choice choice) {
    choice.save();
    if (_multiple) {
      _query.clear();
      setState(() => _highlighted = 0);
      _focus.requestFocus();
    } else {
      _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (choices, note) = _choicesMatchingQuery(ref.watch);
    _shownChoices = choices;
    final typing = _query.text.isNotEmpty;

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _choicesPanel,
      overlayChildBuilder: (context, layout) {
        final cell = MatrixUtils.transformRect(
          layout.childPaintTransform,
          Offset.zero & layout.childSize,
        );
        return CustomSingleChildLayout(
          delegate: PanelBelowLayout(cell),
          // The list is part of the field: clicking it with the mouse does not
          // take its focus away.
          child: TextFieldTapRegion(
            child: _ChoicesPanel(
              width: math.max(cell.width, CellChoiceField.minimumWidth),
              choices: choices,
              note: note,
              highlighted: choices.isEmpty
                  ? -1
                  : _highlighted.clamp(0, choices.length - 1),
              highlightedKey: _highlightedKey,
              onChoose: _choose,
            ),
          ),
        );
      },
      child: widget.cellBuilder(
        // A click on the pills or on the arrow leaves the focus in the field.
        TextFieldTapRegion(
          child: Row(
            children: [
              Expanded(
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if (!typing) widget.value,
                    Padding(
                      // Where the text of the other cells starts.
                      padding: const EdgeInsets.only(left: 3),
                      child: TextField(
                        controller: _query,
                        focusNode: _focus,
                        onChanged: _onTyped,
                        style: widget.textStyle,
                        strutStyle: StrutStyle.disabled,
                        // Not over the pills, until something is typed.
                        showCursor: typing,
                        cursorWidth: 2,
                        maxLines: 1,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        decoration: null,
                        scrollPadding: EdgeInsets.zero,
                        // Enter keeps the focus in the cell.
                        onEditingComplete: () {},
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                  ],
                ),
              ),
              CellChoicesArrow(
                onTap: _toggleFromArrow,
                open: _choicesPanel.isShowing,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The note is shown when there is no choice.
  (List<_Choice>, String) _choicesMatchingQuery(_ProviderReader read) =>
      _column.type == ColumnType.reference
      ? _referenceChoices(read)
      : _categoryChoices();

  (List<_Choice>, String) _categoryChoices() {
    final pendingSaves = ref.read(pendingSavesProvider.notifier);
    final value = _row[_column.id];
    final current = value is CategoryValue
        ? value.categoryIds
        : const <String>[];
    final typed = _query.text.trim();
    final searched = normalizeFormulaName(typed);
    final canAdd =
        typed.isNotEmpty &&
        !_column.categories.any(
          (category) => normalizeFormulaName(category.name) == searched,
        );
    final choices = <_Choice>[
      for (final category in _column.categories)
        if (normalizeFormulaName(category.name).contains(searched))
          (
            label: category.name,
            pillColor: _column.pillColors[category.id],
            checked: current.contains(category.id),
            addsCategory: false,
            save: () =>
                pendingSaves.toggleCellCategory(_row, _column, category.name),
          ),
      if (canAdd)
        (
          label: 'Ajouter « $typed »',
          pillColor: null,
          checked: false,
          addsCategory: true,
          save: () => pendingSaves.toggleCellCategory(_row, _column, typed),
        ),
    ];
    return (
      choices,
      'Aucune catégorie dans cette colonne pour l\'instant : tapez un nom pour '
          'l\'ajouter.',
    );
  }

  (List<_Choice>, String) _referenceChoices(_ProviderReader read) {
    final config = _column.reference ?? const ReferenceConfig();
    final target = config.targetSheetId;
    if (target == null) {
      return (
        const <_Choice>[],
        'Aucune feuille liée pour cette colonne : paramétrez la relation '
            'depuis la barre d\'édition.',
      );
    }
    final targetColumns = read(columnsProvider(target)).value ?? const [];
    final targetRows = read(rowsProvider(target)).value ?? const [];
    final targetRowPositions = read(rowPositionsProvider(target));
    final value = _row[_column.id];
    final held = value is ReferenceValue
        ? rowIdsInSheetOrder(value.rowIds, targetRowPositions)
        : const <RowId>[];
    // A 1–n cell shows a single row, and only that one is checked.
    final current = config.cardinality == Cardinality.many
        ? held
        : held.take(1).toList();
    final query = _query.text.trim();
    final pendingSaves = ref.read(pendingSavesProvider.notifier);
    final choices = <_Choice>[
      for (final candidate in searchRows(
        targetRows,
        targetColumns,
        searchColumnIds: config.searchColumnIds,
        query: query,
        // The list scrolls.
        limit: 100,
      ))
        (
          label: rowLabel(candidate, targetColumns),
          pillColor: _column.pillColors[candidate.id.value],
          checked: current.contains(candidate.id),
          addsCategory: false,
          save: () => pendingSaves.save(_row, {
            _column: toggleReference(
              value,
              candidate.id,
              cardinality: config.cardinality,
              referencedRowPositions: targetRowPositions,
            ),
          }),
        ),
    ];
    return (
      choices,
      query.isEmpty
          ? 'Aucune ligne à référencer dans la feuille liée pour l\'instant.'
          : 'Aucun résultat pour « $query ».',
    );
  }
}

/// The small arrow on the right of the pills.
class CellChoicesArrow extends StatelessWidget {
  const CellChoicesArrow({super.key, required this.onTap, required this.open});

  final VoidCallback onTap;

  /// Drawn in blue while the choices are shown.
  final bool open;

  @override
  Widget build(BuildContext context) => Semantics(
    // A button of its own, rather than a part of the label of the cell.
    container: true,
    button: true,
    label: 'Ouvrir la liste',
    excludeSemantics: true,
    // On the background of the cell, in every row: see InklessTapArea.
    child: InklessTapArea(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: 18,
        height: 20,
        child: Center(
          child: AppIcon(
            AppIcons.chevronDown,
            size: 10,
            color: open ? AppColors.accent : AppColors.fieldBorder,
          ),
        ),
      ),
    ),
  );
}

class _ChoicesPanel extends StatelessWidget {
  const _ChoicesPanel({
    required this.width,
    required this.choices,
    required this.note,
    required this.highlighted,
    required this.highlightedKey,
    required this.onChoose,
  });

  final double width;
  final List<_Choice> choices;

  /// Shown when there is no choice.
  final String note;

  /// -1 when there is no choice.
  final int highlighted;
  final GlobalKey highlightedKey;
  final ValueChanged<_Choice> onChoose;

  static const double _largestListHeight = 300;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('cell-choices'),
    width: width,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AppColors.headerLine),
      boxShadow: AppShadows.panel,
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _largestListHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (choices.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Text(note, style: AppText.help),
                ),
              for (final (index, choice) in choices.indexed)
                _ChoiceItem(
                  key: index == highlighted ? highlightedKey : null,
                  choice: choice,
                  highlighted: index == highlighted,
                  onTap: () => onChoose(choice),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Like the item of a panel, with the highlight of the arrows.
class _ChoiceItem extends StatelessWidget {
  const _ChoiceItem({
    super.key,
    required this.choice,
    required this.highlighted,
    required this.onTap,
  });

  final _Choice choice;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final checked = choice.checked;
    final color = checked ? AppColors.accent : AppColors.text;
    return Semantics(
      button: true,
      selected: checked,
      child: Material(
        color: highlighted
            ? AppColors.hover
            : (checked ? AppColors.accentTint : Colors.transparent),
        borderRadius: BorderRadius.circular(6),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                if (choice.addsCategory) ...[
                  const AppIcon(
                    AppIcons.plus,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 8),
                ],
                if (choice.pillColor case final pillColor?) ...[
                  ColorDot(Color(pillColor)),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    choice.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: color,
                      fontWeight: checked ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (checked) AppIcon(AppIcons.check, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
