import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_storage_drift/excellium_storage_drift.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// As created for the first users.
const _schemaV1 = '''
CREATE TABLE sheets (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, position INTEGER NOT NULL);
CREATE TABLE columns (id TEXT NOT NULL PRIMARY KEY, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL);
CREATE TABLE rows (id TEXT NOT NULL PRIMARY KEY, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL);
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Budget', 'number', 0, 150.0, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"number","v":1234.5}');
PRAGMA user_version = 1;
''';

/// Before formulas and calc cells.
const _schemaV2 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Statut', 'singleCategory', 0, 150.0, NULL, '{"bold":true}', '["À faire","Terminé"]');
INSERT INTO rows VALUES ('r1', 's1', 0, 44.0);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"category","v":["Terminé"]}');
INSERT INTO views VALUES ('v1', 's1', 'Terminées', 0, '{"layout":"kanban","key":"c1","sort":null,"filters":{},"hidden":[]}');
PRAGMA user_version = 2;
''';

/// Before the conversations with the assistant.
const _schemaV3 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Budget', 'number', 0, 150.0, NULL, NULL, NULL, NULL, '=Somme(Budget)', '{"1":"x"}');
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"number","v":1234.5}');
PRAGMA user_version = 3;
''';

/// Before every category had to be among those of its column: "Bloqué",
/// "Terminé" and all the tags are only in cells.
const _schemaV4 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Statut', 'singleCategory', 0, 150.0, NULL, NULL, '["À faire"]', NULL, NULL, NULL);
INSERT INTO columns VALUES ('c2', 's1', 'Étiquettes', 'multiCategory', 1, 150.0, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('c3', 's1', 'Nom', 'text', 2, 150.0, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r2', 's1', 1, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO cells VALUES ('r2', 'c1', '{"t":"category","v":["Terminé"]}');
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"category","v":["Bloqué"]}');
INSERT INTO cells VALUES ('r1', 'c2', '{"t":"category","v":["Design","Urgent"]}');
INSERT INTO cells VALUES ('r2', 'c2', '{"t":"category","v":["Urgent","Client"]}');
INSERT INTO cells VALUES ('r1', 'c3', '{"t":"text","v":"Maquette"}');
INSERT INTO assistant_conversations VALUES ('a', 'Titre', 0, 'modele', '[]', '[]');
PRAGMA user_version = 4;
''';

/// Before the choice of the assistant was kept.
const _schemaV5 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Budget', 'number', 0, 150.0, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"number","v":1234.5}');
INSERT INTO assistant_conversations VALUES ('a', 'Titre', 0, 'modele', '[]', '[]');
PRAGMA user_version = 5;
''';

/// Before the unit of the Quantity columns was kept.
const _schemaV6 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Trajets', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Distance', 'number', 0, 150.0, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"number","v":3.5}');
INSERT INTO assistant_choice VALUES (0, 'claude-opus-5-5', 'high');
PRAGMA user_version = 6;
''';

/// Before the index on the rows of each sheet.
const _schemaV7 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, quantity_unit TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Tâche', 'text', 0, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO rows VALUES ('r2', 's1', 1, NULL);
INSERT INTO cells VALUES ('r2', 'c1', '{"t":"text","v":"Maquette"}');
PRAGMA user_version = 7;
''';

/// Before the colors of the pills.
const _schemaV9 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, quantity_unit TEXT NULL, constraints TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE INDEX rows_by_sheet ON rows (sheet_id, position);
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Tâche', 'text', 0, 150.0, NULL, NULL, '["À faire"]', NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"text","v":"Maquette"}');
PRAGMA user_version = 9;
''';

/// Before the default view of each sheet.
const _schemaV10 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, quantity_unit TEXT NULL, constraints TEXT NULL, pill_colors TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE INDEX rows_by_sheet ON rows (sheet_id, position);
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Statut', 'singleCategory', 0, 150.0, NULL, NULL, '["À faire"]', NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO views VALUES ('v1', 's1', 'Par étape', 0, '{"layout":"kanban","key":"c1","sort":null,"filters":{},"hidden":[]}');
INSERT INTO views VALUES ('v2', 's1', 'Agenda', 1, '{"layout":"calendar","key":null,"sort":null,"filters":{},"hidden":[]}');
PRAGMA user_version = 10;
''';

