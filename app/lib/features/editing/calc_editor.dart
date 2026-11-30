import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/providers.dart';
import '../../shared/workbook_fields.dart';
import '../formulas/formula_text.dart';
import '../grid/grid_providers.dart';

/// The text is saved on every keystroke. The field is the source of truth: it
/// is only realigned on the saved value when [identity] changes (another column
/// or another calc cell was picked) or when that value was changed elsewhere
/// (an undo, for example), so as never to overwrite what is being typed.
class _FormulaField extends StatefulWidget {
  const _FormulaField({
    super.key,
    required this.identity,
    required this.text,
    required this.onChanged,
    required this.label,
    required this.hint,
    required this.error,
    this.autofocus = false,
    this.focusSignal = 0,
    this.leading,
    this.trailing = const [],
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

  /// Whether to take focus as soon as [identity] changes.
  final bool autofocus;

  /// The field takes focus back every time this value changes: it counts the
  /// clicks on a cell (see [editRequestProvider]).
  final int focusSignal;
  final Widget? leading;

  /// Placed after the field; they receive what they need to write in it.
  final List<Widget> trailing;

  /// Shown when there is no error.
  final String? note;

  @override
  State<_FormulaField> createState() => _FormulaFieldState();
}

class _FormulaFieldState extends State<_FormulaField> {
  late final _controller = TextEditingController(text: widget.text);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Every keystroke is saved: Ctrl+Z undoes in the workbook, where the whole
    // input counts as a single change.
    WorkbookFields.register(_focus);
    if (widget.autofocus) _takeFocus();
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
      _controller.text = widget.text;
      if (widget.autofocus) _takeFocus();
    } else if (widget.text != old.text &&
        widget.text != _controller.text &&
        !_echoes.contains(widget.text)) {
      // The saved text has changed without coming from this field (Ctrl+Z, for
      // example): the field takes it over.
      _echoes.clear();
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

  /// Meant for the function buttons.
  void append(String text) {
    final next = _controller.text + text;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _save(next);
    _takeFocus();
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
    // The error message is on the same line as the field: the bar keeps its
    // height, and the grid does not jump on every character during input, where
    // almost all the intermediate states are errors.
    return Row(
      children: [
        ?widget.leading,
        Expanded(
          flex: 3,
          child: Semantics(
            label: widget.label,
            child: SizedBox(
              height: 32,
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                // Every keystroke is saved: if the field selected everything
                // when receiving focus, one key would erase the formula of the
                // whole column.
                selectAllOnFocus: false,
                onChanged: _save,
                autocorrect: false,
                enableSuggestions: false,
                textAlignVertical: TextAlignVertical.center,
                style: AppText.mono.copyWith(color: AppColors.text),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: AppText.mono.copyWith(color: AppColors.textMuted),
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
                  children: [
                    const AppIcon(
                      AppIcons.error,
                      size: 14,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        formulaErrorMessage(error),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.4,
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
        // The buttons are part of the field: clicking them with the mouse does
        // not take its focus away.
        for (final button in widget.trailing) TextFieldTapRegion(child: button),
      ],
    );
  }
}

/// The formula applies to all the rows: it is reached by selecting a cell or
/// the column.
class FormulaEditor extends ConsumerWidget {
  const FormulaEditor({super.key, required this.column});

  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = ref
        .watch(sheetFormulasProvider(column.sheetId))
        .column(column.id);
    return _FormulaField(
      key: const Key('formula-editor'),
      identity: column.id.value,
      text: column.formula,
      onChanged: (text) =>
          ref.read(workbookServiceProvider).setFormula(column, text),
      label: 'Formule de la colonne',
      hint: 'Quantité × Prix',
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
class CalcEditor extends ConsumerStatefulWidget {
  const CalcEditor({super.key, required this.column, required this.selection});

  final ColumnDef column;

  /// Either a [CalcCellSelected] or a [GroupCalcSelected].
  final GridSelection selection;

  @override
  ConsumerState<CalcEditor> createState() => _CalcEditorState();
}

class _CalcEditorState extends ConsumerState<CalcEditor> {
  final _field = GlobalKey<_FormulaFieldState>();

  @override
  Widget build(BuildContext context) {
    final column = widget.column;
    final selection = widget.selection;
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
      key: _field,
      identity: identity,
      text: text,
      onChanged: save,
      label: 'Contenu de la case de calcul',
      hint: 'Texte, ou calcul : =Somme(Budget)',
      error: display.error,
      autofocus: true,
      focusSignal: ref.watch(editRequestProvider),
      trailing: [
        for (final function in formulas.functions)
          if (function.kind == FormulaFunctionKind.column)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: OutlinedButton(
                style:
                    OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.standard,
                      minimumSize: const Size(0, 28),
                      maximumSize: const Size(double.infinity, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      foregroundColor: AppColors.text,
                      backgroundColor: AppColors.surface,
                      side: const BorderSide(color: AppColors.fieldBorder),
                      textStyle: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ).copyWith(
                      overlayColor: const WidgetStatePropertyAll(
                        AppColors.hover,
                      ),
                    ),
                onPressed: () {
                  final field = _field.currentState;
                  if (field == null) return;
                  final current = field._controller.text;
                  final lead = current.trim().isEmpty
                      ? calcPrefix
                      : (RegExp(r'[=(\s]$').hasMatch(current) ? '' : ' ');
                  field.append('$lead${function.name}(');
                },
                child: Text(function.name),
              ),
            ),
      ],
    );
  }
}
