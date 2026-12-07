import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';

/// In the order in which the help suggests them, after the other functions.
const List<FormulaFunction> textFunctions = [
  ConcatFunction(),
  JoinTextsFunction(),
  LeftFunction(),
  RightFunction(),
  MiddleFunction(),
  LengthFunction(),
  UpperCaseFunction(),
  LowerCaseFunction(),
  ProperCaseFunction(),
  TrimSpacesFunction(),
  SubstituteFunction(),
  ReplaceFunction(),
  SearchFunction(),
  FindFunction(),
  ContainsFunction(),
  RepeatFunction(),
  FormatAsTextFunction(),
  NumberFromTextFunction(),
  ExactFunction(),
  IsTextFunction(),
  IsNumberFunction(),
  DistinctCountFunction(),
  RegexTestFunction(),
  RegexExtractFunction(),
  RegexReplaceFunction(),
];

const _text = FormulaParameterInfo('texte', FormulaParameterType.text);
const _searched = FormulaParameterInfo('cherché', FormulaParameterType.text);
const _pattern = FormulaParameterInfo('motif', FormulaParameterType.text);
const _ignoresCase = FormulaParameterInfo(
  'ignorer casse',
  FormulaParameterType.condition,
  optional: true,
);

/// `Concat(Prénom; " "; Nom)`, as `Prénom & " " & Nom`.
final class ConcatFunction extends TextFunction {
  const ConcatFunction();

  @override
  String get name => 'Concat';

  @override
  List<String> get aliases => const ['CONCATENER', 'CONCATENATE'];

  @override
  String get example => 'Concat(Prénom; " "; Nom)';

  @override
  String get description =>
      'Met bout à bout les textes de chaque ligne, comme l\'opérateur &.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('texte', FormulaParameterType.text, repeatable: true),
  ];

  @override
  String compute(List<Object?> arguments) => arguments.join();
}

/// Excel's TEXTJOIN, over whole columns: one text for the whole table.
final class JoinTextsFunction extends TextColumnFunction {
  const JoinTextsFunction();

  @override
  String get name => 'Joindre.Texte';

  @override
  List<String> get aliases => const ['TEXTJOIN'];

  @override
  String get example => 'Joindre.Texte(", "; Vrai; Tâche)';

  @override
  String get description =>
      'Met bout à bout toutes les valeurs des colonnes, séparées par le '
      'séparateur ; les cases vides sont sautées quand « ignorer vides » est '
      'vrai.';

  @override
  List<FormulaParameterInfo> get parametersBeforeColumns => const [
    FormulaParameterInfo('séparateur', FormulaParameterType.text),
    FormulaParameterInfo('ignorer vides', FormulaParameterType.condition),
  ];

  @override
  String get columnParameterName => 'texte';

  @override
  FormulaUnit get unit => FormulaUnit.text;

  @override
  String compute(List<String> texts, List<Object?> parameters) {
    final skipsEmptyTexts = _holds(parameters[1]);
    return [
      for (final text in texts)
        if (!skipsEmptyTexts || text.isNotEmpty) text,
    ].join(parameters[0]! as String);
  }
}

/// Google Sheets' COUNTUNIQUE.
final class DistinctCountFunction extends TextColumnFunction {
  const DistinctCountFunction();

  @override
  String get name => 'Nombre.Distinct';

  @override
  List<String> get aliases => const ['COUNTUNIQUE'];

  @override
  String get example => 'Nombre.Distinct(Statut)';

  @override
  String get description =>
      'Compte les valeurs différentes des colonnes, sans les cases vides ; '
      'la casse ne compte pas.';

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double compute(List<String> texts, List<Object?> parameters) => {
    for (final text in texts)
      if (text.isNotEmpty) text.toLowerCase(),
  }.length.toDouble();
}

final class LeftFunction extends TextFunction {
  const LeftFunction();

  @override
  String get name => 'Gauche';

  @override
  List<String> get aliases => const ['LEFT'];

  @override
  String get example => 'Gauche(Code; 3)';

  @override
  String get description =>
      'Donne les premiers caractères de chaque texte : un seul sans nombre.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    FormulaParameterInfo(
      'nombre',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final count = arguments.length > 1 ? _whole(arguments[1]) : 1;
    if (count < 0) return null;
    return _fromCharacters(_characters(arguments[0]).take(count));
  }
}

final class RightFunction extends TextFunction {
  const RightFunction();

  @override
  String get name => 'Droite';

  @override
  List<String> get aliases => const ['RIGHT'];

