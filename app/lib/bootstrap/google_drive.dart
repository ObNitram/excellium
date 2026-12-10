import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive_api;
import 'package:http/http.dart' as http;

import '../features/files/google_drive.dart';
import 'google_authorization.dart';
import 'google_authorizer.dart';
import 'system_secret.dart';

GoogleDrive createSystemGoogleDrive({required DateTime Function() clock}) {
  final httpClient = http.Client();
  return SystemGoogleDrive(
    authorizer: createSystemGoogleAuthorizer(
      httpClient: httpClient,
      clock: clock,
    ),
    savedConnection: const SystemSecret('google_drive_connection'),
    httpClient: httpClient,
    clock: clock,
  );
}

/// The account whose Drive is reached, and what opens it. Without
/// [authorization], only the user can connect again; the account is kept to be
/// proposed then.
typedef _Connection = ({String account, GoogleAuthorization? authorization});

/// Google Drive through its API, with the authorization [GoogleAuthorizer]
/// obtained.
///
/// The connection is kept in [SecretEntry], which every window and every tab
/// reads before each call: connecting, or disconnecting, in one holds for all.
///
/// Along with the authorizers, this is the only file that knows the
/// `googleapis` package.
final class SystemGoogleDrive implements GoogleDrive {
  SystemGoogleDrive({
    required this._authorizer,
    required this._savedConnection,
    required this._httpClient,
    required this._clock,
  });

  final GoogleAuthorizer _authorizer;
  final SecretEntry _savedConnection;
  final http.Client _httpClient;
  final DateTime Function() _clock;

  /// Kept out of [_savedConnection] too: in a browser, [connect] cannot wait
  /// for anything before it opens the window of Google.
  String? _lastKnownAccount;

  static const _describedFields =
      'id, name, headRevisionId, modifiedTime, trashed';

  // Every call that names a file says `supportsAllDrives`: without it, Drive
  // no longer finds a file the user moved to a shared drive.

  /// A call that starts with less than this left would see its token expire on
  /// the way.
  static const _shortestUsefulValidity = Duration(minutes: 1);

  @override
  bool get isConfigured => _authorizer.isConfigured;

  @override
  Future<String?> connectedAccount() async {
    if (!isConfigured) return null;
    final connection = await _readConnection();
    final authorization = connection?.authorization;
    if (connection != null &&
        authorization != null &&
        (authorization.refreshToken != null || _isStillValid(authorization))) {
      return connection.account;
    }
    _authorizer.prepareToAskUser();
    return null;
  }

  @override
  Future<String?> connect() async {
    // A workbook may have got its Drive file from a build that was configured.
    if (!isConfigured) {
      throw const GoogleAuthorizationFailure(
        'cette version d\'Excellium n\'a pas les identifiants que Google '
        'demande',
      );
    }
    final authorization = await _authorizer.askUser(account: _lastKnownAccount);
    if (authorization == null) return null;
    final about = await _driveWith(authorization).about
        .get($fields: 'user(emailAddress)');
    final account = about.user?.emailAddress;
    if (account == null) {
      throw const GoogleAuthorizationFailure(
        'Google n\'a pas dit quel compte s\'est connecté',
      );
    }
    await _saveConnection((account: account, authorization: authorization));
    return account;
  }

  @override
  void cancelConnecting() => _authorizer.cancelAsking();

  @override
  Future<void> disconnect() async {
    _lastKnownAccount = null;
    await _savedConnection.delete();
  }

  @override
  Future<List<DriveFile>> listFiles() => _reachingDrive((drive) async {
    final files = <DriveFile>[];
    String? nextPage;
    do {
      final page = await drive.files.list(
        q: "trashed = false and mimeType != 'application/vnd.google-apps.folder'",
        orderBy: 'modifiedTime desc',
        pageSize: 200,
        pageToken: nextPage,
        $fields: 'nextPageToken, files($_describedFields)',
      );
      for (final file in page.files ?? const <drive_api.File>[]) {
        // What has no revision is not a file Excellium wrote.
        if (file.headRevisionId != null) files.add(_described(file));
      }
      nextPage = page.nextPageToken;
    } while (nextPage != null);
    return files;
  });

  @override
  Future<DriveFile?> describe(String fileId) => _reachingDrive((drive) async {
    final drive_api.File file;
    try {
      file = await drive.files.get(
        fileId,
        supportsAllDrives: true,
        $fields: _describedFields,
      ) as drive_api.File;
    } on drive_api.DetailedApiRequestError catch (refusal) {
      if (refusal.status == _notFound) return null;
      rethrow;
    }
    return (file.trashed ?? false) ? null : _described(file);
  });

  @override
  Future<({DriveFile file, Uint8List bytes})> read(String fileId) async {
    // Described before it is read: see [GoogleDrive.read].
    final file = await describe(fileId);
    if (file == null) throw const DriveFileMissing();
    final bytes = await _reachingDrive(
      (drive) => _missingWhenNotFound(() async {
        final content = await drive.files.get(
          fileId,
          supportsAllDrives: true,
          downloadOptions: drive_api.DownloadOptions.fullMedia,
        ) as drive_api.Media;
        final bytes = BytesBuilder(copy: false);
        await content.stream.forEach(bytes.add);
        return bytes.takeBytes();
      }),
    );
    return (file: file, bytes: bytes);
  }

