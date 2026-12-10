@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:excellium_app/bootstrap/google_authorization.dart';
import 'package:excellium_app/bootstrap/google_authorizer_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  // The binding of the tests answers 400 to every request, where the browser
  // of these tests really calls the address the authorizer listens on.
  final overridesOfTheBinding = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = overridesOfTheBinding);

  final now = DateTime(2026, 12, 7, 10);

  /// The pages the authorizer opened in the browser.
  late List<Uri> opened;

  /// What the token endpoint of Google received, and what it answers.
  late List<Map<String, String>> tokenRequests;
  late http.Response Function(Map<String, String> request) tokensOfGoogle;

  /// What the user does in the page of Google, which then sends the browser
  /// to the address the authorizer gave.
  late Future<void> Function(Uri pageOfGoogle) user;

  http.Response json(Object? body, {int status = 200}) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Future<({int status, String page})> visit(Uri address) async {
    final browser = HttpClient();
    try {
      final response = await (await browser.getUrl(address)).close();
      return (
        status: response.statusCode,
        page: await utf8.decodeStream(response),
      );
    } finally {
      browser.close(force: true);
    }
  }

  Uri answerTo(Uri pageOfGoogle, Map<String, String> answer) =>
      Uri.parse(pageOfGoogle.queryParameters['redirect_uri']!).replace(
        queryParameters: {
          'state': pageOfGoogle.queryParameters['state']!,
          ...answer,
        },
      );

  BrowserGoogleAuthorizer authorizer({
    String clientId = 'bureau.apps.googleusercontent.com',
    String clientSecret = 'secret-du-bureau',
    bool browserOpens = true,
  }) => BrowserGoogleAuthorizer(
    httpClient: MockClient((request) async {
      expect(request.url, Uri.parse('https://oauth2.googleapis.com/token'));
      tokenRequests.add(request.bodyFields);
      return tokensOfGoogle(request.bodyFields);
    }),
    openInBrowser: (address) async {
      opened.add(address);
      if (browserOpens) unawaited(user(address));
      return browserOpens;
    },
    clock: () => now,
    clientId: clientId,
    clientSecret: clientSecret,
  );

  setUp(() {
    opened = [];
    tokenRequests = [];
    tokensOfGoogle = (request) => json({
      'access_token': 'jeton-1',
      'expires_in': 3599,
      'refresh_token': 'renouvellement',
      'scope': driveFilePermission,
      'token_type': 'Bearer',
    });
    user = (pageOfGoogle) async {
      await visit(answerTo(pageOfGoogle, {'code': 'le-code'}));
    };
  });

  test('sans les identifiants de Google, rien n\'est configuré', () {
    expect(authorizer().isConfigured, isTrue);
    expect(authorizer(clientId: '').isConfigured, isFalse);
    expect(authorizer(clientSecret: '').isConfigured, isFalse);
  });

  test('l\'utilisateur autorise Excellium dans son navigateur', () async {
    late ({int status, String page}) shownToTheUser;
    user = (pageOfGoogle) async {
      shownToTheUser = await visit(answerTo(pageOfGoogle, {'code': 'le-code'}));
    };

    final authorization = await authorizer().askUser();

    expect(authorization, (
      accessToken: 'jeton-1',
      expiresAt: now.add(const Duration(seconds: 3599)),
      refreshToken: 'renouvellement',
    ));
    expect(shownToTheUser.status, 200);
    expect(shownToTheUser.page, contains('Retournez dans Excellium'));

    final pageOfGoogle = opened.single;
    final asked = pageOfGoogle.queryParameters;
    expect(pageOfGoogle.host, 'accounts.google.com');
    expect(pageOfGoogle.path, '/o/oauth2/v2/auth');
    expect(asked['client_id'], 'bureau.apps.googleusercontent.com');
    expect(asked['response_type'], 'code');
    expect(asked['scope'], driveFilePermission);
    expect(asked['prompt'], 'select_account');
    expect(asked.containsKey('login_hint'), isFalse);
    expect(asked['redirect_uri'], matches(r'^http://127\.0\.0\.1:\d+$'));
    expect(asked['code_challenge_method'], 'S256');

    final exchanged = tokenRequests.single;
    expect(exchanged['grant_type'], 'authorization_code');
    expect(exchanged['code'], 'le-code');
    expect(exchanged['client_id'], 'bureau.apps.googleusercontent.com');
    expect(exchanged['client_secret'], 'secret-du-bureau');
    expect(exchanged['redirect_uri'], asked['redirect_uri']);
    // Google only gives the tokens to who proves it made the request.
    expect(
      base64Url
          .encode(
            sha256.convert(ascii.encode(exchanged['code_verifier']!)).bytes,
          )
          .replaceAll('=', ''),
      asked['code_challenge'],
    );
  });

  test('le compte connu est proposé, sans le choix du compte', () async {
    await authorizer().askUser(account: 'camille@example.org');

    final asked = opened.single.queryParameters;
    expect(asked['login_hint'], 'camille@example.org');
    expect(asked.containsKey('prompt'), isFalse);
  });

  test('deux demandes ne se prouvent pas de la même façon', () async {
    final asking = authorizer();
    await asking.askUser();
    await asking.askUser();

    expect(
      opened.first.queryParameters['state'],
      isNot(opened.last.queryParameters['state']),
    );
    expect(
      tokenRequests.first['code_verifier'],
      isNot(tokenRequests.last['code_verifier']),
    );
  });

  test(
    'l\'utilisateur refuse : pas d\'autorisation, rien n\'est demandé',
    () async {
      user = (pageOfGoogle) async {
        await visit(answerTo(pageOfGoogle, {'error': 'access_denied'}));
      };

      expect(await authorizer().askUser(), isNull);
      expect(tokenRequests, isEmpty);
    },
  );

  test('une autre erreur de Google est rapportée', () async {
    user = (pageOfGoogle) async {
      await visit(answerTo(pageOfGoogle, {'error': 'invalid_scope'}));
    };

    await expectLater(
      authorizer().askUser(),
      throwsA(
        isA<GoogleAuthorizationFailure>().having(
          (failure) => failure.reason,
          'reason',
          contains('invalid_scope'),
        ),
      ),
    );
  });

  test('ce qui ne répond pas à la demande est ignoré', () async {
    late ({int status, String page}) stranger;
    user = (pageOfGoogle) async {
      final address = Uri.parse(pageOfGoogle.queryParameters['redirect_uri']!);
      await visit(address.replace(path: '/favicon.ico'));
      stranger = await visit(
        address.replace(
          queryParameters: {'code': 'code-d-un-autre', 'state': 'inventé'},
        ),
      );
      await visit(answerTo(pageOfGoogle, {'code': 'le-code'}));
    };

    expect(await authorizer().askUser(), isNotNull);
    expect(stranger.status, 404);
    expect(stranger.page, isEmpty);
    expect(tokenRequests.single['code'], 'le-code');
  });

  test('annuler arrête d\'écouter la réponse de Google', () async {
    final asking = authorizer();
    final browserIsOpen = Completer<void>();
    user = (pageOfGoogle) async => browserIsOpen.complete();

    final answer = asking.askUser();
    await browserIsOpen.future;
    asking.cancelAsking();

    expect(await answer, isNull);
    expect(tokenRequests, isEmpty);
    await expectLater(
      visit(answerTo(opened.single, {'code': 'le-code'})),
      throwsA(isA<SocketException>()),
    );
  });

  test('le navigateur qui ne s\'ouvre pas est rapporté', () async {
    await expectLater(
      authorizer(browserOpens: false).askUser(),
      throwsA(isA<GoogleAuthorizationFailure>()),
    );
    await expectLater(
      visit(answerTo(opened.single, {'code': 'le-code'})),
      throwsA(isA<SocketException>()),
    );
  });

  test('une autorisation sans l\'accès à Drive est refusée', () async {
    tokensOfGoogle = (request) => json({
      'access_token': 'jeton-1',
      'expires_in': 3599,
      'scope': 'openid',
      'token_type': 'Bearer',
    });

    await expectLater(
      authorizer().askUser(),
      throwsA(isA<GoogleAuthorizationFailure>()),
    );
  });

  test(
    'le refus de l\'échange est rapporté avec la raison de Google',
    () async {
      tokensOfGoogle = (request) => json({
        'error': 'invalid_client',
        'error_description': 'The OAuth client was not found.',
      }, status: 401);

      await expectLater(
        authorizer().askUser(),
        throwsA(
          isA<GoogleAuthorizationFailure>().having(
            (failure) => failure.reason,
            'reason',
            allOf(contains('401'), contains('The OAuth client was not found.')),
          ),
        ),
      );
    },
  );

  group('renouvellement', () {
    final expired = (
      accessToken: 'jeton-1',
      expiresAt: now.subtract(const Duration(minutes: 5)),
      refreshToken: 'renouvellement',
    );

    test('un nouvel accès est obtenu sans l\'utilisateur', () async {
      tokensOfGoogle = (request) => json({
        'access_token': 'jeton-2',
        'expires_in': 3599,
        'scope': driveFilePermission,
        'token_type': 'Bearer',
      });

      expect(await authorizer().renew(expired), (
        accessToken: 'jeton-2',
        expiresAt: now.add(const Duration(seconds: 3599)),
        refreshToken: 'renouvellement',
      ));
      expect(tokenRequests.single, {
        'client_id': 'bureau.apps.googleusercontent.com',
        'client_secret': 'secret-du-bureau',
        'refresh_token': 'renouvellement',
        'grant_type': 'refresh_token',
      });
      expect(opened, isEmpty);
    });

    test('l\'autorisation retirée demande l\'utilisateur', () async {
      tokensOfGoogle = (request) => json({
        'error': 'invalid_grant',
        'error_description': 'Token has been expired or revoked.',
      }, status: 400);

      expect(await authorizer().renew(expired), isNull);
    });

    test('sans de quoi renouveler, rien n\'est demandé à Google', () async {
      expect(
        await authorizer().renew((
          accessToken: 'jeton-1',
          expiresAt: expired.expiresAt,
          refreshToken: null,
        )),
        isNull,
      );
      expect(tokenRequests, isEmpty);
    });

    test('une panne de Google n\'est pas prise pour un retrait', () async {
      tokensOfGoogle = (request) => http.Response('Service Unavailable', 503);

      await expectLater(
        authorizer().renew(expired),
        throwsA(isA<GoogleAuthorizationFailure>()),
      );
    });
  });
}