  @override
  String get example => 'Droite(Code; 2)';

  @override
  String get description =>
      'Donne les derniers caractères de chaque texte : un seul sans nombre.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    FormulaParameterInfo(
      'nombre',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final count = arguments.length > 1 ? _whole(arguments[1]) : 1;
    if (count < 0) return null;
    final characters = _characters(arguments[0]);
    return _fromCharacters(
      characters.skip(math.max(0, characters.length - count)),
    );
  }
}

/// Excel's MID.
final class MiddleFunction extends TextFunction {
  const MiddleFunction();

  @override
  String get name => 'Stxt';

  @override
  List<String> get aliases => const ['MID'];

  @override
  String get example => 'Stxt(Référence; 4; 2)';

  @override
  String get description =>
      'Donne une partie de chaque texte : « nombre » caractères à partir du '
      'caractère « début », le premier étant 1.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    FormulaParameterInfo('début', FormulaParameterType.integer),
    FormulaParameterInfo('nombre', FormulaParameterType.integer),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final start = _whole(arguments[1]);
    final count = _whole(arguments[2]);
    if (start < 1 || count < 0) return null;
    return _fromCharacters(
      _characters(arguments[0]).skip(start - 1).take(count),
    );
  }
}

/// Excel's LEN.
final class LengthFunction extends TextFunction {
  const LengthFunction();

  @override
  String get name => 'Nbcar';

  @override
  List<String> get aliases => const ['LEN'];

  @override
  String get example => 'Nbcar(Description)';

  @override
  String get description =>
      'Compte les caractères de chaque texte, espaces compris.';

  @override
  List<FormulaParameterInfo> get signature => const [_text];

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double compute(List<Object?> arguments) =>
      _characters(arguments[0]).length.toDouble();
}

final class UpperCaseFunction extends TextFunction {
  const UpperCaseFunction();

  @override
  String get name => 'Majuscule';

  @override
  List<String> get aliases => const ['UPPER'];

  @override
  String get example => 'Majuscule(Ville)';

  @override
  String get description => 'Écrit chaque texte en majuscules.';

  @override
  List<FormulaParameterInfo> get signature => const [_text];

  @override
  String compute(List<Object?> arguments) =>
      (arguments[0]! as String).toUpperCase();
}

final class LowerCaseFunction extends TextFunction {
  const LowerCaseFunction();

  @override
  String get name => 'Minuscule';

  @override
  List<String> get aliases => const ['LOWER'];

  @override
  String get example => 'Minuscule(Courriel)';

  @override
  String get description => 'Écrit chaque texte en minuscules.';

  @override
  List<FormulaParameterInfo> get signature => const [_text];

  @override
  String compute(List<Object?> arguments) =>
      (arguments[0]! as String).toLowerCase();
}

/// Excel's PROPER: a letter after anything but a letter is capitalized, so
/// `2-way` gives `2-Way`.
final class ProperCaseFunction extends TextFunction {
  const ProperCaseFunction();

  @override
  String get name => 'Nompropre';

  @override
  List<String> get aliases => const ['PROPER'];

  @override
  String get example => 'Nompropre(Nom)';

  @override
  String get description =>
      'Met une majuscule au début de chaque mot et des minuscules ailleurs.';

  @override
  List<FormulaParameterInfo> get signature => const [_text];

  @override
  String compute(List<Object?> arguments) {
    final result = StringBuffer();
    var followsALetter = false;
    for (final character in _characters(arguments[0])) {
      final single = String.fromCharCode(character);
      final isLetter = single.toUpperCase() != single.toLowerCase();
      result.write(
        !isLetter
            ? single
            : followsALetter
            ? single.toLowerCase()
            : single.toUpperCase(),
      );
      followsALetter = isLetter;
    }
    return result.toString();
  }
}

/// Excel's TRIM, which also counts the non-breaking spaces and the tabs.
final class TrimSpacesFunction extends TextFunction {
  const TrimSpacesFunction();

  @override
  String get name => 'Supprespace';

  @override
  List<String> get aliases => const ['TRIM'];

  @override
  String get example => 'Supprespace(Nom)';

  @override
  String get description =>
      'Retire les espaces au début et à la fin de chaque texte, et n\'en '
      'garde qu\'un entre les mots.';

  @override
  List<FormulaParameterInfo> get signature => const [_text];

  @override
  String compute(List<Object?> arguments) =>
      (arguments[0]! as String).replaceAll(RegExp('[ \t  ]+'), ' ').trim();
}

