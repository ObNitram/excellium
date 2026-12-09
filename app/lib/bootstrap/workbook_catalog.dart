/// The list of the workbooks, shared by every tab or window: a file beside the
/// databases on the desktop, the local storage of the site in a browser.
library;

export 'workbook_catalog_native.dart'
    if (dart.library.js_interop) 'workbook_catalog_web.dart';
