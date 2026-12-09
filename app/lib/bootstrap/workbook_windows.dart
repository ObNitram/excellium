/// A workbook per window of the desktop application, each its own process,
/// named on its command line (`--classeur=<id>`); a workbook per tab of a
/// browser, named in its address (`?classeur=<id>`).
library;

export 'workbook_windows_native.dart'
    if (dart.library.js_interop) 'workbook_windows_web.dart';