/// Excel's SUBSTITUTE: case counts.
final class SubstituteFunction extends TextFunction {
  const SubstituteFunction();

  @override
  String get name => 'Substitue';

  @override
  List<String> get aliases => const ['SUBSTITUTE'];

  @override
  String get example => 'Substitue(Référence; "-"; " ")';

  @override
  String get description =>
      'Remplace dans chaque texte l\'ancien texte par le nouveau : partout, '
      'ou seulement à l\'occurrence donnée. La casse compte.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    FormulaParameterInfo('ancien', FormulaParameterType.text),
    FormulaParameterInfo('nouveau', FormulaParameterType.text),
    FormulaParameterInfo(
      'occurrence',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final text = arguments[0]! as String;
    final old = arguments[1]! as String;
    final replacement = arguments[2]! as String;
    if (old.isEmpty) return text;
    if (arguments.length < 4) return text.replaceAll(old, replacement);
    final occurrence = _whole(arguments[3]);
    if (occurrence < 1) return null;
    var index = -old.length;
    for (var found = 0; found < occurrence; found++) {
      index = text.indexOf(old, index + old.length);
      if (index < 0) return text;
    }
    return text.replaceRange(index, index + old.length, replacement);
  }
}

/// Excel's REPLACE.
final class ReplaceFunction extends TextFunction {
  const ReplaceFunction();

  @override
  String get name => 'Remplacer';

  @override
  List<String> get aliases => const ['REPLACE'];

  @override
  String get example => 'Remplacer(Référence; 1; 3; "FR-")';

  @override
  String get description =>
      'Remplace dans chaque texte « nombre » caractères, à partir du '
      'caractère « début », par le nouveau texte.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    FormulaParameterInfo('début', FormulaParameterType.integer),
    FormulaParameterInfo('nombre', FormulaParameterType.integer),
    FormulaParameterInfo('nouveau', FormulaParameterType.text),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final start = _whole(arguments[1]);
    final count = _whole(arguments[2]);
    if (start < 1 || count < 0) return null;
    final characters = _characters(arguments[0]);
    return '${_fromCharacters(characters.take(start - 1))}'
        '${arguments[3]}'
        '${_fromCharacters(characters.skip(start - 1 + count))}';
  }
}

/// Excel's SEARCH: case does not count, and `?` stands for any character,
/// `*` for any characters, `~` before them for themselves.
final class SearchFunction extends TextFunction {
  const SearchFunction();

  @override
  String get name => 'Cherche';

  @override
  List<String> get aliases => const ['SEARCH'];

  @override
  String get example => 'Cherche("urgent"; Tâche)';

  @override
  String get description =>
      'Donne la position du texte cherché dans chaque texte, 1 pour le '
      'premier caractère, rien s\'il n\'y est pas. La casse ne compte pas ; ? '
      'remplace un caractère et * plusieurs.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _searched,
    _text,
    FormulaParameterInfo('début', FormulaParameterType.integer, optional: true),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double? compute(List<Object?> arguments) => _position(
    arguments,
    (text, offset) =>
        _wildcards(arguments[0]! as String)
            .allMatches(text, offset)
            .firstOrNull
            ?.start,
  );
}

/// Excel's FIND: case counts, without wildcards.
final class FindFunction extends TextFunction {
  const FindFunction();

  @override
  String get name => 'Trouve';

  @override
  List<String> get aliases => const ['FIND'];

  @override
  String get example => 'Trouve("-"; Référence)';

  @override
  String get description =>
      'Donne la position du texte cherché dans chaque texte, 1 pour le '
      'premier caractère, rien s\'il n\'y est pas. La casse compte.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _searched,
    _text,
    FormulaParameterInfo('début', FormulaParameterType.integer, optional: true),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double? compute(List<Object?> arguments) =>
      _position(arguments, (text, offset) {
        final index = text.indexOf(arguments[0]! as String, offset);
        return index < 0 ? null : index;
      });
}

final class ContainsFunction extends TextFunction {
  const ContainsFunction();

  @override
  String get name => 'Contient';

  @override
  String get example => 'Contient(Tâche; "urgent")';

  @override
  String get description =>
      'Vrai quand chaque texte contient le texte cherché, sans tenir compte '
      'de la casse.';

  @override
  List<FormulaParameterInfo> get signature => const [_text, _searched];

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double compute(List<Object?> arguments) => _truth(
    (arguments[0]! as String).toLowerCase().contains(
      (arguments[1]! as String).toLowerCase(),
    ),
  );
}

