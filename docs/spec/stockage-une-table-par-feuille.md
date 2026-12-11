# Stockage : une table par feuille

Statut : niveau 1 implémenté, schéma v14 (11 décembre 2026). Niveau 2 à faire.

## Objectif

- Remplacer « une ligne par case » (`cells(row_id, column_id, value JSON)`, schéma v13) par une table SQLite par feuille, avec une colonne SQLite par colonne Excellium.
- Niveau 1 : contrat `Store` inchangé. Tri, filtres, formules et totaux restent en Dart.
- Niveau 2 : SQLite sert les pages triées et filtrées. Méthodes ajoutées au contrat, sans en retirer : page d'une vue (`RowQuery` / `ViewSpec`), fenêtre, nombre de lignes. Le stockage en mémoire sert de référence aux tests de contrat.

## Mesures

SQLite seul, 100 000 lignes, 1,07 million de cases. Source : `docs/architecture/2026-12-11-edition-a-plusieurs-copie-locale-ou-serveur-seul.html`.

| Opération | Une ligne par case (v13, sans rowid) | Une table par feuille |
|---|---|---|
| Taille du fichier | 167 Mo | 28,5 Mo |
| Écrire toute la feuille | 2,5 s | 0,30 s |
| Lire toute la feuille | 0,81 s | 0,15 s |
| Page de 200 lignes | 2,7 ms | 0,9 ms |
| Page triée par un nombre, sans index | 228 ms | 11 ms |
| Page filtrée et triée | 216 ms | 10 ms |
| Somme d'une colonne | 76 ms | 5,9 ms |
| Somme par catégorie | 144 ms | 23 ms |
| Écrire une case | 0,2 ms | 0,2 ms |
| Changer le type d'une colonne | 1,6 s | 0,10 s |
| Supprimer une colonne | 1,3 s | 0,09 s |

Niveau 1, mesuré par `DriftStore` : 100 000 lignes, 12 colonnes de tous les types, base dans un fichier et un isolate comme dans l'application, SQLite 3.54.1, macOS ; moyenne de 2 passes.

| Opération | v13 | v14 |
|---|---|---|
| Taille du fichier | 172 Mo | 43 Mo |
| Ajouter les lignes (`addRows`) | 2,1 s | 1,1 s |
| Lire toute la feuille (`getRows`) | 1,39 s | 0,92 s |
| Lire 200 lignes (`getRowsById`) | 4,3 ms | 3,3 ms |
| Lire une ligne (`getRow`) | 0,1 ms | 0,2 ms |
| Écrire une case (`setCell`) | 0,3 ms | 0,4 ms |
| Écrire toute une colonne (`setCellsOfColumn`) | 0,59 s | 0,28 s |
| Changer le type d'une colonne, Texte → Nombre | 0,59 s | 0,69 s |
| Supprimer une colonne | 0,54 s | 0,09 s |
| Déplacer la dernière ligne en tête | 0,21 s | 0,24 s |
| Supprimer 100 lignes | 0,14 s | 0,18 s |

- Lire une ligne, écrire une case : une requête de plus, qui lit la forme des colonnes.
- Déplacer, supprimer des lignes : la renumérotation réécrit des lignes plus larges.
- Changer de type : la colonne est écrite deux fois, par le stockage puis par la conversion.

## Identifiants

- UUID v7 (`newId()`), forme texte de 36 caractères, rangés en `TEXT`.
- SQLite n'a pas de type UUID : seulement `NULL`, `INTEGER`, `REAL`, `TEXT`, `BLOB`.
- `BLOB` de 16 octets écarté pour l'instant :
  - gain estimé de 15 à 20 % sur la taille du fichier, non mesuré ;
  - illisible sans `hex()` ;
  - conversion à chaque lecture et écriture ;
  - les catégories antérieures aux identifiants sont identifiées par leur nom (`Category.identifiedByItsName`), pas par un UUID.
