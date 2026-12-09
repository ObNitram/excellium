/// A browser may delete the data of a site to make room on the disk, unless
/// the site was granted persistent storage. The desktop keeps its files.
library;

export 'persistent_storage_native.dart'
    if (dart.library.js_interop) 'persistent_storage_web.dart';
