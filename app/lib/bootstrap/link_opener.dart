import 'package:url_launcher/url_launcher.dart';

import '../shared/linked_text.dart';

/// The default browser, mail and phone applications of the system; in a
/// browser, a new tab for a web address.
///
/// This is the only file that knows the `url_launcher` package.
final class SystemLinkOpener implements LinkOpener {
  const SystemLinkOpener();

  @override
  Future<bool> open(Uri uri) => launchUrl(uri);
}
