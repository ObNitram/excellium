import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/popover.dart';
import '../formulas/formula_text.dart';
import '../grid/column_type_ui.dart';
import 'formula_signature.dart';

sealed class FormulaSuggestion {
  const FormulaSuggestion();

  String get label;
}

final class FunctionSuggestion extends FormulaSuggestion {
  const FunctionSuggestion(this.function);

  final FormulaFunctionInfo function;

  @override
  String get label => function.name;
}

final class ColumnSuggestion extends FormulaSuggestion {
  const ColumnSuggestion(this.column);

  final ColumnDef column;

  @override
  String get label => formulaReference(column);
}

/// The name under the caret: [start] and [end] delimit what a suggestion
/// replaces, [prefix] is what was typed of it before the caret.
typedef NameBeingTyped = ({
  int start,
  int end,
  String prefix,

  /// After an opening bracket, where only a column can be written.
  bool inBrackets,
});

/// The dot belongs to function names such as `Arrondi.Sup`.
final _nameCharacter = RegExp(r'[\p{L}\p{N}_.]', unicode: true);
final _nameFirstCharacter = RegExp(r'[\p{L}_]', unicode: true);
final _wordSeparator = RegExp(r'[^\p{L}\p{N}_]+', unicode: true);

/// The closing quote of each opening one, as the formulas read texts.
const _closingQuotes = {'"': '"', '“': '”', '«': '»'};

/// Whether [caret] is in a text between quotes (`Statut = "Fa`), where a word
/// is not a name.
bool _insideText(String text, int formulaStart, int caret) {
  String? closingQuote;
  for (var index = formulaStart; index < caret; index++) {
    final char = text[index];
    if (closingQuote == null) {
      closingQuote = _closingQuotes[char];
    } else if (char == closingQuote) {
      closingQuote = null;
    }
  }
  return closingQuote != null;
}

final _space = RegExp(r'\s');
final _digit = RegExp(r'\d');

/// `null` when the caret is not at the end of a name, or when there is a
/// selection. With [afterCalcPrefix], only in a calculation (`=Somme(…`), not
/// in the free text of a calc cell.
NameBeingTyped? nameBeingTyped(
  TextEditingValue value, {
  required bool afterCalcPrefix,
}) {
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  final text = value.text;
  final caret = selection.baseOffset;
  var formulaStart = 0;
  if (afterCalcPrefix) {
    final leadingSpaces = text.length - text.trimLeft().length;
    if (!text.startsWith(calcPrefix, leadingSpaces)) return null;
    formulaStart = leadingSpaces + calcPrefix.length;
  }
  if (caret < formulaStart || caret > text.length) return null;
  if (_insideText(text, formulaStart, caret)) return null;

  // A column name with spaces is written in brackets: everything after the
  // opening one is part of the name.
  final opening = caret == 0 ? -1 : text.lastIndexOf('[', caret - 1);
  if (opening >= formulaStart &&
      !text.substring(opening, caret).contains(']')) {
    final closing = text.indexOf(']', caret);
    final nextOpening = text.indexOf('[', caret);
    final closesThisName =
        closing >= 0 && (nextOpening < 0 || closing < nextOpening);
    return (
      start: opening,
      end: closesThisName ? closing + 1 : caret,
      prefix: text.substring(opening + 1, caret),
      inBrackets: true,
    );
  }

  var start = caret;
  while (start > formulaStart && _nameCharacter.hasMatch(text[start - 1])) {
    start--;
  }
  // A number is not a name: `2` in `Prix × 2`. Letters glued to it, or after
  // it and a space, are the unit of a duration, `h` in `2h` or `2 h`.
  if (start == caret || !_nameFirstCharacter.hasMatch(text[start])) {
    return null;
  }
  var beforeName = start;
  while (beforeName > formulaStart && _space.hasMatch(text[beforeName - 1])) {
    beforeName--;
  }
  if (beforeName > formulaStart && _digit.hasMatch(text[beforeName - 1])) {
    return null;
  }
  var end = caret;
  while (end < text.length && _nameCharacter.hasMatch(text[end])) {
    end++;
  }
  return (
    start: start,
    end: end,
    prefix: text.substring(start, caret),
    inBrackets: false,
  );
}

