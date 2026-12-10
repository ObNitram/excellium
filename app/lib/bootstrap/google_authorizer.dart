/// The desktop application sends the user to their browser and waits for the
/// answer of Google on the computer itself; in a browser, Google opens its own
/// window over the tab.
library;

export 'google_authorizer_native.dart'
    if (dart.library.js_interop) 'google_authorizer_web.dart';
