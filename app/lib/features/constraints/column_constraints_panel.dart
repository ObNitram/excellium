import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/segmented.dart';
import '../editing/cell_input_error_text.dart';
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
    final type = current.type;
    final formulas = ref.watch(sheetFormulasProvider(column.sheetId));
    // Read now: a bound is also saved when the panel closes, once this widget
    // can no longer read anything.
    final service = ref.read(workbookServiceProvider);
    void save(ColumnConstraints next) =>
        service.setColumnConstraints(current, next);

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
                      save(constraints.withNotEmpty(severity)),
                ),
              ),
              if (type.acceptsUniqueConstraint)
                _Constraint(
                  title: 'Unique',
                  help:
                      'Deux lignes n\'ont pas la même valeur ; les textes '
                      'sont comparés sans leurs majuscules.',
                  child: _SeverityOrOff(
                    key: const Key('constraint-unique'),
                    selected: constraints.unique,
                    onSelected: (severity) =>
                        save(constraints.withUnique(severity)),
                  ),
                ),
              if (type.acceptsBoundConstraints) ...[
                _Constraint(
                  title: 'Minimum${_unitSuffix(current)}',
                  help:
                      'Une valeur, ou = suivi d\'une colonne ou d\'un calcul, '
                      'évalué pour chaque ligne : ${_computedExamples(type)}.',
                  child: _BoundEditor(
                    key: ValueKey('constraint-minimum-${current.id.value}'),
                    column: current,
                    formulas: formulas,
                    bound: constraints.minimum,
                    onChanged: (bound) => save(constraints.withMinimum(bound)),
                  ),
                ),
                _Constraint(
                  title: 'Maximum${_unitSuffix(current)}',
                  child: _BoundEditor(
                    key: ValueKey('constraint-maximum-${current.id.value}'),
                    column: current,
                    formulas: formulas,
                    bound: constraints.maximum,
                    onChanged: (bound) => save(constraints.withMaximum(bound)),
                  ),
                ),
              ],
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

  static String _computedExamples(ColumnType type) => switch (type) {
    ColumnType.date => '=Début, =Aujourdhui() + 7',
    ColumnType.duration => '=Estimation × 1,5',
    _ => '=Budget, =Budget × 1,1',
  };

  /// A bound is in the unit of the column, as its values.
  static String _unitSuffix(ColumnDef column) => switch (column) {
    ColumnDef(type: ColumnType.quantity, quantityUnit: final unit?) =>
      ' (${unit.symbol})',
    _ => '',
  };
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

/// The bound is typed like a cell of the column, or as `=` followed by a
/// formula computed for each row; the button beside the field picks another
/// column. It is saved on Enter, when the field loses the focus or when the
/// panel closes; an empty field removes it. Its severity is chosen beside it.
class _BoundEditor extends StatefulWidget {
  const _BoundEditor({
    super.key,
    required this.column,
    required this.formulas,
    required this.bound,
    required this.onChanged,
  });

  final ColumnDef column;

  /// The formulas of the sheet of [column], to check a computed bound.
  final SheetFormulas formulas;

  final ConstraintBound? bound;
  final ValueChanged<ConstraintBound?> onChanged;

  @override
  State<_BoundEditor> createState() => _BoundEditorState();
}

class _BoundEditorState extends State<_BoundEditor> {
  late final _controller = TextEditingController(text: _text(widget.bound));
  final _focus = FocusNode();

  /// Why the text of the field cannot be saved.
  String? _problem;

  /// Enter, then the loss of the focus that follows, save only once.
  late ConstraintBound? _lastSaved = widget.bound;

  /// Kept while there is no bound, for the one that will be typed.
  late ConstraintSeverity _severity =
      widget.bound?.severity ?? ConstraintSeverity.warning;

