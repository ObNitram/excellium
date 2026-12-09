import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../features/workbooks/workbook_storage.dart';

/// Returns once this process holds [workbook]. If another window holds it,
/// [onWaiting] is called, and the lock comes when that window closes.
Future<WorkbookLock> lockWorkbook(
  String workbook, {
  required void Function() onWaiting,
}) async => lockFile(await _lockFileOf(workbook), onWaiting: onWaiting);

/// `null` if another window holds it.
Future<WorkbookLock?> tryLockWorkbook(String workbook) async =>
    tryLockFile(await _lockFileOf(workbook));

/// Among [workbooks], those another window holds.
Future<Set<String>> workbooksOpenElsewhere(Iterable<String> workbooks) async {
  final openElsewhere = <String>{};
  for (final workbook in workbooks) {
    if (await isLockedElsewhere(await _lockFileOf(workbook))) {
      openElsewhere.add(workbook);
    }
  }
  return openElsewhere;
}

/// Once the workbook is deleted, under its lock. Unix lets a file open in this
/// process be deleted; Windows does not, and the file stays.
Future<void> deleteWorkbookLock(String workbook) async {
  try {
    await (await _lockFileOf(workbook)).delete();
  } on FileSystemException {
    // Already gone, or still open: it only takes a few bytes.
  }
}

Future<File> _lockFileOf(String workbook) async {
  final directory = await getApplicationSupportDirectory();
  await directory.create(recursive: true);
  return File('${directory.path}/$workbook.lock');
}

/// The locks of the system belong to a process, and closing any file of this
/// process open on a lock file releases them all: a lock file held here is
/// never opened a second time, not even to look at it. By absolute path.
final Map<String, RandomAccessFile> _heldHere = {};

final class _FileLock implements WorkbookLock {
  _FileLock(this._path, this._opened);

  final String _path;
  final RandomAccessFile _opened;

  @override
  Future<void> release() async {
    if (_heldHere[_path] != _opened) return;
    _heldHere.remove(_path);
    await _opened.close();
  }
}

/// The lock of the file is held by one process at a time, and released by the
/// system when it ends, even abruptly.
@visibleForTesting
Future<WorkbookLock> lockFile(
  File file, {
  required void Function() onWaiting,
  Duration retryEvery = const Duration(seconds: 1),
}) async {
  var waiting = false;
  while (true) {
    if (await tryLockFile(file) case final lock?) return lock;
    if (!waiting) {
      waiting = true;
      onWaiting();
    }
    await Future<void>.delayed(retryEvery);
  }
}

/// `null` if another process, or this one, holds it.
@visibleForTesting
Future<WorkbookLock?> tryLockFile(File file) async {
  final path = file.absolute.path;
  if (_heldHere.containsKey(path)) return null;
  final opened = await file.open(mode: FileMode.append);
  try {
    await opened.lock(FileLock.exclusive);
  } on FileSystemException {
    await opened.close();
    return null;
  }
  _heldHere[path] = opened;
  return _FileLock(path, opened);
}

/// Without taking the lock: a file locked by this process is not locked
/// elsewhere.
@visibleForTesting
Future<bool> isLockedElsewhere(File file) async {
  if (_heldHere.containsKey(file.absolute.path)) return false;
  if (!await file.exists()) return false;
  final opened = await file.open(mode: FileMode.append);
  try {
    await opened.lock(FileLock.exclusive);
    await opened.unlock();
    return false;
  } on FileSystemException {
    return true;
  } finally {
    await opened.close();
  }
}
