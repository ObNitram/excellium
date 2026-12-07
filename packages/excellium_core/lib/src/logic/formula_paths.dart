import '../model/column.dart';
import '../model/ids.dart';
import '../model/sheet.dart';
import '../ports/formula.dart';
import 'formulas.dart';

/// The column a formula cites as [name]: by its name, whatever its case and
/// accents, or else by its letter.
ColumnDef? columnCitedAs(String name, List<ColumnDef> columns) {
  final key = normalizeFormulaName(name);
  for (final column in columns) {
    if (column.name.trim().isNotEmpty &&
        normalizeFormulaName(column.name) == key) {
      return column;
    }
  }
  for (final column in columns) {
    if (normalizeFormulaName(column.letter) == key) return column;
  }
  return null;
}

Sheet? sheetCitedAs(String name, List<Sheet> sheets) {
  final key = normalizeFormulaName(name);
  for (final sheet in sheets) {
    if (normalizeFormulaName(sheet.name) == key) return sheet;
  }
  return null;
}

/// What one name of a formula path designates, or two for a
/// [FormulaLinkingSheetStep] that names its Reference column.
sealed class FormulaPathStep {
  const FormulaPathStep();

  int get nameCount;
}

/// A column of the sheet reached so far. Unless it ends the path, it is a
/// Reference column, which leads to its linked sheet.
final class FormulaColumnStep extends FormulaPathStep {
  const FormulaColumnStep(this.column);

  final ColumnDef column;

  @override
  int get nameCount => 1;
}

/// The rows of [sheet] that point to the rows reached so far, through its
/// Reference column [via]. The path names [via] right after the sheet when
/// [namesVia] (`Tâches.Relecteur.Budget`); it may leave it out when the sheet
/// has no other Reference column to the sheet reached (`Tâches.Budget`).
final class FormulaLinkingSheetStep extends FormulaPathStep {
  const FormulaLinkingSheetStep(this.sheet, this.via, {required this.namesVia});

  final Sheet sheet;
  final ColumnDef via;
  final bool namesVia;

  @override
  int get nameCount => namesVia ? 2 : 1;
}

/// The [steps] are those read before the [error], if any.
typedef FormulaPathResolution = ({
  List<FormulaPathStep> steps,
  FormulaError? error,
});

/// Reads [path] from the sheet [from]. Each name is a column of the sheet
/// reached so far, which, unless it ends the path, must be a Reference column
/// linked to a sheet; or else a sheet whose Reference columns point to the
/// sheet reached. A column wins over a sheet of the same name.
FormulaPathResolution resolveFormulaPath(
  List<String> path, {
  required SheetId from,
  required List<Sheet> sheets,
  required List<ColumnDef> Function(SheetId sheetId) columnsOf,
}) {
  final steps = <FormulaPathStep>[];
  FormulaPathResolution failed(FormulaErrorCode code, String detail) =>
      (steps: steps, error: FormulaError(code, detail));
  var reached = from;
  var index = 0;
  while (index < path.length) {
    final name = path[index];
    final isLast = index == path.length - 1;
    final column = columnCitedAs(name, columnsOf(reached));
    if (column != null) {
      steps.add(FormulaColumnStep(column));
      if (isLast) break;
      final target = column.type == ColumnType.reference
          ? column.reference?.targetSheetId
          : null;
      if (target == null) {
        return failed(FormulaErrorCode.notAReference, column.label);
      }
      reached = target;
      index++;
      continue;
    }
    final sheet = sheetCitedAs(name, sheets);
    if (sheet == null) {
      return failed(
        index == 0
            ? FormulaErrorCode.unknownColumn
            : FormulaErrorCode.unknownLinkedColumn,
        name,
      );
    }
    final pointing = [
      for (final candidate in columnsOf(sheet.id))
        if (candidate.type == ColumnType.reference &&
            candidate.reference?.targetSheetId == reached)
          candidate,
    ];
    final named = isLast ? null : columnCitedAs(path[index + 1], pointing);
    final ColumnDef via;
    if (named != null) {
      via = named;
    } else if (pointing.length == 1) {
      via = pointing.single;
    } else {
      return failed(
        pointing.isEmpty
            ? FormulaErrorCode.sheetNotLinked
            : FormulaErrorCode.ambiguousLink,
        sheet.name,
      );
    }
    final step = FormulaLinkingSheetStep(sheet, via, namesVia: named != null);
    steps.add(step);
    index += step.nameCount;
    reached = sheet.id;
  }
  return (steps: steps, error: null);
}

/// The columns a formula of the sheet [from] may write after [path] and a
/// dot: those of the sheet the path reaches; after a sheet that points to
/// the one reached through several Reference columns, those columns, one of
/// which must come next (`Tâches.Relecteur`). `null` when [path] leads to no
/// sheet.
List<ColumnDef>? columnsAfterFormulaPath(
  List<String> path, {
  required SheetId from,
  required List<Sheet> sheets,
  required List<ColumnDef> Function(SheetId sheetId) columnsOf,
}) {
  final (:steps, :error) = resolveFormulaPath(
    path,
    from: from,
    sheets: sheets,
    columnsOf: columnsOf,
  );
  var reached = from;
  for (final step in steps) {
    switch (step) {
      case FormulaColumnStep(:final column):
        final target = column.type == ColumnType.reference
            ? column.reference?.targetSheetId
            : null;
        if (target == null) return null;
        reached = target;
      case FormulaLinkingSheetStep(:final sheet):
        reached = sheet.id;
    }
  }
  if (error == null) return columnsOf(reached);
  final namesRead = steps.fold(0, (count, step) => count + step.nameCount);
  if (error.code != FormulaErrorCode.ambiguousLink ||
      namesRead != path.length - 1) {
    return null;
  }
  return [
    for (final column in columnsOf(sheetCitedAs(path.last, sheets)!.id))
      if (column.type == ColumnType.reference &&
          column.reference?.targetSheetId == reached)
        column,
  ];
}

/// [source], a formula of the sheet [from], with each name that designates
/// [renamedColumn] or [renamedSheet] written [newName]: `Responsable.Salaire`
/// becomes `Responsable.[Salaire brut]` once the column of the linked sheet is
/// renamed. The names are read as they were before the change; a column cited
/// by its letter keeps it.
String formulaWithNewName(
  FormulaEngine engine,
  String source, {
  required SheetId from,
  required List<Sheet> sheets,
  required List<ColumnDef> Function(SheetId sheetId) columnsOf,
  ColumnDef? renamedColumn,
  Sheet? renamedSheet,
  required String newName,
}) => engine.renamePaths(source, (path) {
  final (:steps, error: _) = resolveFormulaPath(
    path,
    from: from,
    sheets: sheets,
    columnsOf: columnsOf,
  );
  final renamed = [...path];
  var changed = false;
  void rename(int index, String oldName) {
    if (normalizeFormulaName(path[index]) != normalizeFormulaName(oldName)) {
      return;
    }
    renamed[index] = newName;
    changed = true;
  }

  var index = 0;
  for (final step in steps) {
    switch (step) {
      case FormulaColumnStep(:final column):
        if (column.id == renamedColumn?.id) rename(index, column.name);
      case FormulaLinkingSheetStep(:final sheet, :final via, :final namesVia):
        if (sheet.id == renamedSheet?.id) rename(index, sheet.name);
        if (namesVia && via.id == renamedColumn?.id) {
          rename(index + 1, via.name);
        }
    }
    index += step.nameCount;
  }
  return changed ? renamed : null;
});