/// Excel's REPT.
final class RepeatFunction extends TextFunction {
  const RepeatFunction();

  @override
  String get name => 'Rept';

  @override
  List<String> get aliases => const ['REPT'];

  @override
  String get example => 'Rept("★"; Note)';

  @override
  String get description => 'Répète chaque texte le nombre de fois donné.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    FormulaParameterInfo('nombre', FormulaParameterType.integer),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final text = arguments[0]! as String;
    final count = _whole(arguments[1]);
    if (count < 0 || text.length * count > _longestText) return null;
    return text * count;
  }
}

/// Excel's TEXT, with its French and English codes: `0`, `#`, the decimal
/// comma or point, the space or comma that groups the thousands, `%`; `j` or
/// `d` for the day, `m` the month (the minutes next to `h` or `s`), `a` or `y`
/// the year, `h`, `s`; `[h]` counts the hours beyond a day. A duration counts
/// its hours whole, beyond a day, unless the format shows days.
final class FormatAsTextFunction extends TextFunction {
  const FormatAsTextFunction();

  @override
  String get name => 'Texte';

  @override
  List<String> get aliases => const ['TEXT'];

  @override
  String get example => 'Texte(Échéance; "jjjj j mmmm")';

  @override
  String get description =>
      'Écrit chaque valeur selon un format : "# ##0,00 €", "0 %", '
      '"jj/mm/aaaa", "mmmm aaaa", "hh:mm"…';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('valeur', FormulaParameterType.anyType),
    FormulaParameterInfo('format', FormulaParameterType.text),
  ];

  @override
  String? compute(List<Object?> arguments) {
    final format = arguments[1]! as String;
    return switch (arguments[0]) {
      final String text => _formatText(text, format),
      FormulaNumber(unit: FormulaUnit.boolean, :final value) =>
        value != 0 ? 'Vrai' : 'Faux',
      final FormulaNumber number => _formatNumber(number, format),
      _ => null,
    };
  }
}

/// Excel's VALUE: `12,5`, `1 200`, `1,200.50`, `20 %`, `15 €`.
final class NumberFromTextFunction extends TextFunction {
  const NumberFromTextFunction();

  @override
  String get name => 'Cnum';

  @override
  List<String> get aliases => const ['VALUE'];

  @override
  String get example => 'Cnum(Montant)';

  @override
  String get description =>
      'Lit le nombre écrit dans chaque texte : "12,5", "1 200", "20 %" ; '
      'rien quand le texte n\'est pas un nombre.';

  @override
  List<FormulaParameterInfo> get signature => const [_text];

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double? compute(List<Object?> arguments) =>
      _parsedNumber(arguments[0]! as String);
}

/// Excel's EXACT: case counts.
final class ExactFunction extends TextFunction {
  const ExactFunction();

  @override
  String get name => 'Exact';

  @override
  List<String> get aliases => const ['EXACT'];

  @override
  String get example => 'Exact(Code; "AB12")';

  @override
  String get description =>
      'Vrai quand les deux textes sont identiques, casse comprise.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('texte 1', FormulaParameterType.text),
    FormulaParameterInfo('texte 2', FormulaParameterType.text),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double compute(List<Object?> arguments) =>
      _truth(arguments[0] == arguments[1]);
}

final class IsTextFunction extends TextFunction {
  const IsTextFunction();

  @override
  String get name => 'Esttexte';

  @override
  List<String> get aliases => const ['ISTEXT'];

  @override
  String get example => 'Esttexte(Référence)';

  @override
  String get description =>
      'Vrai quand la valeur est un texte ; faux quand elle est vide.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('valeur', FormulaParameterType.anyType),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double compute(List<Object?> arguments) => _truth(arguments[0] is String);
}

/// As in Excel, a date, a duration or a percentage is a number; a checkbox
/// is not.
final class IsNumberFunction extends TextFunction {
  const IsNumberFunction();

  @override
  String get name => 'Estnum';

  @override
  List<String> get aliases => const ['ISNUMBER'];

  @override
  String get example => 'Estnum(Budget)';

  @override
  String get description =>
      'Vrai quand la valeur est un nombre, une date ou une durée ; faux '
      'quand elle est vide.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('valeur', FormulaParameterType.anyType),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double compute(List<Object?> arguments) => _truth(switch (arguments[0]) {
    FormulaNumber(:final unit) => unit != FormulaUnit.boolean,
    _ => false,
  });
}

/// Excel's REGEXTEST. As in Excel, case counts unless asked otherwise.
final class RegexTestFunction extends TextFunction {
  const RegexTestFunction();