/// Before categories had an identifier: cells and pill colors cite their name.
const _schemaV11 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, quantity_unit TEXT NULL, constraints TEXT NULL, pill_colors TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE INDEX rows_by_sheet ON rows (sheet_id, position);
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)), PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Statut', 'singleCategory', 0, 150.0, NULL, NULL, '["À faire","Terminé"]', NULL, NULL, NULL, NULL, NULL, '{"Terminé":4291422927}');
INSERT INTO columns VALUES ('c2', 's1', 'Note', 'text', 1, 150.0, NULL, NULL, 'pas du JSON', NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, NULL);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"category","v":["Terminé"]}');
PRAGMA user_version = 11;
''';

/// Before the cells and their styles were stored by their key: SQLite kept an
/// index of it beside each table.
const _schemaV12 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, quantity_unit TEXT NULL, constraints TEXT NULL, pill_colors TEXT NULL, PRIMARY KEY (id));
CREATE TABLE rows (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE INDEX rows_by_sheet ON rows (sheet_id, position);
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES rows (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id));
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)), PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO columns VALUES ('c1', 's1', 'Tâche', 'text', 0, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('c2', 's1', 'Statut', 'singleCategory', 1, 150.0, NULL, NULL, '[{"id":"a1","name":"À faire"}]', NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO rows VALUES ('r1', 's1', 0, 44.0);
INSERT INTO rows VALUES ('r2', 's1', 1, NULL);
INSERT INTO cells VALUES ('r1', 'c1', '{"t":"text","v":"Maquette"}');
INSERT INTO cells VALUES ('r1', 'c2', '{"t":"category","v":["a1"]}');
INSERT INTO cells VALUES ('r2', 'c1', '{"t":"text","v":"Recette"}');
INSERT INTO cell_styles VALUES ('r2', 'c1', '{"bold":true}');
PRAGMA user_version = 12;
''';

