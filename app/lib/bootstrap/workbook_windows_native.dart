import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../features/workbooks/workbook_windows.dart';

const _workbookArgument = '--classeur=';

/// `null` when the application is started without naming a workbook.
String? requestedWorkbookId(List<String> arguments) => arguments
    .where((argument) => argument.startsWith(_workbookArgument))
    .map((argument) => argument.substring(_workbookArgument.length))
    .where((id) => id.isNotEmpty)
    .firstOrNull;

/// Only a browser shows it, in the address of the tab.
void showWorkbookAddress(String workbookId) {}

final class SystemWorkbookWindows implements WorkbookWindows {
  const SystemWorkbookWindows();

  /// Answered by `linux/runner/my_application.cc`.
  static const _channel = MethodChannel('excellium/window');

  @override
  bool get opensTabs => false;

  /// Another process of the application, which keeps running once this one
  /// ends.
  @override
  Future<bool> open(String workbookId) async {
    await Process.start(Platform.resolvedExecutable, [
      '$_workbookArgument$workbookId',
    ], mode: ProcessStartMode.detached);
    return true;
  }

  @override
  void setTitle(String title) => unawaited(_setTitle(title));

  Future<void> _setTitle(String title) async {
    try {
      await _channel.invokeMethod<void>('setTitle', title);
    } on MissingPluginException {
      // Only the Linux runner answers; elsewhere the window keeps its title.
    }
  }
}
