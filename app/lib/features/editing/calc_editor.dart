import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/providers.dart';
import '../../shared/panel_below.dart';
import '../../shared/workbook_fields.dart';
import '../formulas/formula_text.dart';
import '../grid/grid_providers.dart';
import 'formula_browsers.dart';
import 'formula_suggestions.dart';

/// The text is saved on every keystroke. The field is the source of truth: it
/// is only realigned on the saved value when [identity] changes (another column
/// or another calc cell was picked) or when that value was changed elsewhere
/// (an undo, for example), so as never to overwrite what is being typed.
///
/// While a name is being typed, a panel under the field suggests the functions
/// and the columns that start with it; after a path and a dot
/// (`Responsable.`), the columns of the sheet it reaches. The buttons on its
/// right list every function and every column.
class _FormulaField extends StatefulWidget {
  const _FormulaField({
    super.key,
    required this.identity,
    required this.text,
    required this.onChanged,
    required this.label,
    required this.hint,
    required this.error,
    required this.functions,
    required this.columns,
    required this.columnsAfterPath,
    this.isCalcCell = false,
    this.autofocus = false,
    this.focusSignal = 0,
    this.leading,
    this.note,
  });

  /// What the field edits; a change reloads the text.
  final String identity;
  final String text;
  final ValueChanged<String> onChanged;

  /// For accessibility.
  final String label;
  final String hint;
  final FormulaError? error;

  final List<FormulaFunctionInfo> functions;

  /// Those the formula may cite.
  final List<ColumnDef> columns;

  /// Those the formula may cite after a path and a dot; `null` when the path
  /// leads to no sheet (see `SheetFormulas.columnsAfterPath`).
  final List<ColumnDef>? Function(List<String> path) columnsAfterPath;

  /// A calc cell may hold free text: nothing is suggested before its `=`, and a
  /// function chosen in an empty one comes after `=`.
  final bool isCalcCell;

  /// Whether to take focus as soon as [identity] changes.
  final bool autofocus;

  /// The field takes focus back every time this value changes: it counts the
  /// clicks on a cell (see [editRequestProvider]).
  final int focusSignal;
  final Widget? leading;

  /// Shown when there is no error.
  final String? note;

  @override
  State<_FormulaField> createState() => _FormulaFieldState();
}

class _FormulaFieldState extends State<_FormulaField> {
  late final _controller = TextEditingController(text: widget.text);
  late final _focus = FocusNode(onKeyEvent: _steerSuggestions);
  final _suggestionPanel = OverlayPortalController();

  /// Suggestions follow typing only: not a formula that has just been loaded,
  /// accepted, or closed with Escape.
  bool _suggesting = false;
  int _highlighted = 0;

  @override
  void initState() {
    super.initState();
    // Every keystroke is saved: Ctrl+Z undoes in the workbook, where the whole
    // input counts as a single change.
    WorkbookFields.register(_focus);
    _focus.addListener(_stopSuggestingWithoutFocus);
    // Always shown: the panel is empty while there is nothing to suggest.
    _suggestionPanel.show();
    if (widget.autofocus) _takeFocus();
  }

  void _stopSuggestingWithoutFocus() {
    if (!_focus.hasFocus) _suggesting = false;
  }

  ({NameBeingTyped name, List<FormulaSuggestion> suggestions})?
  _currentSuggestions() {
    if (!_suggesting || !_focus.hasFocus) return null;
    return suggestionsAtCaret(
      _controller.value,
      afterCalcPrefix: widget.isCalcCell,
      functions: widget.functions,
      columns: widget.columns,
      columnsAfterPath: widget.columnsAfterPath,
    );
  }

