/// A workbook is open in a single place at a time: one tab of a browser, one
/// window of the desktop application. The history of each place only knows its
/// own changes: undoing in one would write old values back over the changes of
/// the other, or fail on what the other deleted. Another workbook, under
/// another name, opens freely.
library;

export 'workbook_lock_native.dart'
    if (dart.library.js_interop) 'workbook_lock_web.dart';
