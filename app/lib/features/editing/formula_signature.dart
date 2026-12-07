import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

String formulaParameterTypeLabel(FormulaParameterType type) => switch (type) {
  FormulaParameterType.numeric => 'Numérique',
  FormulaParameterType.integer => 'Entier',
  FormulaParameterType.date => 'Date',
  FormulaParameterType.numericOrDate => 'Numérique | Date',
  FormulaParameterType.event => 'Événement',
  FormulaParameterType.anyType => 'Tout type',
  FormulaParameterType.condition => 'Condition',
};

/// `(valeur : Numérique; [décimales : Entier])`, as written after the name of
/// [function]: brackets around an optional parameter, `; …` after one that can
/// be repeated. The types are muted, the rest takes [style].
///
/// A long signature only goes to the next line after a semicolon: the spaces
/// inside a parameter are non-breaking.
TextSpan formulaParametersSpan(
  FormulaFunctionInfo function, {
  required TextStyle style,
}) {
  final typeStyle = style.copyWith(color: AppColors.textMuted);
  return TextSpan(
    style: style,
    children: [
      const TextSpan(text: '('),
      for (final (index, parameter) in function.signature.indexed) ...[
        if (index > 0) const TextSpan(text: '; '),
        if (parameter.optional) const TextSpan(text: '['),
        TextSpan(text: _unbreakable('${parameter.name} : ')),
        TextSpan(
          text: _unbreakable(formulaParameterTypeLabel(parameter.type)),
          style: typeStyle,
        ),
        if (parameter.optional) const TextSpan(text: ']'),
        if (parameter.repeatable) TextSpan(text: _unbreakable('; …')),
      ],
      const TextSpan(text: ')'),
    ],
  );
}

String _unbreakable(String text) => text.replaceAll(' ', '\u00a0');