/// Before each sheet had its table: every cell of the workbook was a row of
/// the `cells` table. The values of `r1` fit the type of their column, those
/// of `r2` do not, or cannot be read.
const _schemaV13 = '''
CREATE TABLE sheets (id TEXT NOT NULL, name TEXT NOT NULL, position INTEGER NOT NULL, PRIMARY KEY (id));
CREATE TABLE columns (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, type TEXT NOT NULL, position INTEGER NOT NULL, width REAL NOT NULL, reference TEXT NULL, style TEXT NULL, options TEXT NULL, formula TEXT NULL, group_calc TEXT NULL, calc_cells TEXT NULL, quantity_unit TEXT NULL, constraints TEXT NULL, pill_colors TEXT NULL, PRIMARY KEY (id));
CREATE TABLE "rows" (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, position INTEGER NOT NULL, height REAL NULL, PRIMARY KEY (id));
CREATE INDEX rows_by_sheet ON "rows" (sheet_id, position);
CREATE TABLE cells (row_id TEXT NOT NULL REFERENCES "rows" (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, value TEXT NOT NULL, PRIMARY KEY (row_id, column_id)) WITHOUT ROWID;
CREATE TABLE cell_styles (row_id TEXT NOT NULL REFERENCES "rows" (id) ON DELETE CASCADE, column_id TEXT NOT NULL REFERENCES columns (id) ON DELETE CASCADE, style TEXT NOT NULL, PRIMARY KEY (row_id, column_id)) WITHOUT ROWID;
CREATE TABLE views (id TEXT NOT NULL, sheet_id TEXT NOT NULL REFERENCES sheets (id) ON DELETE CASCADE, name TEXT NOT NULL, position INTEGER NOT NULL, spec TEXT NOT NULL, is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)), PRIMARY KEY (id));
CREATE TABLE assistant_conversations (id TEXT NOT NULL, title TEXT NOT NULL, last_message_at INTEGER NOT NULL, model_id TEXT NOT NULL, transcript TEXT NOT NULL, model_memory TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE assistant_choice (id INTEGER NOT NULL, model_id TEXT NOT NULL, effort TEXT NULL, PRIMARY KEY (id));
INSERT INTO sheets VALUES ('s1', 'Tâches', 0);
INSERT INTO sheets VALUES ('s2', 'Clients', 1);
INSERT INTO columns VALUES ('title', 's1', 'Titre', 'text', 0, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('budget', 's1', 'Budget', 'number', 1, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('progress', 's1', 'Avancement', 'percent', 2, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('due', 's1', 'Échéance', 'date', 3, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('period', 's1', 'Période', 'event', 4, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('length', 's1', 'Durée', 'duration', 5, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('done', 's1', 'Fait', 'boolean', 6, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('status', 's1', 'Statut', 'singleCategory', 7, 150.0, NULL, NULL, '[{"id":"a1","name":"À faire"},{"id":"a2","name":"Fait"}]', NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('tags', 's1', 'Étiquettes', 'multiCategory', 8, 150.0, NULL, NULL, '[{"id":"t2","name":"Urgent"},{"id":"t1","name":"Client"}]', NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('client', 's1', 'Client', 'reference', 9, 150.0, '{"target":"s2","cardinality":"one","search":[]}', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('contacts', 's1', 'Contacts', 'reference', 10, 150.0, '{"target":"s2","cardinality":"many","search":[]}', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('calc', 's1', 'Calcul', 'formula', 11, 150.0, NULL, NULL, NULL, 'Budget * 2', NULL, NULL, NULL, NULL, NULL);
INSERT INTO columns VALUES ('name', 's2', 'Nom', 'text', 0, 150.0, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
INSERT INTO "rows" VALUES ('r1', 's1', 0, 44.0);
INSERT INTO "rows" VALUES ('r2', 's1', 1, NULL);
INSERT INTO "rows" VALUES ('r3', 's1', 2, NULL);
INSERT INTO "rows" VALUES ('k1', 's2', 0, NULL);
INSERT INTO "rows" VALUES ('k2', 's2', 1, NULL);
INSERT INTO "rows" VALUES ('k3', 's2', 2, NULL);
INSERT INTO cells VALUES ('r1', 'title', '{"t":"text","v":"Maquette « accueil »"}');
INSERT INTO cells VALUES ('r1', 'budget', '{"t":"number","v":0.30000000000000004}');
INSERT INTO cells VALUES ('r1', 'progress', '{"t":"number","v":12}');
INSERT INTO cells VALUES ('r1', 'due', '{"t":"date","v":"2026-12-11"}');
INSERT INTO cells VALUES ('r1', 'period', '{"t":"event","v":"2026-12-03T09:00/2026-12-03T11:30"}');
INSERT INTO cells VALUES ('r1', 'length', '{"t":"duration","v":5400000000}');
INSERT INTO cells VALUES ('r1', 'done', '{"t":"bool","v":true}');
INSERT INTO cells VALUES ('r1', 'status', '{"t":"category","v":["a2"]}');
INSERT INTO cells VALUES ('r1', 'tags', '{"t":"category","v":["t2","t1","t2"]}');
INSERT INTO cells VALUES ('r1', 'client', '{"t":"reference","v":["k2"]}');
INSERT INTO cells VALUES ('r1', 'contacts', '{"t":"reference","v":["k3","k1"]}');
INSERT INTO cells VALUES ('r2', 'title', '{"t":"number","v":3.0}');
INSERT INTO cells VALUES ('r2', 'budget', '{"t":"text","v":"abc"}');
INSERT INTO cells VALUES ('r2', 'due', 'pas du JSON');
INSERT INTO cells VALUES ('r2', 'period', '{"t":"event","v":"2026-12-01/2026-12-04"}');
INSERT INTO cells VALUES ('r2', 'done', '{"t":"bool","v":false}');
INSERT INTO cells VALUES ('r2', 'status', '{"t":"category","v":["a1","a2"]}');
INSERT INTO cells VALUES ('r2', 'client', '{"t":"reference","v":["k1","k2"]}');
INSERT INTO cells VALUES ('r2', 'contacts', '{"t":"text","v":"x"}');
INSERT INTO cells VALUES ('r2', 'calc', '{"t":"number","v":7.0}');
INSERT INTO cells VALUES ('r2', 'name', '{"t":"text","v":"ailleurs"}');
INSERT INTO cells VALUES ('k1', 'name', '{"t":"text","v":"Dupont"}');
INSERT INTO cell_styles VALUES ('r3', 'title', '{"bold":true}');
INSERT INTO cell_styles VALUES ('r3', 'budget', 'pas du JSON');
INSERT INTO cell_styles VALUES ('r1', 'contacts', '{"italic":true}');
PRAGMA user_version = 13;
''';

