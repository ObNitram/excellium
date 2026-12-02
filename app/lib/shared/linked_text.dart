import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'confirm.dart';
import 'text_links.dart';

/// The actual implementation is in `bootstrap/link_opener.dart`; tests replace
/// it with a fake one.
abstract interface class LinkOpener {
  /// The browser for a web address, the mail application for an email
  /// address, the phone application for a number. Returns `false` when no
  /// application of the device can open [uri].
  Future<bool> open(Uri uri);
}

/// Provided at startup, like the store.
final linkOpenerProvider = Provider<LinkOpener>(
  (ref) => throw UnimplementedError(
    'linkOpenerProvider doit être surchargé au démarrage de l\'application.',
  ),
);

/// Like [Text], but the web addresses, email addresses and phone numbers of
/// [text] are underlined in the accent color, and a click on one opens it.
///
/// A click on a link does not reach the widgets around it: it opens the link
/// without selecting the cell or the card that holds it.
class LinkedText extends ConsumerStatefulWidget {
  const LinkedText(
    this.text, {
    super.key,
    this.leadingText = '',
    this.style,
    this.textAlign,
    this.maxLines,
    this.softWrap,
    this.overflow,
  });

  final String text;

  /// Written before [text] and never searched for links, such as the name of
  /// the column before a value on a card.
  final String leadingText;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final bool? softWrap;
  final TextOverflow? overflow;

  @override
  ConsumerState<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends ConsumerState<LinkedText> {
  List<TextLink> _links = const [];
  List<TapGestureRecognizer> _recognizers = const [];

  @override
  void initState() {
    super.initState();
    _findLinks();
  }

  @override
  void didUpdateWidget(LinkedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _disposeRecognizers();
      _findLinks();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _findLinks() {
    _links = findTextLinks(widget.text);
    _recognizers = [
      for (final link in _links)
        TapGestureRecognizer()..onTap = () => _open(link),
    ];
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
  }

  Future<void> _open(TextLink link) async {
    final written = widget.text.substring(link.start, link.end);
    String message;
    try {
      final opened = await ref.read(linkOpenerProvider).open(link.uri);
      if (opened) return;
      message = switch (link.kind) {
        TextLinkKind.web => 'Aucun navigateur n\'a pu ouvrir « $written ».',
        TextLinkKind.email =>
          'Aucune application de messagerie n\'a pu écrire à « $written ».',
        TextLinkKind.phone =>
          'Aucune application de cet appareil ne permet d\'appeler le '
              '« $written ».',
      };
    } on Object catch (error) {
      // Not the fault of the browser or of the mail application: the
      // application could not even ask the system.
      message =
          '« $written » n\'a pas pu être transmis au système. '
          'Détail technique : $error';
    }
    if (!mounted) return;
    await showMessage(
      context,
      title: 'Le lien n\'a pas pu être ouvert',
      message: message,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final linkStyle = (widget.style ?? const TextStyle()).copyWith(
      color: AppColors.accent,
      decoration: TextDecoration.underline,
      decorationColor: AppColors.accent,
    );
    final spans = <InlineSpan>[
      if (widget.leadingText.isNotEmpty) TextSpan(text: widget.leadingText),
    ];
    var endOfPreviousLink = 0;
    for (final (index, link) in _links.indexed) {
      if (link.start > endOfPreviousLink) {
        spans.add(
          TextSpan(text: text.substring(endOfPreviousLink, link.start)),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(link.start, link.end),
          style: linkStyle,
          recognizer: _recognizers[index],
        ),
      );
      endOfPreviousLink = link.end;
    }
    if (endOfPreviousLink < text.length) {
      spans.add(TextSpan(text: text.substring(endOfPreviousLink)));
    }
    return Text.rich(
      TextSpan(children: spans),
      style: widget.style,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      softWrap: widget.softWrap,
      overflow: widget.overflow,
    );
  }
}
