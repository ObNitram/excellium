import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// Independent of the sheet model.
final class _Scope implements FormulaScope {
  static double _day(int year, int month, int day) =>
      DateTime.utc(year, month, day).millisecondsSinceEpoch /
      Duration.millisecondsPerDay;

  static final Map<String, FormulaOperand> _columns = {
    'tache': const FormulaTexts([
      'Rédiger le devis',
      'Relire',
      null,
      'Publier',
      'relire',
      '  Envoyer   le devis ',
    ], name: 'Tâche'),
    'reference': const FormulaTexts([
      'FR-0012',
      'be-0345',
      null,
      'FR-9',
      'DE-0001',
      'FR-0012',
    ], name: 'Référence'),
    'budget': const FormulaSeries([
      1200,
      850.5,
      null,
      600,
      300,
      0,
    ], name: 'Budget'),
    'avancement': const FormulaSeries(
      [60, 0, 35, 100, null, 12.5],
      unit: FormulaUnit.percent,
      name: 'Avancement',
    ),
    'echeance': FormulaSeries(
      [_day(2026, 12, 4), _day(2026, 11, 20), null, null, null, null],
      unit: FormulaUnit.date,
      name: 'Échéance',
    ),
    'duree': const FormulaSeries(
      [6.5, 4, null, 30, 0.25, null],
      unit: FormulaUnit.duration,
      name: 'Durée',
    ),
    'valide': const FormulaSeries(
      [1, 0, 0, 1, 0, 1],
      unit: FormulaUnit.boolean,
      name: 'Validé',
    ),
    'statut': const FormulaLabels([
      true,
      true,
      false,
      true,
      true,
      true,
    ], name: 'Statut'),
  };

  @override
  FormulaOperand? column(String name) => _columns[normalizeFormulaName(name)];

  @override
  FormulaOperand? linked(List<String> path) => null;

  @override
  DateTime get now => DateTime(2026, 12, 7);

  @override
  DateTime get nowWithTheTimeOfDay => DateTime(2026, 12, 7, 9, 5);

  @override
  int get rowCount => 6;
}

