import 'dart:convert';
import 'dart:typed_data';

import 'package:excellium_app/bootstrap/google_authorization.dart';
import 'package:excellium_app/bootstrap/google_drive.dart';
import 'package:excellium_app/bootstrap/system_secret.dart';
import 'package:excellium_app/features/files/google_drive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _SecretInMemory implements SecretEntry {
  String? secret;

  @override
  Future<String?> read() async => secret;

  @override
  Future<void> write(String secret) async => this.secret = secret;

  @override
  Future<void> delete() async => secret = null;
}

class _FakeAuthorizer implements GoogleAuthorizer {
  @override
  bool isConfigured = true;

  /// What the page of Google gives; `null` when the user closes it.
  GoogleAuthorization? authorizationOfTheUser;

  /// What Google gives without the user; `null` when it wants them back.
  GoogleAuthorization? renewal;

  /// One per call of [askUser]: the account it was told to propose.
  final List<String?> proposedAccounts = [];

  int preparations = 0;
  int cancellations = 0;
  int renewals = 0;

  @override
  void prepareToAskUser() => preparations++;

  @override
  Future<GoogleAuthorization?> askUser({String? account}) async {
    proposedAccounts.add(account);
    return authorizationOfTheUser;
  }

  @override
  void cancelAsking() => cancellations++;

  @override
  Future<GoogleAuthorization?> renew(GoogleAuthorization authorization) async {
    renewals++;
    return renewal;
  }
}

typedef _StoredFile = ({
  String name,
  String revision,
  String modifiedTime,
  bool trashed,
  List<int> bytes,
});

/// Google Drive as its API answers, reduced to what Excellium calls.
class _DriveOfGoogle {
  String account = 'camille@example.org';

  /// The only access token Drive takes; any other gets 401.
  String acceptedToken = 'jeton-1';

  final Map<String, _StoredFile> files = {};

  /// One per request, in order: "GET /drive/v3/about".
  final List<String> requests = [];
  final List<http.Request> received = [];

  int filesPerPage = 200;
  int _lastFileNumber = 0;
  int _lastRevisionNumber = 0;

  String put(
    String name,
    List<int> bytes, {
    String? id,
    String modifiedTime = '2026-12-07T08:48:00.000Z',
    bool trashed = false,
  }) {
    final fileId = id ?? 'fichier-${++_lastFileNumber}';
    files[fileId] = (
      name: name,
      revision: 'revision-${++_lastRevisionNumber}',
      modifiedTime: modifiedTime,
      trashed: trashed,
      bytes: bytes,
    );
    return fileId;
  }

  Map<String, Object?> _described(String id) {
    final file = files[id]!;
    return {
      'id': id,
      'name': file.name,
      'headRevisionId': file.revision,
      'modifiedTime': file.modifiedTime,
      'trashed': file.trashed,
    };
  }

  http.Response _json(Object? body, {int status = 200}) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  http.Response _refusal(int status, String message) => _json({
    'error': {'code': status, 'message': message},
  }, status: status);

  /// The content a multipart upload carries, which the client of Google
  /// writes in base64 after the description of the file.
  ({Map<String, Object?> description, List<int> bytes}) _uploaded(
    http.Request request,
  ) {
    final parts = request.body.split(RegExp(r'\r\n\r\n'));
    return (
      description:
          jsonDecode(parts[1].split('\r\n').first) as Map<String, Object?>,
      bytes: base64Decode(parts[2].split('\r\n').first),
    );
  }

