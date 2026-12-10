/// The only permission Excellium asks Google for: the files it created itself
/// on the Drive of the user.
const driveFilePermission = 'https://www.googleapis.com/auth/drive.file';

/// What Google hands over once the user allowed Excellium. [accessToken] opens
/// their Drive until [expiresAt]; [refreshToken], which only the desktop
/// application receives, obtains the next ones without the user.
typedef GoogleAuthorization = ({
  String accessToken,
  DateTime expiresAt,
  String? refreshToken,
});

/// Obtains from Google, with the user, the right to reach their Drive.
///
/// The desktop application and the browser do not ask the same way: see
/// `google_authorizer.dart`.
abstract interface class GoogleAuthorizer {
  /// False when the application was built without the identifiers Google gave
  /// it (see « Google Drive » in the README).
  bool get isConfigured;

  /// Called as soon as the user is likely to connect: in a browser, what
  /// [askUser] needs is then already there when they click.
  void prepareToAskUser();

  /// Shows the page of Google, which proposes [account] when it is given, the
  /// accounts of the user otherwise. Returns `null` if the user gives up or
  /// [cancelAsking] is called.
  Future<GoogleAuthorization?> askUser({String? account});

  void cancelAsking();

  /// `null` when only the user can give a new authorization.
  Future<GoogleAuthorization?> renew(GoogleAuthorization authorization);
}

final class GoogleAuthorizationFailure implements Exception {
  const GoogleAuthorizationFailure(this.reason);

  final String reason;

  @override
  String toString() => reason;
}
