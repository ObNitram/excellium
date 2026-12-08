import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/segmented.dart';
import '../editing/formula_browsers.dart';
import '../editing/formula_suggestions.dart';
import '../formulas/formula_text.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';

/// Wide enough for "Non", "Avertissement" and "Erreur" side by side.
const double columnConstraintsPanelWidth = 400;

/// "Aucune", "1 active", "3 actives": beside the entry of the column menu.
String constraintsSummary(ColumnDef column) =>
    switch (column.constraints.count) {
      0 => 'Aucune',
      1 => '1 active',
      final count => '$count actives',
    };

/// The constraints of a column, each with its severity. Every change is saved
/// at once, and undone by Ctrl+Z.
class ColumnConstraintsPanel extends ConsumerWidget {
  const ColumnConstraintsPanel({super.key, required this.column});

  /// As the panel was opened with: the panel follows the column as it is
  /// stored.
  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref
            .watch(columnsProvider(column.sheetId))
            .value
            ?.where((other) => other.id == column.id)
            .firstOrNull ??
        column;
    final constraints = current.constraints;
    final formulas = ref.watch(sheetFormulasProvider(column.sheetId));
    // Read now: a condition is also saved when the panel closes, once this
    // widget can no longer read anything.
    final service = ref.read(workbookServiceProvider);
    // Applied to the constraints as stored, not as last shown: a condition
    // saved when its field loses the focus to a click on Obligatoire is not
    // overwritten by the change of Obligatoire.
    void save(ColumnConstraints Function(ColumnConstraints stored) update) =>
        service.updateColumnConstraints(current, update);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Contraintes de la colonne'),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _Constraint(
                title: 'Obligatoire',
                help: 'Une ligne remplie ne laisse pas cette cellule vide.',
                child: _SeverityOrOff(
                  key: const Key('constraint-not-empty'),
                  selected: constraints.notEmpty,
                  onSelected: (severity) =>
                      save((stored) => stored.withNotEmpty(severity)),
                ),
              ),
              if (current.type.acceptsUniqueConstraint)
                _Constraint(
                  title: 'Unique',
                  help:
                      'Deux lignes n\'ont pas la même valeur ; les textes '
                      'sont comparés sans leurs majuscules.',
                  child: _SeverityOrOff(
                    key: const Key('constraint-unique'),
                    selected: constraints.unique,
                    onSelected: (severity) =>
                        save((stored) => stored.withUnique(severity)),
                  ),
                ),
              _Constraint(
                title: 'Conditions',
                help:
                    'Des formules vraies ou fausses, vérifiées pour chaque '
                    'cellule remplie, qui citent la colonne par son nom : '
                    '${_conditionExamples(current)}. Le message, facultatif, '
                    's\'affiche à la place de la formule.',
                child: _ConditionsEditor(
                  key: ValueKey('constraint-conditions-${current.id.value}'),
                  formulas: formulas,
                  conditions: constraints.conditions,
                  onChanged: (conditions) =>
                      save((stored) => stored.withConditions(conditions)),
                ),
              ),
            ],
          ),
        ),
        const PanelNote(
          'Avertissement : la valeur est acceptée, et signalée sur la cellule '
          'et en haut à droite. Erreur : la valeur est refusée à la saisie ; '
          'celles déjà saisies restent, signalées.',
        ),
      ],
    );
  }

  /// Written with the name of [column]: a minimum and a maximum for an
  /// ordered type, a rule for the others.
  static String _conditionExamples(ColumnDef column) {
    final self = formulaReference(column);
    return switch (column.type) {
      ColumnType.date => '=$self >= Début, =$self <= Aujourdhui() + 30',
      ColumnType.duration => '=$self > 0, =$self <= 8 h',
      ColumnType.percent => '=$self >= 0, =$self <= 100',
      ColumnType.number ||
      ColumnType.quantity => '=$self >= 0, =$self <= Budget × 1,1',
      ColumnType.event => '=Début($self) >= Aujourdhui()',
      ColumnType.boolean => '=Ou(Non($self); Montant > 0)',
      _ => '=Montant > 0, =Et(Quantité > 0; Prix > 0)',
    };
  }
}