  Future<http.Response> answer(http.Request request) async {
    received.add(request);
    requests.add('${request.method} ${request.url.path}');
    if (request.headers['authorization'] != 'Bearer $acceptedToken') {
      return _refusal(401, 'Invalid Credentials');
    }
    final path = request.url.path;
    final query = request.url.queryParameters;
    if (path == '/drive/v3/about') {
      return _json({
        'user': {'emailAddress': account},
      });
    }
    if (path == '/drive/v3/files' && request.method == 'GET') {
      final ids = [
        for (final MapEntry(key: id, value: file) in files.entries)
          if (!file.trashed) id,
      ];
      final start = int.parse(query['pageToken'] ?? '0');
      final end = start + filesPerPage;
      return _json({
        'files': [
          for (final id in ids.skip(start).take(filesPerPage)) _described(id),
        ],
        if (end < ids.length) 'nextPageToken': '$end',
      });
    }
    if (path == '/upload/drive/v3/files' && request.method == 'POST') {
      final (:description, :bytes) = _uploaded(request);
      return _json(_described(put(description['name']! as String, bytes)));
    }
    final id = path.split('/').last;
    final file = files[id];
    if (file == null) return _refusal(404, 'File not found: $id.');
    if (path == '/drive/v3/files/$id' && request.method == 'GET') {
      if (query['alt'] != 'media') return _json(_described(id));
      return http.Response.bytes(
        file.bytes,
        200,
        headers: {'content-type': 'application/octet-stream'},
      );
    }
    if (path == '/upload/drive/v3/files/$id' && request.method == 'PATCH') {
      put(file.name, _uploaded(request).bytes, id: id);
      return _json(_described(id));
    }
    return _refusal(400, 'Unexpected request');
  }
}

