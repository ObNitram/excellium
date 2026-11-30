/// Cœur métier d'Excellium : modèle, règles, cas d'usage et interfaces de
/// stockage. Aucune dépendance à Flutter ni à une base de données.
library;

export 'src/logic/cell_input.dart';
export 'src/logic/categories.dart';
export 'src/logic/formulas.dart';
export 'src/logic/grouping.dart';
export 'src/logic/references.dart';
export 'src/logic/row_query.dart';
export 'src/logic/style.dart';
export 'src/logic/workbook_file.dart';
export 'src/model/cell_value.dart';
export 'src/model/column.dart';
export 'src/model/ids.dart';
export 'src/model/query.dart';
export 'src/model/row.dart';
export 'src/model/sheet.dart';
export 'src/model/style.dart';
export 'src/model/view.dart';
export 'src/model/workbook_content.dart';
export 'src/ports/formula.dart';
export 'src/ports/store.dart';
export 'src/usecases/undo_history.dart';
export 'src/usecases/workbook_service.dart';
