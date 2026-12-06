import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Returns once this tab holds [workbook], for as long as it stays open. If
/// another tab holds it, [onWaiting] is called, and the lock comes when that
/// tab closes.
///
/// Web Locks only exist in a secure context (HTTPS or the local machine):
/// served otherwise, the workbook opens without a lock rather than not at all.
Future<void> lockWorkbook(
  String workbook, {
  required void Function() onWaiting,
}) async {
  if (!web.window.isSecureContext) return;
  final name = 'excellium-classeur-$workbook';
  if (await _request(name, ifAvailable: true)) return;
  onWaiting();
  await _request(name, ifAvailable: false);
}

/// Without [ifAvailable], waits in the queue of the lock.
Future<bool> _request(String name, {required bool ifAvailable}) {
  final granted = Completer<bool>();
  JSPromise<JSAny?>? hold(web.Lock? lock) {
    granted.complete(lock != null);
    // A promise that never settles keeps the lock until the tab closes.
    return lock == null ? null : Completer<void>().future.toJS;
  }

  web.window.navigator.locks.request(
    name,
    web.LockOptions(ifAvailable: ifAvailable),
    hold.toJS,
  );
  return granted.future;
}
