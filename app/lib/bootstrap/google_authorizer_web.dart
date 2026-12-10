import 'dart:async';

import 'package:google_identity_services_web/loader.dart';
import 'package:google_identity_services_web/oauth2.dart';
import 'package:http/http.dart' as http;

import 'google_authorization.dart';

GoogleAuthorizer createSystemGoogleAuthorizer({
  required http.Client httpClient,
  required DateTime Function() clock,
}) => PopupGoogleAuthorizer(clock: clock);

/// What Google documents for a page without a server of its own: its script
/// opens a window where the user allows Excellium, and hands the page an access
/// that lasts an hour. Nothing renews it without the user.
///
/// https://developers.google.com/identity/oauth2/web/guides/use-token-model
final class PopupGoogleAuthorizer implements GoogleAuthorizer {
  PopupGoogleAuthorizer({
    required this._clock,
    this.clientId = const String.fromEnvironment('GOOGLE_DRIVE_WEB_CLIENT_ID'),
  });

  final DateTime Function() _clock;

  final String clientId;

  Future<void>? _scriptOfGoogle;
  bool _scriptOfGoogleIsLoaded = false;
  Completer<GoogleAuthorization?>? _asking;

  @override
  bool get isConfigured => clientId.isNotEmpty;

  /// The script of Google is only loaded for who uses Drive: the others do
  /// not tell Google that they opened Excellium.
  @override
  void prepareToAskUser() {
    if (isConfigured) unawaited(_loadScriptOfGoogle());
  }

  @override
  Future<GoogleAuthorization?> askUser({String? account}) async {
    cancelAsking();
    // No pause before the window of Google once its script is there: a browser
    // only lets a click open a window.
    if (!_scriptOfGoogleIsLoaded) {
      await _loadScriptOfGoogle().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          _scriptOfGoogle = null;
          throw const GoogleAuthorizationFailure(
            'la page de connexion de Google ne répond pas',
          );
        },
      );
    }
    final asking = Completer<GoogleAuthorization?>();
    _asking = asking;

    void answered(TokenResponse answer) {
      if (asking.isCompleted) return;
      final accessToken = answer.access_token;
      final secondsOfValidity = answer.expires_in;
      if (answer.error == 'access_denied') {
        asking.complete(null);
      } else if (accessToken == null || secondsOfValidity == null) {
        asking.completeError(
          GoogleAuthorizationFailure(
            'Google a répondu « '
            '${answer.error_description ?? answer.error ?? 'rien'} »',
          ),
        );
      } else if (!answer.scope.contains(driveFilePermission)) {
        asking.completeError(
          const GoogleAuthorizationFailure(
            'l\'accès à Google Drive n\'a pas été accordé',
          ),
        );
      } else {
        asking.complete((
          accessToken: accessToken,
          expiresAt: _clock().add(Duration(seconds: secondsOfValidity)),
          refreshToken: null,
        ));
      }
    }

    void windowFailed(GoogleIdentityServicesError? failure) {
      if (asking.isCompleted) return;
      switch (failure?.type) {
        case GoogleIdentityServicesErrorType.popup_closed:
          asking.complete(null);
        case GoogleIdentityServicesErrorType.popup_failed_to_open:
          asking.completeError(
            const GoogleAuthorizationFailure(
              'le navigateur a bloqué la fenêtre de Google ; recommencez, ou '
              'autorisez ce site à ouvrir des fenêtres',
            ),
          );
        default:
          asking.completeError(
            GoogleAuthorizationFailure(
              failure?.message ?? 'la fenêtre de Google a échoué',
            ),
          );
      }
    }

    oauth2
        .initTokenClient(
          TokenClientConfig(
            client_id: clientId,
            scope: const [driveFilePermission],
            callback: answered,
            error_callback: windowFailed,
          ),
        )
        .requestAccessToken(
          OverridableTokenClientConfig(
            // Left out, the permission would be sent empty over the one given
            // above, and the script of Google would refuse to ask.
            scope: const [driveFilePermission],
            // Without a prompt, Google closes its window by itself when the
            // account it is told already allowed Excellium.
            prompt: account == null ? 'select_account' : '',
            login_hint: account,
          ),
        );
    return asking.future;
  }

  /// The window of Google stays open: its script gives no way to close it. Its
  /// answer is then ignored.
  @override
  void cancelAsking() {
    final asking = _asking;
    _asking = null;
    if (asking != null && !asking.isCompleted) asking.complete(null);
  }

  @override
  Future<GoogleAuthorization?> renew(GoogleAuthorization authorization) async =>
      null;

  Future<void> _loadScriptOfGoogle() => _scriptOfGoogle ??= loadWebSdk().then(
    (_) => _scriptOfGoogleIsLoaded = true,
  );
}
