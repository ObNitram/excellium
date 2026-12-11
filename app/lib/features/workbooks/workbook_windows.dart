import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A window that opens a workbook shared by someone else: its copy joins the
/// room [room] of the relay at [relay] (`null`: the one chosen at build time),
/// under the name [participantName] (`null` lets the window pick one).
typedef SharedWorkbookInvitation = ({
  String room,
  String? participantName,
  Uri? relay,
});

/// The parameters of the address that invites someone in a browser:
/// `?partage=<code>&relais=<address of the relay>`.
const invitationRoomParameter = 'partage';
const invitationRelayParameter = 'relais';

/// The tabs of a browser, or the windows of the desktop application, each its
/// own process.
///
/// The actual implementation is in `bootstrap/workbook_windows.dart`; tests
/// replace it with a fake one.
abstract interface class WorkbookWindows {
  /// Decides the wording: "onglet" or "fenêtre".
  bool get opensTabs;

  /// Shows the workbook in a new tab or window. Returns `false` when the
  /// browser blocks the tab: it only lets a page open one during a click, or
  /// shortly after. A browser opens it before the returned future completes,
  /// so it must be called before any other wait.
  ///
  /// With [invitation], the workbook becomes there a copy of a workbook shared
  /// by someone else.
  Future<bool> open(String workbookId, {SharedWorkbookInvitation? invitation});

  /// The title of this window, in the task bar.
  void setTitle(String title);
}

/// Provided at startup, like the store.
final workbookWindowsProvider = Provider<WorkbookWindows>(
  (ref) => throw UnimplementedError(
    'workbookWindowsProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);
