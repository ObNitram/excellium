/// A workbook is open in a single place at a time: one tab of a browser, one
/// window of the desktop application. Two places writing to the same database
/// would undo each other's changes, since undoing puts back a copy of the
/// whole workbook. Another workbook, under another name, opens freely.
library;

export 'workbook_lock_native.dart'
    if (dart.library.js_interop) 'workbook_lock_web.dart';