  static String _text(ConstraintBound? bound) => switch (bound) {
    null => '',
    ConstraintBound(:final formula?) => '$calcPrefix$formula',
    ConstraintBound(:final value) => cellInputText(value),
  };

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && mounted) _commit();
    });
  }

  @override
  void didUpdateWidget(_BoundEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Undone, or changed elsewhere: the field follows, unless it is being
    // typed in.
    if (widget.bound != oldWidget.bound) {
      _lastSaved = widget.bound;
      if (!_focus.hasFocus) {
        _controller.text = _text(widget.bound);
        _problem = null;
      }
    }
    if (widget.bound case final bound?) _severity = bound.severity;
  }

  @override
  void dispose() {
    // The panel closes while the bound is being typed.
    _commit(showsProblem: false);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// The bound the field holds (`null` when it is empty), or why it cannot be
  /// saved.
  ({ConstraintBound? bound, String? problem}) _read() {
    final column = widget.column;
    final text = _controller.text.trim();
    if (text.startsWith(calcPrefix)) {
      final formula = text.substring(calcPrefix.length).trim();
      return switch (computedBoundProblem(column, formula, widget.formulas)) {
        null => (
          bound: ConstraintBound.computed(formula, _severity),
          problem: null,
        ),
        final problem => (bound: null, problem: _problemText(problem)),
      };
    }
    return switch (parseCellInput(
      column.type,
      text,
      quantityUnit: column.quantityUnit,
    )) {
      CellInputOk(:final value) => (
        bound: value == null ? null : ConstraintBound(value, _severity),
        problem: null,
      ),
      CellInputRejected(:final error) => (
        bound: null,
        problem: cellInputErrorText(error, column.quantityUnit),
      ),
    };
  }

  String _problemText(ComputedBoundProblem problem) => switch (problem) {
    ComputedBoundProblem(:final error?) => formulaErrorMessage(error),
    ComputedBoundProblem(:final unitGiven?) =>
      'Ce calcul donne ${_kindOfResult(unitGiven)}, et la colonne attend '
          '${_kindOfValue(widget.column.type)}.',
    _ => '',
  };

  static String _kindOfResult(FormulaUnit unit) => switch (unit) {
    FormulaUnit.number || FormulaUnit.percent => 'un nombre',
    FormulaUnit.date => 'une date',
    FormulaUnit.duration => 'une durée',
    FormulaUnit.boolean => 'Vrai ou Faux',
    FormulaUnit.text => 'un texte',
  };

  static String _kindOfValue(ColumnType type) => switch (type) {
    ColumnType.date => 'une date',
    ColumnType.duration => 'une durée',
    _ => 'un nombre',
  };

  void _commit({bool showsProblem = true}) {
    final (:bound, :problem) = _read();
    if (showsProblem) setState(() => _problem = problem);
    if (problem != null || bound == _lastSaved) return;
    _lastSaved = bound;
    widget.onChanged(bound);
  }

  void _chooseSeverity(ConstraintSeverity severity) {
    setState(() => _severity = severity);
    if (_lastSaved case final bound? when bound.severity != severity) {
      _lastSaved = bound.withSeverity(severity);
      widget.onChanged(_lastSaved);
    }
  }

  void _useColumn(ColumnDef column) {
    _controller.text = '$calcPrefix${formulaReference(column)}';
    _commit();
  }

  /// The other columns of the sheet whose values a bound of the column can be
  /// compared with, Formula columns included.
  List<ColumnDef> _comparableColumns() => [
    for (final other in widget.formulas.columns)
      if (other.id != widget.column.id &&
          computedBoundProblem(
                widget.column,
                formulaReference(other),
                widget.formulas,
              ) ==
              null)
        other,
  ];

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final problemBorder = problem == null
        ? null
        : fieldBorder(color: AppColors.danger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 32,
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape): () =>
                        setState(() {
                          _controller.text = _text(widget.bound);
                          _problem = null;
                        }),
                  },
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    style: const TextStyle(fontSize: 13),
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      hintText: widget.column.type == ColumnType.date
                          ? 'JJ/MM/AAAA'
                          : 'Aucun',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      enabledBorder: problemBorder,
                      focusedBorder: problemBorder,
                    ),
                    onSubmitted: (_) => _commit(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Popover(
              width: 240,
              anchorBuilder: (context, toggle, isOpen) => IconBtn(
                tooltip: 'Prendre la valeur d\'une autre colonne',
                icon: AppIcons.columns,
                on: isOpen,
                onPressed: toggle,
              ),
              panelBuilder: (context, close) => _ColumnChoices(
                columns: _comparableColumns(),
                onChosen: (column) {
                  close();
                  _useColumn(column);
                },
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
                (value: ConstraintSeverity.error, label: 'Erreur', icon: null),
              ],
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
      ],
    );
  }
}

class _ColumnChoices extends StatelessWidget {
  const _ColumnChoices({required this.columns, required this.onChosen});

  final List<ColumnDef> columns;
  final ValueChanged<ColumnDef> onChosen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const PanelTitle('Colonne'),
      if (columns.isEmpty)
        const PanelNote('Aucune autre colonne de ce type dans la feuille.'),
      for (final column in columns)
        PanelItem(
          icon: column.type.icon,
          label: columnTitle(column),
          onTap: () => onChosen(column),
        ),
    ],
  );
}
