import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The same cells in the two formats that spreadsheets share: tab-separated
/// [text], which every application reads, and an [html] table, which also
/// carries the formatting and, from a spreadsheet, the numbers behind the
/// texts. `null` [html] when the clipboard only holds text.
typedef ClipboardContent = ({String text, String? html});

/// What answers the copy, cut and paste commands of a browser.
typedef BrowserClipboardCommands = ({
  /// What goes to the clipboard; `null` leaves the command to the browser,
  /// which copies the text selected in the focused field.
  ClipboardContent? Function() copy,
  ClipboardContent? Function() cut,

  /// Whether [paste] takes what the clipboard holds, rather than the browser,
  /// which pastes its text in the focused field.
  bool Function() takesPaste,
  void Function(ClipboardContent content) paste,
});

/// The clipboard of the system. The actual implementation is in
/// `bootstrap/clipboard.dart`; tests replace it with a fake one.
abstract interface class SystemClipboard {
  Future<void> write(ClipboardContent content);

  /// `null` when the clipboard holds neither text nor HTML, or when the
  /// system does not hand it over. A browser may first ask the user.
  Future<ClipboardContent?> read();

  /// A browser lets a page read and write the clipboard without asking only
  /// while it runs its own copy, cut or paste command (Ctrl+C, Ctrl+X, Ctrl+V,
  /// or its menu): [commands] then answer it. Returns what stops them from
  /// doing so.
  ///
  /// Does nothing outside a browser, where the application reads these keys
  /// itself and calls [write] and [read].
  void Function() answerBrowser(BrowserClipboardCommands commands);
}

/// Provided at startup, like the store.
final systemClipboardProvider = Provider<SystemClipboard>(
  (ref) => throw UnimplementedError(
    'systemClipboardProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);
