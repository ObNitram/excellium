import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';

/// Along with `storage.dart`, this is the only place that knows a concrete
/// engine. To replace it, or to give it other functions, change this function;
/// the rest of the application only sees the [FormulaEngine] interface.
FormulaEngine createFormulaEngine() => ExcelliumFormulaEngine();
