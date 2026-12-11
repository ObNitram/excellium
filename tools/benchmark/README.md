# Mesure des opérations de base

`tools/benchmark` mesure la durée des opérations courantes d'Excellium (écrire une case, supprimer une ligne, trier, filtrer, supprimer une colonne…) dans une ou plusieurs versions du dépôt, sur des feuilles de 1 000 à 100 000 lignes, dans l'application de bureau et dans Chrome. Il écrit ensuite un rapport HTML qui compare les versions entre elles, comme ceux de `docs/mesures/`.

Chaque durée va de l'action jusqu'à l'écran entièrement à jour : l'écriture enregistrée, les lignes relues, puis deux à quatre images dessinées. Les actions passent par les mêmes appels que l'interface.

## Prérequis

- Flutter, dans la version du projet, et git.
- Pour le web : Chrome ou Chromium. L'outil le cherche aux emplacements habituels ; sinon, donner son chemin par `--chrome` ou par la variable `CHROME_EXECUTABLE`.
- Sous Linux : de quoi compiler l'application de bureau (`flutter doctor`). Si `kwin_wayland` et `dbus-run-session` sont installés, l'application tourne dans un KWin virtuel sans écran et n'ouvre aucune fenêtre dans la session. Sinon, elle s'ouvre dans une fenêtre qui doit rester visible pendant toute la mesure : une fenêtre cachée ne dessine pas, et les durées perdraient l'écran.
- Sous macOS : Xcode, pour compiler l'application macOS. Elle s'ouvre dans une fenêtre, qui doit rester visible pendant la mesure.

## Utilisation

Depuis n'importe quel dossier, comparer deux pull requests (la première version nommée est la référence des comparaisons) :

```bash
tools/benchmark/benchmark run -v "PR 9=pr/9" -v "PR 11=pr/11"
```

Une version s'écrit `[nom=]référence`, où la référence est une branche, un commit, une étiquette, ou `pr/<numéro>` pour la tête d'une pull request (lue sur `origin`, ou sur le dépôt distant donné par `--remote`). Le nom est celui du rapport.

Options utiles :

- `--sizes 1000,10000,50000,100000` : nombres de lignes de la grande feuille (ce sont les tailles par défaut).
- `--platforms desktop,web` : `desktop` est l'application Linux ou macOS de la machine, `web` la version web dans Chrome sans fenêtre.
- `--runs 3` : trois passes par version, taille et plateforme ; le rapport donne leur médiane. Une seule passe par défaut.
- `--only delete_column,change_column_type` ou `--skip …` : ne mesurer que certaines opérations, ou en écarter. Les identifiants sont ceux de `operationCatalog`, dans `app_entry/operations_benchmark.dart`.
- `--timeout-minutes 5` : une opération plus longue est abandonnée, et les suivantes de la même passe ne sont pas mesurées.
- `--display virtual` ou `--display session` (Linux) : imposer le KWin virtuel ou une fenêtre de la session.
- `--report docs/mesures/<date>-<sujet>.html`, `--title …` et `--findings constats.html` : où écrire le rapport, son titre, et un fragment HTML écrit à la main qui y paraît sous « Ce qui ressort ».

La série complète, deux versions, deux plateformes et quatre tailles, prend environ 9 minutes par passe (26 minutes avec `--runs 3` le 11 décembre 2026, sous Linux, sur 20 cœurs), plus 4 minutes de compilation quand le point d'entrée ou une version change. Les résultats sont écrits au fur et à mesure dans `results.json`, avec le journal de chaque passe dans `logs/`.

Réécrire le rapport sans rien mesurer, par exemple après avoir écrit les constats :

```bash
tools/benchmark/benchmark report <dossier>/results.json --output docs/mesures/<date>-<sujet>.html --findings constats.html
```

`report` accepte plusieurs `results.json` : pour mesurer à nouveau une taille perturbée, lancer `run` sur cette taille seule, puis donner les deux fichiers ; leurs mesures comptent comme des passes.

Effacer les versions extraites, les compilations et les mesures du dossier de travail :

```bash
tools/benchmark/benchmark clean
```

## Fonctionnement

1. Chaque version est extraite par `git archive` dans le dossier de travail (`--work-dir`, par défaut `excellium-benchmark` dans le dossier temporaire du système). Le dépôt n'est pas touché : ni worktree, ni changement de branche, ni compilation dans `app/build/`.
2. Le dossier `app_entry/` est copié dans `app/tool/benchmark/` de chaque version, qui est compilée en mode profile avec ce point d'entrée (`flutter build linux|macos|web --profile -t tool/benchmark/operations_benchmark.dart`). Une compilation est gardée tant que la version, le point d'entrée et Flutter ne changent pas.
3. Le point d'entrée ouvre une base à part (`benchmark-<lignes>-<horodatage>`, effacée à la fin), y importe le classeur de `app/tool/large_workbook.dart` à la taille demandée, l'affiche dans la vraie application, puis enchaîne les opérations. Il imprime une ligne `BENCHMARK {json}` par événement, et `BENCHMARK DONE` à la fin.
4. Sur le bureau, l'outil lance l'exécutable avec la taille dans l'environnement (`EXCELLIUM_BENCHMARK_ROWS`…) et lit sa sortie. Sous Linux, la base va dans un `XDG_DATA_HOME` temporaire. Sur le web, il sert la compilation avec les en-têtes qui placent la base dans OPFS, ouvre la page (`?rows=…`) dans un Chrome sans fenêtre au profil neuf, et lit la console par le protocole DevTools.
5. À chaque taille, les versions passent l'une après l'autre, dans un ordre qui alterne d'une passe à l'autre : une machine qui ralentit un moment pèse sur toutes.
6. Le rapport colore chaque durée selon les seuils de 0,5, 1, 2 et 5 s, marque les écarts avec la référence (plus de 25 % et plus de 50 ms), et donne le coût par ligne (pente de la droite ajustée sur les tailles), la taille de la base après l'import et la mémoire en fin de série.

## Ajouter une opération

Dans `app_entry/operations_benchmark.dart`, ajouter l'opération à `operationCatalog` (identifiant, groupe et libellé du rapport, à la place où le rapport la liste), puis l'appel `operation('<identifiant>', act: …, done: …)` à l'endroit où elle doit s'exécuter. `act` fait ce que fait l'interface ; `done` dit quand le résultat est dans les lignes du stockage.

Le point d'entrée est compilé dans chaque version mesurée : il doit compiler contre chacune. Après un changement de l'interface du code qu'il appelle, les versions antérieures se mesurent avec l'outil d'un commit de leur époque.

## Lire les mesures

Les durées varient d'une passe à l'autre, parfois du simple au double sur la même machine dans la même journée : pour comparer finement, mesurer plusieurs passes (`--runs 3`), et vérifier que chaque opération croît d'une taille à la suivante. Une opération instantanée affiche le temps de quelques images, environ 0,08 s sur le bureau et 0,2 s dans Chrome sans fenêtre : c'est le plancher de la mesure.
