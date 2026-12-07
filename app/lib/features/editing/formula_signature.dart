import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../grid/column_type_ui.dart';

String formulaParameterTypeLabel(FormulaParameterType type) => switch (type) {
  FormulaParameterType.numeric => 'Numérique',
  FormulaParameterType.integer => 'Entier',
  FormulaParameterType.date => 'Date',
  FormulaParameterType.numericOrDate => 'Numérique | Date',
  FormulaParameterType.event => 'Événement',
  FormulaParameterType.text => 'Texte',
  FormulaParameterType.anyType => 'Tout type',
  FormulaParameterType.condition => 'Condition',
};

/// "Nombre", or "même type que colonne" when it depends on that argument.
String formulaResultLabel(FormulaResultType result) => switch (result) {
  FormulaResultType(:final unit?, :final keepsTheTimeOfDay) => formulaUnitLabel(
    unit,
    keepsTheTimeOfDay: keepsTheTimeOfDay,
  ),
  FormulaResultType(:final sameAsParameter) => 'même type que $sameAsParameter',
};

/// `(valeur : Numérique; [décimales : Entier]) → même type que valeur`, as
/// written after the name of [function]: brackets around an optional
/// parameter, `; …` after one that can be repeated, then what it gives. The
/// types are muted, the rest takes [style].
///
/// A long signature only goes to the next line after a semicolon or before
/// the arrow: the spaces inside a parameter or a type are non-breaking.
TextSpan formulaParametersAndResultSpan(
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
      const TextSpan(text: ' →\u00a0'),
      TextSpan(
        text: _unbreakable(formulaResultLabel(function.result)),
        style: typeStyle,
      ),
    ],
  );
}

String _unbreakable(String text) => text.replaceAll(' ', '\u00a0');
