enum TextLinkKind { web, email, phone }

/// A web address, an email address or a phone number found in a text, between
/// [start] (included) and [end] (excluded).
typedef TextLink = ({int start, int end, TextLinkKind kind, Uri uri});

/// The links of [text], in order, without overlaps: when two candidates
/// overlap, the one that starts first wins, so the domain of an email address
/// or the digits of a web address are not links of their own.
List<TextLink> findTextLinks(String text) {
  if (text.isEmpty) return const [];
  final candidates = [
    ..._webLinks(text),
    ..._emailLinks(text),
    ..._phoneLinks(text),
  ]..sort((a, b) => a.start != b.start ? a.start - b.start : b.end - a.end);
  final links = <TextLink>[];
  var endOfPreviousLink = 0;
  for (final candidate in candidates) {
    if (candidate.start < endOfPreviousLink) continue;
    links.add(candidate);
    endOfPreviousLink = candidate.end;
  }
  return links;
}

const _urlCharacters = r'''[^\s<>"«»]''';

final _addressWithScheme = RegExp(
  'https?://$_urlCharacters+',
  caseSensitive: false,
);

/// The lookbehind keeps out the end of an email address or of a path.
final _addressStartingWithWww = RegExp(
  '(?<![\\w.@/-])www\\.$_urlCharacters+',
  caseSensitive: false,
);

/// Without a scheme or "www.", a word with dots is only taken for a domain
/// when it ends with one of these: "rapport.pdf", "main.py" or "notes.md" stay
/// plain text.
const _knownTopLevelDomains = [
  'com', 'net', 'org', 'info', 'biz', 'edu', 'gov', 'int', //
  'fr', 'be', 'ch', 'lu', 'mc', 'ca', 'eu', 'de', 'uk', 'es', 'it', 'nl', //
  'pt', 'io', 'dev', 'app',
];

final _bareDomain = RegExp(
  '(?<![\\w.@/-])'
  '(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\.)+'
  '(?:${_knownTopLevelDomains.join('|')})'
  '(?![\\w-])'
  '(?::\\d+)?'
  '(?:/$_urlCharacters*)?',
  caseSensitive: false,
);

Iterable<TextLink> _webLinks(String text) sync* {
  for (final match in [
    ..._addressWithScheme.allMatches(text),
    ..._addressStartingWithWww.allMatches(text),
    ..._bareDomain.allMatches(text),
  ]) {
    final end = _endWithoutTrailingPunctuation(text, match.start, match.end);
    final address = text.substring(match.start, end);
    final hasScheme = address.toLowerCase().startsWith('http');
    final uri = Uri.tryParse(hasScheme ? address : 'https://$address');
    if (uri == null || uri.host.isEmpty) continue;
    yield (start: match.start, end: end, kind: TextLinkKind.web, uri: uri);
  }
}

/// The punctuation that ends a sentence is not part of the address it follows,
/// nor is the closing bracket of a parenthesis that the address does not open.
int _endWithoutTrailingPunctuation(String text, int start, int end) {
  const sentencePunctuation = '.,;:!?…\'"’';
  const closingToOpening = {')': '(', ']': '[', '}': '{'};
  while (end > start) {
    final last = text[end - 1];
    if (sentencePunctuation.contains(last)) {
      end--;
      continue;
    }
    final opening = closingToOpening[last];
    if (opening != null) {
      final address = text.substring(start, end);
      final openings = opening.allMatches(address).length;
      final closings = last.allMatches(address).length;
      if (closings > openings) {
        end--;
        continue;
      }
    }
    break;
  }
  return end;
}

final _emailAddress = RegExp(
  r'(?<![\w.%+-])'
  r'[a-z0-9._%+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}'
  r'(?![\w-])',
  caseSensitive: false,
);

Iterable<TextLink> _emailLinks(String text) sync* {
  for (final match in _emailAddress.allMatches(text)) {
    yield (
      start: match.start,
      end: match.end,
      kind: TextLinkKind.email,
      uri: Uri(scheme: 'mailto', path: match[0]),
    );
  }
}

/// "+33 6 12 34 56 78", "+33 (0)6 12 34 56 78", "+1 (555) 123-4567",
/// "06 12 34 56 78", "06.12.34.56.78" or "0033 6 12 34 56 78": digits
/// separated by at most one space, dot or hyphen. A number must start with
/// "+" or "0", which keeps out dates, amounts and years.
final _phoneNumber = RegExp(
  r'(?<![\w+])'
  r'(?:\+\d|0)'
  r'(?:[ .\-\u00A0\u202F]?(?:\d|\(\d{1,4}\)))+',
);

/// The longest international number, by the ITU E.164 recommendation.
const _maximumInternationalPhoneDigits = 15;

/// A country code and a number of at least six digits.
const _minimumInternationalPhoneDigits = 8;

/// "0" followed by the nine digits of a French, Belgian mobile or Swiss
/// number.
const _nationalPhoneDigits = 10;

final _wordCharacter = RegExp(r'\w');

Iterable<TextLink> _phoneLinks(String text) sync* {
  for (final match in _phoneNumber.allMatches(text)) {
    // "0612345678abc" is a reference rather than a number.
    if (match.end < text.length && _wordCharacter.hasMatch(text[match.end])) {
      continue;
    }
    final written = match[0]!;
    final hasPlusPrefix = written.startsWith('+');
    final hasDoubleZeroPrefix = written.startsWith('00');
    final isInternational = hasPlusPrefix || hasDoubleZeroPrefix;
    // The "(0)" of "+33 (0)6…" is only dialed from within the country.
    var digits = (isInternational ? written.replaceAll('(0)', '') : written)
        .replaceAll(RegExp(r'\D'), '');
    if (hasDoubleZeroPrefix) digits = digits.substring(2);
    final hasValidLength = isInternational
        ? digits.length >= _minimumInternationalPhoneDigits &&
              digits.length <= _maximumInternationalPhoneDigits
        : digits.length == _nationalPhoneDigits;
    if (!hasValidLength) continue;
    yield (
      start: match.start,
      end: match.end,
      kind: TextLinkKind.phone,
      uri: Uri(scheme: 'tel', path: isInternational ? '+$digits' : digits),
    );
  }
}
