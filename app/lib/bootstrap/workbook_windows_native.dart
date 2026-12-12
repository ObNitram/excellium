import 'dart:async';
import 'dart:io';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:flutter/services.dart';

import '../features/workbooks/workbook_windows.dart';

const _workbookArgument = '--classeur=';
const _sharingCodeArgument = '--partage=';
const _participantNameArgument = '--nom=';

String? _valueOf(List<String> arguments, String prefix) => arguments
    .where((argument) => argument.startsWith(prefix))
    .map((argument) => argument.substring(prefix.length))
    .where((value) => value.isNotEmpty)
    .firstOrNull;

/// `null` when the application is started without naming a workbook.
String? requestedWorkbookId(List<String> arguments) =>
    _valueOf(arguments, _workbookArgument);

/// The shared workbook the window joins (`--partage=<sharing code>`, and
/// optionally `--nom=<name>`); `null` without one.
SharedWorkbookInvitation? requestedInvitation(List<String> arguments) =>
    switch (roomAndRelayOf(_valueOf(arguments, _sharingCodeArgument) ?? '')) {
      null => null,
      (:final room, :final relay) => (
        room: room,
        participantName: _valueOf(arguments, _participantNameArgument),
        relay: relay,
      ),
    };

/// Only a browser opens an address: on a computer, the others type the
/// sharing code, which names the relay too.
Uri? invitationAddress(String room, Uri relay) => null;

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
  Future<bool> open(
    String workbookId, {
    SharedWorkbookInvitation? invitation,
  }) async {
    await Process.start(Platform.resolvedExecutable, [
      '$_workbookArgument$workbookId',
      if (invitation != null) ...[
        '$_sharingCodeArgument${sharingCode(invitation.room, invitation.relay)}',
        if (invitation.participantName case final name?)
          '$_participantNameArgument$name',
      ],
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