  @override
  String get name => 'Regex.Test';

  @override
  List<String> get aliases => const ['REGEXTEST'];

  @override
  String get example => r'Regex.Test(Courriel; "^[^@]+@[^@]+\.[a-z]+$")';

  @override
  String get description =>
      'Vrai quand chaque texte correspond à l\'expression régulière.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    _pattern,
    _ignoresCase,
  ];

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double compute(List<Object?> arguments) =>
      _truth(_regex(arguments).hasMatch(arguments[0]! as String));
}

/// Gives the first match, or its first group when the expression has groups,
/// as Google Sheets' REGEXEXTRACT.
final class RegexExtractFunction extends TextFunction {
  const RegexExtractFunction();

  @override
  String get name => 'Regex.Extraire';

  @override
  List<String> get aliases => const ['REGEXEXTRACT'];

  @override
  String get example => r'Regex.Extraire(Référence; "\d+")';

  @override
  String get description =>
      'Donne la première partie de chaque texte qui correspond à '
      'l\'expression régulière, ou son premier groupe entre parenthèses.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    _pattern,
    _ignoresCase,
  ];

  @override
  String? compute(List<Object?> arguments) {
    final match = _regex(arguments).firstMatch(arguments[0]! as String);
    if (match == null) return null;
    return match.groupCount > 0 ? match[1] : match[0];
  }
}

/// Excel's REGEXREPLACE, on every match; `$1` writes a group, `$$` a dollar.
final class RegexReplaceFunction extends TextFunction {
  const RegexReplaceFunction();

  @override
  String get name => 'Regex.Remplacer';

  @override
  List<String> get aliases => const ['REGEXREPLACE'];

  @override
  String get example => r'Regex.Remplacer(Téléphone; "\D"; "")';

  @override
  String get description =>
      'Remplace dans chaque texte ce qui correspond à l\'expression '
      'régulière ; \$1 y reprend le premier groupe entre parenthèses.';

  @override
  List<FormulaParameterInfo> get signature => const [
    _text,
    _pattern,
    FormulaParameterInfo('remplacement', FormulaParameterType.text),
    _ignoresCase,
  ];

  @override
  String compute(List<Object?> arguments) {
    final replacement = arguments[2]! as String;
    return (arguments[0]! as String).replaceAllMapped(
      _regex(arguments, ignoresCaseAt: 3),
      (match) => _withGroups(replacement, match),
    );
  }
}

/// Excel's limit on the text of a cell, which also keeps `Rept` from filling
/// the memory.
const _longestText = 32767;

bool _holds(Object? condition) => condition != null && condition != 0;

double _truth(bool holds) => holds ? 1 : 0;

/// Excel drops the decimals of a count of characters.
int _whole(Object? argument) => (argument! as double).truncate();

/// The characters of a text: an emoji, two UTF-16 code units, counts as one.
List<int> _characters(Object? text) => (text! as String).runes.toList();

String _fromCharacters(Iterable<int> characters) =>
    String.fromCharCodes(characters);

/// The position, from 1, at which [indexIn] finds the searched text (the
/// first argument) in the text (the second), from the optional start (the
/// third). [indexIn] works in UTF-16 code units.
double? _position(
  List<Object?> arguments,
  int? Function(String text, int offset) indexIn,
) {
  final text = arguments[1]! as String;
  final characters = _characters(text);
  final start = arguments.length > 2 ? _whole(arguments[2]) : 1;
  if (start < 1 || start > characters.length + 1) return null;
  final offset = _fromCharacters(characters.take(start - 1)).length;
  final index = indexIn(text, offset);
  if (index == null) return null;
  return (text.substring(0, index).runes.length + 1).toDouble();
}

RegExp _wildcards(String searched) {
  final pattern = StringBuffer();
  for (var index = 0; index < searched.length; index++) {
    final character = searched[index];
    if (character == '~' && index + 1 < searched.length) {
      pattern.write(RegExp.escape(searched[++index]));
    } else if (character == '*') {
      pattern.write('.*');
    } else if (character == '?') {
      pattern.write('.');
    } else {
      pattern.write(RegExp.escape(character));
    }
  }
  return RegExp(pattern.toString(), caseSensitive: false, dotAll: true);
}

/// Each expression is read once for all the rows. Bounded, as the expressions
/// may come from a column.
final _readExpressions = <(String, bool), RegExp>{};