  @override
  Future<DriveFile> create({required String name, required Uint8List bytes}) =>
      _reachingDrive(
        (drive) async => _described(
          await drive.files.create(
            drive_api.File()..name = name,
            uploadMedia: _content(bytes),
            $fields: _describedFields,
          ),
        ),
      );

  @override
  Future<DriveFile> overwrite({
    required String fileId,
    required Uint8List bytes,
  }) => _reachingDrive(
    (drive) => _missingWhenNotFound(
      () async => _described(
        await drive.files.update(
          drive_api.File(),
          fileId,
          supportsAllDrives: true,
          uploadMedia: _content(bytes),
          $fields: _describedFields,
        ),
      ),
    ),
  );

  static const _unauthorized = 401;
  static const _notFound = 404;

  static drive_api.Media _content(Uint8List bytes) =>
      drive_api.Media(Stream.value(bytes), bytes.length);

  static DriveFile _described(drive_api.File file) {
    final id = file.id;
    final name = file.name;
    final revision = file.headRevisionId;
    final modifiedAt = file.modifiedTime;
    if (id == null || name == null || revision == null || modifiedAt == null) {
      throw const FormatException('Google Drive a décrit le fichier à moitié');
    }
    return (
      id: id,
      name: name,
      revision: revision,
      modifiedAt: modifiedAt.toLocal(),
    );
  }

  static Future<T> _missingWhenNotFound<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on drive_api.DetailedApiRequestError catch (refusal) {
      if (refusal.status == _notFound) throw const DriveFileMissing();
      rethrow;
    }
  }

  /// Throws [DriveConnectionRequired] when only the user can open their Drive
  /// again.
  Future<T> _reachingDrive<T>(
    Future<T> Function(drive_api.DriveApi drive) call,
  ) async {
    final (:account, :authorization) = await _usableConnection();
    try {
      return await call(_driveWith(authorization));
    } on drive_api.DetailedApiRequestError catch (refusal) {
      if (refusal.status != _unauthorized) rethrow;
      // Google refuses a token that had time left: the user withdrew the
      // authorization in their Google account. The next call finds out
      // whether the refresh token went with it.
      await _saveConnection((
        account: account,
        authorization: authorization.refreshToken == null
            ? null
            : (
                accessToken: '',
                expiresAt: DateTime.fromMillisecondsSinceEpoch(0),
                refreshToken: authorization.refreshToken,
              ),
      ));
      throw const DriveConnectionRequired();
    }
  }

  Future<({String account, GoogleAuthorization authorization})>
  _usableConnection() async {
    final connection = await _readConnection();
    final authorization = connection?.authorization;
    if (connection == null || authorization == null) {
      throw const DriveConnectionRequired();
    }
    if (_isStillValid(authorization)) {
      return (account: connection.account, authorization: authorization);
    }
    final renewed = await _authorizer.renew(authorization);
    await _saveConnection((
      account: connection.account,
      authorization: renewed,
    ));
    if (renewed == null) throw const DriveConnectionRequired();
    return (account: connection.account, authorization: renewed);
  }

  bool _isStillValid(GoogleAuthorization authorization) =>
      authorization.expiresAt.isAfter(_clock().add(_shortestUsefulValidity));

  drive_api.DriveApi _driveWith(GoogleAuthorization authorization) =>
      drive_api.DriveApi(
        _AuthorizedClient(_httpClient, authorization.accessToken),
      );

  Future<_Connection?> _readConnection() async {
    final saved = await _savedConnection.read();
    final connection = saved == null ? null : _decodeConnection(saved);
    _lastKnownAccount = connection?.account;
    return connection;
  }

  Future<void> _saveConnection(_Connection connection) {
    _lastKnownAccount = connection.account;
    return _savedConnection.write(_encodeConnection(connection));
  }
}

String _encodeConnection(_Connection connection) => jsonEncode({
  'account': connection.account,
  if (connection.authorization case final authorization?) ...{
    'accessToken': authorization.accessToken,
    'expiresAt': authorization.expiresAt.toUtc().toIso8601String(),
    'refreshToken': ?authorization.refreshToken,
  },
});

/// `null` when [saved] is not what [_encodeConnection] writes.
_Connection? _decodeConnection(String saved) {
  final Object? decoded;
  try {
    decoded = jsonDecode(saved);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, Object?>) return null;
  final account = decoded['account'];
  if (account is! String) return null;
  final accessToken = decoded['accessToken'];
  final expiresAt = decoded['expiresAt'];
  final refreshToken = decoded['refreshToken'];
  final expiry = expiresAt is String ? DateTime.tryParse(expiresAt) : null;
  return (
    account: account,
    authorization: accessToken is String && expiry != null
        ? (
            accessToken: accessToken,
            expiresAt: expiry,
            refreshToken: refreshToken is String ? refreshToken : null,
          )
        : null,
  );
}

/// Presents the access token with every request.
final class _AuthorizedClient extends http.BaseClient {
  _AuthorizedClient(this._httpClient, this._accessToken);

  final http.Client _httpClient;
  final String _accessToken;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['authorization'] = 'Bearer $_accessToken';
    return _httpClient.send(request);
  }
}
