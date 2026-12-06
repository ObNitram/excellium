import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Returns once this process holds [workbook], for as long as it runs. If
/// another window holds it, [onWaiting] is called, and the lock comes when
/// that window closes.
Future<void> lockWorkbook(
  String workbook, {
  required void Function() onWaiting,
}) async {
  final directory = await getApplicationSupportDirectory();
  await directory.create(recursive: true);
  await lockFile(
    File('${directory.path}/$workbook.lock'),
    onWaiting: onWaiting,
  );
}

/// Kept open, and so locked, until the process ends.
final List<RandomAccessFile> _heldLocks = [];

/// The lock of the file is held by one process at a time, and released by the
/// system when it ends, even abruptly.
@visibleForTesting
Future<void> lockFile(
  File file, {
  required void Function() onWaiting,
  Duration retryEvery = const Duration(seconds: 1),
}) async {
  final opened = await file.open(mode: FileMode.append);
  var waiting = false;
  while (true) {
    try {
      await opened.lock(FileLock.exclusive);
      _heldLocks.add(opened);
      return;
    } on FileSystemException {
      if (!waiting) {
        waiting = true;
        onWaiting();
      }
      await Future<void>.delayed(retryEvery);
    }
  }
}