/// The expression is the second argument; the condition at [ignoresCaseAt],
/// when given, ignores case. An expression that cannot be read throws a
/// `FormatException`, which rejects the formula.
RegExp _regex(List<Object?> arguments, {int ignoresCaseAt = 2}) {
  final pattern = arguments[1]! as String;
  final ignoresCase =
      arguments.length > ignoresCaseAt && _holds(arguments[ignoresCaseAt]);
  if (_readExpressions.length > 100) _readExpressions.clear();
  return _readExpressions.putIfAbsent((
    pattern,
    ignoresCase,
  ), () => RegExp(pattern, caseSensitive: !ignoresCase));
}

/// [replacement], with `$0` to `$99` replaced by the groups of [match] and
/// `$$` by a dollar. `$12` with a single group is the group 1 then `2`.
String _withGroups(String replacement, Match match) =>
    replacement.replaceAllMapped(RegExp(r'\$(\$|\d\d?)'), (reference) {
      final target = reference[1]!;
      if (target == r'$') return r'$';
      final group = int.parse(target);
      if (group <= match.groupCount) return match[group] ?? '';
      final firstDigit = int.parse(target[0]);
      if (target.length == 2 && firstDigit <= match.groupCount) {
        return '${match[firstDigit] ?? ''}${target[1]}';
      }
      return reference[0]!;
    });

double? _parsedNumber(String text) {
  var written = text.replaceAll(RegExp('[\\s  ]'), '');
  var divisor = 1;
  if (written.endsWith('%')) {
    written = written.substring(0, written.length - 1);
    divisor = 100;
  }
  written = written.replaceAll(RegExp(r'^[€$£]|[€$£]$'), '');
  final points = '.'.allMatches(written).length;
  final commas = ','.allMatches(written).length;
  if (points > 0 && commas > 0) {
    // The last of the two separates the decimals: 1,200.50 or 1.200,50.
    final decimalIsComma = written.lastIndexOf(',') > written.lastIndexOf('.');
    written = written
        .replaceAll(decimalIsComma ? '.' : ',', '')
        .replaceAll(',', '.');
  } else if (commas > 1 || points > 1) {
    written = written.replaceAll(RegExp('[.,]'), '');
  } else {
    written = written.replaceAll(',', '.');
  }
  if (!RegExp(
    r'^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?$',
    caseSensitive: false,
  ).hasMatch(written)) {
    return null;
  }
  final number = double.parse(written) / divisor;
  return number.isFinite ? number : null;
}

// The `Texte` formats.

/// A code of a format, or text written as it is.
typedef _FormatPiece = ({String code, String literal});

_FormatPiece _code(String code) => (code: code, literal: '');

_FormatPiece _literal(String literal) => (code: '', literal: literal);

const _dateCodeLetters = 'jdmayhs';

/// The sections of [format], split by the semicolons that are not quoted:
/// positive; negative; zero.
List<String> _sections(String format) {
  final sections = <String>[];
  final section = StringBuffer();
  var quoted = false;
  for (var index = 0; index < format.length; index++) {
    final character = format[index];
    if (character == '"') quoted = !quoted;
    if (character == r'\' && !quoted && index + 1 < format.length) {
      section.write(character + format[++index]);
    } else if (character == ';' && !quoted) {
      sections.add(section.toString());
      section.clear();
    } else {
      section.write(character);
    }
  }
  return [...sections, section.toString()];
}

List<_FormatPiece> _pieces(String section) {
  final pieces = <_FormatPiece>[];
  var index = 0;
  while (index < section.length) {
    final character = section[index];
    final lower = character.toLowerCase();
    if (character == '"') {
      final end = section.indexOf('"', index + 1);
      final close = end < 0 ? section.length : end;
      pieces.add(_literal(section.substring(index + 1, close)));
      index = close + 1;
    } else if (character == r'\' && index + 1 < section.length) {
      pieces.add(_literal(section[index + 1]));
      index += 2;
    } else if (character == '[') {
      final end = section.indexOf(']', index);
      final inside = end < 0 ? '' : section.substring(index + 1, end);
      // `[h]`, `[mm]`, `[ss]`: elapsed. Other brackets, such as colors, are
      // dropped.
      if (RegExp(r'^(h+|m+|s+)$', caseSensitive: false).hasMatch(inside)) {
        pieces.add(_code('[${inside.toLowerCase()}'));
      }
      index = end < 0 ? section.length : end + 1;
    } else if (_dateCodeLetters.contains(lower)) {
      var end = index + 1;
      while (end < section.length && section[end].toLowerCase() == lower) {
        end++;
      }
      pieces.add(_code(section.substring(index, end).toLowerCase()));
      index = end;
    } else if ('0#?.,%@'.contains(character)) {
      pieces.add(_code(character));
      index++;
    } else {
      pieces.add(_literal(character));
      index++;
    }
  }
  return pieces;
}

