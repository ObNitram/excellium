import 'package:web/web.dart' as web;

import '../features/workbooks/workbook_windows.dart';

const _workbookParameter = 'classeur';
const _roomParameter = 'partage';
const _participantNameParameter = 'nom';

String? _parameter(String name) => switch (Uri.base.queryParameters[name]) {
  null || '' => null,
  final value => value,
};

/// `null` when the address of the tab names no workbook.
String? requestedWorkbookId(List<String> arguments) =>
    _parameter(_workbookParameter);

/// The shared workbook the tab joins (`?partage=<code>`, and optionally
/// `&nom=<name>`): the address someone sharing a workbook gives the others.
/// `null` without one.
SharedWorkbookInvitation? requestedInvitation(List<String> arguments) =>
    switch (_parameter(_roomParameter)) {
      null => null,
      final room => (
        room: room,
        participantName: _parameter(_participantNameParameter),
      ),
    };

/// The address that invites someone into the room [room], in a browser.
Uri? invitationAddress(String room) =>
    Uri.base.replace(queryParameters: {_roomParameter: room}, fragment: '');

/// Puts the workbook in the address of the tab, without reloading it: a reload
/// or a bookmark comes back to it.
void showWorkbookAddress(String workbookId) {
  if (Uri.base.queryParameters[_workbookParameter] == workbookId) return;
  web.window.history.replaceState(null, '', _addressOf(workbookId).toString());
}

Uri _addressOf(String workbookId, {SharedWorkbookInvitation? invitation}) =>
    Uri.base.replace(
      queryParameters: {
        ...Uri.base.queryParameters,
        _workbookParameter: workbookId,
        if (invitation != null) ...{
          _roomParameter: invitation.room,
          _participantNameParameter: ?invitation.participantName,
        },
      },
    );

final class SystemWorkbookWindows implements WorkbookWindows {
  const SystemWorkbookWindows();

  @override
  bool get opensTabs => true;

  /// Opens the tab right away, without waiting: a browser blocks a tab opened
  /// a few seconds after the click.
  @override
  Future<bool> open(
    String workbookId, {
    SharedWorkbookInvitation? invitation,
  }) => Future.value(
    web.window.open(
          _addressOf(workbookId, invitation: invitation).toString(),
          '_blank',
        ) !=
        null,
  );

  /// The tab takes the title of `MaterialApp`.
  @override
  void setTitle(String title) {}
}