void main() {
  late DateTime now;
  late _DriveOfGoogle google;
  late _FakeAuthorizer authorizer;
  late _SecretInMemory saved;
  late SystemGoogleDrive drive;

  SystemGoogleDrive driveOfAnotherWindow() => SystemGoogleDrive(
    authorizer: authorizer,
    savedConnection: saved,
    httpClient: MockClient(google.answer),
    clock: () => now,
  );

  GoogleAuthorization authorization(
    String accessToken, {
    String? refreshToken,
  }) => (
    accessToken: accessToken,
    expiresAt: now.add(const Duration(hours: 1)),
    refreshToken: refreshToken,
  );

  setUp(() {
    now = DateTime(2026, 12, 7, 10);
    google = _DriveOfGoogle();
    authorizer = _FakeAuthorizer()
      ..authorizationOfTheUser = authorization('jeton-1');
    saved = _SecretInMemory();
    drive = driveOfAnotherWindow();
  });

  final workbookBytes = Uint8List.fromList([31, 139, 8, 0, 255, 0, 13, 10]);

  group('connexion', () {
    test('sans connexion, aucun compte, et Drive demande de se connecter', () {
      expect(drive.connectedAccount(), completion(isNull));
      expect(drive.listFiles(), throwsA(isA<DriveConnectionRequired>()));
      expect(google.requests, isEmpty);
    });

    test('se connecter retient le compte que Google annonce', () async {
      expect(await drive.connect(), 'camille@example.org');

      expect(authorizer.proposedAccounts, [null]);
      expect(google.requests, ['GET /drive/v3/about']);
      expect(
        google.received.single.url.queryParameters['fields'],
        'user(emailAddress)',
      );
      expect(await drive.connectedAccount(), 'camille@example.org');
    });

    test('la connexion vaut pour les autres fenêtres', () async {
      await drive.connect();

      final otherWindow = driveOfAnotherWindow();
      expect(await otherWindow.connectedAccount(), 'camille@example.org');
      expect(await otherWindow.listFiles(), isEmpty);
    });

    test(
      'l\'utilisateur qui ferme la page de Google n\'est pas connecté',
      () async {
        authorizer.authorizationOfTheUser = null;

        expect(await drive.connect(), isNull);
        expect(await drive.connectedAccount(), isNull);
        expect(google.requests, isEmpty);
      },
    );

    test('annuler la connexion ferme la demande faite à Google', () {
      drive.cancelConnecting();
      expect(authorizer.cancellations, 1);
    });

    test('sans compte connecté, la page de Google se prépare', () async {
      await drive.connectedAccount();
      expect(authorizer.preparations, 1);

      await drive.connect();
      await drive.connectedAccount();
      expect(authorizer.preparations, 1);
    });

    test('se déconnecter oublie le compte, pour toutes les fenêtres', () async {
      await drive.connect();
      await drive.disconnect();

      expect(await drive.connectedAccount(), isNull);
      expect(await driveOfAnotherWindow().connectedAccount(), isNull);
      expect(drive.listFiles(), throwsA(isA<DriveConnectionRequired>()));
      await drive.connect();
      expect(authorizer.proposedAccounts, [null, null]);
    });

    test('sans les identifiants de Google, rien ne se connecte', () async {
      authorizer.isConfigured = false;

      expect(drive.isConfigured, isFalse);
      expect(await drive.connectedAccount(), isNull);
      expect(drive.connect(), throwsA(isA<GoogleAuthorizationFailure>()));
      expect(authorizer.proposedAccounts, isEmpty);
    });
  });

  group('accès qui expire', () {
    test('dans un navigateur, l\'accès expiré demande l\'utilisateur, et la '
        'page de Google propose son compte', () async {
      await drive.connect();
      now = now.add(const Duration(minutes: 59, seconds: 30));

      expect(await drive.connectedAccount(), isNull);
      await expectLater(
        drive.listFiles(),
        throwsA(isA<DriveConnectionRequired>()),
      );
      expect(authorizer.renewals, 1);

      authorizer.authorizationOfTheUser = authorization('jeton-2');
      google.acceptedToken = 'jeton-2';
      expect(await drive.connect(), 'camille@example.org');
      expect(authorizer.proposedAccounts, [null, 'camille@example.org']);
      expect(await drive.listFiles(), isEmpty);
    });

    test(
      'sur le bureau, l\'accès expiré se renouvelle sans l\'utilisateur',
      () async {
        authorizer.authorizationOfTheUser = authorization(
          'jeton-1',
          refreshToken: 'renouvellement',
        );
        await drive.connect();
        now = now.add(const Duration(hours: 2));
        authorizer.renewal = authorization(
          'jeton-2',
          refreshToken: 'renouvellement',
        );
        google.acceptedToken = 'jeton-2';

        expect(await drive.connectedAccount(), 'camille@example.org');
        expect(await drive.listFiles(), isEmpty);
        expect(authorizer.renewals, 1);

        // The renewed access is kept, for this window and the others.
        expect(await drive.listFiles(), isEmpty);
        expect(await driveOfAnotherWindow().listFiles(), isEmpty);
        expect(authorizer.renewals, 1);
      },
    );

    test(
      'sur le bureau, l\'autorisation retirée demande l\'utilisateur',
      () async {
        authorizer.authorizationOfTheUser = authorization(
          'jeton-1',
          refreshToken: 'renouvellement',
        );
        await drive.connect();
        now = now.add(const Duration(hours: 2));
        authorizer.renewal = null;

        await expectLater(
          drive.listFiles(),
          throwsA(isA<DriveConnectionRequired>()),
        );
        expect(await drive.connectedAccount(), isNull);
      },
    );

    test('un accès que Google refuse avant l\'heure est abandonné', () async {
      await drive.connect();
      google.acceptedToken = 'jeton-2';

      await expectLater(
        drive.listFiles(),
        throwsA(isA<DriveConnectionRequired>()),
      );
      expect(await drive.connectedAccount(), isNull);
    });

    test('sur le bureau, un accès refusé avant l\'heure se renouvelle au '
        'prochain appel', () async {
      authorizer.authorizationOfTheUser = authorization(
        'jeton-1',
        refreshToken: 'renouvellement',
      );
      await drive.connect();
      google.acceptedToken = 'jeton-2';
      authorizer.renewal = authorization(
        'jeton-2',
        refreshToken: 'renouvellement',
      );

      await expectLater(
        drive.listFiles(),
        throwsA(isA<DriveConnectionRequired>()),
      );
      expect(await drive.connectedAccount(), 'camille@example.org');
      expect(await drive.listFiles(), isEmpty);
    });
  });

  group('fichiers', () {
    setUp(() => drive.connect());

    test('la liste ne demande que les fichiers hors corbeille, les plus '
        'récents d\'abord, page après page', () async {
      google
        ..filesPerPage = 2
        ..put('Budget.excellium', workbookBytes)
        ..put('Ventes.excellium', workbookBytes)
        ..put('Jeté.excellium', workbookBytes, trashed: true)
        ..put(
          'Inventaire.excellium',
          workbookBytes,
          modifiedTime: '2026-11-28T08:05:00.000Z',
        );

      final files = await drive.listFiles();

      expect(files.map((file) => file.name), [
        'Budget.excellium',
        'Ventes.excellium',
        'Inventaire.excellium',
      ]);
      expect(files.last.id, 'fichier-4');
      expect(files.last.revision, 'revision-4');
      expect(files.last.modifiedAt.isUtc, isFalse);
      expect(
        files.last.modifiedAt.isAtSameMomentAs(
          DateTime.utc(2026, 11, 28, 8, 5),
        ),
        isTrue,
      );
      final lists = google.received.skip(1).toList();
      expect(lists.map((request) => request.url.queryParameters['pageToken']), [
        null,
        '2',
      ]);
      final asked = lists.first.url.queryParameters;
      expect(
        asked['q'],
        "trashed = false and mimeType != 'application/vnd.google-apps.folder'",
      );
      expect(asked['orderBy'], 'modifiedTime desc');
      expect(asked['fields'], contains('headRevisionId'));
    });

    test('décrire un fichier donne sa révision', () async {
      final id = google.put('Budget.excellium', workbookBytes);

      final file = await drive.describe(id);

      expect(file?.name, 'Budget.excellium');
      expect(file?.revision, 'revision-1');
    });

    test('un fichier supprimé ou à la corbeille n\'est plus décrit', () async {
      final id = google.put('Jeté.excellium', workbookBytes, trashed: true);

      expect(await drive.describe(id), isNull);
      expect(await drive.describe('inconnu'), isNull);
    });

    test('lire un fichier le décrit d\'abord, puis rend son contenu', () async {
      final id = google.put('Budget.excellium', workbookBytes);

      final read = await drive.read(id);

      expect(read.bytes, workbookBytes);
      expect(read.file.revision, 'revision-1');
      expect(google.requests.skip(1), [
        'GET /drive/v3/files/$id',
        'GET /drive/v3/files/$id',
      ]);
      expect(google.received.last.url.queryParameters['alt'], 'media');
    });

    test('lire un fichier qui n\'est plus là le dit', () {
      expect(drive.read('inconnu'), throwsA(isA<DriveFileMissing>()));
    });

    test('créer un fichier envoie son nom et son contenu', () async {
      final file = await drive.create(
        name: 'Budget 2027.excellium',
        bytes: workbookBytes,
      );

      expect(file.name, 'Budget 2027.excellium');
      expect(google.files[file.id]?.bytes, workbookBytes);
      expect(google.files[file.id]?.revision, file.revision);
      expect(google.requests.last, 'POST /upload/drive/v3/files');
    });

    test('écraser un fichier change son contenu et sa révision', () async {
      final id = google.put('Budget.excellium', [1, 2, 3]);

      final file = await drive.overwrite(fileId: id, bytes: workbookBytes);

      expect(file.id, id);
      expect(file.name, 'Budget.excellium');
      expect(file.revision, 'revision-2');
      expect(google.files[id]?.bytes, workbookBytes);
      expect(google.requests.last, 'PATCH /upload/drive/v3/files/$id');
    });

    test('écraser un fichier qui n\'est plus là le dit', () {
      expect(
        drive.overwrite(fileId: 'inconnu', bytes: workbookBytes),
        throwsA(isA<DriveFileMissing>()),
      );
    });

    test('un fichier déplacé dans un Drive partagé reste demandé', () async {
      final id = google.put('Budget.excellium', [1, 2, 3]);

      await drive.read(id);
      await drive.overwrite(fileId: id, bytes: workbookBytes);

      expect(
        google.received
            .skip(1)
            .map((request) => request.url.queryParameters['supportsAllDrives']),
        everyElement('true'),
      );
    });

    test('un autre refus de Google remonte tel quel', () async {
      final refusing = SystemGoogleDrive(
        authorizer: authorizer,
        savedConnection: saved,
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'error': {'code': 403, 'message': 'Rate Limit Exceeded'},
            }),
            403,
            headers: {'content-type': 'application/json'},
          ),
        ),
        clock: () => now,
      );

      await expectLater(
        refusing.listFiles(),
        throwsA(
          isA<Exception>().having(
            (error) => '$error',
            'message',
            contains('Rate Limit Exceeded'),
          ),
        ),
      );
      expect(await refusing.connectedAccount(), 'camille@example.org');
    });
  });
}