class _Constraint extends StatelessWidget {
  const _Constraint({required this.title, required this.child, this.help});

  final String title;
  final String? help;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSubtle,
          ),
        ),
        if (help case final help?) ...[
          const SizedBox(height: 2),
          Text(help, style: AppText.help),
        ],
        const SizedBox(height: 6),
        child,
      ],
    ),
  );
}

class _SeverityOrOff extends StatelessWidget {
  const _SeverityOrOff({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final ConstraintSeverity? selected;
  final ValueChanged<ConstraintSeverity?> onSelected;

  @override
  Widget build(BuildContext context) => Segmented<ConstraintSeverity?>(
    expanded: true,
    padding: 8,
    selected: selected,
    onSelected: onSelected,
    options: const [
      (value: null, label: 'Non', icon: null),
      (value: ConstraintSeverity.warning, label: 'Avertissement', icon: null),
      (value: ConstraintSeverity.error, label: 'Erreur', icon: null),
    ],
  );
}

/// The conditions of a column, one editor each, and a button that adds one.
/// An added condition stays a draft, not saved, until its formula gives true
/// or false.
class _ConditionsEditor extends StatefulWidget {
  const _ConditionsEditor({
    super.key,
    required this.formulas,
    required this.conditions,
    required this.onChanged,
  });

  /// The formulas of the sheet of the column, to check a condition.
  final SheetFormulas formulas;

  final List<ConstraintCondition> conditions;
  final ValueChanged<List<ConstraintCondition>> onChanged;

  @override
  State<_ConditionsEditor> createState() => _ConditionsEditorState();
}

class _ConditionsEditorState extends State<_ConditionsEditor> {
  /// As last saved here, ahead of the store, so that a draft just saved keeps
  /// its editor, and its focus, until the store shows it.
  late List<ConstraintCondition> _conditions = widget.conditions;

  /// One per condition, so that each editor keeps its own field when another
  /// condition is removed.
  late List<int> _editorIds = [for (var i = 0; i < _conditions.length; i++) i];
  late int _nextEditorId = _conditions.length;

  int? _draftEditorId;

  /// Saved here, in order, and not shown by the store yet.
  final _savedNotYetStored = <List<ConstraintCondition>>[];

  @override
  void didUpdateWidget(_ConditionsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(widget.conditions, oldWidget.conditions)) return;
    // A save made here, coming back from the store: the editors are level
    // with it, or ahead of it when other saves followed.
    final echoed = _savedNotYetStored.indexWhere(
      (saved) => listEquals(saved, widget.conditions),
    );
    if (echoed >= 0) {
      _savedNotYetStored.removeRange(0, echoed + 1);
      return;
    }
    // Undone, or changed by the assistant: the editors start again from the
    // conditions as stored.
    _savedNotYetStored.clear();
    _conditions = widget.conditions;
    _editorIds = [for (final _ in _conditions) _nextEditorId++];
  }

  void _save(List<ConstraintCondition> conditions, List<int> editorIds) {
    _savedNotYetStored.add(conditions);
    setState(() {
      _conditions = conditions;
      _editorIds = editorIds;
    });
    widget.onChanged(conditions);
  }

  /// [condition] is `null` when the editor is emptied or removed. An editor
  /// already removed still reports its field when it is disposed: ignored.
  void _changed(int editorId, ConstraintCondition? condition) {
    if (editorId == _draftEditorId) {
      if (condition == null) {
        setState(() => _draftEditorId = null);
        return;
      }
      _draftEditorId = null;
      _save([..._conditions, condition], [..._editorIds, editorId]);
      return;
    }
    final index = _editorIds.indexOf(editorId);
    if (index < 0) return;
    if (condition == null) {
      _save(
        [..._conditions]..removeAt(index),
        [..._editorIds]..removeAt(index),
      );
    } else {
      _save([..._conditions]..[index] = condition, _editorIds);
    }
  }

  Widget _editor(int editorId, ConstraintCondition? condition) =>
      _ConditionEditor(
        key: ValueKey(editorId),
        formulas: widget.formulas,
        condition: condition,
        onChanged: (changed) => _changed(editorId, changed),
      );

  @override
  Widget build(BuildContext context) {
    final draftEditorId = _draftEditorId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, condition) in _conditions.indexed)
          _editor(_editorIds[index], condition),
        if (draftEditorId != null) _editor(draftEditorId, null),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('constraint-add-condition'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.only(left: 6, right: 10),
            ),
            onPressed: draftEditorId != null
                ? null
                : () => setState(() => _draftEditorId = _nextEditorId++),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  AppIcons.plus,
                  size: 14,
                  color: draftEditorId != null
                      ? AppColors.disabled
                      : AppColors.accent,
                ),
                const SizedBox(width: 6),
                const Text('Ajouter une condition'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The formula of a condition, written with or without its leading `=`, its
/// severity, and its message. It is saved on Enter, when a field loses the
/// focus or when the panel closes, once its formula gives true or false; an
/// empty formula removes it.
class _ConditionEditor extends StatefulWidget {
  const _ConditionEditor({
    super.key,
    required this.formulas,
    required this.condition,
    required this.onChanged,
  });

  final SheetFormulas formulas;

  /// `null` for a condition being added.
  final ConstraintCondition? condition;

  final ValueChanged<ConstraintCondition?> onChanged;

  @override
  State<_ConditionEditor> createState() => _ConditionEditorState();
}

class _ConditionEditorState extends State<_ConditionEditor> {
  late final _formula = TextEditingController(
    text: _formulaText(widget.condition),
  );
  late final _message = TextEditingController(
    text: widget.condition?.message ?? '',
  );
  final _formulaFocus = FocusNode();
  final _messageFocus = FocusNode();

  /// Why the formula cannot be saved.
  String? _problem;

  /// Enter, then the loss of the focus that follows, save only once.
  late ConstraintCondition? _lastSaved = widget.condition;

  /// Kept while the condition is a draft, for when its formula reads.
  late ConstraintSeverity _severity =
      widget.condition?.severity ?? ConstraintSeverity.warning;

  /// The list of the columns or of the functions is open: the formula field
  /// lent it the focus, and gets it back with the chosen entry. A formula half
  /// written is not checked meanwhile.
  bool _browsing = false;

  static String _formulaText(ConstraintCondition? condition) =>
      condition == null ? '' : '$calcPrefix${condition.formula}';

  @override
  void initState() {
    super.initState();
    _formulaFocus.addListener(() {
      if (_formulaFocus.hasFocus) {
        _browsing = false;
      } else if (!_browsing && mounted) {
        _commit();
      }
    });
    _messageFocus.addListener(() {
      if (!_messageFocus.hasFocus && mounted) _commit();
    });
  }

  /// At the caret, after an `=` when the field is empty.
  void _insert(String text) {
    _formula.value = insertIntoFormula(_formula.value, text, inCalcCell: true);
    _formulaFocus.requestFocus();
  }

  Widget _browserButton(Widget button) => Listener(
    onPointerDown: (_) => _browsing = _formulaFocus.hasFocus,
    child: button,
  );

  @override
  void didUpdateWidget(_ConditionEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Undone, or changed elsewhere: the fields follow, unless they are being
    // typed in.
    if (widget.condition != oldWidget.condition) {
      _lastSaved = widget.condition;
      if (!_formulaFocus.hasFocus && !_messageFocus.hasFocus) _restoreFields();
    }
    if (widget.condition case final condition?) _severity = condition.severity;
  }

  @override
  void dispose() {
    // The panel closes while the condition is being typed.
    _commit(showsProblem: false);
    _formula.dispose();
    _message.dispose();
    _formulaFocus.dispose();
    _messageFocus.dispose();
    super.dispose();
  }

  void _restoreFields() {
    _formula.text = _formulaText(widget.condition);
    _message.text = widget.condition?.message ?? '';
    _problem = null;
  }

  /// The condition the fields hold (`null` when the formula is empty), or why
  /// it cannot be saved.
  ({ConstraintCondition? condition, String? problem}) _read() {
    var formula = _formula.text.trim();
    if (formula.startsWith(calcPrefix)) {
      formula = formula.substring(calcPrefix.length).trim();
    }
    if (formula.isEmpty) return (condition: null, problem: null);
    return switch (conditionProblem(formula, widget.formulas)) {
      null => (
        condition: ConstraintCondition(
          formula,
          _severity,
          message: _message.text.trim(),
        ),
        problem: null,
      ),
      ConditionProblem(:final error?) => (
        condition: null,
        problem: formulaErrorMessage(error),
      ),
      ConditionProblem(:final unitGiven) => (
        condition: null,
        problem:
            'Ce calcul donne un résultat de type '
            '${formulaUnitLabel(unitGiven!)} ; une condition donne Vrai ou '
            'Faux : une comparaison (Budget > 0), une colonne Booléen, ou Et, '
            'Ou, Non.',
      ),
    };
  }

  void _commit({bool showsProblem = true}) {
    final (:condition, :problem) = _read();
    if (showsProblem) setState(() => _problem = problem);
    if (problem != null || condition == _lastSaved) return;
    _lastSaved = condition;
    widget.onChanged(condition);
  }

  void _chooseSeverity(ConstraintSeverity severity) {
    setState(() => _severity = severity);
    if (_lastSaved case final condition? when condition.severity != severity) {
      _lastSaved = condition.withSeverity(severity);
      widget.onChanged(_lastSaved);
    }
  }

  Widget _field({
    required TextEditingController controller,
    required FocusNode focus,
    required String hint,
    bool autofocus = false,
    InputBorder? border,
  }) => SizedBox(
    height: 32,
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            setState(_restoreFields),
      },
      child: TextField(
        controller: controller,
        focusNode: focus,
        autofocus: autofocus,
        style: const TextStyle(fontSize: 13),
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          hintText: hint,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 6,
          ),
          enabledBorder: border,
          focusedBorder: border,
        ),
        onSubmitted: (_) => _commit(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The formula takes the whole width: it is often long.
          Row(
            children: [
              Expanded(
                child: _field(
                  controller: _formula,
                  focus: _formulaFocus,
                  hint: '=Fin >= Début',
                  autofocus: widget.condition == null,
                  border: problem == null
                      ? null
                      : fieldBorder(color: AppColors.danger),
                ),
              ),
              const SizedBox(width: 4),
              _browserButton(
                FormulaFunctionsButton(
                  functions: widget.formulas.functions,
                  onChosen: (function) => _insert('${function.name}('),
                ),
              ),
              _browserButton(
                FormulaColumnsButton(
                  columns: widget.formulas.columns,
                  onChosen: (column) => _insert(formulaReference(column)),
                ),
              ),
              IconBtn(
                tooltip: 'Retirer la condition',
                icon: AppIcons.delete,
                onPressed: () {
                  // Removed whatever its fields hold.
                  _lastSaved = null;
                  _formula.clear();
                  widget.onChanged(null);
                },
              ),
            ],
          ),
          if (problem != null) ...[
            const SizedBox(height: 4),
            Text(
              problem,
              style: const TextStyle(fontSize: 12, color: AppColors.danger),
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: _field(
                  controller: _message,
                  focus: _messageFocus,
                  hint: 'Message, facultatif',
                ),
              ),
              const SizedBox(width: 8),
              Segmented<ConstraintSeverity>(
                padding: 6,
                selected: _severity,
                onSelected: _chooseSeverity,
                options: const [
                  (
                    value: ConstraintSeverity.warning,
                    label: 'Avertissement',
                    icon: null,
                  ),
                  (
                    value: ConstraintSeverity.error,
                    label: 'Erreur',
                    icon: null,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
