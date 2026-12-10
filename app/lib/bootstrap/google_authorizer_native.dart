import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'google_authorization.dart';
import 'link_opener.dart';

GoogleAuthorizer createSystemGoogleAuthorizer({
  required http.Client httpClient,
  required DateTime Function() clock,
}) => BrowserGoogleAuthorizer(
  httpClient: httpClient,
  openInBrowser: const SystemLinkOpener().open,
  clock: clock,
);

/// What Google documents for an application installed on a computer: the user
/// allows Excellium in their browser, and Google sends the browser back to an
/// address of the computer itself, where the application listens meanwhile.
///
/// https://developers.google.com/identity/protocols/oauth2/native-app
final class BrowserGoogleAuthorizer implements GoogleAuthorizer {
  BrowserGoogleAuthorizer({
    required this._httpClient,
    required this._openInBrowser,
    required this._clock,
    this.clientId = const String.fromEnvironment(
      'GOOGLE_DRIVE_DESKTOP_CLIENT_ID',
    ),
    this.clientSecret = const String.fromEnvironment(
      'GOOGLE_DRIVE_DESKTOP_CLIENT_SECRET',
    ),
  });

  final http.Client _httpClient;
  final Future<bool> Function(Uri address) _openInBrowser;
  final DateTime Function() _clock;

  final String clientId;

  /// Google asks for it although an installed application cannot keep it
  /// secret: it only tells which application is asking.
  final String clientSecret;

  static final _pageOfGoogle = Uri.https(
    'accounts.google.com',
    '/o/oauth2/v2/auth',
  );
  static final _tokensOfGoogle = Uri.https('oauth2.googleapis.com', '/token');

  HttpServer? _listeningForTheAnswer;

  @override
  bool get isConfigured => clientId.isNotEmpty && clientSecret.isNotEmpty;

  @override
  void prepareToAskUser() {}

  @override
  Future<GoogleAuthorization?> askUser({String? account}) async {
    cancelAsking();
    final listening = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _listeningForTheAnswer = listening;
    try {
      final addressOfTheAnswer = 'http://127.0.0.1:${listening.port}';
      // Both prove to Google, then to Excellium, that the answer belongs to
      // this request and to no other application of the computer.
      final proofOfTheRequest = _unguessableText();
      final markOfTheRequest = _unguessableText();
      final opened = await _openInBrowser(
        _pageOfGoogle.replace(
          queryParameters: {
            'client_id': clientId,
            'redirect_uri': addressOfTheAnswer,
            'response_type': 'code',
            'scope': driveFilePermission,
            'code_challenge': _withoutPadding(
              base64Url.encode(
                sha256.convert(ascii.encode(proofOfTheRequest)).bytes,
              ),
            ),
            'code_challenge_method': 'S256',
            'state': markOfTheRequest,
            'login_hint': ?account,
            if (account == null) 'prompt': 'select_account',
          },
        ),
      );
      if (!opened) {
        throw const GoogleAuthorizationFailure(
          'le navigateur ne s\'est pas ouvert',
        );
      }
      final answer = await _answerOfGoogle(listening, markOfTheRequest);
      if (answer == null) return null;
      final code = answer['code'];
      if (code == null) {
        final refusal = answer['error'];
        if (refusal == 'access_denied') return null;
        throw GoogleAuthorizationFailure(
          'Google a répondu « ${refusal ?? 'rien'} »',
        );
      }
      final (:status, :tokens) = await _askForTokens({
        'code': code,
        'code_verifier': proofOfTheRequest,
        'grant_type': 'authorization_code',
        'redirect_uri': addressOfTheAnswer,
      });
      if (status != HttpStatus.ok) throw _refusalOfTokens(status, tokens);
      final granted = tokens['scope'];
      if (granted is! String ||
          !granted.split(' ').contains(driveFilePermission)) {
        throw const GoogleAuthorizationFailure(
          'l\'accès à Google Drive n\'a pas été accordé',
        );
      }
      return _authorization(tokens, refreshToken: null);
    } finally {
      if (identical(_listeningForTheAnswer, listening)) {
        _listeningForTheAnswer = null;
      }
      await listening.close(force: true);
    }
  }

