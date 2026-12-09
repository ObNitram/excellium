import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Asks the browser to keep the workbooks of the site, rather than delete them
/// when the disk runs out of space. Chrome and Edge answer alone, from how the
/// site is used; Firefox asks the user. Whatever the answer, the application
/// opens, and the workbooks are kept as long as the browser allows.
///
/// The Storage API only exists in a secure context (HTTPS or the local
/// machine).
Future<void> askBrowserToKeepWorkbooks() async {
  if (!web.window.isSecureContext) return;
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return;
    await storage.persist().toDart;
  } on Object {
    // A browser without the Storage API: nothing changes.
  }
}
