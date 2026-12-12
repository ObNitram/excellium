# Excellium

Un tableur à colonnes typées (texte, nombre, pourcentage, quantité avec unité, date, événement, durée, catégories, booléen, référence vers une autre feuille), écrit en Flutter.

## Organisation

Le dépôt est un espace de travail Dart composé de neuf paquets, plus un relais en .NET (`relay/`, voir « Édition à plusieurs »). Les dépendances ne vont que dans un sens : l'application et le stockage dépendent du cœur, jamais l'inverse.

| Paquet | Rôle | Dépend de |
|---|---|---|
| `packages/excellium_core` | Cœur métier en Dart pur : modèle, règles de saisie, tri et filtres, cas d'usage, **interfaces de stockage** | rien (ni Flutter, ni base) |
| `packages/excellium_storage_drift` | Implémentation SQLite des interfaces de stockage, avec Drift | `excellium_core`, `drift` |
| `packages/excellium_formula` | Moteur de formules : implémente l'interface `FormulaEngine` du cœur | `excellium_core` |
| `packages/excellium_store_contract` | Suite de tests que tout moteur de stockage doit réussir | `excellium_core`, `test` |
| `packages/excellium_assistant` | Assistant en Dart pur : les outils par lesquels un modèle lit et modifie le classeur, et l'interface `AssistantEngine` du moteur qui les lui présente | `excellium_core` |
| `packages/excellium_assistant_genkit` | Moteur de l'assistant : implémente `AssistantEngine` avec Genkit et les modèles d'Anthropic | `excellium_assistant`, `genkit`, `genkit_anthropic` |
| `packages/excellium_collaboration` | Édition à plusieurs en Dart pur : les écritures du classeur en messages, le stockage partagé (`SharedStore`), la session qui les échange par le relais et la présence des participants ; un relais en mémoire pour les tests (`in_memory_relay.dart`) | `excellium_core` |
| `app` | Interface Flutter et état (Riverpod) | `excellium_core`, `excellium_assistant`, et les moteurs concrets (stockage, formules, assistant, presse-papiers) **uniquement** dans `lib/bootstrap/` |
| `tools/benchmark` | Mesure des opérations de base dans plusieurs versions du dépôt, et rapport qui les compare (voir son `README.md`) | `args` ; compile l'application de chaque version |

### Le cœur (`excellium_core`)

