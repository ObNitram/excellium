import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';

/// Next to the formula field: opens the list of every function, searchable by
/// name or description. The chosen one goes to [onChosen], once the panel is
/// closed and the field has its focus back.
class FormulaFunctionsButton extends StatelessWidget {
  const FormulaFunctionsButton({
    super.key,
    required this.functions,
    required this.onChosen,
  });

  final List<FormulaFunctionInfo> functions;
  final ValueChanged<FormulaFunctionInfo> onChosen;

  @override
  Widget build(BuildContext context) {
    return Popover(
      width: 440,
      anchorBuilder: (context, toggle, isOpen) => IconBtn(
        tooltip: 'Toutes les fonctions',
        icon: AppIcons.formula,
        bordered: true,
        on: isOpen ? true : null,
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => _FunctionBrowser(
        functions: functions,
        onChosen: (function) {
          close();
          onChosen(function);
        },
      ),
    );
  }
}

class _FunctionBrowser extends StatefulWidget {
  const _FunctionBrowser({required this.functions, required this.onChosen});

  final List<FormulaFunctionInfo> functions;
  final ValueChanged<FormulaFunctionInfo> onChosen;

  @override
  State<_FunctionBrowser> createState() => _FunctionBrowserState();
}

class _FunctionBrowserState extends State<_FunctionBrowser> {
  /// The search field and the list fill the largest panel.
  static const double _largestListHeight = 460;

  String _query = '';

  /// Moved by the arrows of the search field; Enter chooses it.
  int _highlighted = 0;
  final _highlightedKey = GlobalKey();

  /// Grouped by kind, in the order of the engine within each group. Case and
  /// accents are ignored.
  List<FormulaFunctionInfo> get _found {
    final query = normalizeFormulaName(_query);
    bool matches(FormulaFunctionInfo function) =>
        normalizeFormulaName(function.name).contains(query) ||
        normalizeFormulaName(function.description).contains(query);
    return [
      for (final kind in FormulaFunctionKind.values)
        for (final function in widget.functions)
          if (function.kind == kind && matches(function)) function,
    ];
  }

  void _moveHighlight(int step, int count) {
    if (count == 0) return;
    final next = (_highlighted + step + count) % count;
    final policy = next > _highlighted
        ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
        : ScrollPositionAlignmentPolicy.keepVisibleAtStart;
    setState(() => _highlighted = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final highlighted = _highlightedKey.currentContext;
      if (highlighted == null || !highlighted.mounted) return;
      Scrollable.ensureVisible(highlighted, alignmentPolicy: policy);
    });
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    final highlighted = found.isEmpty
        ? -1
        : _highlighted.clamp(0, found.length - 1);
    final query = _query.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _moveHighlight(1, found.length),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _moveHighlight(-1, found.length),
            },
            child: SizedBox(
              height: 32,
              child: TextField(
                autofocus: true,
                onChanged: (text) => setState(() {
                  _query = text;
                  _highlighted = 0;
                }),
                onSubmitted: (_) {
                  if (highlighted >= 0) widget.onChosen(found[highlighted]);
                },
                style: const TextStyle(fontSize: 13),
                textAlignVertical: TextAlignVertical.center,
                decoration: const InputDecoration(
                  // Without loose constraints, the decorator stretches the
                  // icon to its minimum width.
                  prefixIcon: Padding(
                    padding: EdgeInsets.only(left: 10, right: 2),
                    child: AppIcon(AppIcons.search, size: 14),
                  ),
                  prefixIconConstraints: BoxConstraints(),
                  hintText: 'Rechercher une fonction',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Text(
              'Aucune fonction ne correspond à « $query ».',
              style: AppText.help,
            ),
          )
        else
          ConstrainedBox(
            // The search field stays in view while the list scrolls.
            constraints: const BoxConstraints(maxHeight: _largestListHeight),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, function) in found.indexed)
                    _buildEntry(found, index, function, highlighted),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// A title above the first function of each kind; scrolling to that function
  /// also reveals its title.
  Widget _buildEntry(
    List<FormulaFunctionInfo> found,
    int index,
    FormulaFunctionInfo function,
    int highlighted,
  ) {
    final item = _FunctionItem(
      function: function,
      highlighted: index == highlighted,
      onTap: () => widget.onChosen(function),
    );
    final key = index == highlighted ? _highlightedKey : null;
    final startsGroup = index == 0 || found[index - 1].kind != function.kind;
    if (!startsGroup) return KeyedSubtree(key: key, child: item);
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelTitle(switch (function.kind) {
          FormulaFunctionKind.column => 'Résumer une colonne',
          FormulaFunctionKind.row => 'Transformer chaque valeur',
        }),
        item,
      ],
    );
  }
}

class _FunctionItem extends StatelessWidget {
  const _FunctionItem({
    required this.function,
    required this.highlighted,
    required this.onTap,
  });

  final FormulaFunctionInfo function;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: highlighted,
      label: '${function.name}, ${function.description}',
      excludeSemantics: true,
      child: Material(
        color: highlighted ? AppColors.hover : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: AppIcon(
                    AppIcons.formula,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            function.name,
                            style: AppText.mono.copyWith(
                              fontSize: 13,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              function.example,
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.mono.copyWith(
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (function.description.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(function.description, style: AppText.help),
                      ],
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