bool _isDateCode(String code) =>
    code.isNotEmpty && (code[0] == '[' || _dateCodeLetters.contains(code[0]));

bool _isDigitCode(String code) => code == '0' || code == '#' || code == '?';

String? _formatText(String text, String format) {
  final sections = _sections(format);
  // A text takes the fourth section when there is one, as in Excel.
  final pieces = _pieces(sections.length > 3 ? sections[3] : sections.first);
  if (!pieces.any((piece) => piece.code == '@')) return text;
  return [for (final piece in pieces) piece.code == '@' ? text : piece.literal]
      .join();
}

String? _formatNumber(FormulaNumber number, String format) {
  if (const {
    'standard',
    'general',
    'général',
  }.contains(format.trim().toLowerCase())) {
    return formulaValueAsText(number.value, number.unit);
  }
  final value = number.unit == FormulaUnit.percent
      ? number.value / 100
      : number.value;
  final sections = _sections(format);
  final String section;
  var signed = value;
  if (value < 0 && sections.length > 1) {
    section = sections[1];
    signed = -value;
  } else if (value == 0 && sections.length > 2) {
    section = sections[2];
  } else {
    section = sections.first;
  }
  final pieces = _pieces(section);
  final text = pieces.any((piece) => _isDateCode(piece.code))
      ? _formatMoment(pieces, signed, number.unit)
      : _formatDigits(pieces, signed);
  return text;
}

String _formatDigits(List<_FormatPiece> pieces, double value) {
  final codes = [for (final piece in pieces) piece.code];
  final firstDigit = codes.indexWhere(_isDigitCode);
  final lastDigit = codes.lastIndexWhere(_isDigitCode);
  final decimalSeparator = _decimalSeparator(pieces, firstDigit, lastDigit);
  final decimalAt = decimalSeparator == null
      ? -1
      : codes.indexOf(decimalSeparator);
  var groupsThousands = false;
  var integerZeros = 0;
  var decimalZeros = 0;
  var decimalPlaces = 0;
  final before = StringBuffer();
  final after = StringBuffer();
  var percentCount = 0;
  for (final (index, piece) in pieces.indexed) {
    final code = piece.code;
    final inDecimals = decimalAt >= 0 && index > decimalAt;
    if (_isDigitCode(code)) {
      if (inDecimals) {
        decimalPlaces++;
        if (code == '0') decimalZeros++;
      } else if (code == '0') {
        integerZeros++;
      }
    } else if (index == decimalAt) {
      continue;
    } else if (index > firstDigit &&
        index < lastDigit &&
        !inDecimals &&
        (code == '.' || code == ',' || _isSpace(piece.literal))) {
      groupsThousands = true;
    } else {
      if (code == '%') percentCount++;
      final written = code == '%' || code == '.' || code == ','
          ? code
          : piece.literal;
      (firstDigit < 0 || index < firstDigit ? before : after).write(written);
    }
  }
  if (firstDigit < 0) return before.toString();
  final scaled = withFifteenSignificantDigits(
    value.abs() * math.pow(100, percentCount) * math.pow(10, decimalPlaces),
  ).roundToDouble();
  if (scaled >= 1e21) return formatNumber(value);
  final digits = scaled.toStringAsFixed(0).padLeft(decimalPlaces + 1, '0');
  var integerDigits = digits.substring(0, digits.length - decimalPlaces);
  var decimalDigits = digits.substring(digits.length - decimalPlaces);
  while (decimalDigits.length > decimalZeros && decimalDigits.endsWith('0')) {
    decimalDigits = decimalDigits.substring(0, decimalDigits.length - 1);
  }
  if (integerDigits == '0' && integerZeros == 0) integerDigits = '';
  integerDigits = integerDigits.padLeft(integerZeros, '0');
  if (groupsThousands) {
    integerDigits = integerDigits.replaceAllMapped(
      RegExp(r'\d(?=(\d{3})+$)'),
      (digit) => '${digit[0]} ',
    );
  }
  final isNegative = value < 0 && scaled != 0;
  return '${isNegative ? '-' : ''}$before$integerDigits'
      '${decimalDigits.isEmpty ? '' : ',$decimalDigits'}$after';
}

bool _isSpace(String literal) =>
    literal == ' ' || literal == ' ' || literal == ' ';

