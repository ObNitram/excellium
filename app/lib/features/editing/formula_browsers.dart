import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../formulas/formula_text.dart';
import '../grid/column_type_ui.dart';
import 'formula_signature.dart';

/// Next to the formula field: opens the list of every function, grouped by
/// kind, searchable by name or description.
class FormulaFunctionsButton extends StatelessWidget {
  const FormulaFunctionsButton({
    super.key,
    required this.functions,
    required this.onChosen,
  });

  final List<FormulaFunctionInfo> functions;

  /// Called once the panel is closed and the field has its focus back.
  final ValueChanged<FormulaFunctionInfo> onChosen;

  @override
  Widget build(BuildContext context) {
    return _BrowserButton<FormulaFunctionInfo>(
      tooltip: 'Toutes les fonctions',
      icon: AppIcons.formula,
      // The longest signatures fit on one line.
      panelWidth: 500,
      searchHint: 'Rechercher une fonction',
      emptyText: 'Aucune fonction disponible.',
      noMatchText: (query) => 'Aucune fonction ne correspond à « $query ».',
      onChosen: onChosen,
      entries: [
        // In the order of the engine within each kind.
        for (final kind in FormulaFunctionKind.values)
          for (final function in functions)
            if (function.kind == kind)
              _BrowserEntry(
                value: function,
                icon: AppIcons.formula,
                name: function.name,
                parameters: formulaParametersSpan(
                  function,
                  style: _entryNameStyle,
                ),
                description: function.description,
                group: switch (kind) {
                  FormulaFunctionKind.column => 'Résumer une colonne',
                  FormulaFunctionKind.row => 'Transformer chaque valeur',
                  FormulaFunctionKind.value => 'Donner une valeur',
                },
                searchedTexts: [function.name, function.description],
              ),
      ],
    );
  }
}

/// Next to the formula field: opens the list of the columns a formula may
/// cite, in the order of the sheet, searchable by name or type.
class FormulaColumnsButton extends StatelessWidget {
  const FormulaColumnsButton({
    super.key,
    required this.columns,
    required this.onChosen,
  });

  final List<ColumnDef> columns;

  /// Called once the panel is closed and the field has its focus back.
  final ValueChanged<ColumnDef> onChosen;

  @override
  Widget build(BuildContext context) {
    return _BrowserButton<ColumnDef>(
      tooltip: 'Toutes les colonnes',
      icon: AppIcons.columns,
      panelWidth: 360,
      searchHint: 'Rechercher une colonne',
      emptyText: 'Aucune autre colonne dans la feuille.',
      noMatchText: (query) => 'Aucune colonne ne correspond à « $query ».',
      onChosen: onChosen,
      entries: [
        for (final column in columns)
          _BrowserEntry(
            value: column,
            icon: column.type.icon,
            name: formulaReference(column),
            typeLabel: columnTypeLabel(column),
            searchedTexts: [column.label, columnTypeLabel(column)],
          ),
      ],
    );
  }
}

final class _BrowserEntry<T> {
  const _BrowserEntry({
    required this.value,
    required this.icon,
    required this.name,
    required this.searchedTexts,
    this.parameters,
    this.typeLabel = '',
    this.description = '',
    this.group,
  });

  final T value;
  final AppIconData icon;

  /// As written in a formula.
  final String name;

  /// Matched by the search, case and accents ignored.
  final List<String> searchedTexts;

  /// Right after [name], those of a function: `(valeur : Numérique)`.
  final TextSpan? parameters;

  /// In plain text, on the right of [name].
  final String typeLabel;

  /// Under [name].
  final String description;

  /// A title above the first entry of each group.
  final String? group;
}