/// A version 8 database that a version 7 build opened: Drift lowered its
/// version without removing the index.
const _schemaV8LoweredTo7 =
    '''
$_schemaV7
CREATE INDEX rows_by_sheet ON "rows" (sheet_id, position);
''';

void main() {
  test('une base en version 8 ramenée à 7 par une version plus ancienne de '
      'l\'application s\'ouvre, et passe à la dernière version', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV8LoweredTo7);
    expect(raw.select('PRAGMA user_version').single.values.single, 7);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    await store.open();

    final sheet = (await store.sheets.getSheets()).single;
    expect(await store.rows.getRows(sheet.id), hasLength(2));
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base ouverte en dernier par une version plus récente de '
      'l\'application est refusée sans être modifiée, aussi depuis un autre '
      'isolate', () async {
    final directory = Directory.systemTemp.createTempSync('newer_database_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/excellium.sqlite');
    sqlite3.open(file.path)
      ..execute(_schemaV8LoweredTo7)
      ..execute('PRAGMA user_version = 15')
      ..close();

    // Like the application, which opens its database in a background isolate.
    final store = DriftStore(NativeDatabase.createInBackground(file));
    await expectLater(
      store.open(),
      throwsA(
        isA<StoreFromNewerVersionException>()
            .having((error) => error.storedVersion, 'storedVersion', 15)
            .having((error) => error.supportedVersion, 'supportedVersion', 14),
      ),
    );
    await store.close();

    final raw = sqlite3.open(file.path);
    addTearDown(raw.close);
    expect(raw.select('PRAGMA user_version').single.values.single, 15);
    expect(raw.select('SELECT id FROM "rows"'), hasLength(2));
  });

  test('une base en version 7 garde l\'ordre de ses lignes, et les lignes '
      'ajoutées vont toujours à la fin', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV7);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final added = await store.rows.addRow(sheet.id);

    expect(added.position, 2);
    expect(
      [for (final row in await store.rows.getRows(sheet.id)) row.id],
      [const RowId('r1'), const RowId('r2'), added.id],
    );
    expect(
      raw.select(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND "
        "tbl_name = 'sheet_s1' AND name = 'sheet_s1_position'",
      ),
      hasLength(1),
    );
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 10 reçoit de quoi garder la vue par défaut de '
      'chaque feuille, sans perdre de vue', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV10);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    var views = await store.views.getViews(sheet.id);
    expect(views.map((view) => view.name), ['Par étape', 'Agenda']);
    expect(views.first.spec.layout, const ViewLayout.kanban(ColumnId('c1')));
    // Until a view is chosen, the sheet opens on the full view, as before.
    expect(views.map((view) => view.isDefault), [false, false]);

    await store.views.setDefaultView(sheet.id, views.last.id);
    views = await store.views.getViews(sheet.id);
    expect(views.map((view) => view.isDefault), [false, true]);
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 13 range chaque feuille dans sa table, chaque '
      'valeur dans la forme de sa colonne, et les autres à part, sans perdre '
      'de données', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV13);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final [tasks, clients] = await store.sheets.getSheets();
    const title = ColumnId('title');
    const budget = ColumnId('budget');
    const period = ColumnId('period');
    const done = ColumnId('done');
    const status = ColumnId('status');
    const tags = ColumnId('tags');
    const client = ColumnId('client');
    const contacts = ColumnId('contacts');
    final [r1, r2, r3] = await store.rows.getRows(tasks.id);
    expect(r1.height, 44);
    expect(r1.cells, {
      title: const TextValue('Maquette « accueil »'),
      budget: const NumberValue(0.1 + 0.2),
      const ColumnId('progress'): const NumberValue(12),
      const ColumnId('due'): DateValue(2026, 12, 11),
      period: EventValue.timed(
        DateTime(2026, 12, 3, 9),
        DateTime(2026, 12, 3, 11, 30),
      ),
      const ColumnId('length'): const DurationValue(
        Duration(hours: 1, minutes: 30),
      ),
      done: const BoolValue(true),
      status: CategoryValue.single('a2'),
      tags: CategoryValue(['t1', 't2']),
      client: ReferenceValue(const [RowId('k2')]),
      contacts: ReferenceValue(const [RowId('k1'), RowId('k3')]),
    });
    expect(r1.styles, {contacts: const CellStyle(italic: true)});
    expect(r2.cells, {
      title: const NumberValue(3),
      budget: const TextValue('abc'),
      period: EventValue.allDay(DateValue(2026, 12, 1), DateValue(2026, 12, 4)),
      done: const BoolValue(false),
      status: CategoryValue(['a1', 'a2']),
      client: ReferenceValue(const [RowId('k1'), RowId('k2')]),
      contacts: const TextValue('x'),
      const ColumnId('calc'): const NumberValue(7),
      const ColumnId('name'): const TextValue('ailleurs'),
    });
    expect(r3.cells, isEmpty);
    expect(r3.styles, {title: const CellStyle(bold: true)});
    expect(
      [for (final row in await store.rows.getRows(clients.id)) row.id],
      const [RowId('k1'), RowId('k2'), RowId('k3')],
    );

    final stored = raw.select(
      'SELECT id, typeof(c_budget) AS budget, c_period_start, c_period_end, '
      'c_done, c_status, c_tags, c_client, stray_cells '
      'FROM sheet_s1 ORDER BY position',
    );
    expect(stored[0], {
      'id': 'r1',
      'budget': 'real',
      'c_period_start': '2026-12-03T09:00',
      'c_period_end': '2026-12-03T11:30',
      'c_done': 1,
      'c_status': 'a2',
      'c_tags': '["t1","t2"]',
      'c_client': 'k2',
      'stray_cells': null,
    });
    expect(stored[1]['c_done'], 0);
    expect(
      (jsonDecode(stored[1]['stray_cells'] as String) as Map).keys,
      unorderedEquals([
        'title',
        'budget',
        'status',
        'client',
        'contacts',
        'calc',
        'name',
      ]),
    );
    expect(
      raw
          .select('SELECT row_id, target_id FROM link_contacts')
          .map((link) => '${link['row_id']} ${link['target_id']}'),
      ['r1 k1', 'r1 k3'],
    );
    expect(
      raw.select(
        "SELECT name FROM sqlite_master WHERE name IN ('rows', 'cells', "
        "'cell_styles', 'rows_by_sheet')",
      ),
      isEmpty,
    );
    expect(raw.select('PRAGMA user_version').single.values.single, 14);

    // The tables keep working.
    await store.rows.setCell(
      r3.id,
      contacts,
      ReferenceValue(const [RowId('k2')]),
    );
    final added = await store.rows.addRow(tasks.id);
    expect(added.position, 3);
    await store.rows.deleteRow(r1.id);
    expect(
      raw
          .select('SELECT row_id, target_id FROM link_contacts')
          .map((link) => '${link['row_id']} ${link['target_id']}'),
      ['r3 k2'],
    );
  });

  test('une base en version 12 garde ses cases, leurs styles et la hauteur '
      'de ses lignes', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV12);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final [title, status] = await store.columns.getColumns(sheet.id);
    final rows = await store.rows.getRows(sheet.id);
    expect(rows.map((row) => row.height), [44, null]);
    expect(rows[0].cells, {
      title.id: const TextValue('Maquette'),
      status.id: CategoryValue.single('a1'),
    });
    expect(rows[1].cells, {title.id: const TextValue('Recette')});
    expect(rows[1].styles, {title.id: const CellStyle(bold: true)});
    expect(status.categories, const [Category(id: 'a1', name: 'À faire')]);
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 11 donne à chaque catégorie son nom pour '
      'identifiant : les cases et les couleurs des puces la citent '
      'toujours', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV11);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final [status, note] = await store.columns.getColumns(sheet.id);
    expect(status.categories, const [
      Category.identifiedByItsName('À faire'),
      Category.identifiedByItsName('Terminé'),
    ]);
    expect(status.pillColors, {'Terminé': 0xFFC9EACF});
    expect(
      (await store.rows.getRows(sheet.id)).single[status.id],
      CategoryValue.single('Terminé'),
    );
    // What could not be read is left as it was.
    expect(note.categories, isEmpty);
    expect(
      raw.select("SELECT options FROM columns WHERE id = 'c2'").single.values,
      ['pas du JSON'],
    );
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 9 reçoit de quoi garder les couleurs des puces, '
      'sans perdre de données', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV9);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final column = (await store.columns.getColumns(sheet.id)).single;
    expect(column.categoryNames, ['À faire']);
    expect(column.pillColors, isEmpty);
    expect(
      (await store.rows.getRows(sheet.id)).single[column.id],
      const TextValue('Maquette'),
    );

    await store.columns.updateColumn(
      column.copyWith(pillColors: {'À faire': 0xFFFFD4CF}),
    );
    expect((await store.columns.getColumns(sheet.id)).single.pillColors, {
      'À faire': 0xFFFFD4CF,
    });
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 6 reçoit de quoi garder l\'unité des colonnes '
      'Quantité, sans perdre de données', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV6);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final column = (await store.columns.getColumns(sheet.id)).single;
    expect(column.quantityUnit, isNull);
    expect(
      (await store.rows.getRows(sheet.id)).single[column.id],
      const NumberValue(3.5),
    );
    expect(
      await store.assistantChoice.getChoice(),
      const AssistantChoice(modelId: 'claude-opus-5-5', effort: 'high'),
    );

    await store.columns.updateColumn(
      column.copyWith(
        type: ColumnType.quantity,
        quantityUnit: QuantityUnit.kilometer,
      ),
    );
    final quantity = (await store.columns.getColumns(sheet.id)).single;
    expect(quantity.type, ColumnType.quantity);
    expect(quantity.quantityUnit, QuantityUnit.kilometer);
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 5 reçoit de quoi garder le choix de '
      'l\'assistant, sans perdre de données', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV5);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final column = (await store.columns.getColumns(sheet.id)).single;
    final row = (await store.rows.getRows(sheet.id)).single;
    expect(row[column.id], const NumberValue(1234.5));
    expect(
      (await store.assistantConversations.getConversations()).single.title,
      'Titre',
    );

    expect(await store.assistantChoice.getChoice(), isNull);
    const choice = AssistantChoice(modelId: 'claude-opus-5-5', effort: 'high');
    await store.assistantChoice.saveChoice(choice);
    expect(await store.assistantChoice.getChoice(), choice);
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 4 déclare sur chaque colonne les catégories que '
      'seules ses cellules portaient, dans l\'ordre des lignes', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV4);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final columns = await store.columns.getColumns(sheet.id);
    expect(columns[0].categoryNames, ['À faire', 'Bloqué', 'Terminé']);
    expect(columns[1].categoryNames, ['Design', 'Urgent', 'Client']);
    expect(columns[2].categoryNames, isEmpty);

    // Nothing else moved.
    final rows = await store.rows.getRows(sheet.id);
    expect(rows[0][columns[0].id], CategoryValue.single('Bloqué'));
    expect(rows[1][columns[0].id], CategoryValue.single('Terminé'));
    expect(rows[0][columns[1].id], CategoryValue(['Design', 'Urgent']));
    expect(rows[0][columns[2].id], const TextValue('Maquette'));
    expect(
      (await store.assistantConversations.getConversations()).single.title,
      'Titre',
    );
    expect(raw.select('PRAGMA user_version').single.values.single, 14);
  });

  test('une base en version 3 reçoit de quoi garder les conversations, sans '
      'perdre de données', () async {
    final raw = sqlite3.openInMemory()..execute(_schemaV3);
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);

    final sheet = (await store.sheets.getSheets()).single;
    final column = (await store.columns.getColumns(sheet.id)).single;
    final row = (await store.rows.getRows(sheet.id)).single;
    expect(sheet.name, 'Tâches');
    expect(column.groupCalc, '=Somme(Budget)');
    expect(column.calcCells, {1: 'x'});
    expect(row[column.id], const NumberValue(1234.5));

    expect(await store.assistantConversations.getConversations(), isEmpty);
    final conversation = SavedAssistantConversation(
      summary: AssistantConversationSummary(
        id: const AssistantConversationId('a'),
        title: 'Première demande',
        lastMessageAt: DateTime(2026, 12, 2, 10, 30),
        modelId: 'claude-opus-5-5',
      ),
      transcript: '[{"user":"Première demande"}]',
      modelMemory: '[]',
    );
    await store.assistantConversations.saveConversation(conversation);
    expect(
      await store.assistantConversations.getConversation(
        conversation.summary.id,
      ),
      conversation,
    );
  });

  test(
    'une base en version 2 est mise à niveau sans perdre de données',
    () async {
      final raw = sqlite3.openInMemory()..execute(_schemaV2);
      final store = DriftStore(NativeDatabase.opened(raw));
      addTearDown(store.close);

      final sheet = (await store.sheets.getSheets()).single;
      final column = (await store.columns.getColumns(sheet.id)).single;
      final row = (await store.rows.getRows(sheet.id)).single;
      final view = (await store.views.getViews(sheet.id)).single;

      expect(column.name, 'Statut');
      expect(column.style, const CellStyle(bold: true));
      expect(column.categoryNames, ['À faire', 'Terminé']);
      expect(row.height, 44);
      expect(row[column.id], CategoryValue.single('Terminé'));
      expect(view.spec.layout, ViewLayout.kanban(column.id));

      expect(column.formula, isEmpty);
      expect(column.groupCalc, isEmpty);
      expect(column.calcCells, isEmpty);
      expect(view.spec.groupBy, isNull);

      await store.columns.updateColumn(
        column.copyWith(
          groupCalc: '=Nombre(Statut)',
          calcCells: const {1: 'x'},
        ),
      );
      final formula = await store.columns.addColumn(
        sheet.id,
        type: ColumnType.formula,
      );
      await store.columns.updateColumn(formula.copyWith(formula: 'A + 1'));
      await store.views.createView(
        sheet.id,
        name: 'Groupée',
        spec: ViewSpec(groupBy: column.id),
      );

      final columns = await store.columns.getColumns(sheet.id);
      expect(columns.first.groupCalc, '=Nombre(Statut)');
      expect(columns.first.calcCells, {1: 'x'});
      expect(columns.last.formula, 'A + 1');
      expect(
        (await store.views.getViews(sheet.id)).last.spec.groupBy,
        column.id,
      );
    },
  );

  test(
    'une base en version 1 est mise à niveau sans perdre de données',
    () async {
      final raw = sqlite3.openInMemory()..execute(_schemaV1);
      final store = DriftStore(NativeDatabase.opened(raw));
      addTearDown(store.close);

      final sheet = (await store.sheets.getSheets()).single;
      final column = (await store.columns.getColumns(sheet.id)).single;
      final row = (await store.rows.getRows(sheet.id)).single;

      expect(sheet.name, 'Tâches');
      expect(column.name, 'Budget');
      expect(column.type, ColumnType.number);
      expect(column.width, 150);
      expect(row[column.id], const NumberValue(1234.5));

      expect(column.style, CellStyle.none);
      expect(column.categoryNames, isEmpty);
      expect(row.height, isNull);
      expect(row.styles, isEmpty);
      expect(await store.views.getViews(sheet.id), isEmpty);
      expect(column.formula, isEmpty);
      expect(column.calcCells, isEmpty);

      await store.columns.updateColumn(
        column.copyWith(style: const CellStyle(bold: true)),
      );
      await store.rows.setCellStyle(
        row.id,
        column.id,
        const CellStyle(italic: true),
      );
      await store.rows.setRowHeight(row.id, 40);
      await store.views.createView(sheet.id, name: 'Vue', spec: ViewSpec.full);

      expect(
        (await store.columns.getColumns(sheet.id)).single.style,
        const CellStyle(bold: true),
      );
      final saved = (await store.rows.getRows(sheet.id)).single;
      expect(saved.height, 40);
      expect(saved.styles, {column.id: const CellStyle(italic: true)});
      expect(await store.views.getViews(sheet.id), hasLength(1));
    },
  );
}
