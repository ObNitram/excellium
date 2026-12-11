import 'dart:async';
import 'dart:io';

import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:flutter/services.dart';

import '../features/workbooks/workbook_windows.dart';

const _workbookArgument = '--classeur=';
const _roomArgument = '--partage=';
const _participantNameArgument = '--nom=';
const _relayArgument = '--relais=';

String? _valueOf(List<String> arguments, String prefix) => arguments
    .where((argument) => argument.startsWith(prefix))
    .map((argument) => argument.substring(prefix.length))
    .where((value) => value.isNotEmpty)
    .firstOrNull;

/// `null` when the application is started without naming a workbook.
String? requestedWorkbookId(List<String> arguments) =>
    _valueOf(arguments, _workbookArgument);

/// The shared workbook the window joins (`--partage=<code>`, and optionally
/// `--relais=<address>` and `--nom=<name>`); `null` without one.
SharedWorkbookInvitation? requestedInvitation(List<String> arguments) =>
    switch (_valueOf(arguments, _roomArgument)) {
      null => null,
      final room => (
        room: room,
        participantName: _valueOf(arguments, _participantNameArgument),
        relay: relayAddressFrom(_valueOf(arguments, _relayArgument) ?? ''),
      ),
    };

/// Only a browser opens an address: on a computer, the others type the code
/// of the room and the address of the relay.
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
        '$_roomArgument${invitation.room}',
        if (invitation.relay case final relay?) '$_relayArgument$relay',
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