/// The functions first, as in the help; then the columns whose name starts
/// with the prefix, then those with a word that starts with it ("fin" finds
/// "Date de fin"). Case and accents are ignored.
List<FormulaSuggestion> formulaSuggestions(
  NameBeingTyped name, {
  required List<FormulaFunctionInfo> functions,
  required List<ColumnDef> columns,
}) {
  final prefix = normalizeFormulaName(name.prefix);
  bool startsWithPrefix(String candidate) =>
      normalizeFormulaName(candidate).startsWith(prefix);
  bool hasWordStartingWithPrefix(String candidate) =>
      normalizeFormulaName(candidate)
          .split(_wordSeparator)
          .any((word) => word.startsWith(prefix));

  final namedColumns = [
    for (final column in columns)
      if (column.name.trim().isNotEmpty) column,
  ];
  return [
    if (!name.inBrackets)
      for (final function in functions)
        if (startsWithPrefix(function.name)) FunctionSuggestion(function),
    for (final column in namedColumns)
      if (startsWithPrefix(column.name)) ColumnSuggestion(column),
    for (final column in namedColumns)
      if (!startsWithPrefix(column.name) &&
          hasWordStartingWithPrefix(column.name))
        ColumnSuggestion(column),
    // A column without a name is cited by its letter.
    if (!name.inBrackets && prefix.isNotEmpty)
      for (final column in columns)
        if (column.name.trim().isEmpty && startsWithPrefix(column.letter))
          ColumnSuggestion(column),
  ];
}

/// Replaces [name] with [suggestion]. A function comes with its opening
/// parenthesis, so that its argument can be typed right away.
TextEditingValue acceptFormulaSuggestion(
  TextEditingValue value,
  NameBeingTyped name,
  FormulaSuggestion suggestion,
) {
  final text = value.text;
  final String inserted;
  final int caret;
  switch (suggestion) {
    case FunctionSuggestion(:final function):
      final parenthesisAlreadyThere = text.startsWith('(', name.end);
      inserted = parenthesisAlreadyThere ? function.name : '${function.name}(';
      caret = name.start + inserted.length + (parenthesisAlreadyThere ? 1 : 0);
    case ColumnSuggestion(:final column):
      inserted = formulaReference(column);
      caret = name.start + inserted.length;
  }
  return TextEditingValue(
    text: text.replaceRange(name.start, name.end, inserted),
    selection: TextSelection.collapsed(offset: caret),
  );
}

final _endsWithName = RegExp(r'[\p{L}\p{N}_\])]$', unicode: true);

/// Writes [inserted] at the caret, or in place of the selection, separated by a
/// space from a name written just before. An empty calc cell also receives its
/// `=`.
TextEditingValue insertIntoFormula(
  TextEditingValue value,
  String inserted, {
  required bool inCalcCell,
}) {
  final text = value.text;
  if (inCalcCell && text.trim().isEmpty) {
    final calculation = '$calcPrefix$inserted';
    return TextEditingValue(
      text: calculation,
      selection: TextSelection.collapsed(offset: calculation.length),
    );
  }
  final selection = value.selection.isValid
      ? value.selection
      : TextSelection.collapsed(offset: text.length);
  final before = text.substring(0, selection.start);
  final separated = '${_endsWithName.hasMatch(before) ? ' ' : ''}$inserted';
  return TextEditingValue(
    text: text.replaceRange(selection.start, selection.end, separated),
    selection: TextSelection.collapsed(
      offset: selection.start + separated.length,
    ),
  );
}

/// Placed under the formula field, which keeps the focus and the keyboard: the
/// arrows move [highlighted], Tab or Enter accept it.
class FormulaSuggestionPanel extends StatefulWidget {
  const FormulaSuggestionPanel({
    super.key,
    required this.fieldWidth,
    required this.suggestions,
    required this.highlighted,
    required this.onAccept,
  });

  /// The keyboard help would not fit in less.
  static const double _smallestWidth = 360;
  static const double _largestListHeight = 300;

  /// The panel is as wide as its field.
  final double fieldWidth;
  final List<FormulaSuggestion> suggestions;
  final int highlighted;
  final ValueChanged<FormulaSuggestion> onAccept;

  @override
  State<FormulaSuggestionPanel> createState() => _FormulaSuggestionPanelState();
}

class _FormulaSuggestionPanelState extends State<FormulaSuggestionPanel> {
  final _highlightedKey = GlobalKey();