/// `.` or `,`, whichever separates the decimals between the first and the
/// last digit codes; `null` without decimals. With both, the last one does,
/// as in `#,##0.00` or `# ##0,00`. A comma alone does, as in French, unless
/// it groups the thousands in English: `#,##0`.
String? _decimalSeparator(
  List<_FormatPiece> pieces,
  int firstDigit,
  int lastDigit,
) {
  if (firstDigit < 0) return null;
  final between = [
    for (final piece in pieces.sublist(firstDigit, lastDigit + 1)) piece.code,
  ];
  final lastPoint = between.lastIndexOf('.');
  final lastComma = between.lastIndexOf(',');
  if (lastPoint >= 0 && lastComma >= 0) {
    return lastPoint > lastComma ? '.' : ',';
  }
  if (lastPoint >= 0) return '.';
  if (lastComma < 0) return null;
  final commaCount = between.where((code) => code == ',').length;
  final digitsAfter = between.skip(lastComma + 1).where(_isDigitCode).length;
  final groupsThousands =
      commaCount > 1 || (between.first == '#' && digitsAfter == 3);
  return groupsThousands ? null : ',';
}

String _formatMoment(
  List<_FormatPiece> pieces,
  double value,
  FormulaUnit unit,
) {
  final isDuration = unit == FormulaUnit.duration;
  // A date counts in days, a duration in hours.
  final seconds = (value.abs() * (isDuration ? 3600 : 86400)).round();
  final moment = DateTime.utc(1970)
      .add(Duration(seconds: value < 0 && !isDuration ? -seconds : seconds));
  final showsDays = pieces.any(
    (piece) => piece.code.startsWith('j') || piece.code.startsWith('d'),
  );
  final codes = [
    for (final piece in pieces)
      if (piece.code.isNotEmpty) piece.code,
  ];
  bool isMinute(int codeIndex) {
    final code = codes[codeIndex];
    if (code.length > 2 || code.startsWith('[')) return code.startsWith('[m');
    final previous = codeIndex > 0 ? codes[codeIndex - 1] : '';
    final next = codeIndex + 1 < codes.length ? codes[codeIndex + 1] : '';
    return previous.startsWith('h') ||
        previous.startsWith('[h') ||
        next.startsWith('s') ||
        next.startsWith('[s');
  }

  String two(int number) => number.toString().padLeft(2, '0');
  String sized(String code, int number) =>
      code.replaceAll('[', '').length > 1 ? two(number) : '$number';

  final result = StringBuffer(isDuration && value < 0 ? '-' : '');
  var codeIndex = -1;
  for (final piece in pieces) {
    final code = piece.code;
    if (code.isEmpty) {
      result.write(piece.literal);
      continue;
    }
    if (_isDateCode(code)) codeIndex++;
    result.write(switch (code[0]) {
      'j' || 'd' when code.length >= 4 => _weekdayNames[moment.weekday - 1],
      'j' ||
      'd' when code.length == 3 => _shortWeekdayNames[moment.weekday - 1],
      'j' || 'd' => sized(code, isDuration ? seconds ~/ 86400 : moment.day),
      'm' when isMinute(codeIndex) => sized(code, seconds ~/ 60 % 60),
      'm' when code.length >= 5 => _monthNames[moment.month - 1][0],
      'm' when code.length == 4 => _monthNames[moment.month - 1],
      'm' when code.length == 3 => _shortMonthNames[moment.month - 1],
      'm' => sized(code, moment.month),
      'a' || 'y' when code.length <= 2 => two(moment.year % 100),
      'a' || 'y' => '${moment.year}',
      'h' => sized(
        code,
        isDuration && !showsDays ? seconds ~/ 3600 : seconds ~/ 3600 % 24,
      ),
      's' => sized(code, seconds % 60),
      '[' => switch (code[1]) {
        'h' => sized(code, seconds ~/ 3600),
        'm' => sized(code, seconds ~/ 60),
        _ => sized(code, seconds),
      },
      _ => code,
    });
  }
  return result.toString();
}

const _monthNames = [
  'janvier',
  'février',
  'mars',
  'avril',
  'mai',
  'juin',
  'juillet',
  'août',
  'septembre',
  'octobre',
  'novembre',
  'décembre',
];

const _shortMonthNames = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

/// From Monday, as `DateTime.weekday`.
const _weekdayNames = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

const _shortWeekdayNames = [
  'lun.',
  'mar.',
  'mer.',
  'jeu.',
  'ven.',
  'sam.',
  'dim.',
];
