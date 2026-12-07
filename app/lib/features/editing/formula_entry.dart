import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../formulas/formula_text.dart';
import '../grid/column_type_ui.dart';
import 'formula_signature.dart';

/// A function or a column, shown the same way in the list of every function,
/// the list of the columns and the suggestions during input.
final class FormulaEntry {
  FormulaEntry.function(FormulaFunctionInfo function)
    : icon = AppIcons.formula,
      name = function.name,
      parameters = formulaParametersAndResultSpan(
        function,
        style: _entryNameStyle,
      ),
      typeLabel = '',
      description = function.description;

  /// [typeLabel] gives the type of a formula result: `Formule (Durée)`.
  FormulaEntry.column(ColumnDef column, {required this.typeLabel})
    : icon = column.type.icon,
      name = formulaReference(column),
      parameters = null,
      description = '';

  final AppIconData icon;

  /// As written in a formula.
  final String name;

  /// Right after [name], those of a function and what it gives:
  /// `(valeur : Numérique) → même type que valeur`.
  final TextSpan? parameters;

  /// In plain text, on the right of [name].
  final String typeLabel;

  /// Under [name].
  final String description;
}

class FormulaEntryTile extends StatelessWidget {
  const FormulaEntryTile({
    super.key,
    required this.entry,
    required this.highlighted,
    required this.onTap,
  });

  final FormulaEntry entry;

  /// Moved by the arrows; Enter or Tab chooses it.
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
