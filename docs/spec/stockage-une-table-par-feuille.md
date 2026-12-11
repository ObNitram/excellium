# Stockage : une table par feuille

Statut : proposition, non implémentée (11 décembre 2026).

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
  id       TEXT PRIMARY KEY,
  position INTEGER NOT NULL,
  height   REAL,
  styles   TEXT,          -- JSON {colonne: style}, NULL sans style
  "c_<colonne>",          -- une par colonne Excellium, sans type déclaré
  "c_<période>_start",
  "c_<période>_end"
);
CREATE INDEX "sheet_<feuille>_position" ON "sheet_<feuille>" (position);

CREATE TABLE "multi_<colonne>" (            -- catégories multiples
  row_id TEXT NOT NULL, category_id TEXT NOT NULL,
  PRIMARY KEY (row_id, category_id)
) WITHOUT ROWID;
CREATE INDEX "multi_<colonne>_category" ON "multi_<colonne>" (category_id);

CREATE TABLE "link_<colonne>" (             -- références n–n
  row_id TEXT NOT NULL, target_id TEXT NOT NULL,
  PRIMARY KEY (row_id, target_id)
) WITHOUT ROWID;
CREATE INDEX "link_<colonne>_target" ON "link_<colonne>" (target_id);
```

- Colonne SQL nommée d'après l'identifiant de la colonne : la renommer n'écrit rien.
- Colonnes sans type déclaré (affinité BLOB, aucune conversion) : changer de type revient à un `UPDATE`.
- Tables de liaison sans colonne d'ordre.
- Définition des colonnes (nom, type, largeur, catégories, couleurs des pastilles, feuille cible, unité, formule, contraintes) : table `columns`, inchangée.
- Tables créées et modifiées en SQL direct, hors description Drift.
- Lire une feuille : une requête sur sa table (`ORDER BY position`), puis une par table de liaison (`ORDER BY row_id, …`).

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
| Catégories multiples | `"multi_<colonne>"(row_id, category_id)` | une ligne par catégorie |
| Référence 1–n | `TEXT` indexé : identifiant de la ligne visée | `'0193a…'` |
| Référence n–n | `"link_<colonne>"(row_id, target_id)` | une ligne par ligne visée |
| Formule | aucune colonne : calculée en Dart | — |

- Case vide : `NULL`. Pour une période, les deux bornes sont à `NULL`. Pour une case à plusieurs valeurs, aucune ligne de liaison.
- Case à cocher : `NULL` (case vide) ≠ `0` (case décochée).
- Période : l'heure se déduit de la forme du texte. Le tri textuel est correct : un jour sans heure passe avant les heures de ce jour.

## Valeurs multiples

- Aucun ordre stocké. `CategoryValue` et `ReferenceValue` rangent leurs identifiants triés, sans doublon (en place depuis `0379e71`).
- Lire dans l'ordre de la clé donne directement l'ordre du modèle.
- L'ordre affiché est calculé à l'affichage :
  - catégories : ordre défini dans la colonne ;
  - références : ordre des lignes de la feuille visée.
- Réordonner les catégories ou déplacer des lignes ne réécrit aucune case.
- Quand une seule valeur est prise parmi plusieurs, c'est la première affichée :
  - n–n vers 1–n, par recopie, collage ou changement de cardinalité ;
  - cocher une ligne en 1–n ;
  - catégories multiples vers catégorie simple.
- Fichier de classeur : valeurs écrites dans l'ordre affiché.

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
| Supprimer une feuille | `DROP TABLE`, avec ses tables de liaison |
| Ajouter une colonne | `ADD COLUMN` (deux pour une période), ou `CREATE TABLE` de liaison |
| Supprimer une colonne | `DROP COLUMN` (deux pour une période), ou `DROP TABLE` de liaison |
| Changer de type entre types à une colonne | `UPDATE` |
| Changer de type vers ou depuis Période | ajouter ou supprimer la deuxième colonne |
| Changer de type vers ou depuis un type à plusieurs valeurs | déplacer les valeurs entre la colonne et la table de liaison |
| Passer de 1–n à n–n | déplacer les valeurs de la colonne vers la table de liaison |
| Passer de n–n à 1–n | garder la première ligne affichée ; annulable ; repasser en n–n ne rend pas les autres (aujourd'hui, elles restent cachées dans la case) |
| Déplacer des lignes | `UPDATE position` des seules lignes situées entre les places quittées et les places prises |
| Migrer de v13 à v14 | un `INSERT … SELECT` par feuille depuis `cells` |

## Limites

- 2 000 colonnes SQL par table : limite par défaut de SQLite, réglable à la compilation jusqu'à 32 767. Une période compte pour 2 ; une colonne à plusieurs valeurs ou une formule, pour 0.
- `DROP COLUMN` réécrit toute la table : 0,09 s à 100 000 lignes, deux fois pour une période.

## Niveau 2 : points à résoudre

- **Formules :** les traduire en SQL, ou matérialiser leurs valeurs.
- **Tri identique à Dart :**
  - SQLite compare en binaire, Dart compare les textes en minuscules.
  - Le worker web `drift_worker.js` est téléchargé déjà compilé (`app/tool/web_storage.dart`) : pas de collation sur mesure.
  - Solution envisagée : stocker une clé de tri normalisée.
- **Tri par une case à cocher :** une case vide sur une ligne non vide se trie comme décochée.
- **Tri par une référence n–n :** jointure sur la position des lignes de la feuille visée.
- **Tri par des catégories :** leur ordre est dans le JSON de la colonne. Une table `categories(column_id, id, name, position)` le rendrait accessible en SQL.
- **Calendrier et chronologie :** chevauchement de périodes avec `start <= :fin AND end >= :debut` et un index sur `start`. Une période avec heure qui finit à 00:00 n'occupe pas le jour qui commence alors.
- **Filtres :** une ligne entièrement vide est masquée dès qu'un filtre est actif.
- **Reste à traiter :** pages observées en direct, totaux, groupes, sélection, recherche, vues kanban, calendrier et chronologie.
