import 'package:super_clipboard/super_clipboard.dart' hide SystemClipboard;
import 'package:super_clipboard/super_clipboard.dart'
    as super_clipboard
    show SystemClipboard;

import '../features/clipboard/system_clipboard.dart';

/// The pasteboard of macOS, the clipboards of Windows and Linux; in a browser,
/// its copy, cut and paste events, and its asynchronous clipboard for the
/// commands of the menu.
///
/// This is the only file that knows the `super_clipboard` package.
final class NativeSystemClipboard implements SystemClipboard {
  const NativeSystemClipboard();

  @override
  Future<void> write(ClipboardContent content) async {
    await super_clipboard.SystemClipboard.instance?.write([_itemOf(content)]);
  }

  @override
  Future<ClipboardContent?> read() async {
    final clipboard = super_clipboard.SystemClipboard.instance;
    if (clipboard == null) return null;
    return _contentOf(await clipboard.read());
  }

  @override
  void Function() answerBrowser(BrowserClipboardCommands commands) {
    final events = ClipboardEvents.instance;
    if (events == null) return () {};
    void write(ClipboardWriteEvent event, ClipboardContent? content) {
      // Writing takes the command away from the browser.
      if (content != null) event.write([_itemOf(content)]);
    }

    void onCopy(ClipboardWriteEvent event) => write(event, commands.copy());
    void onCut(ClipboardWriteEvent event) => write(event, commands.cut());
    Future<void> onPaste(ClipboardReadEvent event) async {
      if (!commands.takesPaste()) return;
      // Asking for the reader takes the command away from the browser: it must
      // be asked before the event is over.
      final content = await _contentOf(await event.getClipboardReader());
      if (content != null) commands.paste(content);
    }

    events
      ..registerCopyEventListener(onCopy)
      ..registerCutEventListener(onCut)
      ..registerPasteEventListener(onPaste);
    return () => events
      ..unregisterCopyEventListener(onCopy)
      ..unregisterCutEventListener(onCut)
      ..unregisterPasteEventListener(onPaste);
  }

  static DataWriterItem _itemOf(ClipboardContent content) {
    final item = DataWriterItem()..add(Formats.plainText(content.text));
    if (content.html case final html?) item.add(Formats.htmlText(html));
    return item;
  }

  static Future<ClipboardContent?> _contentOf(ClipboardReader reader) async {
    final text = reader.canProvide(Formats.plainText)
        ? await reader.readValue(Formats.plainText)
        : null;
    final html = reader.canProvide(Formats.htmlText)
        ? await reader.readValue(Formats.htmlText)
        : null;
    if (text == null && html == null) return null;
    return (text: text ?? '', html: html);
  }
}
