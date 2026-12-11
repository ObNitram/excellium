import 'dart:js_interop';

/// A setting of the run, such as `rows`, from the address of the page.
String? benchmarkSetting(String name) => Uri.base.queryParameters[name];

@JS('navigator.storage.estimate')
external JSPromise<_StorageEstimate> _estimateStorage();

extension type _StorageEstimate._(JSObject _) implements JSObject {
  external double? get usage;
}

/// What the site stores: the browser profile is new for each run, so this is
/// the database, give or take the files the page caches.
Future<int?> databaseSizeInBytes(String workbookId) async {
  final estimate = await _estimateStorage().toDart;
  return estimate.usage?.round();
}

/// `gc()`, which Chrome exposes with `--js-flags=--expose-gc`.
@JS('gc')
external JSFunction? get _garbageCollector;

/// Chrome only, precise with `--enable-precise-memory-info`.
@JS('performance.memory')
external _MemoryInformation? get _memoryInformation;

extension type _MemoryInformation._(JSObject _) implements JSObject {
  external double get usedJSHeapSize;
}

/// The JavaScript heap once its garbage is collected.
Future<int?> memoryInBytes() async {
  _garbageCollector?.callAsFunction();
  return _memoryInformation?.usedJSHeapSize.round();
}
