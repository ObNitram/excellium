import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/segmented.dart';
import '../editing/cell_input_error_text.dart';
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
                  child: _BoundEditor(
                    key: ValueKey('constraint-minimum-${current.id.value}'),
                    column: current,
                    bound: constraints.minimum,
                    onChanged: (bound) => save(constraints.withMinimum(bound)),
                  ),
                ),
                _Constraint(
                  title: 'Maximum${_unitSuffix(current)}',
                  child: _BoundEditor(
                    key: ValueKey('constraint-maximum-${current.id.value}'),
                    column: current,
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

/// The bound is typed like a cell of the column, and saved on Enter, when the
/// field loses the focus or when the panel closes; an empty field removes it.
/// Its severity is chosen beside it.
class _BoundEditor extends StatefulWidget {
  const _BoundEditor({
    super.key,
    required this.column,
    required this.bound,
    required this.onChanged,
  });

  final ColumnDef column;
  final ConstraintBound? bound;
  final ValueChanged<ConstraintBound?> onChanged;

  @override
  State<_BoundEditor> createState() => _BoundEditorState();
}

class _BoundEditorState extends State<_BoundEditor> {
  late final _controller = TextEditingController(text: _text(widget.bound));
  final _focus = FocusNode();
  CellInputError? _error;

  /// Enter, then the loss of the focus that follows, save only once.
  late ConstraintBound? _lastSaved = widget.bound;

  /// Kept while there is no bound, for the one that will be typed.
  late ConstraintSeverity _severity =
      widget.bound?.severity ?? ConstraintSeverity.warning;

  static String _text(ConstraintBound? bound) =>
      bound == null ? '' : cellInputText(bound.value);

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
        _error = null;
      }
    }
    if (widget.bound case final bound?) _severity = bound.severity;
  }

  @override
  void dispose() {
    // The panel closes while the bound is being typed.
    _commit(showsError: false);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// A text that does not read is not saved.
  void _commit({bool showsError = true}) {
    final column = widget.column;
    final input = parseCellInput(
      column.type,
      _controller.text,
      quantityUnit: column.quantityUnit,
    );
    if (showsError) {
      setState(
        () => _error = switch (input) {
          CellInputRejected(:final error) => error,
          CellInputOk() => null,
        },
      );
    }
    if (input case CellInputOk(:final value)) {
      final bound = value == null ? null : ConstraintBound(value, _severity);
      if (bound == _lastSaved) return;
      _lastSaved = bound;
      widget.onChanged(bound);
    }
  }

  void _chooseSeverity(ConstraintSeverity severity) {
    setState(() => _severity = severity);
    if (_lastSaved case final bound? when bound.severity != severity) {
      _lastSaved = ConstraintBound(bound.value, severity);
      widget.onChanged(_lastSaved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final errorBorder = error == null
        ? null
        : fieldBorder(color: AppColors.danger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SizedBox(
              width: 124,
              height: 32,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      setState(() {
                        _controller.text = _text(widget.bound);
                        _error = null;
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
                    enabledBorder: errorBorder,
                    focusedBorder: errorBorder,
                  ),
                  onSubmitted: (_) => _commit(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Segmented<ConstraintSeverity>(
                expanded: true,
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
            ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 4),
          Text(
            cellInputErrorText(error, widget.column.quantityUnit),
            style: const TextStyle(fontSize: 12, color: AppColors.danger),
          ),
        ],
      ],
    );
  }
}