  @override
  void didUpdateWidget(FormulaSuggestionPanel old) {
    super.didUpdateWidget(old);
    if (old.highlighted == widget.highlighted) return;
    final policy = widget.highlighted > old.highlighted
        ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
        : ScrollPositionAlignmentPolicy.keepVisibleAtStart;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final highlighted = _highlightedKey.currentContext;
      if (highlighted == null || !highlighted.mounted) return;
      Scrollable.ensureVisible(highlighted, alignmentPolicy: policy);
    });
  }

  /// The functions and the columns are told apart by a title above each group.
  /// Scrolling to the first suggestion of a group also reveals its title.
  Widget _buildEntry(int index, FormulaSuggestion suggestion) {
    final highlighted = index == widget.highlighted;
    final item = _SuggestionItem(
      suggestion: suggestion,
      highlighted: highlighted,
      onTap: () => widget.onAccept(suggestion),
    );
    final startsGroup =
        index == 0 ||
        widget.suggestions[index - 1].runtimeType != suggestion.runtimeType;
    final key = highlighted ? _highlightedKey : null;
    if (!startsGroup) return KeyedSubtree(key: key, child: item);
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelTitle(switch (suggestion) {
          FunctionSuggestion() => 'Fonctions',
          ColumnSuggestion() => 'Colonnes',
        }),
        item,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = widget.suggestions;
    return Semantics(
      container: true,
      label: 'Suggestions',
      child: Container(
        key: const Key('formula-suggestions'),
        width: math.max(
          widget.fieldWidth,
          FormulaSuggestionPanel._smallestWidth,
        ),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.headerLine),
          boxShadow: AppShadows.panel,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxHeight: FormulaSuggestionPanel._largestListHeight,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(Popover.padding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, suggestion) in suggestions.indexed)
                        _buildEntry(index, suggestion),
                    ],
                  ),
                ),
              ),
              const PanelDivider(),
              const _KeyboardHelp(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionItem extends StatelessWidget {
  const _SuggestionItem({
    required this.suggestion,
    required this.highlighted,
    required this.onTap,
  });

  final FormulaSuggestion suggestion;

  /// Only the highlighted function shows its description and its signature.
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final suggestion = this.suggestion;
    final (icon, typeLabel) = switch (suggestion) {
      FunctionSuggestion() => (AppIcons.formula, null),
      ColumnSuggestion(:final column) => (
        column.type.icon,
        columnTypeLabel(column),
      ),
    };
    final function = suggestion is FunctionSuggestion
        ? suggestion.function
        : null;
    final showsDetail = highlighted && function != null;

    return Semantics(
      button: true,
      selected: highlighted,
      label: '${suggestion.label}, ${typeLabel ?? 'fonction'}',
      excludeSemantics: true,
      child: Material(
        color: highlighted ? AppColors.hover : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 0, 10, showsDetail ? 8 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 32,
                  child: Row(
                    children: [
                      AppIcon(icon, size: 14, color: AppColors.textMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          suggestion.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.mono.copyWith(
                            fontSize: 13,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      if (typeLabel != null) ...[
                        const SizedBox(width: 10),
                        Text(
                          typeLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (showsDetail)
                  Padding(
                    padding: const EdgeInsets.only(left: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (function.description.isNotEmpty) ...[
                          Text(function.description, style: AppText.help),
                          const SizedBox(height: 4),
                        ],
                        Text.rich(_signatureSpan(function)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `Arrondi(valeur : Numérique; [décimales : Entier])`, as in the list of
/// every function.
TextSpan _signatureSpan(FormulaFunctionInfo function) {
  final style = AppText.mono.copyWith(color: AppColors.text);
  return TextSpan(
    style: style,
    children: [
      TextSpan(text: function.name),
      formulaParametersSpan(function, style: style),
    ],
  );
}

class _KeyboardHelp extends StatelessWidget {
  const _KeyboardHelp();

  @override
  Widget build(BuildContext context) {
    const text = TextStyle(fontSize: 12, color: AppColors.textMuted);
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        children: [
          _KeyCap('Tab'),
          SizedBox(width: 6),
          Text('pour accepter', style: text),
          SizedBox(width: 14),
          _KeyCap('↑'),
          SizedBox(width: 3),
          _KeyCap('↓'),
          SizedBox(width: 6),
          Text('pour naviguer', style: text),
        ],
      ),
    );
  }
}

class _KeyCap extends StatelessWidget {
  const _KeyCap(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 18),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: AppColors.header,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: AppColors.headerLine),
    ),
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 11, color: AppColors.textSubtle),
    ),
  );
}