void main() {
  final engine = ExcelliumFormulaEngine();
  final scope = _Scope();

  FormulaOutcome run(String source) => engine.evaluate(source, scope);

  String? text(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaTextScalar>(), reason: '$source → $outcome');
    return (outcome as FormulaTextScalar).text;
  }

  List<String?> texts(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaTextColumn>(), reason: '$source → $outcome');
    return (outcome as FormulaTextColumn).texts;
  }

  double? scalar(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaScalar>(), reason: '$source → $outcome');
    return (outcome as FormulaScalar).value;
  }

  List<double?> column(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaColumn>(), reason: '$source → $outcome');
    return (outcome as FormulaColumn).values;
  }

  FormulaError error(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaFailure>(), reason: '$source → $outcome');
    return (outcome as FormulaFailure).error;
  }

  group('un texte comme résultat', () {
    test('un texte entre guillemets ou une colonne Texte seule', () {
      expect(text('"Bonjour"'), 'Bonjour');
      expect(text('""'), isNull);
      expect(texts('Tâche'), [
        'Rédiger le devis',
        'Relire',
        null,
        'Publier',
        'relire',
        '  Envoyer   le devis ',
      ]);
    });

    test('& met bout à bout, une case vide comptant pour un texte vide', () {
      expect(text('"Pré" & "nom"'), 'Prénom');
      expect(texts('Tâche & " !"'), [
        'Rédiger le devis !',
        'Relire !',
        ' !',
        'Publier !',
        'relire !',
        '  Envoyer   le devis  !',
      ]);
    });

    test('toute autre valeur s\'écrit comme elle s\'affiche', () {
      expect(texts('"Budget : " & Budget').take(2), [
        'Budget : 1200',
        'Budget : 850,5',
      ]);
      expect(texts('"Échéance : " & Échéance').take(3), [
        'Échéance : 04/12/2026',
        'Échéance : 20/11/2026',
        'Échéance : ',
      ]);
      expect(texts('Avancement & ""').take(2), ['60 %', '0 %']);
      expect(texts('Durée & ""').take(2), ['6 h 30 min', '4 h']);
      expect(texts('Validé & ""').take(2), ['Vrai', 'Faux']);
    });

    test('& se calcule après + et - et avant les comparaisons', () {
      expect(text('"Total : " & 1 + 2'), 'Total : 3');
      expect(scalar('"a" & "b" = "AB"'), 1);
    });

    test('Si et Choisir choisissent aussi parmi des textes', () {
      expect(texts('Si(Avancement = 100; "Fait"; "En cours")'), [
        'En cours',
        'En cours',
        'En cours',
        'Fait',
        'En cours',
        'En cours',
      ]);
      expect(texts('Si(Validé; Tâche; "—")').take(3), [
        'Rédiger le devis',
        '—',
        '—',
      ]);
      // A number among the choices is written as it is displayed.
      expect(texts('Si(Budget > 1000; "Gros"; Budget)').take(3), [
        'Gros',
        '850,5',
        null,
      ]);
      expect(
        texts(
          'Si.Conditions(Budget > 1000; "Gros"; Budget > 500; "Moyen"; Vrai; '
          '"Petit")',
        ),
        ['Gros', 'Moyen', 'Petit', 'Moyen', 'Petit', 'Petit'],
      );
      expect(text('Choisir(2; "un"; "deux"; "trois")'), 'deux');
      expect(text('Si(Vrai; "oui"; "non")'), 'oui');
      expect(text('Si(Faux; "oui"; "non")'), 'non');
    });
  });

  group('fonctions de texte', () {
    test('extraire une partie', () {
      expect(texts('Gauche(Référence; 2)'), [
        'FR',
        'be',
        null,
        'FR',
        'DE',
        'FR',
      ]);
      expect(text('Gauche("Bonjour")'), 'B');
      expect(text('Droite("Bonjour"; 4)'), 'jour');
      expect(text('Droite("Bonjour"; 20)'), 'Bonjour');
      expect(text('Stxt("Bonjour"; 4; 2)'), 'jo');
      expect(text('Stxt("Bonjour"; 0; 2)'), isNull);
      // An emoji counts as one character.
      expect(text('Gauche("👍 ok"; 1)'), '👍');
    });

    test('compter les caractères', () {
      expect(column('Nbcar(Tâche)'), [16, 6, 0, 7, 6, 21]);
      expect(scalar('Nbcar("👍 ok")'), 4);
    });

    test('changer la casse et les espaces', () {
      expect(text('Majuscule("éric")'), 'ÉRIC');
      expect(text('Minuscule("ÉRIC")'), 'éric');
      expect(text('Nompropre("jean-pierre DUPONT")'), 'Jean-Pierre Dupont');
      expect(texts('Supprespace(Tâche)').last, 'Envoyer le devis');
    });

    test('remplacer', () {
      expect(text('Substitue("a-b-c"; "-"; " ")'), 'a b c');
      expect(text('Substitue("a-b-c"; "-"; " "; 2)'), 'a-b c');
      expect(text('Substitue("a-b-c"; "-"; " "; 5)'), 'a-b-c');
      expect(text('Substitue("A-b"; "a"; "x")'), 'A-b');
      expect(text('Remplacer("FR-0012"; 1; 2; "BE")'), 'BE-0012');
    });

    test('chercher', () {
      expect(column('Cherche("devis"; Tâche)'), [
        12,
        null,
        null,
        null,
        null,
        16,
      ]);
      expect(scalar('Cherche("D?VIS"; "Le devis")'), 4);
      expect(scalar('Cherche("l*e"; "Relire")'), 3);
      expect(scalar('Cherche("~?"; "Quoi ?")'), 6);
      expect(scalar('Cherche("e"; "Relire"; 3)'), 6);
      expect(scalar('Trouve("D"; "dD")'), 2);
      expect(scalar('Trouve("x"; "dD")'), isNull);
      expect(column('Contient(Tâche; "DEVIS")'), [1, 0, 0, 0, 0, 1]);
    });

    test('répéter, comparer, tester', () {
      expect(text('Rept("★"; 3)'), '★★★');
      expect(text('Rept("ab"; 0)'), isNull);
      expect(scalar('Exact("Fait"; "fait")'), 0);
      expect(scalar('Exact("Fait"; "Fait")'), 1);
      expect(column('Esttexte(Tâche)'), [1, 1, 0, 1, 1, 1]);
      expect(column('Estnum(Budget)'), [1, 1, 0, 1, 1, 1]);
      expect(scalar('Estnum(Aujourdhui())'), 1);
      expect(column('Estnum(Validé)'), everyElement(0));
      expect(column('Estnum(Tâche)'), everyElement(0));
    });

    test('Cnum lit un nombre écrit en texte', () {
      expect(scalar('Cnum("12,5")'), 12.5);
      expect(scalar('Cnum("1 200,50")'), 1200.5);
      expect(scalar('Cnum("1,200.50")'), 1200.5);
      expect(scalar('Cnum("1.200.000")'), 1200000);
      expect(scalar('Cnum("20 %")'), 0.2);
      expect(scalar('Cnum("15 €")'), 15);
      expect(scalar('Cnum("-3")'), -3);
      expect(scalar('Cnum("douze")'), isNull);
      expect(scalar('Cnum("")'), isNull);
    });

    test('Joindre.Texte réunit des colonnes entières, comme dans Excel', () {
      expect(
        text('Joindre.Texte(", "; Vrai; Tâche)'),
        'Rédiger le devis, Relire, Publier, relire,   Envoyer   le devis ',
      );
      expect(
        text('Joindre.Texte("/"; Faux; Gauche(Référence; 2))'),
        'FR/be//FR/DE/FR',
      );
      expect(
        text('Joindre.Texte(" "; Vrai; "Budgets :"; Budget)'),
        'Budgets : 1200 850,5 600 300 0',
      );
    });

    test('Nombre.Distinct compte les valeurs différentes, sans la casse', () {
      expect(scalar('Nombre.Distinct(Tâche)'), 4);
      expect(scalar('Nombre.Distinct(Référence)'), 4);
      expect(scalar('Nombre.Distinct(Référence; Tâche)'), 8);
    });

    test('expressions régulières', () {
      expect(column(r'Regex.Test(Référence; "^[A-Z]{2}-\d{4}$")'), [
        1,
        0,
        0,
        0,
        1,
        1,
      ]);
      expect(column(r'Regex.Test(Référence; "^[A-Z]{2}-\d{4}$"; Vrai)'), [
        1,
        1,
        0,
        0,
        1,
        1,
      ]);
      expect(text(r'Regex.Extraire("FR-0012"; "\d+")'), '0012');
      expect(text(r'Regex.Extraire("FR-0012"; "([A-Z]+)-")'), 'FR');
      expect(text(r'Regex.Extraire("FR-0012"; "x")'), isNull);
      expect(text(r'Regex.Remplacer("06 12 34"; "\s"; "")'), '061234');
      expect(
        text(r'Regex.Remplacer("Dupont Jean"; "(\w+) (\w+)"; "$2 $1")'),
        'Jean Dupont',
      );
      expect(text(r'Regex.Remplacer("10"; "^"; "$$")'), r'$10');
      expect(
        error('Regex.Test("a"; "(")'),
        const FormulaError(FormulaErrorCode.invalidPattern, 'Regex.Test'),
      );
    });
  });

  group('Texte', () {
    test('nombres, en français ou en anglais', () {
      expect(text('Texte(1234,5; "# ##0,00")'), '1 234,50');
      expect(text('Texte(1234,5; "#,##0.00")'), '1 234,50');
      expect(text('Texte(1234567; "#,##0")'), '1 234 567');
      expect(text('Texte(2,675; "0,00")'), '2,68');
      expect(text('Texte(3; "000")'), '003');
      expect(text('Texte(0,5; "0,##")'), '0,5');
      expect(text('Texte(12; "0,## €")'), '12 €');
      expect(text('Texte(-5; "0,0")'), '-5,0');
      expect(text('Texte(-5; "0;(0)")'), '(5)');
      expect(text('Texte(0; "0;-0;""zéro""")'), 'zéro');
      expect(text('Texte(15; "0 ""jours""")'), '15 jours');
      expect(text(r'Texte(15; "0 \j")'), '15 j');
      expect(text('Texte(1200; "Standard")'), '1200');
    });

    test('pourcentages', () {
      expect(text('Texte(0,256; "0,0 %")'), '25,6 %');
      expect(texts('Texte(Avancement; "0 %")').take(2), ['60 %', '0 %']);
      expect(texts('Texte(Avancement; "0,00")').first, '0,60');
    });

    test('dates et heures', () {
      expect(texts('Texte(Échéance; "jj/mm/aaaa")').first, '04/12/2026');
      expect(texts('Texte(Échéance; "dd/mm/yyyy")').first, '04/12/2026');
      expect(
        texts('Texte(Échéance; "jjjj j mmmm aaaa")').first,
        'vendredi 4 décembre 2026',
      );
      expect(texts('Texte(Échéance; "jjj j mmm aa")').first, 'ven. 4 déc. 26');
      expect(text('Texte(Maintenant(); "hh:mm")'), '09:05');
      expect(text('Texte(Maintenant(); "h""h""mm")'), '9h05');
    });

    test('durées, en heures au-delà d\'un jour sauf si les jours sont '
        'écrits', () {
      expect(texts('Texte(Durée; "h:mm")').take(5), [
        '6:30',
        '4:00',
        null,
        '30:00',
        '0:15',
      ]);
      expect(texts(r'Texte(Durée; "j \j h \h")')[3], '1 j 6 h');
      expect(texts('Texte(Durée; "[mm]")')[0], '390');
    });

    test('un texte reste tel quel, sauf à la place de @', () {
      expect(text('Texte("abc"; "0,00")'), 'abc');
      expect(text('Texte("abc"; "<@>")'), '<abc>');
      expect(texts('Texte(Validé; "0")').take(2), ['Vrai', 'Faux']);
    });
  });

  group('Datedif', () {
    test('années, mois et jours pleins', () {
      expect(scalar('Datedif(Date(2020; 6; 15); Date(2026; 6; 14); "a")'), 5);
      expect(scalar('Datedif(Date(2020; 6; 15); Date(2026; 6; 15); "y")'), 6);
      expect(scalar('Datedif(Date(2026; 1; 31); Date(2026; 3; 1); "m")'), 1);
      expect(scalar('Datedif(Date(2026; 1; 31); Date(2026; 3; 1); "j")'), 29);
      expect(scalar('Datedif(Date(2026; 1; 31); Date(2026; 3; 1); "mj")'), 1);
      expect(scalar('Datedif(Date(2020; 6; 15); Date(2026; 5; 20); "am")'), 11);
      expect(
        scalar('Datedif(Date(2020; 6; 15); Date(2026; 5; 20); "aj")'),
        339,
      );
    });

    test('rien quand la fin précède le début ou que l\'unité est '
        'inconnue', () {
      expect(
        scalar('Datedif(Date(2026; 3; 1); Date(2026; 1; 1); "j")'),
        isNull,
      );
      expect(
        scalar('Datedif(Date(2026; 1; 1); Date(2026; 3; 1); "x")'),
        isNull,
      );
    });

    test('une colonne de dates, ligne à ligne', () {
      expect(column('Datedif(Échéance; Aujourdhui(); "j")').take(3), [
        3,
        17,
        null,
      ]);
    });
  });

  group('erreurs', () {
    test('un texte ne se calcule pas', () {
      expect(
        error('Tâche × 2'),
        const FormulaError(FormulaErrorCode.notNumeric, 'Tâche'),
      );
      expect(
        error('Majuscule(Tâche) + 1'),
        const FormulaError(
          FormulaErrorCode.textNotComputable,
          'Majuscule(Tâche)',
        ),
      );
      expect(
        error('"abc" × 2'),
        const FormulaError(FormulaErrorCode.textNotComputable, '"abc"'),
      );
      expect(
        error('Somme(Majuscule(Tâche))').code,
        FormulaErrorCode.textNotComputable,
      );
    });

    test('une colonne à plusieurs catégories ne s\'écrit pas en texte', () {
      expect(
        error('Statut & "!"'),
        const FormulaError(FormulaErrorCode.notText, 'Statut'),
      );
    });

    test('nombre d\'arguments et dates attendues', () {
      expect(
        error('Gauche(Tâche; 1; 2)'),
        const FormulaError(FormulaErrorCode.wrongArgumentCount, 'Gauche'),
      );
      expect(
        error('Joindre.Texte(", "; Vrai)').code,
        FormulaErrorCode.wrongArgumentCount,
      );
      expect(
        error('Datedif(Budget; Échéance; "j")'),
        const FormulaError(FormulaErrorCode.dateExpected, 'Datedif'),
      );
    });
  });
}