- Clé entière interne : écartée, car il faudrait traduire les identifiants partout (fichiers, historique d'annulation, références).

## Schéma

```sql
CREATE TABLE "sheet_<feuille>" (
  id          TEXT NOT NULL PRIMARY KEY,
  position    INTEGER NOT NULL,
  height      REAL,
  styles      TEXT,       -- JSON {colonne: style}, NULL sans style
  stray_cells TEXT,       -- JSON {colonne: valeur}, valeurs hors forme
  "c_<colonne>",          -- une par colonne Excellium, sans type déclaré
  "c_<période>_start",
  "c_<période>_end",
  "c_<étiquettes>"        -- catégories multiples : tableau JSON trié
);
CREATE INDEX "sheet_<feuille>_position" ON "sheet_<feuille>" (position);
CREATE INDEX "c_<référence 1–n>_index" ON "sheet_<feuille>" ("c_<référence 1–n>");

CREATE TABLE "link_<colonne>" (             -- références n–n
  row_id TEXT NOT NULL, target_id TEXT NOT NULL,
  PRIMARY KEY (row_id, target_id)
) WITHOUT ROWID;
CREATE INDEX "link_<colonne>_target" ON "link_<colonne>" (target_id);
```

- Colonne SQL nommée d'après l'identifiant de la colonne : la renommer n'écrit rien.
- Colonnes sans type déclaré (affinité BLOB, aucune conversion) : changer de type revient à un `UPDATE`.
- Tables de liaison pour les seules références n–n, sans colonne d'ordre.
- Définition des colonnes (nom, type, largeur, catégories, couleurs des pastilles, feuille cible, unité, formule, contraintes) : table `columns`, inchangée.
- Tables créées et modifiées en SQL direct, hors description Drift.
- Lire une feuille : une requête sur sa table (`ORDER BY position`). Les références n–n y sont lues par une sous-requête `json_group_array` sur leur table de liaison.
- Lire des lignes de feuilles inconnues (`getRow`, `getRowsById`) : une requête, `UNION ALL` des tables des feuilles.

## Types

| Type | Stockage | Exemple |
|---|---|---|
| Texte | `TEXT` | `'Relancer le client'` |
| Nombre | `REAL` | `1250.5` |
| Pourcentage | `REAL`, valeur affichée | `12.5` pour 12,5 % |
| Quantité | `REAL`, dans l'unité de la colonne | `3.2` si la colonne est en km |
| Date | `TEXT` `AAAA-MM-JJ` | `'2026-12-11'` |
| Période | 2 colonnes `TEXT`, `_start` et `_end` : `AAAA-MM-JJ` sans heure, `AAAA-MM-JJTHH:MM` avec | `'2026-12-03T09:00'` / `'2026-12-03T11:30'` |
| Durée | `INTEGER`, en microsecondes | `5400000000` pour 1 h 30 |
| Case à cocher | `INTEGER` 0 ou 1 | `1` |
| Catégorie simple | `TEXT` : identifiant de la catégorie | `'k3f9…'` |
| Catégories multiples | `TEXT` : tableau JSON des identifiants, trié | `'["0193a5c2-…","0193a5c9-…"]'` |
| Référence 1–n | `TEXT` indexé : identifiant de la ligne visée | `'0193a…'` |
| Référence n–n | `"link_<colonne>"(row_id, target_id)` | une ligne par ligne visée |
| Formule | aucune colonne : calculée en Dart | — |

- Case vide : `NULL`. Pour une période, les deux bornes sont à `NULL`. Pour des catégories multiples, `NULL`, jamais `[]`. Pour une référence n–n, aucune ligne de liaison.
- Case à cocher : `NULL` (case vide) ≠ `0` (case décochée).
- Période : l'heure se déduit de la forme du texte. Le tri textuel est correct : un jour sans heure passe avant les heures de ce jour.

## Valeurs hors forme

- Le contrat accepte toute valeur dans toute colonne : un nombre dans une colonne Texte, par exemple le temps d'une conversion de type.
- Une valeur qui n'a pas la forme de sa colonne va dans `stray_cells`, encodée par `cell_codec.dart` (`{"t": …, "v": …}`) :
  - valeur d'un autre type ;
  - plusieurs catégories dans une colonne Catégorie simple, plusieurs lignes dans une référence 1–n ;
  - liste vide de catégories ou de références ;
  - valeur écrite dans une colonne Formule ;
  - case d'une colonne d'une autre feuille.
- Écrire une valeur dans sa forme retire son entrée de `stray_cells`, et inversement.
- Changer de type ou de cardinalité : le stockage relit la colonne, change ses colonnes SQL, puis réécrit chaque valeur dans sa nouvelle forme ou dans `stray_cells`. Le service convertit ensuite les valeurs.
- Une colonne SQL commune aux deux formes est gardée : Texte → Nombre n'exécute pas de `DROP COLUMN`.

## Valeurs multiples

- Aucun ordre stocké. `CategoryValue` et `ReferenceValue` rangent leurs identifiants triés, sans doublon (en place depuis `0379e71`).
- Le tableau JSON est écrit trié ; une table de liaison se lit dans l'ordre de sa clé. Les deux donnent directement l'ordre du modèle.
- L'ordre affiché est calculé à l'affichage :
  - catégories : ordre défini dans la colonne ;
  - références : ordre des lignes de la feuille visée.
- Réordonner les catégories ou déplacer des lignes ne réécrit aucune case.
- Quand une seule valeur est prise parmi plusieurs, c'est la première affichée :
  - n–n vers 1–n, par recopie, collage ou changement de cardinalité ;
  - cocher une ligne en 1–n ;
  - catégories multiples vers catégorie simple.
- Fichier de classeur : valeurs écrites dans l'ordre affiché.

### Catégories multiples : JSON dans la colonne, pas de table de liaison

- Forme : tableau JSON trié dans `"c_<colonne>"`. En SQL, `json_each` le lit comme une table, avec une ligne par élément.
- Filtrer : `WHERE EXISTS (SELECT 1 FROM json_each(t."c_<colonne>") WHERE value IN (…))`.
- Compter par catégorie : `SELECT je.value, COUNT(*) FROM "sheet_<feuille>" t, json_each(t."c_<colonne>") je GROUP BY je.value`.

Mesure : SQLite 3.54.1 seul, 100 000 lignes, de 0 à 3 catégories parmi 8 par ligne, plus une 9ᵉ sur 1 % des lignes ; médianes.

| Opération | JSON dans la colonne | Table de liaison indexée |
|---|---|---|
| Taille du fichier | 18,2 Mo | 35,7 Mo |
| Lire toute la feuille | 48 ms (1 requête) | 77 ms (2 requêtes) |
| 1ʳᵉ page de 200 lignes, catégorie courante (19 %) | 0,2 ms | 0,45 à 13,6 ms, selon la requête |
| 1ʳᵉ page de 200 lignes, catégorie rare (1 %) | 2,4 ms | 1,2 à 28 ms, selon la requête |
| Compter les lignes d'une catégorie | 12 ms | 0,02 à 0,2 ms |
| Compter par catégorie | 37 ms | 4,6 ms |

Pourquoi le JSON :
- deux fois plus compact, et une requête de moins pour lire la feuille ;
- une colonne Excellium reste une colonne SQL : pas de table à créer, à supprimer ou à remplir lors d'un changement de type ;
- seuls les comptages perdent l'index, et ils restent sous 40 ms à 100 000 lignes ;
- une colonne a peu de catégories, donc les filtres sont peu sélectifs, et un index y aide peu ;
- avec une table de liaison, la bonne forme de requête dépend de la rareté de la catégorie.

Pourquoi garder une table de liaison pour les références n–n :
- supprimer une ligne de la feuille visée oblige à trouver les cases qui pointent vers elle (`workbook_service.dart:495`) ;
- les formules suivent aussi les lignes qui pointent vers une ligne ;
- l'index sur `target_id` répond à ces deux recherches, alors qu'en JSON chacune relirait toutes les feuilles liées ;
- les lignes visées sont nombreuses et chacune est rare : c'est le cas où un index sert.

## Intégrité

Pas de `FOREIGN KEY` :
- `ON DELETE` contournerait l'historique d'annulation. Le service retire déjà les références aux lignes supprimées, dans la même étape annulable (`workbook_service.dart:495`).
- `DROP COLUMN` refuse une colonne qui porte une clé étrangère.
- `ALTER TABLE` ne peut pas ajouter de contrainte à une colonne existante.
- Après un `DROP TABLE` de la feuille visée, les écritures dans les tables qui pointent vers elle échoueraient.

Une catégorie supprimée laisse son identifiant dans les cases, où il ne compte plus.

## Opérations

| Opération | SQL |
|---|---|
| Créer une feuille | `CREATE TABLE` |
| Supprimer une feuille | `DROP TABLE`, avec les tables de liaison de ses références n–n |
| Ajouter une colonne | `ADD COLUMN` (deux pour une période), ou `CREATE TABLE` de liaison pour une référence n–n |
| Supprimer une colonne | `DROP COLUMN` (deux pour une période), ou `DROP TABLE` de liaison pour une référence n–n |
| Changer de type entre types à une colonne | `UPDATE` |
| Changer de type vers ou depuis Période | ajouter ou supprimer la deuxième colonne |
| Passer de catégorie simple à catégories multiples | `UPDATE … SET "c_<colonne>" = json_array("c_<colonne>") WHERE "c_<colonne>" IS NOT NULL` |
| Passer de catégories multiples à catégorie simple | `UPDATE` : chaque case garde la première catégorie affichée, calculée en Dart |
| Passer de 1–n à n–n | déplacer les valeurs de la colonne vers la table de liaison |
| Passer de n–n à 1–n | garder la première ligne affichée ; annulable ; repasser en n–n ne rend pas les autres (aujourd'hui, elles restent cachées dans la case) |
| Déplacer des lignes | `UPDATE position` des seules lignes situées entre les places quittées et les places prises |
| Migrer de v13 à v14 | un `INSERT … SELECT` par feuille depuis `cells`, plus un par table de liaison |

Niveau 1 :
- les changements de type et de cardinalité passent par Dart : relire la colonne, puis la réécrire ;
- n–n vers 1–n garde les autres lignes visées dans `stray_cells`, cachées, comme avant ;
- la place libérée par la migration est réutilisée par les écritures suivantes, pas rendue : le fichier garde sa taille jusqu'à un `VACUUM`.

## Limites

- 2 000 colonnes SQL par table : limite par défaut de SQLite, réglable à la compilation jusqu'à 32 767. Une période compte pour 2 ; une référence n–n ou une formule, pour 0.
- `DROP COLUMN` réécrit toute la table : 0,09 s à 100 000 lignes, deux fois pour une période.

## Niveau 2 : points à résoudre

- **Formules :** les traduire en SQL, ou matérialiser leurs valeurs.
- **Tri identique à Dart :**
  - SQLite compare en binaire, Dart compare les textes en minuscules.
  - Le worker web `drift_worker.js` est téléchargé déjà compilé (`app/tool/web_storage.dart`) : pas de collation sur mesure.
  - Solution envisagée : stocker une clé de tri normalisée.
- **Tri par une case à cocher :** une case vide sur une ligne non vide se trie comme décochée.
- **Tri par une référence n–n :** jointure sur la position des lignes de la feuille visée.
- **Filtres et comptages sur des catégories multiples :** `json_each` sans index, qui relit toute la feuille (12 à 37 ms à 100 000 lignes).
- **Tri par des catégories :** leur ordre est dans le JSON de la colonne. Une table `categories(column_id, id, name, position)` le rendrait accessible en SQL.
- **Calendrier et chronologie :** chevauchement de périodes avec `start <= :fin AND end >= :debut` et un index sur `start`. Une période avec heure qui finit à 00:00 n'occupe pas le jour qui commence alors.
- **Filtres :** une ligne entièrement vide est masquée dès qu'un filtre est actif.
- **Reste à traiter :** pages observées en direct, totaux, groupes, sélection, recherche, vues kanban, calendrier et chronologie.