  @override
  void cancelAsking() {
    unawaited(_listeningForTheAnswer?.close(force: true));
    _listeningForTheAnswer = null;
  }

  @override
  Future<GoogleAuthorization?> renew(GoogleAuthorization authorization) async {
    final refreshToken = authorization.refreshToken;
    if (refreshToken == null) return null;
    final (:status, :tokens) = await _askForTokens({
      'refresh_token': refreshToken,
      'grant_type': 'refresh_token',
    });
    // The user withdrew the authorization in their Google account, or Google
    // let it expire.
    if (status == HttpStatus.badRequest && tokens['error'] == 'invalid_grant') {
      return null;
    }
    if (status != HttpStatus.ok) throw _refusalOfTokens(status, tokens);
    return _authorization(tokens, refreshToken: refreshToken);
  }

  /// The parameters Google added to the address it sent the browser back to;
  /// `null` when [cancelAsking] stopped listening first.
  Future<Map<String, String>?> _answerOfGoogle(
    HttpServer listening,
    String markOfTheRequest,
  ) async {
    await for (final request in listening) {
      final parameters = request.uri.queryParameters;
      // A browser also asks for the icon of the page.
      final isTheAnswer = parameters['state'] == markOfTheRequest;
      request.response
        ..statusCode = isTheAnswer ? HttpStatus.ok : HttpStatus.notFound
        ..headers.contentType = ContentType('text', 'html', charset: 'utf-8');
      if (isTheAnswer) request.response.write(_pageShownAfterTheAnswer);
      await request.response.close();
      if (isTheAnswer) return parameters;
    }
    return null;
  }

  Future<({int status, Map<String, Object?> tokens})> _askForTokens(
    Map<String, String> request,
  ) async {
    final response = await _httpClient.post(
      _tokensOfGoogle,
      body: {'client_id': clientId, 'client_secret': clientSecret, ...request},
    );
    Object? tokens;
    try {
      tokens = jsonDecode(response.body);
    } on FormatException {
      tokens = null;
    }
    return (
      status: response.statusCode,
      tokens: tokens is Map<String, Object?> ? tokens : <String, Object?>{},
    );
  }

  GoogleAuthorization _authorization(
    Map<String, Object?> tokens, {
    required String? refreshToken,
  }) {
    final accessToken = tokens['access_token'];
    final secondsOfValidity = tokens['expires_in'];
    if (accessToken is! String || secondsOfValidity is! num) {
      throw const GoogleAuthorizationFailure('réponse de Google illisible');
    }
    final newRefreshToken = tokens['refresh_token'];
    return (
      accessToken: accessToken,
      expiresAt: _clock().add(Duration(seconds: secondsOfValidity.toInt())),
      refreshToken: newRefreshToken is String ? newRefreshToken : refreshToken,
    );
  }

  GoogleAuthorizationFailure _refusalOfTokens(
    int status,
    Map<String, Object?> tokens,
  ) => GoogleAuthorizationFailure(
    'Google a répondu $status « '
    '${tokens['error_description'] ?? tokens['error'] ?? 'rien'} »',
  );

  static String _unguessableText() {
    final random = Random.secure();
    return _withoutPadding(
      base64Url.encode([for (var i = 0; i < 48; i++) random.nextInt(256)]),
    );
  }

  static String _withoutPadding(String base64Text) =>
      base64Text.replaceAll('=', '');

  static const _pageShownAfterTheAnswer = '''
<!doctype html>
<html lang="fr">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Excellium</title>
<body style="font-family: system-ui, sans-serif; max-width: 32em; margin: 18vh auto; padding: 0 1.5em; color: #1f2328;">
<h1 style="font-size: 1.4em;">Retournez dans Excellium</h1>
<p>Google a transmis votre réponse à Excellium. Vous pouvez fermer cet onglet.</p>
</body>
</html>
''';
}