- `model/` : `Sheet`, `ColumnDef`, `SheetRow`, `CellValue`, unités des colonnes Quantité (`QuantityUnit`), contraintes des colonnes (`ColumnConstraints`), styles (`CellStyle`), critères de tri et de filtre, vues (`ViewSpec`, `SavedView`). Les cellules sont rattachées à l'identifiant de leur colonne, pas à sa lettre ni à sa position.
- `logic/` : interprétation d'une saisie selon le type de colonne (`parseCellInput`), lecture et écriture d'une durée, communes aux cellules et aux formules (`parseDuration`, `durationText`), conversion lors d'un changement de type, tri et filtres (`applyRowQuery`), style effectif d'une cellule (`resolveStyle`), catégories d'une colonne, libellé et recherche des lignes référencées, cellules qui enfreignent une contrainte et valeur refusée par une contrainte (`logic/constraints.dart`), ce qu'écrit la poignée de recopie (`filledCells`, `logic/fill.dart`), forme JSON des contraintes, commune au fichier et à la base (`logic/constraints_json.dart`).
- `logic/workbook_file.dart` : le format de fichier d'un classeur (voir « Fichiers »).
- `logic/formulas.dart` : `SheetFormulas` relie colonnes et lignes au moteur de formules (colonnes Formule, dépendances entre elles, cases de calcul) ; `logic/grouping.dart` répartit les lignes en groupes, et donne la valeur d'une ligne qui passe d'un groupe à un autre (`valueInGroup`).
- `ports/` : `SheetRepository`, `ColumnRepository`, `RowRepository`, `ViewRepository`, `AssistantConversationRepository` et `ExcelliumStore`. Ce sont les seules choses que le reste du code connaît du stockage. `ports/formula.dart` définit de même `FormulaEngine`, la seule chose connue du moteur de formules.
- `usecases/` : `WorkbookService`, pour les actions qui enchaînent plusieurs écritures ou portent une règle (créer une feuille, changer le type d'une colonne, styler une colonne, déplacer, enregistrer une vue…). Toute modification du classeur passe par lui ; il la note dans son `UndoHistory` (voir « Annuler et rétablir »).
- `memory.dart` : un stockage en mémoire, utilisé par les tests de l'interface.

### L'application (`app`)

```
lib/
  main.dart            racine de composition : choisit le classeur, ouvre son
                       stockage et l'injecte
  bootstrap/           seul dossier autorisé à connaître Drift, le moteur de
                       formules concret, les boîtes de fichiers du système,
                       Genkit, le trousseau et le presse-papiers du système,
                       les verrous, la liste des classeurs, l'ouverture
                       d'une fenêtre ou d'un onglet, Google Drive et la
                       connexion à Google
  app/                 MaterialApp, thème, écran d'erreur de démarrage, écran
                       d'attente d'un classeur ouvert ailleurs
  shared/              providers du stockage, pictogrammes, panneau flottant,
                       boutons et cases à cocher, glisser-déposer, calendrier
                       déroulant
  features/
    workbook/          écran principal, onglets, feuille active
    workbooks/         plusieurs classeurs : liste, création, suppression,
                       nom, choix du classeur au démarrage
    files/             ouvrir un fichier de classeur, l'enregistrer sur le
                       disque ou sur Google Drive, sauvegarde automatique
    grid/              grille, rendu des cellules, champ de saisie dans
                       la case, sélection, lignes de groupe, volet des cases
                       de calcul
    clipboard/         copier, couper et coller les cellules sélectionnées
    columns/           en-tête de colonne, menu, filtre, renommage
    constraints/       panneau des contraintes d'une colonne et son bouton
                       dans la barre d'édition, marque des cellules en
                       défaut, compteur de la barre de titre, textes des
                       refus
    styling/           barre de style
    editing/           saisie de la cellule sélectionnée, barre d'édition,
                       choix d'une ligne référencée, éditeurs de formule et
                       de case de calcul
    formulas/          textes des résultats et des erreurs de formule
    views/             vue en cours, vues enregistrées, barre de vue
    kanban/            affichage Kanban
    calendar/          affichage Calendrier, par mois ou par semaine
    timeline/          affichage Chronologie
    assistant/         panneau de conversation, clé API, état de la
                       conversation
    schema/            schéma du classeur : diagramme UML des feuilles et
                       de leurs liens
web/                   page d'accueil de la version navigateur, et les deux
                       fichiers dont le stockage a besoin (voir « Dans un
                       navigateur »)
tool/web_storage.dart  télécharge ces deux fichiers
```

### Apparence

L'interface reprend la maquette Claude Design (`Main.dc.html`) : mêmes couleurs, tailles et espacements. Ils sont rassemblés dans `app/lib/app/theme.dart` (`AppColors`, `AppSizes`, `AppShadows`, `AppText`).

- **Polices** : Inter pour l'interface, en chiffres à chasse fixe comme dans la maquette. Les cellules peuvent aussi utiliser Liberation Serif ou JetBrains Mono (aussi celle des formules). Toutes sont embarquées dans `app/assets/fonts/`, chacune avec sa licence (SIL Open Font License pour Inter et Liberation Serif, Apache 2.0 pour JetBrains Mono). Les tests de l'interface les chargent aussi, pour mesurer la même mise en page que l'application.
- **Pictogrammes** : les tracés SVG de la maquette, dessinés par `AppIcon` (`shared/app_icons.dart`) ; aucune icône Material n'est utilisée.
- Le seul bouton de la maquette absent est « Fusionner les cellules » : dans un tableur aux colonnes typées, deux cellules de colonnes différentes n'ont pas de valeur commune possible.

Les écrans lisent l'état par des providers Riverpod écrits à la main (sans génération de code) et agissent en appelant `WorkbookService`, ou les dépôts à travers `storeProvider`. Les principaux :

- `sheetsProvider`, `columnsProvider`, `rowsProvider`, `savedViewsProvider` : flux issus du stockage ;
- `selectionProvider` : cellule, plage de cellules, lignes ou colonnes sélectionnées ;
- `viewSpecProvider` : vue en cours d'une feuille (affichage, tri, filtres, colonnes masquées). Elle part de la vue par défaut de la feuille, puis vit en mémoire ; seules les vues enregistrées vont dans le stockage ;
- `visibleColumnsProvider`, `visibleRowsProvider` : ce que la vue en cours laisse voir, partagé par la grille, le kanban et le calendrier ;
- `rowGroupsProvider` : les groupes de la grille quand la vue regroupe ;
- `sheetFormulasProvider` : les calculs d'une feuille (colonnes Formule et cases de calcul), à partir de `formulaEngineProvider`.

## Changer de moteur de stockage

1. Créer un paquet qui implémente `ExcelliumStore` et ses quatre dépôts.
2. Lui faire passer la suite de contrat :

   ```dart
   import 'package:excellium_store_contract/excellium_store_contract.dart';

   void main() {
     runStoreContractTests('mon moteur', () => MonStore());
   }
   ```

3. Remplacer le contenu de `app/lib/bootstrap/storage.dart` pour qu'il renvoie ce nouveau stockage.

Aucun écran, provider ou cas d'usage n'est à modifier. Le test `app/test/architecture_test.dart` échoue si un fichier hors de `lib/bootstrap/` importe Drift.

## Formules

Le langage : nombres (virgule décimale), pourcentages (`20 %`), durées, textes entre guillemets, noms de colonne (entre crochets s'ils contiennent des espaces ou une ponctuation, ou lettre de la colonne), chemins qui suivent les colonnes Référence d'une feuille à l'autre (`Responsable.Salaire`, voir « Liens entre feuilles »), `+ - × / ^`, `&` qui met des textes bout à bout, comparaisons `= <> < <= > >=`, parenthèses et fonctions, dont le nom peut contenir un point (`Arrondi.Sup`) ; une fonction sans argument garde ses parenthèses (`Aujourdhui()`). Il sert à trois endroits :

- **colonne Formule** : une formule par colonne, calculée pour chaque ligne (`Quantité × Prix`) ;
- **cases de calcul** sous la table : un texte, ou un calcul qui commence par `=` (`=Somme(Budget)`), sur toute la table ;
- **lignes de regroupement** : même convention, mais chaque groupe calcule sur ses propres lignes ;
- **contraintes** des colonnes : leurs conditions (voir « Contraintes »).

Renommer une colonne réécrit sous son nouveau nom les formules, les calculs de groupe, les cases de calcul et les conditions des contraintes du classeur qui la citent, à travers un lien aussi : renommer `Salaire` dans la feuille des personnes change `Responsable.Salaire` en `Responsable.[Salaire brut]` dans celle des tâches, sans toucher une colonne `Salaire` de cette dernière. Renommer une feuille réécrit de même les chemins qui la citent (`Nombre(Tâches)`). Une colonne dont on efface le nom est désormais citée par sa lettre.

Une colonne Formule a le type de son résultat : la barre de saisie, le menu de la colonne, la liste des colonnes de l'aide et le schéma l'écrivent entre parenthèses, `Formule (Durée)`, et seulement `Formule` tant que la formule est vide ou en erreur. L'aide de saisie écrit aussi, après la signature de chaque fonction, ce qu'elle donne : `→ Nombre` pour `Nombre`, `→ Date et heure` pour `Maintenant`, `→ même type que valeur` pour `Arrondi`, qui garde la nature de son argument.

Une durée fixe s'écrit comme dans une colonne Durée (voir « Durées ») : `1 j 2 h 30 min`, `1j2h120m`, `2h30`, `90 min`, `1,5 j`, `1:30`. Une date plus ou moins un nombre de jours, ou une durée, donne une date (`Échéance + 1 j 12 h`) ; deux dates soustraites donnent une durée (`Échéance - Aujourdhui()`), comptée à la milliseconde et négative si la première est la plus tôt. Une durée multipliée ou divisée par un nombre reste une durée (`1 h 30 × Quantité`). Une formule qui donne une durée s'affiche comme une colonne Durée, avec les mêmes boutons dans la barre de style. Le reste (additionner deux dates, les multiplier, les sommer) est refusé. Le moteur compte une date en jours depuis le 1er janvier 1970, et une heure en fraction de jour : le début d'une réunion à 9 h 30 a une heure, que `Heure` et `Minute` lisent, mais une colonne Formule n'en affiche que le jour. Une colonne Événement ne se lit qu'avec `Début`, `Fin` et `Durée`, ou se compte avec `Nombre`.

La puissance `^` se lit comme en mathématiques, et non comme dans Excel : `-2^2` vaut -4 et `2^3^2` vaut 2^9. Un nombre écrit dans la formule peut être suivi de `%` : `20 %` est un pourcentage. Un pourcentage garde ses points tant que le résultat reste un pourcentage (`Avancement + 10 %`, `Moyenne(Avancement)`, `Arrondi(Avancement)`) et dans une comparaison, où un nombre écrit seul compte en points (`Avancement >= 50`). Dès que le résultat devient un simple nombre, il compte pour sa fraction, comme dans Excel : `Prix × 20 %` vaut `Prix × 0,2`, `Prix × (1 + TVA)` ajoute une TVA de 20 %, `Puissance(Taux; 2)` élève 0,2 au carré. Une durée multipliée par un pourcentage reste une durée (`Durée × 50 %`). Le signe moins garde l'unité de ce qu'il précède : `-2h` est une durée, `-5 %` un pourcentage.

Une comparaison donne Vrai ou Faux, qu'une colonne Formule affiche comme une colonne Booléen : une case à cocher, centrée, qui ne se coche pas à la main, et que la barre de style montre aussi en interrupteur ou en Vrai / Faux. Dans un calcul, Vrai compte 1 et Faux 0 : `Validé + Validé` est un nombre. Un nombre se compare à un nombre, à une durée (en heures), à un pourcentage ou à une case à cocher ; une date à une date ; un texte à un texte, sans tenir compte de la casse. Une case vide n'égale qu'une case vide : `Budget = 0` est faux pour un budget vide, `Statut <> "Fait"` est vrai pour une ligne sans statut, et `Statut = ""` teste le vide ; une comparaison `<` ou `>` avec une case vide est fausse. Une comparaison ne s'enchaîne pas (`A < B < C` est refusé) et passe après les calculs : `Budget × 2 > 1000`. Les arrondis du calcul ne la faussent pas, les nombres étant comparés sur 15 chiffres significatifs : `0,1 + 0,2 = 0,3` est vrai.

Un texte s'écrit entre guillemets droits (`"Fait"`, un guillemet doublé pour en écrire un), typographiques (`“Fait”`) ou français (`« Fait »`). Il se compare, sans tenir compte de la casse, avec une colonne Texte ou Catégorie unique, et une formule peut en donner : `&` met des textes bout à bout (`Prénom & " " & Nom`) ; il passe après `+` et `-`, avant les comparaisons. Toute autre valeur y entre comme sa case l'affiche, sans le style de la colonne : `"Échéance : " & Échéance` donne « Échéance : 04/12/2026 », un nombre « 1200,5 » (sans séparateur de milliers, pour que `Cnum` le relise), un pourcentage « 60 % », une durée « 6 h 30 min », une case à cocher « Vrai » ou « Faux ». `Si`, `Si.Conditions` et `Choisir` choisissent aussi parmi des textes (`Si(Avancement = 100; "Fait"; "En cours")`), un nombre parmi eux s'écrivant de même. Une case vide compte pour un texte vide, et un texte vide laisse la case vide. Un texte n'entre pas dans un calcul : `Cnum` lit le nombre qu'il écrit. Une colonne Formule qui donne du texte s'affiche, se règle dans la barre de style, se trie et se filtre comme une colonne Texte. Les colonnes Catégorie multiple et Référence entrent dans un texte comme leur case les affiche, leurs valeurs séparées par des virgules : `Étiquettes & ""` donne « Design, Urgent », `Contient(Étiquettes; "Urgent")` est vrai pour cette case, et une référence se compare au libellé de sa ligne (`Responsable = "Camille Martin"`) ; seules, elles s'affichent ainsi. `Nombre(Étiquettes)` compte toujours les cases remplies de la colonne, `Nombre.Éléments(Étiquettes)` les valeurs de chaque case, et `Estvide` les teste. `Vrai` et `Faux` s'écrivent aussi sans parenthèses, sauf si une colonne porte ce nom.

Une condition est une comparaison, une colonne Booléen, ou un nombre, vrai s'il n'est pas nul ; une case vide y est fausse. `Si(condition; si vrai; si faux)` ne donne rien quand la condition est fausse et qu'il n'a pas de troisième valeur. Ses deux valeurs, comme celles de `Si.Conditions` et de `Choisir`, sont de même nature ; un nombre écrit seul prend celle de l'autre (`Si(Validé; Durée; 0)` donne une durée), sauf face à une date. `Somme.Si(Budget; Statut = "Fait"; Validé)` additionne les lignes qui remplissent toutes les conditions : leurs variantes d'Excel à plusieurs critères (`Somme.Si.Ens`, `NB.SI.ENS`…) sont les mêmes fonctions, et les conditions s'y écrivent comme ailleurs, pas en texte (`">1000"`).

`Aujourdhui()` donne le jour où la feuille a été calculée pour la dernière fois : la date lue par `clockProvider` quand une colonne ou une ligne change. Après minuit, elle passe au jour suivant à la première modification de la feuille. `Maintenant()` donne la date et l'heure, à la minute : tant qu'une formule affichée le lit, la feuille se recalcule chaque minute. Une date calculée qui a une heure l'affiche, « 07/12/2026 18:42 » : `Maintenant()`, `Début(Réunion)`, `Échéance + 12 h`.

Fonctions fournies, sous leur nom dans l'Excel français ; leur nom dans l'Excel anglais est aussi accepté (`SUM`, `ROUNDUP`…) :

- sur une colonne entière (avec plusieurs colonnes de même nature, sur toutes leurs valeurs ensemble, comme dans Excel : `Max(Devis; Facture)` donne la plus grande valeur des deux colonnes) : `Somme`, `Moyenne`, `Médiane`, `Min`, `Max`, `Nombre`, `Nombre.Vide`, `Mode`, `Produit`, `Écartype`, `Var` ;
- sur une colonne entière, avec un paramètre après la colonne, qui n'en prend alors qu'une : `Grande.Valeur`, `Petite.Valeur`, `Centile`, `Quartile` ;
- sur des colonnes entières, lues comme des textes : `Joindre.Texte`, `Nombre.Distinct` ;
- ligne à ligne, sur des nombres : `Arrondi`, `Arrondi.Sup`, `Arrondi.Inf`, `Plafond`, `Plancher`, `Ent`, `Tronque`, `Abs`, `Signe`, `Mod`, `Puissance`, `Racine`, `Exp`, `Ln`, `Log`, `Log10` ;
- ligne à ligne, sur des dates : `Date`, `Jour`, `Mois`, `Année`, `Joursem`, `No.Semaine.Iso`, `Heure`, `Minute`, `Mois.Décaler`, `Fin.Mois`, `Jours`, `Datedif`, `Nb.Jours.Ouvrés`, `Série.Jour.Ouvré` (ces deux dernières sans jours fériés) ;
- sur une colonne Événement : `Début`, `Fin`, `Durée` (un événement sans heure compte 24 h par jour) ;
- ligne à ligne, entre plusieurs colonnes : `Max.Ligne`, `Min.Ligne`, qui donnent la plus grande ou la plus petite des valeurs remplies de la ligne (nombres, durées ou dates) ;
- conditions, ligne à ligne : `Si`, `Si.Conditions`, `Et`, `Ou`, `Oux`, `Non`, `Estvide`, `Choisir` ;
- sur les lignes d'une colonne qui remplissent des conditions : `Somme.Si`, `Moyenne.Si`, `Nombre.Si`, `Max.Si`, `Min.Si` ;
- ligne à ligne, sur des textes : `Concat`, `Gauche`, `Droite`, `Stxt`, `Nbcar`, `Majuscule`, `Minuscule`, `Nompropre`, `Supprespace`, `Substitue`, `Remplacer`, `Cherche`, `Trouve`, `Contient`, `Rept`, `Texte`, `Cnum`, `Exact`, `Esttexte`, `Estnum`, `Regex.Test`, `Regex.Extraire`, `Regex.Remplacer` ;
- ligne à ligne, sur les valeurs d'une case : `Nombre.Éléments`, qui compte les catégories d'une case Catégorie multiple, ou les lignes liées à la ligne (une autre valeur compte pour un, une case vide pour zéro) ;
- sans argument : `Aujourdhui`, `Maintenant`, `Pi`, `Vrai`, `Faux`.

Les paramètres d'une fonction ligne à ligne sont écrits dans la formule ou pris dans une colonne, ligne par ligne : `Arrondi(Prix; 2)` comme `Nb.Jours.Ouvrés(Début; Fin)`. `Jours(Fin; Début)` donne le même écart que `Fin - Début`, mais en nombre de jours plutôt qu'en durée. Comme dans l'Excel français, `Joursem` numérote de 1 le dimanche à 7 le samedi, et de 1 le lundi à 7 le dimanche avec 2 en second paramètre.

Le paramètre d'une fonction de colonne s'écrit de même, dans la formule ou pris dans une colonne : `Grande.Valeur(Budget; 2)` donne le deuxième plus grand budget, `Grande.Valeur(Budget; Rang)` celui du rang de chaque ligne. Un rang décimal est arrondi à l'entier supérieur, et un rang hors de la colonne ne donne rien. `Centile` reçoit une part, en pourcentage ou en fraction (`Centile(Budget; 90 %)` ou `Centile(Budget; 0,9)`), et interpole entre deux valeurs comme `CENTILE` d'Excel ; `Quartile(Budget; 1)` en est le centile 25 %. `Nombre.Vide` compte les cases vides des lignes non vides : sur une colonne Booléen, où `Nombre` compte les cases cochées, il compte les décochées.

Les fonctions de texte comptent les caractères comme on les voit (un émoji en vaut un) et lisent une case vide comme un texte vide. `Cherche` ignore la casse et accepte `?` (un caractère) et `*` (plusieurs), `~?` cherchant un vrai point d'interrogation ; `Trouve`, `Substitue` et `Exact` respectent la casse, `Contient` et `Nombre.Distinct` non. Un texte introuvable, ou une position hors du texte, laisse la case vide. `Joindre.Texte(", "; Vrai; Tâche)` réunit toute une colonne en un seul texte, comme `JOINDRE.TEXTE` d'Excel : le séparateur, puis Vrai pour sauter les cases vides, puis une ou plusieurs colonnes. `Texte` écrit une valeur selon un format d'Excel, en codes français ou anglais : `0`, `#`, la virgule ou le point décimal, l'espace ou la virgule des milliers (`# ##0,00`, `#,##0.00`), `%`, du texte entre guillemets ou après `\` ; `jj` ou `dd`, `jjj` (« ven. »), `jjjj` (« vendredi »), `mm`, `mmm` (« déc. »), `mmmm`, `aa` ou `yy`, `aaaa` ou `yyyy`, `hh`, `mm` à côté de `h` ou de `s` pour les minutes, `ss`, et `[h]` pour des heures au-delà d'un jour. Une durée compte ses heures entières au-delà d'un jour, sauf si le format en écrit les jours : pour 1 j 6 h, `Texte(Durée; "h:mm")` donne « 30:00 » et `Texte(Durée; "j \j h \h")` « 1 j 6 h ». Jusqu'à trois sections séparées par `;` règlent les nombres positifs, négatifs et nuls (`0;(0);"zéro"`). `Cnum` lit « 12,5 », « 1 200 », « 1,200.50 », « 20 % » ou « 15 € ». Les expressions régulières de `Regex.Test`, `Regex.Extraire` et `Regex.Remplacer` suivent la syntaxe de JavaScript ; la casse y compte, sauf avec Vrai en dernier paramètre. `Regex.Extraire` donne le premier passage trouvé, ou son premier groupe entre parenthèses ; `Regex.Remplacer` remplace tous les passages, `$1` y reprenant le premier groupe et `$$` écrivant un dollar. Une expression qui ne se lit pas met la formule en erreur. `Datedif(début; fin; unité)` compte les années (`"a"` ou `"y"`), les mois (`"m"`) ou les jours (`"j"` ou `"d"`) pleins entre deux dates, et `"mj"`, `"am"` et `"aj"` (`"md"`, `"ym"` et `"yd"` en anglais) ce qui dépasse les mois ou les années pleins ; il ne donne rien quand la fin précède le début.

Une valeur sans résultat (racine d'un nombre négatif, `Mod` par zéro, dépassement de capacité) laisse la case vide. Comme Excel, les arrondis comptent sur 15 chiffres significatifs, pour que les imprécisions des nombres à virgule ne les faussent pas : `Arrondi(2,675; 2)` donne 2,68 et non 2,67.

### Liens entre feuilles

Un point suit une colonne Référence jusqu'à la ligne qu'elle désigne, dans sa feuille liée : `Responsable.Salaire`, `[Chef de projet].[Date d'entrée]`. Le chemin se poursuit de feuille en feuille, `Responsable.Équipe.Nom`, et chaque nom se lit dans la feuille atteinte, sans tenir compte de la casse ni des accents. Une valeur liée se calcule, se compare et s'écrit comme une colonne de la feuille : `Budget / Responsable.Salaire`. Elle est vide quand la case Référence l'est. Une colonne Formule de la feuille liée se calcule avec elle, et une boucle d'une feuille à l'autre est une erreur.

Le nom d'une feuille qui a une colonne Référence vers celle de la formule désigne, pour chaque ligne, les lignes de cette feuille qui pointent vers elle : dans la feuille Équipe, `Nombre(Tâches)` compte les tâches de chaque personne et `Somme(Tâches.Budget)` additionne leurs budgets. Quand la feuille pointe vers celle de la formule par plusieurs colonnes Référence, le chemin nomme celle à suivre juste après la feuille : `Somme(Tâches.Relecteur.Budget)` ; `Tâches.Budget` est alors refusé. Une colonne l'emporte sur une feuille de même nom.

Après un point, l'aide de saisie propose les colonnes de la feuille que le chemin atteint (`Responsable.` propose celles de la feuille des personnes, `Tâches.Relecteur.` celles des tâches) ou, après une feuille qui pointe par plusieurs colonnes Référence (`Tâches.`), ces colonnes ; Tab n'écrit que le nom qui suit le point. Quand le chemin ne mène à aucune feuille, elle propose comme avant les fonctions dont le nom contient un point (`Arrondi.S`).

Dès qu'une ligne peut avoir plusieurs lignes liées (une colonne Référence n – n, ou une feuille qui pointe vers celle-ci), chaque ligne porte une liste de valeurs :

- les fonctions qui résument une colonne la résument ligne par ligne : `Somme(Projets.Budget)`, `Max(Projets.Fin)`, `Nombre(Projets)`, `Grande.Valeur(Projets.Budget; 2)`, `Joindre.Texte(", "; Vrai; Projets.Nom)`, `Nombre.Distinct(Projets.Client)`. Avec plusieurs arguments, elles y ajoutent la valeur des autres sur la même ligne : `Somme(Projets.Budget; Budget)` ;
- une liste seule s'affiche comme ses valeurs séparées par des virgules (« Site, Appli »), et entre ainsi dans un texte ;
- tout autre calcul sur une liste est refusé, qui demande de la résumer : `Projets.Budget × 2`, `Projets.Budget > 100`, `Somme.Si(Projets.Budget; …)` ;
- `Somme(Budget)`, sur une colonne de la feuille, garde son sens : le total de toute la colonne.

Le moteur reçoit un chemin par `FormulaScope.linked`, qui rend les lignes liées à chaque ligne et une colonne de la feuille atteinte (`FormulaLinks`) ; le cœur résout le chemin dans `formula_paths.dart` et le calcule dans `SheetFormulas`, auquel l'application et l'assistant donnent les colonnes de toutes les feuilles et les lignes de celles qu'un lien atteint (`LinkedSheets`).

### Ajouter une fonction

Dans `packages/excellium_formula`, écrire une classe et l'ajouter à la liste `standardFunctions` (`lib/src/standard_functions.dart`). Rien d'autre n'est à modifier : l'analyse, les erreurs et les boutons de la barre d'édition s'appuient sur cette description.

```dart
final class RangeFunction extends ColumnFunction {
  const RangeFunction();

  @override
  String get name => 'Étendue';

  @override
  String get example => 'Étendue(Budget)';

  @override
  String get description =>
      'Donne l\'écart entre la plus grande valeur de la colonne et la plus petite.';

  @override
  double? compute(ColumnInput input) => input.numbers.isEmpty
      ? null
      : input.numbers.reduce(math.max) - input.numbers.reduce(math.min);
}
```

Une fonction ligne à ligne étend `RowFunction` de la même façon. Sa valeur est décrite par `valueParameter` (un nombre par défaut, ou une date), et ses paramètres suivants par `parametersAfterValue` : leur nom, leur type et s'ils sont facultatifs. Le moteur en déduit combien d'arguments la fonction accepte et vérifie leur type, et l'aide affiche sa signature, `Arrondi(valeur : Numérique; [décimales : Entier])`. Une date arrive à `compute` en nombre de jours (voir `FormulaUnit.date`). `unitFor` dit si son résultat garde l'unité de la valeur (un arrondi de durée reste une durée) ou devient un simple nombre (une racine carrée). Ce que la fonction donne, affiché après sa signature (`→ même type que valeur`), s'en déduit sans rien écrire de plus (`FormulaFunctionInfo.result`). Une fonction de colonne qui prend des paramètres après sa colonne les décrit par `parametersAfterColumn`, et les reçoit dans `ColumnInput.parameters`, un pourcentage en fraction. Une fonction qui lit les événements d'une colonne Événement étend `PeriodFunction`, et une fonction sans argument `ValueFunction` ; celle qui lit l'heure, et pas seulement le jour, le dit par `readsTheTimeOfDay`, pour que la feuille se recalcule chaque minute (les fonctions de dates sont dans `lib/src/date_functions.dart`). Une fonction ligne à ligne qui doit voir les cases vides, au lieu de rendre une case vide dès qu'un argument l'est, étend `LogicalFunction` : `Si` choisit une valeur même quand l'autre est vide, `Estvide` lit le vide de n'importe quelle colonne. Ses paramètres de type `condition` lui arrivent en 1 ou 0. Une fonction ligne à ligne sur des textes étend `TextFunction` : ses arguments lui arrivent selon le type de leur paramètre (un `String` pour `text`, un `FormulaNumber` pour `anyType`…), et elle rend un `String`, ou un nombre si son `unit` le dit ; une fonction qui réunit des colonnes entières lues comme des textes étend `TextColumnFunction` (les fonctions de texte sont dans `lib/src/text_functions.dart`). Une fonction de colonne restreinte aux lignes qui remplissent des conditions étend `ConditionalColumnFunction` et nomme sa `reduction`, la fonction de colonne qu'elle applique à ces lignes (les fonctions de conditions sont dans `lib/src/logical_functions.dart`). On peut aussi passer sa propre liste au moteur, sans toucher au paquet : `ExcelliumFormulaEngine(functions: [...standardFunctions, const RangeFunction()])` dans `app/lib/bootstrap/formulas.dart`.

### Changer de moteur de formules

Écrire une classe qui implémente `FormulaEngine` (`evaluate`, `functions`, `renameColumn` et `renamePaths`) et la renvoyer depuis `app/lib/bootstrap/formulas.dart`. Le moteur ne connaît ni les feuilles ni les cellules : il reçoit un texte et un `FormulaScope` qui lui donne des séries de nombres, les événements des colonnes Événement, les valeurs liées par un chemin de noms (`linked`) et l'heure du calcul (`now`, ou `nowWithTheTimeOfDay` pour une fonction qui garde l'heure, ce qui fait recalculer la feuille chaque minute), et rend un `FormulaOutcome`. Le cœur (`SheetFormulas`) et l'interface ne changent pas.

## Schéma du classeur

Le bouton « Schéma » de la barre de titre, ou Affichage → Schéma du classeur, remplace les feuilles par un diagramme du classeur vu comme une base de données, dans la notation des diagrammes de classes UML :

- chaque feuille est une table : son nom, puis une ligne par colonne, écrite « nom : type » ;
- chaque colonne Référence liée à une feuille est une association : un trait part de la colonne et arrive, par une flèche, sur le nom de la table liée. Les multiplicités sont écrites aux deux bouts : `*` du côté de la colonne (plusieurs lignes peuvent viser la même), `0..1` ou `*` du côté de la table liée, selon que la relation est 1 – n ou n – n. Le type de la colonne reprend la table liée et cette multiplicité : « Responsable : Équipe [0..1] » ;
- une colonne Référence qui n'est pas encore liée reste un simple attribut, « Référence (non liée) ».

Le diagramme suit le classeur : il se redessine quand une feuille ou une colonne change, y compris quand c'est l'assistant qui la modifie. Un clic sur un onglet ramène à la feuille.

Les onglets restent utilisables sans quitter le diagramme : le « + » (comme Fichier → Nouvelle feuille et Insertion → Feuille) ajoute une table, et chaque onglet offre son menu, pour renommer la feuille dans l'onglet ou la supprimer. Une table qui apparaît pendant que le diagramme est affiché (feuille ajoutée, créée par l'assistant, ou revenue par Ctrl+Z) est amenée dans la fenêtre, sans changer le zoom ; les tables déjà là restent à l'écran le temps qu'elle arrive.

- **Modifier** : les changements les plus simples se font sur place. Un double-clic sur le nom d'une table ou d'une colonne le remplace par un champ, comme dans la grille (Entrée ou un clic ailleurs enregistre, Échap abandonne). Un clic sur un type ouvre le choix des types de la grille ; choisir Référence y laisse choisir la feuille liée et la relation, et le lien apparaît aussitôt. Ces modifications passent par `WorkbookService` : Ctrl+Z les annule. Le reste (ajouter ou supprimer une colonne, écrire une formule) se fait dans les feuilles.
- **Déplacer** : on fait glisser une table pour la placer où l'on veut, et le fond pour déplacer tout le diagramme.
- **Zoomer** : à la molette, par pincement, avec les boutons en bas à droite (qui affichent le zoom, et dont l'un recadre le diagramme dans la fenêtre), ou avec les commandes habituelles, qui s'appliquent au diagramme tant qu'il est affiché : Affichage → Zoom avant, Zoom arrière, Taille réelle, et Ctrl++, Ctrl+-, Ctrl+0.

Les pièces sans interface du diagramme sont à part, et testées seules : ce qu'il montre (`schema_model.dart`), où il place les tables (`schema_layout.dart`), par où passe un lien (`schema_links.dart`).

Tant qu'aucune table n'a été déplacée, le placement est calculé (`app/lib/features/schema/schema_layout.dart`) : les tables liées entre elles forment un groupe, disposé en colonnes de gauche à droite, chaque table à gauche de celles qu'elle référence ; les groupes se suivent dans l'ordre des onglets et passent à la ligne comme des mots. Dès qu'une table est déplacée, toutes gardent leur place, pour qu'aucune ne bouge toute seule ; une feuille ajoutée ensuite se range à droite des autres. « Disposition automatique » revient au placement calculé. La disposition choisie est gardée le temps de la session : elle n'est pas enregistrée dans le classeur.

## Assistant

Un panneau à droite du classeur (bouton « Assistant » de la barre de titre, ou menu Assistant) permet de demander à un modèle d'Anthropic de décrire le classeur ou de le modifier. Le modèle ne voit et ne change le classeur qu'à travers des outils ; il les appelle autant de fois qu'il le faut, puis répond.

Le bord gauche du panneau se fait glisser pour régler sa largeur, entre 280 px et 70 % de la fenêtre ; un double-clic sur ce bord rétablit la largeur par défaut. La largeur choisie est gardée le temps de la session.

- Les demandes partent de l'ordinateur de l'utilisateur vers l'API d'Anthropic, avec sa propre clé : il n'y a pas de serveur intermédiaire.
- Les outils passent par `WorkbookService`, comme l'interface : les règles du classeur s'appliquent au modèle, et tout ce qu'il change pendant une réponse s'annule d'un seul Ctrl+Z.
- Un outil ne fait jamais échouer la réponse : une valeur refusée ou un identifiant inconnu est expliqué au modèle, qui corrige son appel.
- Changer de modèle (menu du panneau) commence une nouvelle conversation.
- L'effort du modèle se règle sous le champ de saisie, de « Faible » à « Maximal » : plus il est élevé, plus le modèle réfléchit et consomme de tokens. Il vaut pour les messages suivants ; chaque modèle démarre sur son effort par défaut, et le choix est gardé le temps de la session.
- Le nombre de tokens utilisés par la conversation s'affiche au même endroit, avec le détail de chaque requête (voir « Tokens et cache »).
- « Arrêter » coupe aussitôt la connexion à Anthropic, même pendant que la réponse s'écrit (`StoppableClient`, dans `excellium_assistant_genkit`). Le modèle oublie la réponse arrêtée ; ce que les outils ont changé reste.
- Les conversations sont gardées d'une session à l'autre et se reprennent là où elles s'étaient arrêtées (voir « Historique des conversations »).

### Les outils

Le modèle désigne les feuilles et les colonnes par leur identifiant, et les lignes par le numéro affiché dans la grille.

| Pour | Outils |
|---|---|
| Lire | `get_workbook_structure` (feuilles et colonnes), `read_rows` (cellules, valeurs des formules, libellés des références, cases de calcul ; au choix toutes les lignes ou seulement celles que la vue affiche ; 50 lignes par lecture, 500 si le modèle le demande, et de quoi lire la suite) |
| Feuilles | `create_sheet`, `rename_sheet`, `delete_sheet` |
| Colonnes | `add_column`, `rename_column`, `change_column_type`, `set_column_reference` (la feuille liée d'une colonne Référence, la relation 1 – n ou n – n et les colonnes de recherche), `set_column_unit` (l'unité d'une colonne Quantité), `set_column_constraints` (les contraintes d'une colonne, voir « Contraintes »), `delete_column`, `set_style` (toute la colonne ou certaines de ses cellules) |
| Lignes et cellules | `add_rows`, `set_cells`, `delete_rows` |
| Formules | `list_formula_functions` (la syntaxe et les fonctions du moteur), `set_column_formula`, `set_calc_cell` |
| Vue | `sort_rows`, `filter_rows`, `group_rows`, `clear_view`, `save_view` |

Les outils de vue changent la vue en cours de la feuille, pas le classeur : comme un tri fait à la main, ils n'entrent pas dans l'historique d'annulation. `save_view` enregistre cette vue dans le classeur.

Une formule ou un calcul en erreur est refusé avant d'être écrit, avec la raison, pour que le modèle le réécrive ; `set_calc_cell` rend le résultat du calcul et ouvre le volet des cases de calcul.

Une colonne Formule, Référence ou Quantité se crée comme les autres (`add_column`, `create_sheet`, `change_column_type`), puis reçoit ce qui lui manque d'un outil à part : sa formule de `set_column_formula`, sa feuille liée de `set_column_reference`, son unité de `set_column_unit`. Le même outil sert à modifier le lien ; lier la colonne à une autre feuille vide ses cellules, qui visaient des lignes de l'ancienne. Une cellule Référence s'écrit avec `set_cells` ou `add_rows`, par le numéro de la ligne liée (une liste quand la relation en permet plusieurs) ; une ligne vide de la feuille liée est refusée, comme dans l'application, qui ne la propose jamais. Une cellule Quantité se lit et s'écrit en nombre dans l'unité de la colonne, que donnent `get_workbook_structure` et `read_rows` ; elle s'écrit aussi avec une autre unité de la même grandeur (`"3 km"`), convertie comme une saisie.

### Confirmation avant une suppression

`delete_rows`, `delete_column` et `delete_sheet` demandent l'accord de l'utilisateur : le panneau affiche la question (« Supprimer la colonne « Budget » de la feuille « Tâches » ? »), ce qui sera perdu, et les boutons Annuler et Supprimer. La réponse du modèle attend. Sans accord, l'outil ne tourne pas et le modèle est prévenu de ne pas réessayer. Des lignes vides se suppriment sans question, comme dans la grille.

Un outil demande cet accord en renseignant `confirmation` ; `callAssistantTool` (`lib/src/tool_call.dart`), par où tout moteur appelle un outil, pose la question avant de le lancer. L'appel reste en attente de la réponse plutôt que d'interrompre la génération : les outils qui le suivent dans le même tour tournent donc après lui, dans l'ordre voulu par le modèle. Les « interrupts » de Genkit, eux, laissent tourner les autres outils du tour avant la reprise, ce qui inverse l'ordre alors qu'une suppression renumérote les lignes suivantes.

### Ce que l'utilisateur a sous les yeux

Chaque message part précédé d'un bloc `<user_view>` que l'application ajoute (`describeUserView`) : la feuille affichée, la sélection (cellule, plage de cellules, colonne ou case de calcul) et la vue (tri, filtres, regroupement, colonnes masquées, affichage). Le modèle sait ainsi ce que désignent « cette colonne » ou « les lignes que je vois ». Le panneau n'affiche que ce que l'utilisateur a tapé.

### Tokens et cache

Chaque étape d'une réponse (le modèle appelle des outils, puis lit leurs résultats) est une requête, qui renvoie les outils, les consignes et toute la conversation. Anthropic ne les garde en cache que si la requête le demande, ce que le plugin Genkit ne sait pas faire : `PromptCachingClient` (dans `excellium_assistant_genkit`) complète la requête au moment de l'envoi, avec un point de cache après les consignes, commun à toutes les conversations, et un autre qui avance avec la conversation. Le cache dure au moins cinq minutes après le début de la dernière requête qui l'a utilisé : le temps de la réponse en fait partie. Changer d'effort en cours de conversation fait relire l'historique hors cache une fois.

Une petite horloge, à droite du sélecteur d'effort, indique les minutes restantes avant l'expiration du cache de la conversation (« 4m », puis « <1m ») ; son infobulle donne l'heure d'expiration. Chaque requête la relance. Une fois le cache expiré, ou si l'effort n'est plus celui de la dernière réponse, elle est grisée, sans durée, et son infobulle prévient que le prochain message renverra la conversation hors cache. Le modèle oublie une réponse arrêtée, et ce qu'elle a mis en cache ne sert plus : l'horloge compte alors depuis sa première requête si celle-ci a relu toute la conversation dans le cache, et garde sinon l'échéance qu'elle avait, ou reste absente si c'était la première réponse. L'échéance est rangée avec la conversation, et l'horloge la retrouve à sa réouverture.

Le plugin ne rend pas non plus ce qui vient du cache : `UsageMeteringClient` lit la consommation au passage de la réponse, et le moteur la signale par `AssistantUsageUpdated`. Le bouton des tokens, sous le champ de saisie, montre le total abrégé (« 642 k tokens ») et en ouvre le détail : le total de la conversation (entrée hors cache, écrite dans le cache, lue dans le cache, sortie, dont la réflexion quand Anthropic l'indique), puis les mêmes chiffres pour chaque requête de chaque réponse. Le décompte est rangé avec la conversation dans l'historique ; une réponse antérieure à ce suivi n'en a pas. Une requête interrompue ne dit jamais toute sa sortie : elle est marquée « ≥ ».

### Historique des conversations

Le bouton « Historique des conversations » du panneau liste les conversations passées, la plus récemment utilisée en premier, sous leur première demande, avec leur date et leur modèle. En choisir une la réaffiche, et le message suivant la continue.

- Une conversation entre dans l'historique à la fin de chaque réponse, y compris une réponse arrêtée ou en échec, et quand on la quitte pendant qu'une réponse s'écrit.
- Elle se reprend avec le modèle qui l'a produite et l'effort de son dernier message, que la réouverture rétablit, et ce modèle retrouve tout ce dont il se souvenait, appels d'outils compris. Si ce modèle n'est plus proposé, la conversation se relit et continue avec le modèle choisi, qui n'en sait rien.
- Le classeur a pu changer entre-temps : le premier message après une réouverture part précédé d'un bloc `<conversation_resumed>`, que les consignes expliquent au modèle, pour qu'il relise le classeur avant de s'y fier.
- Une réponse interrompue reste affichée telle qu'elle était, mais le modèle ne se souvient que des échanges menés à leur terme.
- La corbeille de chaque ligne supprime la conversation, après une confirmation qui annonce que c'est définitif : contrairement aux suppressions du classeur, Ctrl+Z ne la fait pas revenir. Supprimer la conversation affichée arrête sa réponse en cours et repart sur une nouvelle conversation.

Les conversations sont rangées dans la base du classeur, à côté de son contenu et pas dedans (`AssistantConversationRepository`, dans `excellium_core`) : l'annulation ne les touche pas, et elles ne vont pas dans les fichiers `.excellium`. Chaque classeur a les siennes, puisqu'elles parlent de lui : un classeur ouvert depuis un fichier commence sans conversation. Le modèle et l'effort choisis sont aussi ceux du classeur ; un nouveau classeur part de ceux du classeur qui l'a créé. Le stockage n'en connaît que le titre, la date et le modèle ; le reste lui arrive en texte, écrit et relu par ceux à qui il appartient : ce que le panneau affichait par l'interface (`chat_transcript.dart`), la mémoire du modèle par son moteur (`AssistantConversation.memory`, rendue à `AssistantEngine.startConversation`). Une mémoire qu'un moteur ne sait pas relire est ignorée, et la conversation repart de zéro.

### Ajouter un outil

Dans `packages/excellium_assistant`, écrire un fichier dans `lib/src/tools/` et l'ajouter à la liste `workbookTools` (`lib/src/workbook_tools.dart`). Rien d'autre n'est à modifier : le moteur présente au modèle tous les outils de la liste, et le panneau affiche leur libellé pendant qu'ils tournent. Par exemple, `rename_sheet` :

```dart
AssistantTool renameSheet(WorkbookToolContext context) => AssistantTool(
  name: 'rename_sheet',
  // Read by the model: says when to use the tool and what it returns.
  description: 'Changes the name of a sheet, the one shown on its tab.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'name': ToolSchema.string('New name. It cannot be empty.'),
    },
    required: ['sheet_id', 'name'],
  ),
  // Shown to the user while the tool runs.
  activityLabel: 'Renommage d\'une feuille',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final name = input.string('name').trim();
    if (name.isEmpty) {
      throw const ToolRejection('The name of a sheet cannot be empty.');
    }
    await context.service.renameSheet(sheet, name);
    return {'sheet_id': sheet.id.value, 'name': name};
  },
);
```

`ToolInput` vérifie ce que le modèle envoie, et `context.sheet`, `context.column` ou `context.rowsNumbered` retrouvent une feuille, une colonne ou des lignes ; tous lèvent une `ToolRejection`, dont le message est rendu au modèle. Un outil qui écrit plusieurs fois le fait dans `context.atomically` : tout est enregistré, ou rien. Un outil qui fait disparaître du contenu renseigne `confirmation`. Les consignes générales données au modèle sont dans `lib/src/assistant_instructions.dart`.

### Changer de moteur

Écrire une classe qui implémente `AssistantEngine` (la liste des modèles proposés et `startConversation`) et la renvoyer depuis `app/lib/bootstrap/assistant.dart`. Le moteur reçoit les consignes, les outils et, à chaque message, la clé, l'effort et de quoi demander une confirmation ; il rend le texte de la réponse au fil de l'eau, signale le début et la fin de chaque appel d'outil, et ce que consomme chaque requête. Il rend aussi sa mémoire d'une conversation, dans le format de son choix, et sait repartir de celle qu'on lui rend. Les outils et le panneau ne changent pas. Le test `app/test/architecture_test.dart` échoue si un fichier hors de `lib/bootstrap/` importe Genkit.

### La clé API

Elle se saisit dans le menu Assistant (« Clé API Anthropic… ») ou depuis le panneau, et se remplace ou se supprime au même endroit. Elle est rangée par le paquet `flutter_secure_storage`, derrière l'interface `ApiKeyStore` (`app/lib/features/assistant/`) : trousseau de session sous macOS, gestionnaire d'identifiants sous Windows, service de secrets (GNOME Keyring, KWallet) sous Linux. Dans un navigateur, elle est chiffrée dans le stockage du site, à côté de ce qui sert à la déchiffrer : elle n'y est pas plus à l'abri que le reste des données du site.

Compiler l'application sous Linux demande désormais les fichiers de développement de libsecret (`libsecret-1-dev` sous Debian et Ubuntu, `libsecret-devel` sous Fedora).

### Tester sans modèle

Aucun test n'appelle Anthropic. Chaque niveau a sa doublure :

- les outils (`packages/excellium_assistant/test/`) tournent sur le stockage en mémoire, avec un classeur d'exemple (`TestWorkbook`) qui tient lieu d'application : feuille affichée, sélection, vue, réponse aux confirmations ;
- le moteur (`packages/excellium_assistant_genkit/test/`) parle à un faux Anthropic (`FakeAnthropic`) qui répond au format de l'API : on y vérifie la requête envoyée, l'effort, la boucle d'outils, la confirmation, l'historique et le classement des erreurs ; `PromptCachingClient` et `UsageMeteringClient` ont en plus leurs propres tests, sur des réponses découpées n'importe où ;
- l'interface (`app/test/assistant_test.dart`, `assistant_history_test.dart` pour l'historique, et `assistant_usage_test.dart` pour l'effort, les tokens et l'horloge du cache, avec une heure choisie par le test) reçoit un moteur à scénario (`ScriptedAssistantEngine`) dont chaque réponse appelle de vrais outils, et qui se souvient des demandes dont la réponse est allée à son terme.

## Commandes

Depuis la racine du dépôt :

```bash
flutter pub get
```

Lancer l'application de bureau :

```bash
cd app && flutter run -d linux
```

(`-d macos` ou `-d windows` selon la machine.)

Sous Linux avec Wayland, la fenêtre n'a d'icône que si l'entrée de bureau de l'application est installée : le compositeur la cherche d'après l'identifiant `dev.excellium.excellium_app`. Le script suivant installe l'entrée et l'icône dans `~/.local/share`, une fois pour toutes ; l'entrée lance le paquet de `flutter build linux --release`, ou l'exécutable donné en argument :

```bash
app/linux/install_desktop_entry.sh
```

Les icônes des autres plateformes se refont avec `flutter_launcher_icons`, à partir de `app/assets/icon/app_icon.svg` :

```bash
cd app && tool/render_app_icon.sh && dart run flutter_launcher_icons
```

Lancer l'application dans Chrome, ou la compiler pour un serveur web (le résultat est dans `app/build/web/`) :

```bash
cd app && flutter run -d chrome
```

```bash
cd app && flutter build web
```

Google Drive n'apparaît dans l'application que si elle est lancée ou compilée avec les identifiants que Google lui a donnés (voir « Google Drive ») :

```bash
cd app && flutter run -d chrome --web-port 7357 --dart-define-from-file=google_drive.json
```

Lancer les tests de chaque paquet :

```bash
cd packages/excellium_core && dart test
```

```bash
cd packages/excellium_storage_drift && dart test
```

```bash
cd packages/excellium_formula && dart test
```

```bash
cd packages/excellium_assistant && dart test
```

```bash
cd packages/excellium_assistant_genkit && dart test
```

```bash
cd packages/excellium_collaboration && dart test
```

```bash
cd app && flutter test
```

Ceux du relais de l'édition à plusieurs, en .NET (voir « Les tests » dans « Édition à plusieurs ») :

```bash
cd relay && dotnet test Tests
```

Régénérer le code Drift après une modification du schéma (`packages/excellium_storage_drift/lib/src/database.dart`) :

```bash
cd packages/excellium_storage_drift && dart run build_runner build
```

Retélécharger les fichiers du stockage web après un changement de version de `drift` ou de `sqlite3` (voir « Dans un navigateur ») :

```bash
cd app && dart run tool/web_storage.dart
```

Écrire un grand classeur, pour mesurer l'application sur beaucoup de lignes (ici 100 000 tâches sur 13 colonnes de tous les types, avec une formule, une référence et des vues enregistrées), puis l'ouvrir par Fichier → Ouvrir un fichier… :

```bash
cd app && dart run tool/large_workbook.dart 100000 /tmp/taches-100k.excellium
```

Mesurer la durée des opérations de base dans deux versions, sous Linux ou macOS et dans Chrome, et écrire le rapport qui les compare (voir `tools/benchmark/README.md`) :

```bash
tools/benchmark/benchmark run -v "avant=main" -v "après=pr/12"
```

## Traits nets et échelle de l'écran

Un trait de la grille fait un nombre entier de pixels de l'écran, d'une seule couleur, à 100 %, 125 %, 150 %, 175 % comme à 200 %, zoom de la feuille compris. Deux mécanismes y veillent.

**Dans l'application** (`app/lib/shared/pixel_lines.dart`) : les traits et les fonds sont dessinés par `Lined`, qui cale leurs bords sur les pixels ; les tailles de la table et son défilement font un nombre entier de pixels. C'est nécessaire avec Impeller, le moteur de rendu de Flutter, qui lisse tout bord posé entre deux pixels. `app/test/pixel_lines_test.dart` le vérifie ; il est à lancer aussi avec Impeller :

```bash
cd app && flutter test --enable-impeller test/pixel_lines_test.dart
```

L'Impeller des tests n'est pas exactement celui de l'application : un trait fin de Flutter (épaisseur 0), par exemple, y sort net alors qu'il est lissé dans une vraie fenêtre. Après un changement de rendu, vérifier aussi à l'écran.

**Sous Linux avec Wayland** (`app/linux/runner/fractional_scale.cc` et `app/lib/bootstrap/fractional_scale.dart`) : GTK 3 ne connaît que les échelles entières et annonce 200 % à Flutter sur un écran à 150 % ; le compositeur réduit ensuite l'image, ce qui la rend floue. Le lanceur demande donc l'échelle réelle au compositeur (`wp_fractional_scale_v1`), l'application dessine à cette échelle, et le lanceur fait afficher l'image pixel pour pixel (`wp_viewport`).

- Flutter ne donnant pas accès à sa surface, le lanceur remplace quelques fonctions que Flutter appelle pour la créer et la présenter. Si une version de Flutter s'y prend autrement, rien ne casse : l'application retrouve l'échelle de GTK, donc le flou. Après une mise à jour de Flutter, vérifier à l'écran, à 125 % ou 150 %.
- `EXCELLIUM_FRACTIONAL_SCALE=0` désactive ce mécanisme.
- Sous X11, ou sans ces deux protocoles, il ne fait rien.
- La compilation demande `wayland-scanner` et les fichiers de développement de Wayland, d'EGL et d'epoxy (sous Debian et Ubuntu : `libwayland-dev`, `libegl-dev`, `libepoxy-dev`, en plus de `libgtk-3-dev`).
- À retirer le jour où Flutter gère lui-même les échelles fractionnaires : supprimer les deux fichiers, `linux/runner/protocols/`, leurs lignes dans `linux/runner/CMakeLists.txt` et `my_application.cc`, et revenir à `WidgetsFlutterBinding` dans `main.dart`.

## Fichiers

Le menu Fichier enregistre une copie du classeur dans un fichier `.excellium` (dans un navigateur : le télécharge) et ouvre un tel fichier. Le fichier d'un classeur peut aussi être sur Google Drive (voir « Google Drive ») : ce qui suit décrit un fichier du disque.

- **Enregistrer** (bouton à disquette à droite du nom du classeur, dans la barre de titre ; Ctrl+S ; ou Fichier → Enregistrer), sur le bureau seulement, réécrit le fichier du classeur sans rien demander : celui dont il vient, ou celui où il a été enregistré en dernier. L'infobulle du bouton donne son chemin complet. Le nouveau contenu est écrit à côté, puis renommé par-dessus l'ancien : un échec en cours de route (disque plein, clé retirée) laisse le fichier tel qu'il était. Un classeur sans fichier demande où l'enregistrer, et le fichier choisi devient le sien. Un navigateur ne pouvant pas réécrire un fichier du disque, le bouton n'y apparaît que pour un classeur dont le fichier est sur Google Drive.
- **Fichier → Sauvegarde automatique**, sur le bureau (dans un navigateur : vers Google Drive seulement), se coche classeur par classeur, et le classeur garde ce réglage d'une ouverture à l'autre. Cochée, elle enregistre aussitôt le classeur dans son fichier, puis chaque modification (saisie, Ctrl+Z, réponse de l'assistant) deux secondes après la dernière : une rafale de modifications ne fait qu'une écriture, et rien ne s'affiche. Un classeur sans fichier demande d'abord où l'enregistrer ; y renoncer laisse la sauvegarde automatique arrêtée. L'infobulle du bouton Enregistrer dit qu'elle est activée. Un échec (disque plein, clé retirée) est annoncé une fois, jusqu'à la prochaine écriture réussie ; la modification suivante est de nouveau tentée. Une modification faite dans les deux secondes qui précèdent la fermeture de la fenêtre n'est pas écrite dans le fichier (elle reste dans le classeur de l'application). Les écritures dans le fichier se font l'une après l'autre, jamais deux à la fois.
- **Enregistrer une copie** écrit tout le classeur : feuilles, colonnes, lignes, cellules, styles, formules, cases de calcul et vues enregistrées, dont la vue par défaut de chaque feuille. Le fichier prend le nom du classeur (`Budget.excellium`) ; son chemin s'affiche ensuite sous le classeur dans les documents récents, et Enregistrer écrit désormais dans ce fichier. Le classeur reste dans l'application ; le fichier n'est pas mis à jour par les modifications suivantes.
- **Ouvrir un fichier** fait du fichier un nouveau classeur de l'application, à côté des autres, nommé d'après lui (`budget.excellium` donne « budget », puis « budget 2 » si ce nom est pris), et l'ouvre dans un nouvel onglet ou une nouvelle fenêtre (voir « Plusieurs classeurs »). Les documents récents montrent le chemin du fichier sous ce classeur. Le classeur affiché ne change pas, et le fichier n'est pas modifié par la suite.
- Un fichier qui n'est pas un classeur, qui vient d'une version plus récente ou qui n'a aucune feuille lisible est refusé, et aucun classeur n'est créé.

Le format (`excellium_core`, `logic/workbook_file.dart`) est du JSON compressé en gzip (`zcat classeur.excellium` l'affiche). `encodeWorkbookFile` écrit le fichier et `decodeWorkbookFile` le relit ; `encodeWorkbookJson` et `decodeWorkbookJson` ne s'occupent que du JSON :

```json
{
  "format": "excellium",
  "version": 1,
  "sheets": [
    {
      "id": "…",
      "name": "Dépenses",
      "columns": [
        { "id": "c1", "name": "Montant", "type": "number", "width": 150.0 }
      ],
      "rows": [
        { "id": "r1", "cells": { "c1": { "type": "number", "value": 12.5 } } }
      ]
    }
  ]
}
```

- La compression (gzip au niveau 6, par le paquet `archive`, qui fonctionne aussi dans un navigateur) rend le fichier environ quinze fois plus petit : le JSON répète les mêmes identifiants de colonnes et les mêmes clés dans chaque cellule. Le niveau 9 ne gagne que 5 % et prend plus de deux fois plus de temps.
- Un fichier en JSON non compressé, comme en écrivaient les premières versions, s'ouvre toujours : la lecture reconnaît gzip à ses deux premiers octets (`1F 8B`). Des données compressées coupées ou abîmées sont refusées comme un fichier abîmé.
- L'ordre des listes est celui de l'affichage. Le même classeur donne toujours le même JSON.
- Les identifiants ne servent qu'à l'intérieur du fichier (cellules, références entre feuilles, vues). À l'ouverture, le classeur en reçoit de nouveaux.
- La lecture est tolérante sur les détails : une valeur, un style ou un filtre illisible est laissé de côté, un type de colonne inconnu devient Texte, une unité inconnue est oubliée (les nombres restent). Une valeur qui ne convient pas au type de sa colonne n'est pas reprise.
- Une colonne qui a une unité l'écrit sous son nom (`"unit": "kilometer"`), même si elle n'est plus de type Quantité : elle la retrouvera si elle le redevient.
- La vue par défaut d'une feuille porte `"default": true` dans la liste `"views"` ; sans elle, la feuille s'ouvre sur la vue complète. Si un fichier en marque plusieurs, seule la première l'est à l'ouverture.
- Ce format ne dépend pas du moteur de stockage : `WorkbookService` (`exportWorkbook`, `replaceWorkbook`) ne passe que par les dépôts, et la suite de contrat vérifie l'aller-retour pour chaque moteur.
- Un changement incompatible du format demande d'augmenter `workbookFileVersion` et de continuer à lire les versions précédentes.

Les boîtes « Ouvrir » et « Enregistrer » sont celles du système (paquet `file_selector`), derrière l'interface `FileDialogs` (`app/lib/features/files/`) ; les tests la remplacent par une fausse.

## Google Drive

Le fichier d'un classeur peut être sur Google Drive plutôt que sur le disque, sur le bureau comme dans un navigateur. Le classeur reste dans l'application, qui le modifie sans attendre Drive ; son fichier y est réécrit à chaque enregistrement, et se rouvre sur un autre appareil. Une seule personne y travaille à la fois : ce n'est pas une édition à plusieurs, et deux versions ne se fusionnent pas.

- **Fichier → Enregistrer sur Google Drive…** demande un nom, crée le fichier à la racine de « Mon Drive », et en fait le fichier du classeur : Enregistrer et la sauvegarde automatique y écrivent désormais, et plus dans le fichier du disque que le classeur avait peut-être, qui reste où il est. Le fichier se déplace et se renomme ensuite dans Drive sans qu'Excellium le perde : il le retrouve par son identifiant.
- **Enregistrer** (Ctrl+S, Fichier → Enregistrer, ou le nuage à droite du nom du classeur, qui remplace la disquette) réécrit ce fichier. Le nuage dit où en est le classeur : enregistré (une coche, et l'heure dans l'infobulle), modifié depuis (un point), en cours d'envoi (une flèche) ; en couleur d'alerte avec un point d'exclamation, il demande quelque chose, que l'infobulle nomme et qu'un clic règle. L'infobulle donne aussi le nom du fichier et le compte Google.
- **Fichier → Sauvegarde automatique** écrit sur Drive chaque modification deux secondes après la dernière, comme sur le disque, et dans un navigateur aussi. Elle n'écrit rien tant que rien n'a changé depuis le dernier enregistrement. Ce qui l'arrête (connexion à refaire, fichier changé ailleurs ou disparu, panne) est annoncé une fois ; les modifications restent dans le classeur, et partent au prochain enregistrement réussi.
- **Le fichier a changé ailleurs** : chaque version du fichier porte un numéro que Drive lui donne, et le classeur retient celui qu'il a lu ou écrit en dernier. Avant d'écrire, Excellium le compare à celui de Drive : s'il diffère, il n'écrase rien et demande quelle version garder. « Garder la version de Drive » remplace le contenu du classeur, en une étape que Ctrl+Z annule ; « Garder ma version » réécrit le fichier, dont Drive conserve un temps l'ancienne version dans son historique ; « Plus tard » laisse les deux telles quelles. La même question est posée à l'ouverture du classeur, si Drive est joignable sans rien demander.
- **Le fichier n'est plus sur Drive** (supprimé, à la corbeille, ou hors de portée du compte connecté) : le classeur garde tout son contenu, et Excellium propose de l'enregistrer dans un nouveau fichier.
- **Fichier → Ouvrir depuis Google Drive…** liste les classeurs qu'Excellium a enregistrés sur le Drive du compte, le dernier modifié en premier, et ouvre celui choisi comme un nouveau classeur dans un nouvel onglet ou une nouvelle fenêtre. Un fichier dont l'application a déjà fait un classeur rouvre ce classeur, qui dit alors si le fichier a changé.
- **Enregistrer une copie** (dans un navigateur : Télécharger le classeur) reste une copie : le fichier du classeur est toujours celui de Drive.
- **Fichier → Se déconnecter de Google Drive** oublie le compte sur cet appareil. Les classeurs gardent leur fichier sur Drive, et Excellium reste autorisé dans le compte Google, où l'on retire cette autorisation (https://myaccount.google.com/connections).

Ce qu'Excellium peut faire du Drive tient à la seule permission qu'il demande, `drive.file` : il ne voit et ne modifie que les fichiers qu'il y a lui-même créés. Un fichier `.excellium` déposé à la main dans Drive, ou partagé par quelqu'un d'autre, n'apparaît donc pas dans la liste ; il s'ouvre en le téléchargeant, par Fichier → Ouvrir un fichier….

La connexion se fait dans une page de Google, jamais dans Excellium, qui ne voit pas le mot de passe :

- **sur le bureau**, le navigateur du système s'ouvre sur la page de Google, puis sur une page qui renvoie dans Excellium. Google donne à l'application de quoi renouveler son accès sans l'utilisateur : la connexion dure jusqu'à ce qu'il se déconnecte ou retire l'autorisation. Elle est gardée dans le trousseau du système, et vaut pour toutes les fenêtres ;
- **dans un navigateur**, Google ouvre sa propre fenêtre par-dessus l'onglet, et ne donne qu'un accès d'une heure, que rien ne renouvelle sans l'utilisateur. Passé ce délai, le prochain enregistrement rouvre la fenêtre de Google, qui se referme d'elle-même si le compte est toujours connecté ; la sauvegarde automatique, qui ne peut pas ouvrir de fenêtre sans un clic, attend et le dit. L'accès est gardé dans le stockage du site, et vaut pour tous ses onglets. Le script de Google n'est chargé que pour qui se sert de Drive.

### Relier Excellium à Google

Google ne laisse une application atteindre Drive que si elle se présente avec des identifiants créés dans Google Cloud ; ils ne sont pas dans le dépôt, et sans eux rien de Drive n'apparaît dans l'application. Les noms des écrans ci-dessous sont ceux de la console de Google (https://console.cloud.google.com) au moment où ces lignes sont écrites :

1. créer un projet, et y activer « Google Drive API » (API et services → Bibliothèque) ;
2. remplir l'écran de consentement (Google Auth Platform → Branding, puis Audience → Externe), et y ajouter la permission `https://www.googleapis.com/auth/drive.file` (Accès aux données) ;
3. tant que l'application est « en test », ajouter à ses utilisateurs de test les comptes Google qui s'en serviront. Dans cet état, Google fait expirer chaque autorisation au bout de 7 jours : le bureau redemande alors de se connecter. Publier l'application (« en production ») lève cette limite ;
4. créer un client « Application Web » (Clients → Créer un client), avec pour origines JavaScript autorisées l'adresse où l'application est servie : `http://localhost:7357` pour `flutter run`, et celle du site publié (`https://<compte>.github.io`). Aucun URI de redirection n'est nécessaire ;
5. créer un client « Application de bureau », qui donne un identifiant et un code secret. Google reconnaît qu'une application installée ne peut pas garder ce code secret : il ne fait que dire quelle application demande.

Les identifiants se donnent au lancement et à la compilation, par `--dart-define` ou réunis dans un fichier (`app/google_drive.json`, que git ignore) passé par `--dart-define-from-file=google_drive.json` :

```json
{
  "GOOGLE_DRIVE_WEB_CLIENT_ID": "….apps.googleusercontent.com",
  "GOOGLE_DRIVE_DESKTOP_CLIENT_ID": "….apps.googleusercontent.com",
  "GOOGLE_DRIVE_DESKTOP_CLIENT_SECRET": "…"
}
```

Le navigateur ne lit que le premier, le bureau les deux autres. La publication du site (`.github/workflows/publish-web.yml`) prend le premier dans la variable `GOOGLE_DRIVE_WEB_CLIENT_ID` du dépôt GitHub ; sans elle, le site publié ne propose pas Drive.

### Le code

L'application ne voit Drive que par l'interface `GoogleDrive` (`app/lib/features/files/google_drive.dart`), que les tests remplacent par un faux Drive en mémoire. `DriveSave` (`drive_save.dart`) tient l'état du classeur vis-à-vis de son fichier et décide d'écrire ou non ; `drive_file_actions.dart` porte les dialogues.

- `bootstrap/google_drive.dart` appelle l'API de Drive (paquet `googleapis`). Le numéro de version est `headRevisionId`. Lire un fichier le décrit d'abord, puis lit son contenu : un changement survenu entre les deux sera vu comme fait ailleurs, jamais manqué. Enregistrer fait deux appels, décrire puis écrire : une écriture faite ailleurs entre les deux est écrasée, et reste dans l'historique des versions de Drive.
- `bootstrap/google_authorizer_native.dart` suit ce que Google documente pour une application installée : la page de Google dans le navigateur du système, la réponse reçue sur une adresse de l'ordinateur même (`http://127.0.0.1:<port>`), avec PKCE. Sous macOS, le bac à sable ne le permet qu'avec le droit `com.apple.security.network.server`.
- `bootstrap/google_authorizer_web.dart` passe par le script de Google (Google Identity Services, paquet `google_identity_services_web`), qui n'ouvre sa fenêtre que pendant un clic.
- La connexion (compte, accès, et de quoi le renouveler sur le bureau) est un secret du système (`bootstrap/system_secret.dart`), relu avant chaque appel : se connecter ou se déconnecter dans une fenêtre vaut pour les autres.

Les tests de `app/test/google_drive_test.dart` font répondre un faux serveur comme l'API de Drive, ceux de `google_authorizer_native_test.dart` jouent le navigateur et Google contre la vraie écoute locale, ceux de `drive_test.dart` parcourent l'interface avec le faux Drive.

## Plusieurs classeurs

L'application garde plusieurs classeurs, chacun dans sa propre base, et en affiche un par onglet du navigateur ou par fenêtre du bureau, chaque fenêtre étant un processus à part. Plusieurs classeurs s'ouvrent donc en même temps, côte à côte.

- **Fichier → Nouveau classeur** crée un classeur vide (« Classeur 2 », « Classeur 3 »…) et l'ouvre dans un nouvel onglet ou une nouvelle fenêtre.
- **Fichier → Ouvrir les documents récents** (marqué d'une flèche) ouvre à côté du menu un panneau, comme les sous-menus d'une colonne, qui liste les classeurs, le dernier ouvert en premier, avec le jour de leur dernière ouverture et le chemin complet du fichier dont chacun vient, ou de celui où il a été enregistré en dernier (Enregistrer une copie). Un navigateur ne donne jamais le chemin d'un fichier : il n'y montre que son nom. Un classeur dont le fichier est sur Google Drive y montre « Google Drive : » suivi du nom du fichier. Un classeur jamais lié à un fichier n'a pas de chemin. Un clic ouvre le classeur dans un nouvel onglet ou une nouvelle fenêtre ; il ne relit pas le fichier, que les modifications du classeur ne touchent pas non plus. Le classeur de la fenêtre et ceux qui sont ouverts ailleurs sont indiqués comme tels, et ne s'ouvrent pas une deuxième fois. La corbeille supprime un classeur fermé, après une confirmation qui annonce que c'est définitif et que son fichier reste où il est.
- **Fichier → Ouvrir un fichier…** ouvre de même un fichier `.excellium` dans un nouveau classeur (voir « Fichiers »).
- **Le nom du classeur** est dans la barre de titre ; un clic, ou Fichier → Renommer le classeur, le change sur place. Il donne aussi son titre à l'onglet ou à la fenêtre (« Budget — Excellium ») et son nom au fichier d'une copie.
- **Au lancement**, l'application ouvre le classeur demandé : `?classeur=<id>` dans l'adresse de l'onglet, `--classeur=<id>` sur la ligne de commande du bureau. C'est ainsi que l'application ouvre un nouvel onglet ou une nouvelle fenêtre ; dans un navigateur, l'adresse garde le classeur, pour un rechargement ou un favori. Sans classeur demandé, ou si le classeur demandé n'existe plus, l'application ouvre le dernier classeur ouvert qui ne l'est pas déjà ailleurs ; s'ils le sont tous, un nouveau classeur vide.
- **Un classeur ne s'ouvre qu'à un endroit à la fois** : l'historique de chaque fenêtre ne connaît que ses propres modifications, et Ctrl+Z dans l'une écrirait d'anciennes valeurs par-dessus celles de l'autre. Demandé alors qu'il est ouvert ailleurs, un classeur affiche « « Budget » est déjà ouvert dans un autre onglet », puis s'ouvre de lui-même quand l'autre se ferme.
- Le classeur unique des versions précédentes reste là où il était, sous le nom « Classeur » : c'est le premier de la liste.

Le code est dans `app/lib/features/workbooks/` : la liste des classeurs (`WorkbookCatalog`), leurs bases et leurs verrous (`WorkbookStorage`), l'ouverture d'un onglet ou d'une fenêtre (`WorkbookWindows`), trois interfaces dont `lib/bootstrap/` fournit les implémentations, et que les tests remplacent par des fausses ; le choix du classeur au lancement (`lockWorkbookToOpen`). Dans un navigateur, un onglet ne s'ouvre que pendant un clic, ou peu après : un classeur créé d'un fichier long à lire, ou après un choix de fichier qui a pris du temps, peut trouver le nouvel onglet bloqué. Un message propose alors un bouton qui l'ouvre.

## Édition à plusieurs

Plusieurs personnes modifient le même classeur en même temps, chacune dans sa fenêtre ou son onglet, et chacune voit où sont les autres : la case où se tient chaque participant est encadrée de sa couleur, avec son nom au-dessus, et sa sélection (plage, lignes ou colonnes entières) est entourée d'un trait de la même couleur.

- **Fichier → Partager le classeur…** demande le nom sous lequel les autres vous verront et l'adresse du relais (`relais.exemple.fr` pour `wss://relais.exemple.fr`, `ws://localhost:5180`, ou l'adresse `http://` ou `https://` du relais), puis partage le classeur ouvert. Le champ propose le dernier relais utilisé dans la fenêtre, sinon celui de l'invitation qui l'a ouverte, sinon celui choisi à la compilation. Le bouton des participants, dans la barre de titre, ouvre un panneau qui donne le code du partage et, dans un navigateur, le lien qui l'ouvre (`?partage=<code>`), chacun avec un bouton qui le copie.
- **Le code du partage contient le relais** : `<salle>@<relais>`, le relais sans `wss://`, son schéma habituel (`abcd2345ef@relais.exemple.fr`, `abcd2345ef@ws://localhost:5180`). Il suffit donc pour rejoindre, sans lien ni autre réglage ; un code sans relais (`abcd2345ef`) passe par le dernier relais utilisé dans la fenêtre.
- **Fichier → Rejoindre un classeur partagé…** demande le code, ou le lien, et votre nom, puis ouvre dans un nouvel onglet ou une nouvelle fenêtre un nouveau classeur qui reçoit le contenu et le nom de celui de l'hôte. Sur le bureau, `--partage=<code>` et `--nom=<nom>` sur la ligne de commande font de même au lancement.
- **Le bouton des participants** montre la pastille de chacun, de sa couleur, avec ses initiales ; son infobulle dit l'état du partage (connexion, réception du classeur, connexion perdue). Dans son panneau, un clic sur un participant montre sa feuille et sa case. « Arrêter le partage » (l'hôte) termine le partage pour tous ; « Quitter le partage » (un invité) le quitte seul. Chacun garde sa copie du classeur.
- **Chacun annule ses propres modifications** : Ctrl+Z ne défait que ce que vous avez fait, jamais ce qu'un autre a écrit entre-temps.

### Le relais

Le relais (`relay/`, ASP.NET Core) ne fait que mettre les participants en relation : il reçoit les connexions WebSocket d'une salle (`/rooms/<code>`), dit à chacun qui est là et qui est l'hôte, et transmet les messages sans les lire. Il ne garde aucun classeur et ne vérifie aucune modification : la cohérence est l'affaire de l'hôte, le participant qui a partagé le classeur.

- L'hôte ouvre la salle (`?role=host`) ; une salle qui a déjà un hôte refuse un second hôte (code de fermeture 4409), et une salle inconnue refuse un invité (4404).
- Un message va à l'hôte (`"to": "host"`), à tous les autres (`"all"`) ou à un participant ; le relais l'enveloppe avec son expéditeur. Il garde l'ordre des messages d'une salle, que tous reçoivent dans le même ordre.
- Si l'hôte se déconnecte sans arrêter le partage (connexion perdue), le participant arrivé le plus tôt devient l'hôte ; l'ancien hôte revient en invité. La salle disparaît avec son dernier participant.

```bash
cd relay && dotnet run
```

Il écoute sur `http://localhost:5180` (réglé dans `relay/appsettings.json`, ou avec `--urls`). L'application le propose par défaut ; on en saisit un autre en partageant, et le code du partage le transmet à ceux qui rejoignent. Le relais proposé par défaut se change à la compilation :

```bash
cd app && flutter run -d chrome --dart-define=EXCELLIUM_RELAY=wss://relais.exemple.fr
```

### La cohérence

Chaque participant garde une copie complète du classeur dans sa propre base, et toutes les écritures passent par un stockage partagé (`SharedStore`, `excellium_collaboration`) qui enveloppe le stockage habituel. C'est l'hôte qui décide de l'ordre des modifications ; les copies restent identiques parce qu'elles appliquent toutes les mêmes écritures dans cet ordre.

- **Les écritures, pas les actions** : ce qui voyage, ce sont les écritures du stockage qu'une modification a faites (`StoreOperation` : une cellule, une colonne insérée avec ses cellules, des lignes déplacées…), avec les identifiants choisis par leur auteur. Une copie qui les reçoit n'a donc rien à recalculer ni à décider.
- **L'hôte** écrit ses modifications comme d'habitude, puis les publie, numérotées, à tous.
- **Un invité** fait sa modification dans une transaction, en garde les écritures, puis l'annule et les envoie à l'hôte. L'hôte les applique sur sa copie à leur tour, dans une transaction, et les publie comme les siennes ; l'invité les applique quand elles lui reviennent, à leur place dans l'ordre. La modification de l'invité ne se termine qu'à ce moment-là : ce qui la suit lit bien ce qu'elle a écrit.
- **Un conflit** : si les écritures d'un invité échouent chez l'hôte (une ligne supprimée entre-temps par un autre, par exemple), l'hôte les refuse et elles ne sont écrites nulle part. Ce n'est pas une erreur : la modification se termine normalement, sans rien écrire et sans entrer dans l'historique (`ExcelliumStoreThatMayRefuse`, dans le cœur), et un petit message en bas de la fenêtre prévient l'invité qu'elle n'a pas été enregistrée. Un Ctrl+Z refusé de même laisse l'étape à annuler.
- **Fin du partage** : une modification d'un invité encore en route quand le partage s'arrête est écrite dans sa copie, qui n'appartient plus qu'à lui ; si les modifications des autres reçues entre-temps ne lui laissent plus rien à modifier, le même message le dit.
- **Arrivée** : l'invité qui rejoint reçoit de l'hôte une copie du classeur entier (le format des fichiers `.excellium`, identifiants compris) et le numéro de la dernière modification qu'elle contient ; il remplace son classeur par elle, puis applique les modifications suivantes.
- **Reconnexion** : une connexion perdue se refait d'elle-même, au bout de 1, 2, 5 puis 10 secondes. Un invité qui a manqué une modification redemande la copie entière ; ses modifications en attente sont renvoyées, et l'hôte reconnaît celles qu'il avait déjà appliquées. Si un autre est devenu hôte pendant l'absence de l'ancien, celui-ci lui renvoie en invité ce qu'il a modifié hors connexion.

Limites actuelles : pas de compte ni de mot de passe, le code suffit pour entrer ; une modification de l'hôte en route au moment où il perd la connexion peut être perdue pour les autres ; les conversations de l'assistant et l'historique des modifications restent propres à chacun ; le relais refuse les messages de plus de 128 Mo (`Relay:MaximumMessageBytes`), si bien qu'un classeur dont la copie compressée dépasse environ 96 Mo ne peut pas être rejoint.

### Les tests

- **Le paquet** (`packages/excellium_collaboration/test/`) fait travailler plusieurs copies, chacune sur une base SQLite en mémoire (le stockage Drift, qui refuse vraiment une écriture devenue impossible), par un relais en mémoire (`in_memory_relay.dart`) qui se comporte comme celui de `relay/` : numéros des participants, changement d'hôte, codes de fermeture. On y vérifie que les copies finissent identiques après des modifications croisées, les refus, l'annulation, les départs, la reconnexion, et la réponse à un hôte ou à un invité qui envoie des messages inattendus (modification manquée, version inconnue, copie illisible). Un test y transmet aussi chaque sorte d'écriture du stockage, puis compare la copie à l'original. Le code du partage et l'adresse du relais ont leurs propres tests.
- **L'application** (`app/test/collaboration_test.dart`) passe par les menus et les boîtes de dialogue : partager par le relais saisi, retrouver ce relais dans le code du panneau, rejoindre par un code, un code sans relais ou un lien ; une fenêtre ouverte avec une invitation devient une copie du classeur de l'hôte, en montre la position, et les modifications vont dans les deux sens ; une modification refusée par l'hôte s'efface de la grille, avec le message. La lecture de `--partage=` et `--nom=` est testée dans `workbook_windows_native_test.dart`.
- **Le relais** (`relay/Tests/`, xUnit) est servi en mémoire, sans port réseau : accueil et numéros, destinataires d'un message, données transmises octet pour octet, message en plusieurs morceaux ou plus grand que le tampon, messages illisibles ignorés, changement d'hôte, salle qui disparaît, codes 4404, 4409 et 1009, statuts 400 et 426.

Les tests du relais ne tournent pas dans la publication de l'application web (`publish-web.yml`), qui ne publie pas le relais.

## Annuler et rétablir

L'historique repose sur des opérations inverses, pas sur des copies du classeur. `WorkbookService` écrit à travers le `recordingStore` de son `UndoHistory` (`excellium_core`) : à chaque écriture, ce stockage enregistreur (`RecordingStore`) lit ce qu'elle va remplacer et garde l'écriture inverse (remettre l'ancienne valeur d'une cellule, réinsérer une ligne supprimée avec son identifiant, ses cellules et sa place…). Les écritures d'une modification forment une étape, nommée pour l'utilisateur (« Saisie dans « Budget », ligne 3 »). Annuler applique ses inverses, de la dernière à la première, dans une transaction ; les inverses de ces écritures-là, gardées au passage, servent à rétablir. Le coût d'une étape est donc celui de ce qu'elle change, et non celui du classeur entier.

Pour remettre exactement en place ce qu'une suppression a retiré, le stockage sait réinsérer une feuille, une colonne (avec ses cellules), des lignes ou une vue à leur place, identifiants compris (`insertSheet`, `insertColumn`, `insertRows`, `insertView`), et relire un élément seul (`getColumn`, `getRow`, `getView`).

- Une écriture qui ne change rien ne garde rien, et une étape sans écriture n'entre pas dans l'historique. Une transaction qui échoue, ou que le classeur partagé refuse, oublie les inverses de ce qu'elle a écrit.

- Une action composée (créer une feuille avec ses colonnes et ses lignes) s'annule d'un coup.
- Une formule ou une case de calcul tapée lettre par lettre s'annule d'un coup : les enregistrements de même clé, à moins de deux secondes d'intervalle, sont fusionnés.
- Tout ce que l'assistant change pendant une réponse s'annule d'un coup (`UndoHistory.group`), quel que soit le nombre d'outils appelés. Une modification faite à la main pendant qu'il répond fait partie de la même étape.
- Entrée enregistre une saisie sans l'attendre : annuler, rétablir ou annuler une étape seule attend d'abord la fin des modifications en cours, si bien qu'un Ctrl+Z juste après Entrée annule cette saisie et non l'étape d'avant. Une modification commencée pendant une annulation l'attend à son tour. Seule une réponse de l'assistant n'est pas attendue : Ctrl+Z annule ce qu'elle a déjà écrit. Une action qui lit le classeur avant de savoir ce qu'elle change (une saisie, renommer ou supprimer une feuille…) ouvre son étape avant cette lecture.
- Valider une cellule sans la changer, ou une suppression refusée, ne crée pas d'étape.
- L'historique garde les 100 dernières modifications, en mémoire, le temps de la session.
- La vue en cours (tri, filtres, regroupement, colonnes masquées) n'en fait pas partie : c'est un réglage d'affichage.

Dans l'application : boutons de la barre de style, menu Édition, Ctrl+Z et Ctrl+Y (ou Ctrl+Maj+Z). Dans un champ où une saisie est en cours, Ctrl+Z annule la frappe ; sinon il annule la dernière modification du classeur.

### Panneau d'historique

Le bouton « Historique des modifications », à droite d'Annuler et Rétablir, liste les étapes, la plus récente en haut ; celles qu'on peut rétablir sont en gris.

- **Revenir à un point** : un clic sur une étape ramène le classeur juste après elle (`UndoHistory.goTo`), en annulant ou en rétablissant les étapes intermédiaires. « Début de l'historique » annule tout.
- **Annuler une seule étape** : le bouton d'une étape l'annule seule (`WorkbookService.revert`) et garde les suivantes. L'annulation devient une nouvelle étape (« Annulation : … »), que Ctrl+Z défait ; l'étape annulée est barrée. Si une étape plus récente a modifié la même chose (la même cellule, le même réglage d'une colonne ou d'une vue), l'ancienne valeur revient par-dessus. Les inverses d'une colonne ou d'une vue ne remettent que les réglages que l'étape avait changés : annuler un redimensionnement garde un renommage fait depuis. Ce qui n'existe plus est laissé de côté, et la dernière feuille comme la dernière colonne d'une feuille ne sont jamais supprimées. Enfin, ce qui enfreindrait les règles du classeur est remis d'aplomb dans la même étape : une valeur qui ne correspond plus au type de sa colonne est convertie ou effacée, une catégorie utilisée est ajoutée à sa colonne, une référence perd les lignes qui ne sont plus dans sa feuille liée, et vues comme recherches cessent de citer des colonnes disparues.

## Suppressions

Une confirmation annonce ce qui sera supprimé ; Ctrl+Z annule la suppression. Elles passent par `WorkbookService`, qui garde le classeur cohérent :

- supprimer une feuille vide les colonnes Référence qui la visaient ;
- supprimer une colonne la retire des vues enregistrées et des recherches des colonnes Référence ;
- supprimer une ligne la retire des cellules Référence qui la visaient ;
- supprimer une catégorie (corbeille de sa pastille dans la barre d'édition, ou de son étape dans le kanban) la retire de sa colonne et des cellules qui la portaient, ainsi que des filtres des vues ; la confirmation annonce combien de lignes la portent ;
- il reste toujours au moins une feuille, et au moins une colonne par feuille.

## Copier, couper, coller

Ctrl+C, Ctrl+X et Ctrl+V (Cmd sous macOS), ou le menu Édition, copient, coupent et collent les cellules sélectionnées de la grille : une case, une plage, ou les cases des lignes ou des colonnes entières sélectionnées. Dans un texte en cours de saisie ou de modification (après F2 ou un clic dans la case), dans la barre d'édition et dans tout autre champ, les mêmes touches agissent sur ce texte.

- **Ce qui est écrit** (`CellClipboard.copy`) : les deux formats que les tableurs partagent. Le texte séparé par des tabulations (`tabSeparatedText`), que toute application lit, et un tableau HTML (`htmlTable`), qui porte en plus l'alignement, le gras, l'italique, le soulignement et les couleurs. Chaque cellule y est telle que la grille l'affiche : « 1 234,50 € », « 60 % », « 6 h 30 min », le libellé des lignes référencées, le résultat d'une formule. Couper vide ensuite les cellules, en une étape de l'historique.
- **Ce qui est lu** (`CellClipboard.paste`), dans l'ordre : les cellules de la dernière copie faite dans l'application, tant que le presse-papiers contient encore son texte, et leurs valeurs exactes reviennent alors (toutes les décimales d'un nombre, les lignes d'une référence) ; sinon le tableau HTML (`tableOfHtml`), où Excel et Google Sheets rangent le nombre derrière chaque texte (`x:num`, `data-sheets-value`) et dont les cellules fusionnées sont dépliées ; sinon le texte à tabulations (`tableOfTabSeparatedText`).
- **Où ça va** (`pastedCells`) : à partir du coin haut gauche de la sélection, dans l'ordre d'affichage. Une seule cellule copiée remplit toute la sélection, et un tableau y est répété quand elle en est un multiple entier ; sinon il est collé une fois. Les lignes qui dépassent la dernière ligne affichée sont ajoutées à la fin de la feuille.
- **Comment chaque valeur est lue** (`pastedValueIn`) : comme une saisie dans sa colonne, en acceptant en plus les symboles monétaires et les séparateurs de milliers dans une colonne Nombre ou Pourcentage. Une cellule vide vide la case où elle arrive.
- **Ce qui est laissé de côté** : une valeur qui n'a pas de sens dans sa colonne laisse sa case inchangée, les colonnes collées qui dépassent la dernière colonne affichée ne sont pas collées (un message en bas de l'écran dit combien de valeurs et de colonnes sont concernées), et rien n'est écrit dans une colonne Formule.
- Un collage est une seule étape de l'historique (`WorkbookService.pasteCells`), refusée en entier quand une contrainte bloquante interdit l'une de ses valeurs.

L'application passe par l'interface `SystemClipboard` (`features/clipboard/system_clipboard.dart`) ; seul `bootstrap/clipboard.dart` connaît le paquet `super_clipboard`, qui lit et écrit du texte et du HTML sous macOS, Windows, Linux et dans un navigateur. Sur le bureau, l'écran du classeur lit lui-même les touches. Dans un navigateur, il les laisse passer : le navigateur envoie alors ses événements `copy`, `cut` et `paste`, seul moment où il laisse une page lire et écrire le presse-papiers sans rien demander. Les commandes du menu Édition passent par le presse-papiers asynchrone du navigateur, qui peut demander l'autorisation de lire avant « Coller ».

`super_clipboard` 0.9.1 demande une version de `device_info_plus` incompatible avec `flutter_secure_storage` : le `pubspec.yaml` de la racine en force une plus récente (`dependency_overrides`), ce paquet ne servant à `super_clipboard` que sous Android. Ses bibliothèques natives sont téléchargées déjà compilées à la construction, et il ramène CocoaPods sous macOS (`app/macos/Podfile`). La version 0.10, encore en préversion, compile ces bibliothèques sur place : elle demande Rust (`rustup`) sur chaque machine, même pour `flutter test`.

## Catégories

Une catégorie est toujours déclarée sur sa colonne (`ColumnDef.options`) : c'est la colonne, et elle seule, qui dit quelles catégories existent et dans quel ordre, pour les pastilles de la barre d'édition, les filtres, les groupes et les étapes du kanban. Une catégorie reste donc disponible même quand plus aucune cellule ne la porte, jusqu'à ce qu'on la supprime.

Écrire dans une cellule une catégorie que la colonne n'a pas l'y ajoute, dans la même modification : la saisie, une carte créée ou déplacée dans le kanban, une écriture de l'assistant, et la conversion d'une colonne vers un type catégorie, dont les valeurs deviennent les catégories dans l'ordre des lignes. Ouvrir un fichier déclare de même les catégories que seules ses cellules citaient, et la migration de la base vers la version 5 l'a fait pour les classeurs existants.

## Quantités

Une colonne Quantité range des nombres dans une unité qui est la sienne (`ColumnDef.quantityUnit`) : une colonne en mètres affiche « 3 000 m », et ses formules, filtres, tris et cases de calcul travaillent en mètres. L'unité se choisit dans un panneau qui présente une section par grandeur, avec ses unités courantes en pastilles ; « Autres » déplie les autres unités de la section, et la section de l'unité de la colonne est dépliée d'emblée si cette unité n'est pas courante. Cliquer sur Quantité dans la liste des types ouvre ce panneau à côté du menu, pour voir les deux à la fois : à droite, ou à gauche quand la fenêtre manque de place à droite. Si la colonne n'était pas encore une quantité, le clic change d'abord son type (après confirmation si des valeurs seraient effacées). Choisir une unité referme les deux panneaux ; Échap ou un clic ailleurs ne referme que celui des unités. Le panneau s'ouvre aussi par le bouton de l'unité à côté du champ de la barre d'édition.

- Les grandeurs et leurs unités : comptage (pièce, sac, lot), masse (mg à t, quintal, once, livre), volume (mL à hL, cm³ à m³, gallon américain), longueur (mm à km, pouce, pied, yard, mile), surface (mm² à km², are, hectare, pied carré, acre), température (°C, °F, K), vitesse (m/s, km/h, mph, nœud), énergie (J, kJ, MJ, Wh, kWh, MWh, cal, kcal), puissance (W, kW, MW, cheval-vapeur), pression (Pa, hPa, kPa, MPa, mbar, bar, atm, psi) et données (o à To, Kio à Tio).
- **Saisie** : un nombre seul est dans l'unité de la colonne ; un nombre suivi d'une autre unité de la même grandeur est converti (« 3 km » donne 3000 dans une colonne en mètres). Une unité d'une autre grandeur est refusée, comme un texte qui n'est pas un nombre. Les unités de comptage ne se convertissent pas entre elles (un sac n'a pas un nombre fixe de pièces) : « 3 sacs » est refusé dans une colonne en pièces. Les symboles s'écrivent sans tenir compte de la casse, sauf un M initial (`mW` n'est pas `MW`) ; `m2` vaut `m²`, et quelques symboles anglais ou sans signe de degré sont acceptés (`kB`, `C`, `kn`…).
- **Changer d'unité** pour une autre de la même grandeur convertit les cellules, ainsi que les filtres de la vue en cours et des vues enregistrées. Pour une unité d'une autre grandeur, ou une autre unité de comptage, les nombres restent tels quels. Ctrl+Z annule l'un comme l'autre.
- **Changer de type** : une colonne qui devient Quantité prend l'unité de la première de ses valeurs écrite avec une unité (« 3 km »), qui sont alors converties, et à défaut celle qu'elle avait la dernière fois qu'elle était une colonne Quantité. Une colonne Quantité qui devient Texte écrit l'unité après chaque nombre (« 3000 m »).
- Une conversion est arrondie à 12 chiffres significatifs, pour effacer les erreurs du calcul en virgule flottante : 1,1 km donne 1100 m, pas 1100,0000000000002. Ces chiffres se comptent à partir du plus grand terme du calcul, décalage des températures compris : 0 °F donne -17,777777778 °C, qui redonne 0 °F et non -0,00000000004 °F.

Les unités sont décrites dans `excellium_core` (`model/quantity_unit.dart`) : grandeur, symbole, facteur (et décalage, pour les températures) vers l'unité de référence de la grandeur, autres symboles acceptés ; une unité de comptage n'a pas de facteur. Une unité s'ajoute à cette liste, avec son nom en français dans `app/lib/features/grid/quantity_unit_ui.dart`, où `isCommon` dit aussi si le panneau la montre sans déplier « Autres ». La base garde le nom de l'unité depuis la version 7 de son schéma.

## Contraintes

Une colonne peut imposer des règles à ses valeurs (`ColumnDef.constraints`). Elles se règlent dans son menu, « Contraintes », qui ouvre un panneau à côté du menu, ou par le bouton des contraintes (un bouclier) de la barre d'édition, à droite du choix du type, qui ouvre le même panneau pour la colonne de la cellule ou de la colonne sélectionnée, sans perdre ce qui est en train d'être tapé ; ce bouton est bleu quand la colonne a des contraintes, et son infobulle les compte. Une colonne Formule n'a pas ce bouton. Dans une fenêtre étroite, le nom de la colonne lui laisse la place. Chaque changement est enregistré aussitôt et s'annule par Ctrl+Z.

- **Obligatoire** : la cellule ne reste pas vide. Une ligne entièrement vide n'est pas encore remplie : elle n'est pas concernée, pour que les lignes vierges d'une feuille ne soient pas toutes signalées.
- **Unique** : deux lignes n'ont pas la même valeur ; deux textes qui ne diffèrent que par leurs majuscules, ou par des espaces au début ou à la fin, sont la même valeur. Pas pour une colonne Booléen.
- **Conditions** : des formules qui doivent être vraies pour chaque ligne, écrites comme celle d'une colonne Formule, avec ou sans `=` devant, et qui citent la colonne par son nom. Elles font aussi office de minimum et de maximum, fixes ou calculés à partir d'autres colonnes : `=Prix >= 0`, `=Avancement <= 100`, `=Échéance >= Date(2026; 1; 1)`, `=Durée <= 8 h`, `=Fin >= Début` sur la colonne Fin, `=Remise <= Prix × 0,2`, `=Échéance <= Aujourdhui() + 30` ; et de toute autre règle : `=Et(Quantité > 0; Quantité <= Stock)`, `=Ou(Non(Terminé); Fin <= Aujourdhui())` (voir « Formules » pour les comparaisons et `Et`, `Ou`, `Non`). « Ajouter une condition » ouvre un champ pour sa formule, avec les listes des fonctions et des colonnes de la feuille, qui écrivent au curseur, son niveau et un message facultatif, qui s'affiche à la place de la formule dans l'infobulle et dans le refus (« La fin doit suivre le début. ») ; la corbeille la retire. Une formule qui ne se lit pas, ou qui ne donne pas vrai ou faux (`=Budget`), est refusée avec la raison sous le champ. Une cellule vide n'est pas vérifiée (c'est le rôle d'Obligatoire), ni une ligne pour laquelle la formule ne donne rien (`Si` sans troisième valeur). Une case citée vide se lit comme dans toute formule (voir « Formules ») : elle n'égale qu'une case vide, et une comparaison `<`, `<=`, `>` ou `>=` avec elle est fausse. `=Fin >= Début` signale donc une fin saisie avant le début, et la refuse en erreur, tandis que `=Ou(Estvide(Début); Fin >= Début)` l'accepte ; `=Responsable.Pôle <> "Développement"` est vraie pour une tâche sans responsable. La condition s'enregistre par Entrée, en quittant un de ses champs ou à la fermeture du panneau ; une formule vidée la retire.
- Une colonne Formule n'a pas de contrainte : ses valeurs sont calculées, jamais saisies.

Chaque contrainte a son niveau :

- **Avertissement** : la valeur est acceptée et signalée. La cellule porte un petit triangle orange dans son coin haut droit, dont l'infobulle dit ce qui ne va pas ; la barre d'édition montre le même signe, avec la même infobulle, quand la cellule est sélectionnée.
- **Erreur** : la valeur est refusée quand elle est validée, comme un texte qui n'est pas une date dans une colonne Date. Entrée laisse le texte dans la case, encadrée en rouge, et la raison s'écrit sous la barre d'édition (« La colonne « Budget » est obligatoire : la cellule ne peut pas être vidée. », « La colonne « Fin » n'accepte que des dates qui vérifient =Fin >= Début. », ou le message de la condition) ; sélectionner une autre case abandonne la saisie. Une valeur choisie plutôt que tapée (calendrier, catégorie, case à cocher, « Vider la cellule ») est refusée de même ; une carte glissée dans le kanban, un événement déplacé dans le calendrier ou la chronologie, ou une ligne qu'ils créent, revient à sa place avec la raison dans un message en bas de l'écran. Seule la case écrite est vérifiée : remplir la première case d'une ligne neuve n'est pas refusé parce qu'une autre case obligatoire est encore vide, et repousser le début d'une tâche après sa fin n'est pas refusé parce que la colonne Fin a la condition `=Fin >= Début` ; la case Fin est signalée aussitôt. Les valeurs déjà dans la colonne quand la contrainte est posée restent, signalées en rouge ; seules les saisies suivantes sont refusées. Les écritures de l'assistant suivent la même règle.

En haut à droite, dans la barre de titre, un compteur indique combien de cellules de la feuille affichée sont en avertissement (triangle orange) et en erreur (rond rouge) ; il disparaît quand toutes respectent leurs contraintes. Un clic sélectionne la suivante, dans l'ordre de la grille, parmi les lignes et les colonnes que la vue affiche.

Une condition est calculée à nouveau dès qu'une colonne qu'elle cite change, sur la même ligne ou sur une autre (`=Budget <= Moyenne(Budget) × 1,2`), directement, à travers une colonne Formule, ou dans une autre feuille par une colonne Référence (`=Responsable.Pôle <> "Développement"`) : la marque de la cellule, celle de la barre d'édition et le compteur suivent, que le changement vienne de la grille, d'un autre affichage, de l'assistant ou d'une annulation. Un changement de type garde les contraintes, même celles que le nouveau type n'applique pas (l'unicité d'une colonne Booléen), pour le retour à un type qui les applique. Un changement d'unité ne convertit pas les nombres écrits dans les conditions : `=Distance <= 3` compte ses 3 dans la nouvelle unité. Renommer une colonne réécrit les conditions qui la citent, comme les formules ; une condition qui ne se calcule plus (colonne citée supprimée) ne contraint plus rien. Les conditions passent par le moteur de formules (`SheetFormulas.evaluateForEachRow`), chaque formule une fois pour toute la feuille. Les contraintes s'enregistrent dans la base (version 9 de son schéma) et dans le fichier `.excellium`, sur leur colonne : `"constraints": { "notEmpty": "error", "unique": "warning", "conditions": [ { "formula": "Fin >= Début", "severity": "error", "message": "La fin doit suivre le début." } ] }`. Le minimum et le maximum qu'écrivaient les versions précédentes sont ignorés à la lecture.

L'assistant lit les contraintes avec `get_workbook_structure`, qui compte aussi les cellules en défaut de chaque feuille, et les règle avec `set_column_constraints`, où `conditions` donne la liste des conditions, chacune avec sa `formula`, sa `severity` et son `message` facultatif. Quand `set_cells` ou `add_rows` écrirait une valeur refusée, rien n'est écrit, et la raison lui est rendue.

## Durées

Une colonne Durée, comme une formule, lit et affiche ses durées d'une seule façon (`logic/duration_text.dart`, dans `excellium_core`). Une durée est rangée à la microseconde, mais saisie et affichée à la seconde.

- **Saisie** : des nombres suivis de leur unité, dans n'importe quel ordre, et sans limite : « 1 jour 48 heures 62 minutes » vaut 3 j 1 h 2 min. Les unités s'écrivent en abrégé ou en entier, au singulier ou au pluriel, en français ou en anglais, sans tenir compte de la casse : `sem`, `j`, `h`, `min` (ou `m`, `mn`), `s` (ou `sec`), `jour`, `heures`, `days`… Les parties se collent (`1j2h120m`) ou se séparent par des espaces, une virgule ou « et ». Un nombre peut être décimal (`1,5 h`) ; des minutes sans unité suivent des heures (`2h30`, `2 h 30`) ; `1:30` et `26:30:15` se lisent en heures, minutes et secondes. Un signe moins devant rend la durée négative. Un nombre seul, ou une unité qui n'est pas une durée fixe (`2 mois`), est refusé.
- **Affichage**, réglé dans la barre de style par colonne ou par cellule : quatre boutons, « j », « h », « min » et « s », un par partie de la durée. Chacun a trois états, qu'un clic fait défiler : la partie est affichée si elle n'est pas nulle (bouton allumé, l'état par défaut), toujours affichée même nulle (bouton allumé et marqué d'un cadenas), ou masquée (bouton éteint). Une partie masquée est comptée dans la partie affichée suivante : sans les jours, 1 j 2 h s'écrit `26 h` ; sans les heures, 2 h 30 min s'écrit `150 min`. Ce qui reste sous la plus petite partie affichée est ignoré : sans les secondes, 1 h 30 min 40 s s'écrit `1 h 30 min`. Par défaut, `1 j 2 h 30 min 15 s` : les heures restent sous 24, les minutes et les secondes sous 60, le reste en jours. Quand toutes les parties affichées sont nulles, la plus petite s'écrit (`0 s`). La dernière partie affichée ne peut pas être masquée.
- **Barre d'édition** et saisie dans la case : le champ montre la durée avec toutes ses parties non nulles, quel que soit l'affichage de la cellule, pour ne rien perdre en la modifiant.
- **Filtres** : « Au moins » et « Au plus » s'écrivent comme une saisie.
- **Fichier et stockage** : la durée s'écrit en microsecondes, `{ "type": "duration", "value": 5400000000 }`, et son affichage dans le style, une entrée par partie (`"durationDisplay": { "days": "hidden", "hours": "always", "minutes": "whenNotZero", "seconds": "whenNotZero" }`).
- **Assistant** : le type s'appelle `duration` ; une cellule se lit en affichage automatique (`"1 j 2 h 30 min"`) et s'écrit comme une saisie ; `set_style` règle l'affichage par `duration_display`, partie par partie.

## Événements

Une colonne Événement range une période (`EventValue`, dans `excellium_core`) : des journées entières, d'un jour à un autre, tous deux compris, ou, avec les heures, d'un moment à un autre, à la minute. Le début et la fin ont tous deux une heure, ou aucun des deux. Comme une date, un événement n'a pas de fuseau horaire.

- **Saisie** : `04/12/2026` (une journée), `04/12/2026 – 06/12/2026` (trois journées), `04/12/2026 9:00 – 11:30` (la fin sans jour est le même jour), `04/12/2026 22:00 – 05/12/2026 2:00`. Les deux bornes se séparent par un tiret entouré d'espaces, un tiret demi-cadratin, une flèche ou « au », après un « du » facultatif (« du 04/12/2026 au 06/12/2026 ») ; une heure s'écrit `9:00`, `9h`, `9h30` ou `9 h 30`, éventuellement après « à ». Un moment seul (`04/12/2026 9:00`) est un événement qui finit quand il commence. Une fin avant le début est refusée, avec son message. La forme ISO 8601 d'un intervalle est aussi acceptée (`2026-12-04/2026-12-06`, `2026-12-04T09:00/2026-12-04T11:30`).
- **Barre d'édition** : le champ montre la même saisie que la case ; son bouton ouvre un panneau qui règle l'événement champ par champ : « Toute la journée », puis le jour (calendrier déroulant) et l'heure (liste au quart d'heure) du début et de la fin. Changer le début déplace tout l'événement, qui garde sa durée ; changer la fin change sa durée, et une fin placée avant le début déplace l'événement pour qu'il finisse là. Décocher « Toute la journée » lui donne 9:00 – 10:00.
- **Changer de type** : une date devient un événement d'une journée ; un événement qui devient une date garde son premier jour ; vers le texte, il s'écrit comme on le saisit.
- **Tri et filtres** : le tri suit le début. Le filtre d'une colonne Événement est celui des dates (« À partir du », « Jusqu'au ») et garde les événements qui chevauchent la période, même en partie.
- **Formules** : une colonne Événement s'y compte (`Nombre`), comme un texte.
- **Fichier et stockage** : la valeur s'écrit en intervalle ISO 8601, `{ "type": "event", "value": "2026-12-04T09:00/2026-12-04T11:30" }` ; le stockage SQLite range les cellules en JSON, sans changer son schéma.
- **Assistant** : le type s'appelle `event` ; une cellule se lit et s'écrit en intervalle ISO 8601, et se filtre par `min` et `max` en dates, avec le même chevauchement.

### Calendrier

L'affichage Calendrier place les lignes d'après une colonne Date ou Événement (« Date : … » dans la barre de vue, ou « Utiliser comme vue Calendrier » dans le menu de la colonne). « Mois » et « Semaine », à côté de « Aujourd'hui », changent d'échelle ; les flèches passent au mois ou à la semaine d'avant ou d'après. Passer d'un mois à la semaine montre la semaine d'aujourd'hui si elle est dans ce mois, sa première semaine sinon. L'échelle et la période affichées ne sont gardées que le temps de la session, comme le mois l'était.

- **Mois** : un événement sur plusieurs jours est une barre qui les couvre ; ses coins sont droits là où il continue dans la semaine d'avant ou d'après. Chaque barre prend la plus haute ligne libre sur tous ses jours. Un événement à heure montre son heure de début devant son titre. Quand une case manque de hauteur, sa dernière ligne annonce les autres (« + 2 autres ») ; une barre n'est montrée que si elle tient sur tous ses jours (`fitWeek`, dans `calendar_layout.dart`).
- **Semaine** : en haut, une bande « Journée » porte les dates, les événements sans heure et ceux à heure qui couvrent plusieurs jours, sur trois lignes au plus ; en dessous, une grille de 24 heures, qui défile et s'ouvre sur la matinée (ou plus tôt si un événement de la semaine commence avant 8 h), place les autres événements à leur heure, côte à côte quand ils se chevauchent. Un événement court est montré sur au moins une demi-heure.
- **Déplacer** : déposer une ligne sur un jour l'y déplace en gardant sa durée et ses heures ; pour une barre, c'est le jour saisi sous le pointeur qui arrive sous le pointeur. Dans la grille des heures, un bloc commence au quart d'heure où arrive son haut ; une barre déposée dans la grille ne change que de jour. Pendant le glisser, les jours où la ligne arrivera sont teintés, et dans la grille un cadre montre ses nouvelles heures.
- **Allonger ou raccourcir** (colonne Événement) : le bord droit d'une barre, là où l'événement finit, se tire jusqu'à son nouveau dernier jour, y compris dans une autre semaine du mois ; le bord bas d'un bloc, jusqu'au quart d'heure de sa nouvelle fin, le même jour. Le début ne bouge pas, et la fin reste après lui (un quart d'heure au moins pour un événement à heure) ; le bord d'une barre lâché sur son propre jour ne change rien. Un événement à heure qui finit un autre jour garde son heure de fin.
- **Créer** : un clic sur un endroit vide d'un jour, ou des heures de la semaine, ouvre sous le pointeur le panneau « Nouvelle ligne » : le jour, l'heure, et le titre quand la colonne du titre est une colonne Texte (comme une carte du kanban). Entrée ou « Créer » ajoute la ligne, dans la première ligne vide de la feuille sinon à la fin, en une seule modification : une journée, ou une heure à partir de la demi-heure cliquée (une date pour une colonne Date). La ligne créée est sélectionnée, pour compléter ses autres valeurs dans la barre d'édition. Un clic qui ferme le panneau n'en ouvre pas un autre.
- Ctrl+Z annule chacune de ces actions. À côté des lignes sans date, l'en-tête compte celles que les filtres masquent.

### Chronologie

L'affichage Chronologie montre une ligne par ligne de la feuille, sa période en barre le long des jours, d'après la même colonne Date ou Événement que le calendrier (« Date : … » dans la barre de vue, ou « Utiliser comme vue Chronologie » dans le menu de la colonne). Les titres sont dans une colonne à gauche ; au-dessus des jours, un axe à deux étages.

- **Échelles** : « Jours » montre deux semaines, « Semaines » douze semaines, « Mois » douze mois ; l'axe écrit les jours (« lun. 30 ») sous leurs mois, les lundis (« 30 nov. ») sous leurs mois, ou les mois sous leurs années. La période commence un peu avant le jour visé (sa semaine, deux semaines, deux mois). Les flèches avancent d'une semaine, de quatre semaines ou de trois mois ; « Aujourd'hui » revient au jour même, marqué d'un trait. Par jour, les week-ends sont grisés. L'échelle et la période ne sont gardées que le temps de la session.
- **Barres** : des journées vont de minuit du premier jour à minuit après le dernier ; un événement à heure tombe entre deux jours. Une barre qui déborde de la période y est coupée, coins droits ; une ligne entièrement avant ou après a une flèche au bord de sa ligne, qui mène à son premier jour. La barre écrit sa période en bref (« 2 – 4 déc. », « 3 déc., 09:00 – 17:00 »), sans l'année quand c'est celle de la période, et rien quand elle est trop étroite. Une colonne Date donne des jalons, un losange au milieu du jour.
- **Déplacer et allonger** : une barre ou un jalon se glisse de jours entiers, et montre sa nouvelle période pendant le glisser ; un événement à heure garde ses heures. Les bords d'une barre (colonne Événement) déplacent son premier jour, jamais après le dernier, et son dernier jour, jamais avant le premier (`startingOn` et `endingOn`, dans `calendar_layout.dart`) ; un événement à heure garde ses heures de début et de fin. Glissés au-delà de la période, une barre, un jalon ou un bord y vont : la barre reste à son bord le temps du glisser, puis sa flèche mène à sa nouvelle période. Un clic sur une barre ou un titre sélectionne la ligne.
- **Changer de groupe** : regroupée, une barre ou un jalon glissé sur une ligne ou l'en-tête d'un autre groupe le rejoint : l'en-tête du groupe visé s'encadre, et une barre fantôme se place sur la ligne survolée. La ligne prend la catégorie ou la ligne liée du groupe, et ses nouveaux jours, en une seule modification (`WorkbookService.setValues`). Dans une colonne Catégorie multiple ou une relation n – n, seule la valeur du groupe quitté est remplacée, à sa place ; le groupe sans valeur retire celle du groupe quitté.
- **Planifier et créer** : un clic dans la ligne d'une ligne sans date lui donne le jour cliqué. La dernière ligne de la liste, « Nouvelle ligne », ouvre au jour cliqué le panneau de création du calendrier ; un clic sur son titre le fait pour aujourd'hui, ou le premier jour affiché.
- **Regroupement** : « Regrouper » agit sur la chronologie comme sur la grille, par une colonne Catégorie ou Référence. Chaque groupe a son en-tête, qui le replie, ses lignes et sa ligne « Nouvelle ligne », qui donne le groupe à la ligne créée.

La logique de l'axe et des barres est dans `app/lib/features/timeline/timeline_layout.dart` ; ce que le calendrier et la chronologie partagent (période d'une valeur, valeur d'une nouvelle ligne, titre, panneau de création), dans `app/lib/features/calendar/placed_rows.dart`.

## Où sont les données

Chaque classeur a sa base SQLite, créée dans le dossier de données de l'application fourni par le système (sous Linux, `~/.local/share/dev.excellium.excellium_app/`) : `excellium.sqlite` pour le classeur des versions précédentes, `classeur-<uuid>.sqlite` pour les suivants. Elle contient le classeur et, à part, ses conversations avec l'assistant.

À côté :

- le fichier `<base>.lock` de chaque classeur le garde ouvert dans une seule fenêtre. Le système libère ce verrou quand la fenêtre se ferme, même brutalement ;
- `classeurs.json` liste les classeurs : identifiant (le nom de la base), nom, date de dernière ouverture, chemin du fichier s'il en a un ou, s'il est sur Google Drive, son identifiant, son nom et le numéro de la version lue ou écrite en dernier, et si sa sauvegarde automatique est cochée. Chaque fenêtre le modifie sous le verrou de `classeurs.lock`, et l'écrit d'un coup par un fichier renommé, pour qu'aucune ne le lise à moitié écrit.

Dans un navigateur, les bases sont rangées dans le stockage que le navigateur réserve au site, la liste des classeurs dans son `localStorage`.

La connexion à Google Drive et la clé de l'assistant sont dans le trousseau du système ; dans un navigateur, qui n'en a pas, elles sont chiffrées dans le `localStorage`, à côté de ce qui les déchiffre.

## Dans un navigateur

Le stockage est le même que sur le bureau : Drift et SQLite, ce dernier compilé en WebAssembly. Rien n'est envoyé à un serveur, sauf ce que l'utilisateur demande lui-même : les messages à l'assistant, et les classeurs qu'il enregistre sur Google Drive.

- Chaque navigateur, et chaque adresse de site, a ses propres classeurs.
- Effacer les données du site efface les classeurs. « Télécharger le classeur » (menu Fichier) en fait une copie à garder ou à ouvrir ailleurs ; un classeur enregistré sur Google Drive s'y retrouve par Fichier → Ouvrir depuis Google Drive….
- Sans autre précaution, un navigateur peut aussi effacer de lui-même les données d'un site quand le disque manque de place. Au démarrage, l'application lui demande donc un stockage protégé (`navigator.storage.persist()`, dans `bootstrap/persistent_storage_web.dart`) : Chrome et Edge l'accordent d'eux-mêmes selon l'usage du site, Firefox pose la question. Sans attendre la réponse, l'application s'ouvre ; refusé, les classeurs restent gardés tant que le navigateur le permet. Safari efface en plus les données d'un site qui n'a pas servi pendant 7 jours d'utilisation du navigateur, sauf pour un site ajouté à l'écran d'accueil d'un iPhone ou d'un iPad.
- Un classeur ne s'ouvre que dans un onglet à la fois (voir « Plusieurs classeurs »). Le verrou est un Web Lock au nom de la base (`bootstrap/workbook_lock.dart`) ; la liste des classeurs ouverts ailleurs vient de `navigator.locks.query()`. Les Web Locks n'existant que sur une connexion sûre (HTTPS, ou la machine elle-même), un site servi autrement ouvre ses classeurs sans verrou, et ne sait pas lesquels sont ouverts ailleurs.
- Supprimer un classeur supprime sa base là où Drift l'a rangée, dans OPFS ou dans IndexedDB (`WasmDatabase.probe`, puis `deleteDatabase`).

Deux fichiers de `app/web/` font tourner SQLite : `sqlite3.wasm` et `drift_worker.js`. Ils sont publiés avec chaque version des paquets `sqlite3` et `drift`, et `tool/web_storage.dart` les télécharge aux versions de `pubspec.lock`. Le test `app/test/web_storage_test.dart` échoue s'ils manquent ou si les paquets ont changé de version depuis.

Drift choisit l'endroit où ranger la base selon ce que le navigateur permet. Mesuré dans Chrome :

| Le serveur envoie | Base rangée dans |
|---|---|
| rien de particulier | IndexedDB |
| `Cross-Origin-Opener-Policy: same-origin` et `Cross-Origin-Embedder-Policy: require-corp` | le système de fichiers privé du site (OPFS) |

Drift préfère le second rangement quand il a le choix. D'après sa documentation, c'est aussi le seul qui protège la base quand deux onglets sont ouverts dans un navigateur sans « shared workers ». Une base existante reste là où elle a été créée : mieux vaut choisir avant d'avoir des utilisateurs.

Si le navigateur ne laisse aucun stockage durable, ou si `drift_worker.js` ne se charge pas, l'application affiche son écran d'erreur de démarrage plutôt que de travailler sur un classeur qu'elle perdrait à la fermeture de la page.

## État actuel

Fait :

- feuilles en onglets : ajout, déplacement par glisser-déposer, renommage (double-clic ou menu de l'onglet), suppression ; chaque onglet ouvre son menu par sa flèche ou par un clic droit, sans afficher sa feuille ;
- colonnes typées avec changement de type et conversion des valeurs, renommage (double-clic sur l'en-tête), largeur réglable, déplacement par glisser-déposer, suppression (menu de la colonne), hauteur des lignes réglable, suppression d'une ligne (clic sur son numéro) ;
- sélection d'une cellule ou d'une colonne entière (clic sur l'en-tête) ;
- sélection d'une plage de cellules à la souris, comme dans un tableur : en glissant d'une case à l'autre, ou par Maj+clic à partir de la case sélectionnée. Le rectangle suit l'ordre d'affichage (tri, filtres, groupes) ; quand le pointeur dépasse le bord de la grille, elle défile. Comme dans un tableur, la sélection est double : la plage est teintée et entourée d'un trait fin posé sur les lignes de la grille, et la case d'où elle part, la case active, garde le cadre épais d'une case sélectionnée. Entrée, Tab et les flèches quittent la plage pour la case voisine de la case active, prête à la saisie ; au bord de la grille, la case active reste seule sélectionnée. Suppr ou Retour arrière, comme Édition › Vider les cellules, vide toutes ses cases en une étape, que Ctrl+Z annule ; les cases de formule ne sont pas touchées, et si vider l'une des cases enfreint une contrainte en erreur, aucune n'est vidée. Un glisser commencé dans le texte d'une case en cours d'édition (après un second clic ou F2) y sélectionne du texte, comme dans un tableur ;
- poignée de recopie, comme dans un tableur : le point bleu au coin bas droit de la sélection, une case ou une plage. Tirée vers le bas ou le haut, la droite ou la gauche (le sens où le pointeur s'éloigne le plus de la sélection), elle entoure d'un trait gris le rectangle qu'elle va remplir ; relâchée, elle y recopie les valeurs de la sélection, ou poursuit la suite qu'elles forment : nombres, dates ou durées à pas constant (1, 2 puis 3, 4…), ou une date seule, jour après jour. D'une colonne à l'autre, une valeur prend le type de la colonne où elle arrive (comme lors d'un changement de type), et n'est pas écrite si elle n'y a pas de sens ; une suite ne court que sur des colonnes de même type. Les cases de formule ne sont ni recopiées ni remplies. La recopie est une seule étape, que Ctrl+Z annule ; si une valeur enfreint une contrainte en erreur, rien n'est écrit. Les cases remplies rejoignent ensuite la sélection ;
- copier, couper et coller des cellules, entre elles et avec les autres tableurs : Ctrl+C, Ctrl+X, Ctrl+V et le menu Édition (voir « Copier, couper, coller ») ;
- la grille ne construit que les lignes et les colonnes à l'écran, avec une marge autour : une feuille de beaucoup de lignes ou de colonnes défile sans à-coups. La case en cours de saisie reste construite quand le défilement l'emmène hors de l'écran, et garde le clavier ;
- barre de titre avec les menus Fichier, Édition, Affichage, Insertion, Format, Données et Assistant ;
- annuler et rétablir (boutons, menu, Ctrl+Z / Ctrl+Y) ;
- zoom de la feuille de 50 à 200 % (menu, Ctrl++ / Ctrl+- / Ctrl+0) ;
- barre de style, limitée aux réglages qui ont un sens pour le type : police (Inter, Liberation Serif, JetBrains Mono) et taille, gras, italique, souligné, couleur du texte, couleur de fond, bordure, alignement, retour à la ligne, format des nombres (décimales, €, pourcentage), booléen en case à cocher, interrupteur ou texte, pourcentage en valeur ou en barre de progression, durée partie par partie (jours, heures, minutes, secondes : masquée, affichée si non nulle, toujours affichée) ; par colonne ou par cellule ; une colonne Formule reçoit les réglages du type de son résultat (une formule qui donne un pourcentage s'affiche en valeur ou en barre de progression), sauf le bouton « % », qui change le type de la colonne ;
- Σ écrit sous la colonne une case de calcul (somme, moyenne…) ;
- colonnes Quantité : une unité par colonne, dans onze grandeurs, saisie dans n'importe quelle unité de la même grandeur et convertie (voir « Quantités ») ;
- contraintes des colonnes (obligatoire, unique, et conditions écrites comme une formule qui donne vrai ou faux, dont les minimums et maximums fixes ou calculés à partir d'autres colonnes), chacune en avertissement (valeur signalée) ou en erreur (valeur refusée à la saisie), avec un compteur des cellules en défaut dans la barre de titre (voir « Contraintes ») ;
- barre d'édition adaptée au type : texte, nombre, pourcentage, quantité (avec le bouton de son unité), date, événement (avec le panneau de ses jours et de ses heures), durée, catégories en pastilles (chacune avec sa corbeille pour la supprimer de la colonne), Vrai / Faux, recherche d'une ligne dans la feuille liée (avec choix des colonnes de recherche et relation 1 – n ou n – n) ;
- saisie dans la case : un clic sur une cellule de texte, de nombre, de pourcentage, de date, d'événement ou de durée y fait apparaître son texte et le curseur, comme dans la maquette. Le texte est sélectionné (taper le remplace) et la barre d'édition montre la même saisie. Entrée valide et passe à la ligne suivante ; sélectionner autre chose valide aussi ; Échap abandonne. Une saisie refusée encadre la case en rouge ;
- pour les autres cases, le clic donne la saisie à la barre d'édition : champ « Nouvelle catégorie », formule (le curseur se place à la fin), case de calcul ;
- tri et filtres depuis le menu de la colonne, critères rappelés dans la barre de vue ;
- colonnes masquées, vues enregistrées (affichage, tri, filtres, colonnes) ;
- vue par défaut de chaque feuille, choisie par l'étoile de sa ligne dans le panneau « Vue » : la feuille s'ouvre sur elle, et sur la vue complète tant qu'aucune n'est choisie. Un second clic sur l'étoile rend ce rôle à la vue complète, supprimer la vue aussi ; Ctrl+Z annule le choix. La base la garde depuis la version 11 de son schéma ;
- regroupement de la grille selon une colonne Catégorie ou Référence, avec groupes repliables, ajout de ligne dans un groupe et une opération par colonne sur les lignes de groupe ;
- colonne de type Formule, qui suit les liens entre feuilles (voir « Liens entre feuilles ») ; cases de calcul sous la table, alignées sur les colonnes, dans un volet réglable, replié à l'ouverture ;
- colonnes Événement : une période sur des journées entières ou entre deux moments (voir « Événements ») ;
- affichages Grille, Kanban (à partir d'une colonne Catégorie unique), Calendrier (à partir d'une colonne Date ou Événement, par mois ou par semaine avec ses heures) et Chronologie (les mêmes colonnes, par jour, semaine ou mois, regroupable), avec glisser-déposer des lignes ; dans le calendrier et la chronologie, un événement s'allonge en tirant sa fin, et un clic sur un endroit vide crée une ligne ;
- une carte du kanban montre la valeur de chaque colonne affichée, les vides aussi (« Échéance : — ») ; un clic sur une valeur sélectionne sa cellule et donne la saisie à la barre d'édition, qui la modifie ; les colonnes masquées dans la vue n'y sont pas ;
- le tableau du kanban défile de côté, avec la barre de défilement de la grille ; chaque étape va jusqu'en bas et fait défiler ses propres cartes, dont seules celles à l'écran sont construites ; « Ajouter une carte » reste sous la dernière carte, ou en bas d'une étape trop longue pour tenir ; le titre d'une carte tient sur une ligne, pour que toutes aient la même hauteur et qu'une longue étape aille d'un coup n'importe où ;
- dans le kanban, création d'une carte (une ligne) dans une étape, création et suppression d'une étape (une catégorie de la colonne) ;
- un clic droit sur une carte du kanban ouvre son menu, sous le pointeur : afficher sa ligne dans la grille, qui défile jusqu'à elle et déplie son groupe au besoin, ou supprimer la carte, c'est-à-dire la ligne, avec la même confirmation que dans la grille ;
- enregistrer une copie du classeur dans un fichier `.excellium` et ouvrir un tel fichier (menu Fichier) ;
- enregistrer un classeur sur Google Drive, l'y réécrire à la main ou automatiquement, le rouvrir depuis un autre appareil, et choisir quelle version garder quand le fichier a changé ailleurs (voir « Google Drive ») ;
- persistance SQLite, avec migration du schéma, sur le bureau comme dans un navigateur ;
- schéma du classeur : diagramme UML des feuilles, de leurs colonnes et des liens entre feuilles, dont on déplace les tables, que l'on zoome, et où l'on renomme une table ou une colonne et change le type d'une colonne (voir « Schéma du classeur ») ;
- édition à plusieurs par un relais qui ne fait que transmettre, l'un des participants gardant la cohérence, avec le curseur, la sélection et le nom de chacun dans la grille (voir « Édition à plusieurs ») ;
- assistant : conversation avec un modèle d'Anthropic qui décrit le classeur, crée, renomme et supprime feuilles, colonnes et lignes, lie une colonne à une autre feuille et remplit ses cellules, modifie et met en forme des cellules, écrit des formules et des cases de calcul, trie, filtre et regroupe la vue ; il tient compte de la sélection et demande confirmation avant de supprimer ; les conversations sont gardées, se reprennent et se suppriment (voir « Assistant »).

Pas encore fait :

- calendrier : avancer le début d'un événement en tirant son bord (le panneau de la barre d'édition le fait), et créer un événement de plusieurs heures en tirant sur la grille ;
- l'échelle du calendrier (mois ou semaine) et celle de la chronologie (jours, semaines, mois) ne sont pas enregistrées dans les vues ;
- copier-coller : pas de contour autour des cellules copiées ni de collage spécial (valeurs seules, lignes et colonnes inversées), un texte collé dans une colonne Référence n'y est pas cherché parmi les lignes de la feuille liée, les colonnes en trop ne sont pas créées, et la mise en forme d'un tableau collé n'est pas reprise ; vérifié sous macOS et dans Chrome, pas encore sous Linux ni Windows ;
- sélection d'une plage au clavier (Maj+flèches), saisie directe dans la case active d'une plage, style d'une plage de cellules, fusion de cellules ; la poignée de recopie ne poursuit ni les mois ni les textes numérotés (« Tâche 1 », « Tâche 2 »), qu'elle recopie ;
- la hauteur d'une ligne ne s'adapte pas à une grande police ou au retour à la ligne : on la règle à la main ;
- formules : pas de référence d'une case de calcul à une autre, ni de `Recherchex`, `Index` ou `Equiv` ; pas de somme conditionnelle sur une liste de lignes liées (`Somme.Si(Projets.Budget; …)`) ; la hauteur du volet de calcul et les groupes repliés ne sont pas mémorisés d'une session à l'autre ;
- import et export vers d'autres formats (CSV, tableur) ;
- Google Drive : vérifié contre un faux Drive et un faux serveur de Google, pas encore avec un vrai compte, faute d'identifiants (voir « Relier Excellium à Google ») ; pas de choix du dossier (le fichier est créé à la racine de « Mon Drive »), pas d'ouverture d'un fichier déposé à la main ou partagé, pas d'édition à plusieurs ni de fusion de deux versions ; dans un navigateur, la connexion est à refaire toutes les heures ;
- assistant : pas d'outil pour déplacer ou masquer des colonnes, changer d'affichage (kanban, calendrier, chronologie) ni écrire le calcul des lignes de regroupement ; les réponses s'affichent en texte brut ;
- édition à plusieurs : vérifiée par des tests automatiques (voir « Les tests » dans « Édition à plusieurs ») et sur un vrai relais dans deux fenêtres de Chrome sur la même machine, pas encore sur deux machines ni dans l'application de bureau ; pas d'accès protégé au relais ; les participants n'apparaissent ni dans les onglets des feuilles, ni dans le kanban, le calendrier ou la chronologie ;
- schéma du classeur : on n'y ajoute ni ne supprime de table ou de colonne ; la disposition des tables n'est pas enregistrée d'une session à l'autre, et le diagramme ne s'exporte pas en image.
