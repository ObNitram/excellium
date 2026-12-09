import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../features/workbooks/workbook_storage.dart';

/// Returns once this tab holds [workbook]. If another tab holds it,
/// [onWaiting] is called, and the lock comes when that tab closes.
///
/// Web Locks only exist in a secure context (HTTPS or the local machine):
/// served otherwise, every workbook opens without a lock rather than not at
/// all.
Future<WorkbookLock> lockWorkbook(
  String workbook, {
  required void Function() onWaiting,
}) async {
  if (!web.window.isSecureContext) return const _NoLock();
  final name = _lockName(workbook);
  if (await _request(name, ifAvailable: true) case final lock?) return lock;
  onWaiting();
  return (await _request(name, ifAvailable: false))!;
}

/// `null` if another tab holds it.
Future<WorkbookLock?> tryLockWorkbook(String workbook) async {
  if (!web.window.isSecureContext) return const _NoLock();
  return _request(_lockName(workbook), ifAvailable: true);
}

/// Among [workbooks], those another tab holds.
Future<Set<String>> workbooksOpenElsewhere(Iterable<String> workbooks) async {
  if (!web.window.isSecureContext) return {};
  final snapshot = await web.window.navigator.locks.query().toDart;
  final held = {for (final lock in snapshot.held.toDart) lock.name};
  return {
    for (final workbook in workbooks)
      if (held.contains(_lockName(workbook)) &&
          !_heldHere.contains(_lockName(workbook)))
        workbook,
  };
}

/// A Web Lock leaves nothing behind.
Future<void> deleteWorkbookLock(String workbook) async {}

String _lockName(String workbook) => 'excellium-classeur-$workbook';

final Set<String> _heldHere = {};

final class _WebLock implements WorkbookLock {
  _WebLock(this._name, this._held);

  final String _name;
  final Completer<void> _held;

  @override
  Future<void> release() async {
    _heldHere.remove(_name);
    if (!_held.isCompleted) _held.complete();
  }
}

final class _NoLock implements WorkbookLock {
  const _NoLock();

  @override
  Future<void> release() async {}
}

/// Without [ifAvailable], waits in the queue of the lock.
Future<_WebLock?> _request(String name, {required bool ifAvailable}) {
  final granted = Completer<_WebLock?>();
  JSPromise<JSAny?>? hold(web.Lock? lock) {
    if (lock == null) {
      granted.complete(null);
      return null;
    }
    final held = Completer<void>();
    _heldHere.add(name);
    granted.complete(_WebLock(name, held));
    // The lock is kept until this promise settles: at release, or when the
    // tab closes.
    return held.future.toJS;
  }

  web.window.navigator.locks.request(
    name,
    web.LockOptions(ifAvailable: ifAvailable),
    hold.toJS,
  );
  return granted.future;
}