  /// The field keeps the keyboard while the panel is open: the arrows choose a
  /// suggestion instead of moving the caret.
  KeyEventResult _steerSuggestions(FocusNode node, KeyEvent event) {
    final current = _currentSuggestions();
    if (current == null || event is KeyUpEvent) return KeyEventResult.ignored;
    final count = current.suggestions.length;
    final highlighted = _highlighted.clamp(0, count - 1);
    final keyboard = HardwareKeyboard.instance;
    final modified =
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed;
    if (modified) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        setState(() => _highlighted = (highlighted + 1) % count);
      case LogicalKeyboardKey.arrowUp:
        setState(() => _highlighted = (highlighted - 1 + count) % count);
      case LogicalKeyboardKey.tab ||
          LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter:
        if (event is KeyDownEvent) {
          _accept(current.name, current.suggestions[highlighted]);
        }
      case LogicalKeyboardKey.escape:
        setState(() => _suggesting = false);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _accept(NameBeingTyped name, FormulaSuggestion suggestion) {
    final next = acceptFormulaSuggestion(_controller.value, name, suggestion);
    setState(() => _suggesting = false);
    _controller.value = next;
    _save(next.text);
    _focus.requestFocus();
  }

  void _insert(String text) {
    final next = insertIntoFormula(
      _controller.value,
      text,
      inCalcCell: widget.isCalcCell,
    );
    _controller.value = next;
    _save(next.text);
    _focus.requestFocus();
  }

  void _onTyped(String text) {
    setState(() {
      _suggesting = true;
      _highlighted = 0;
    });
    _save(text);
  }

  /// Puts the cursor at the end of the text, to complete the formula. Not when
  /// the user clicks in the field to choose where to write, nor when a menu
  /// gives focus back to it: the cursor then stays where it is.
  void _takeFocus() {
    if (!_focus.hasFocus) {
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    }
    _focus.requestFocus();
  }

  @override
  void didUpdateWidget(_FormulaField old) {
    super.didUpdateWidget(old);
    // As long as the same thing is being edited, the field is the source of
    // truth: the saved value arrives with a delay, and copying it here would
    // erase what has just been typed or inserted.
    if (old.identity != widget.identity) {
      _echoes.clear();
      _suggesting = false;
      _controller.text = widget.text;
      if (widget.autofocus) _takeFocus();
    } else if (widget.text != old.text &&
        widget.text != _controller.text &&
        !_echoes.contains(widget.text)) {
      // The saved text has changed without coming from this field (Ctrl+Z, for
      // example): the field takes it over.
      _echoes.clear();
      _suggesting = false;
      _controller.value = TextEditingValue(
        text: widget.text,
        selection: TextSelection.collapsed(offset: widget.text.length),
      );
    }
    // A click on the cell, even an already selected one, gives the input back
    // to the field: with the mouse, clicking outside the field takes its focus
    // away.
    if (old.focusSignal != widget.focusSignal) _takeFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    WorkbookFields.unregister(_focus);
    _focus.dispose();
    super.dispose();
  }

  /// Texts sent to be saved since the last load. They come back with a delay,
  /// sometimes out of order: recognizing them avoids overwriting what is being
  /// typed.
  final Set<String> _echoes = {};

  void _save(String text) {
    _echoes.add(text);
    widget.onChanged(text);
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(
        color: error == null ? AppColors.fieldBorder : AppColors.danger,
        width: error == null ? 1 : 2,
      ),
    );
    // The error message is on the same line as the field, on at most two lines
    // no taller than it: the bar keeps its height, and the grid does not jump
    // on every character during input, where almost all the intermediate
    // states are errors.
    return Row(
      children: [
        ?widget.leading,
        Expanded(
          flex: 3,
          child: Semantics(
            label: widget.label,
            child: OverlayPortal.overlayChildLayoutBuilder(
              controller: _suggestionPanel,
              overlayChildBuilder: _buildSuggestionPanel,
              child: SizedBox(
                height: 32,
                child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  // Every keystroke is saved: if the field selected everything
                  // when receiving focus, one key would erase the formula of the
                  // whole column.
                  selectAllOnFocus: false,
                  onChanged: _onTyped,
                  autocorrect: false,
                  enableSuggestions: false,
                  textAlignVertical: TextAlignVertical.center,
                  style: AppText.mono.copyWith(color: AppColors.text),
                  decoration: InputDecoration(
                    hintText: widget.hint,
                    hintStyle: AppText.mono.copyWith(
                      color: AppColors.textMuted,
                    ),
                    border: border,
                    enabledBorder: border,
                    focusedBorder: border.copyWith(
                      borderSide: BorderSide(
                        color: error == null
                            ? AppColors.accent
                            : AppColors.danger,
                        width: 2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        FormulaFunctionsButton(
          functions: widget.functions,
          onChosen: (function) => _insert('${function.name}('),
        ),
        const SizedBox(width: 4),
        FormulaColumnsButton(
          columns: widget.columns,
          onChosen: (column) => _insert(formulaReference(column)),
        ),
        if (error != null) ...[
          const SizedBox(width: 12),
          Flexible(
            flex: 2,
            child: Semantics(
              liveRegion: true,
              child: Tooltip(
                message: formulaErrorMessage(error),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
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
                        formulaErrorMessage(error),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        // Two lines of 12 × 1.3 px fit in the 32 px of the
                        // field.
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
          ),
        ] else if (widget.note != null) ...[
          const SizedBox(width: 10),
          Text(
            widget.note!,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ],
    );
  }

  Widget _buildSuggestionPanel(
    BuildContext context,
    OverlayChildLayoutInfo layout,
  ) => ListenableBuilder(
    // The caret moves without a keystroke, and the focus goes elsewhere.
    listenable: Listenable.merge([_controller, _focus]),
    builder: (context, _) {
      final current = _currentSuggestions();
      if (current == null) return const SizedBox.shrink();
      final field = MatrixUtils.transformRect(
        layout.childPaintTransform,
        Offset.zero & layout.childSize,
      );
      return CustomSingleChildLayout(
        delegate: PanelBelowLayout(field),
        // The panel is part of the field: clicking it with the mouse does not
        // take its focus away.
        child: TextFieldTapRegion(
          child: FormulaSuggestionPanel(
            fieldWidth: field.width,
            suggestions: current.suggestions,
            highlighted: _highlighted.clamp(0, current.suggestions.length - 1),
            onAccept: (suggestion) => _accept(current.name, suggestion),
          ),
        ),
      );
    },
  );
}

/// The formula applies to all the rows: it is reached by selecting a cell or
/// the column.
class FormulaEditor extends ConsumerWidget {
  const FormulaEditor({super.key, required this.column});

  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formulas = ref.watch(sheetFormulasProvider(column.sheetId));
    final values = formulas.column(column.id);
    return _FormulaField(
      key: const Key('formula-editor'),
      identity: column.id.value,
      text: column.formula,
      onChanged: (text) =>
          ref.read(workbookServiceProvider).setFormula(column, text),
      label: 'Formule de la colonne',
      hint: 'Quantité × Prix',
      functions: formulas.functions,
      // Citing itself would be a loop.
      columns: [
        for (final other in formulas.columns)
          if (other.id != column.id) other,
      ],
      columnsAfterPath: (path) => switch (formulas.columnsAfterPath(path)) {
        null => null,
        final linkedColumns => [
          for (final other in linkedColumns)
            if (other.id != column.id) other,
        ],
      },
      // The field takes focus as soon as the column is picked, so that the
      // formula can be written right after choosing the Formula type.
      autofocus: true,
      focusSignal: ref.watch(editRequestProvider),
      error: values.error,
      note: 'Calculée pour chaque ligne de la colonne',
      leading: const Padding(
        padding: EdgeInsets.only(right: 10),
        child: Text(
          '=',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

/// For a calc cell at the bottom of the grid, or on a group row. The content is
/// a text, or a calculation starting with `=`.
class CalcEditor extends ConsumerWidget {
  const CalcEditor({super.key, required this.column, required this.selection});

  final ColumnDef column;

  /// Either a [CalcCellSelected] or a [GroupCalcSelected].
  final GridSelection selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = this.selection;
    final service = ref.read(workbookServiceProvider);
    final formulas = ref.watch(sheetFormulasProvider(column.sheetId));

    final String text;
    final String identity;
    final ValueChanged<String> save;
    if (selection is CalcCellSelected) {
      text = column.calcCells[selection.index] ?? '';
      identity = 'calc-${column.id.value}-${selection.index}';
      save = (next) => service.setCalcCell(column, selection.index, next);
    } else {
      // The content is the same for all the groups: switching groups does not
      // reload the field.
      text = column.groupCalc;
      identity = 'group-${column.id.value}';
      save = (next) => service.setGroupCalc(column, next);
    }
    // The error does not depend on the rows, so it is evaluated on the whole
    // table.
    final display = calcDisplay(formulas.calcCell(text));

    return _FormulaField(
      identity: identity,
      text: text,
      onChanged: save,
      label: 'Contenu de la case de calcul',
      hint: 'Texte, ou calcul : =Somme(Budget)',
      error: display.error,
      autofocus: true,
      focusSignal: ref.watch(editRequestProvider),
      functions: formulas.functions,
      columns: formulas.columns,
      columnsAfterPath: formulas.columnsAfterPath,
      isCalcCell: true,
    );
  }
}