/// The chosen entry goes to [onChosen] once the panel is closed and the field
/// has its focus back.
class _BrowserButton<T> extends StatelessWidget {
  const _BrowserButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.panelWidth,
    required this.searchHint,
    required this.emptyText,
    required this.noMatchText,
    required this.entries,
    required this.onChosen,
  });

  final String tooltip;
  final AppIconData icon;
  final double panelWidth;
  final String searchHint;

  /// When there is nothing to list at all.
  final String emptyText;
  final String Function(String query) noMatchText;
  final List<_BrowserEntry<T>> entries;
  final ValueChanged<T> onChosen;

  @override
  Widget build(BuildContext context) {
    return Popover(
      width: panelWidth,
      anchorBuilder: (context, toggle, isOpen) => IconBtn(
        tooltip: tooltip,
        icon: icon,
        bordered: true,
        on: isOpen ? true : null,
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => _Browser<T>(
        button: this,
        onChosen: (value) {
          close();
          onChosen(value);
        },
      ),
    );
  }
}

class _Browser<T> extends StatefulWidget {
  const _Browser({super.key, required this.button, required this.onChosen});

  final _BrowserButton<T> button;
  final ValueChanged<T> onChosen;

  @override
  State<_Browser<T>> createState() => _BrowserState<T>();
}

class _BrowserState<T> extends State<_Browser<T>> {
  /// The search field and the list fill the largest panel.
  static const double _largestListHeight = 460;

  String _query = '';

  /// Moved by the arrows of the search field; Enter chooses it.
  int _highlighted = 0;
  final _highlightedKey = GlobalKey();

  List<_BrowserEntry<T>> get _found {
    final query = normalizeFormulaName(_query);
    return [
      for (final entry in widget.button.entries)
        if (entry.searchedTexts.any(
          (text) => normalizeFormulaName(text).contains(query),
        ))
          entry,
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
                  if (highlighted >= 0) {
                    widget.onChosen(found[highlighted].value);
                  }
                },
                style: const TextStyle(fontSize: 13),
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration(
                  // Without loose constraints, the decorator stretches the
                  // icon to its minimum width.
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(left: 10, right: 2),
                    child: AppIcon(AppIcons.search, size: 14),
                  ),
                  prefixIconConstraints: const BoxConstraints(),
                  hintText: widget.button.searchHint,
                  contentPadding: const EdgeInsets.symmetric(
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
              query.isEmpty
                  ? widget.button.emptyText
                  : widget.button.noMatchText(query),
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
                  for (final (index, entry) in found.indexed)
                    _buildEntry(found, index, entry, highlighted),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Scrolling to the first entry of a group also reveals its title.
  Widget _buildEntry(
    List<_BrowserEntry<T>> found,
    int index,
    _BrowserEntry<T> entry,
    int highlighted,
  ) {
    final item = _BrowserItem(
      entry: entry,
      highlighted: index == highlighted,
      onTap: () => widget.onChosen(entry.value),
    );
    final key = index == highlighted ? _highlightedKey : null;
    final group = entry.group;
    final startsGroup =
        group != null && (index == 0 || found[index - 1].group != group);
    if (!startsGroup) return KeyedSubtree(key: key, child: item);
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [PanelTitle(group), item],
    );
  }
}

class _BrowserItem extends StatelessWidget {
  const _BrowserItem({
    required this.entry,
    required this.highlighted,
    required this.onTap,
  });

  final _BrowserEntry<Object?> entry;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entry = this.entry;
    final hasDescription = entry.description.isNotEmpty;
    return Semantics(
      button: true,
      selected: highlighted,
      label: [
        entry.name + (entry.parameters?.toPlainText() ?? ''),
        if (entry.typeLabel.isNotEmpty) entry.typeLabel,
        if (hasDescription) entry.description,
      ].join(', '),
      excludeSemantics: true,
      child: Material(
        color: highlighted ? AppColors.hover : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: hasDescription
                ? const EdgeInsets.fromLTRB(10, 7, 10, 8)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AppIcon(
                    entry.icon,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (entry.parameters case final parameters?)
                        // Parameters too long for the line continue under
                        // the opening parenthesis.
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(entry.name, style: _entryNameStyle),
                            Expanded(child: Text.rich(parameters)),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _entryNameStyle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (entry.typeLabel.isNotEmpty)
                              Text(
                                entry.typeLabel,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                          ],
                        ),
                      if (hasDescription) ...[
                        const SizedBox(height: 3),
                        Text(entry.description, style: AppText.help),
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

final _entryNameStyle = AppText.mono.copyWith(
  fontSize: 13,
  color: AppColors.text,
);
