import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:test/test.dart';

void main() {
  group('l\'adresse du relais saisie', () {
    test('ws:// et wss:// sont gardés tels quels', () {
      expect(
        relayAddressFrom('ws://localhost:5180'),
        Uri.parse('ws://localhost:5180'),
      );
      expect(
        relayAddressFrom('wss://relais.exemple.fr/excellium'),
        Uri.parse('wss://relais.exemple.fr/excellium'),
      );
    });

    test('http:// et https:// deviennent ws:// et wss://, au même '
        'endroit', () {
      expect(
        relayAddressFrom('http://localhost:5180'),
        Uri.parse('ws://localhost:5180'),
      );
      expect(
        relayAddressFrom('https://relais.exemple.fr:8443/excellium'),
        Uri.parse('wss://relais.exemple.fr:8443/excellium'),
      );
    });

    test('sans schéma, c\'est wss://, celui d\'un relais sur internet', () {
      expect(
        relayAddressFrom('relais.exemple.fr'),
        Uri.parse('wss://relais.exemple.fr'),
      );
      expect(
        relayAddressFrom('relais.exemple.fr:8443/excellium'),
        Uri.parse('wss://relais.exemple.fr:8443/excellium'),
      );
    });

    test('les espaces autour et les barres finales ne comptent pas', () {
      expect(
        relayAddressFrom('  http://localhost:5180/  '),
        Uri.parse('ws://localhost:5180'),
      );
      expect(
        relayAddressFrom('wss://relais.exemple.fr/excellium//'),
        Uri.parse('wss://relais.exemple.fr/excellium'),
      );
    });

    test('ce qui ne nomme pas un serveur n\'est pas une adresse', () {
      for (final typed in ['', '   ', 'ftp://relais.exemple.fr', 'ws://']) {
        expect(relayAddressFrom(typed), isNull, reason: typed);
      }
    });
  });

  group('le code du partage', () {
    final onTheInternet = Uri.parse('wss://relais.exemple.fr');
    final local = Uri.parse('ws://localhost:5180');
    final withPortAndPath = Uri.parse('wss://relais.exemple.fr:8443/excellium');

    test('donne la salle et le relais, sans wss://, son schéma '
        'habituel', () {
      expect(
        sharingCode('abcd2345ef', onTheInternet),
        'abcd2345ef@relais.exemple.fr',
      );
      expect(
        sharingCode('abcd2345ef', withPortAndPath),
        'abcd2345ef@relais.exemple.fr:8443/excellium',
      );
      expect(
        sharingCode('abcd2345ef', local),
        'abcd2345ef@ws://localhost:5180',
      );
    });

    test('sans relais, c\'est la salle seule', () {
      expect(sharingCode('abcd2345ef', null), 'abcd2345ef');
    });

    test('se relit en sa salle et son relais', () {
      for (final relay in [onTheInternet, local, withPortAndPath]) {
        expect(roomAndRelayOf(sharingCode('abcd2345ef', relay)), (
          room: 'abcd2345ef',
          relay: relay,
        ), reason: '$relay');
      }
    });

    test('un code sans relais donne la salle seule', () {
      expect(roomAndRelayOf(' abcd2345ef '), (room: 'abcd2345ef', relay: null));
    });

    test('un code sans salle, ou dont le relais n\'est pas une adresse, '
        'n\'est pas un code', () {
      for (final code in [
        '',
        '  ',
        '@relais.exemple.fr',
        'abcd2345ef@',
        'abcd2345ef@ftp://relais.exemple.fr',
      ]) {
        expect(roomAndRelayOf(code), isNull, reason: code);
      }
    });
  });

  test('l\'adresse d\'une salle sur le relais, en hôte ou en invité', () {
    expect(
      roomAddress(Uri.parse('ws://localhost:5180'), 'abcd2345ef', asHost: true),
      Uri.parse('ws://localhost:5180/rooms/abcd2345ef?role=host'),
    );
    expect(
      roomAddress(
        Uri.parse('wss://relais.exemple.fr/excellium/'),
        'abcd2345ef',
        asHost: false,
      ),
      Uri.parse('wss://relais.exemple.fr/excellium/rooms/abcd2345ef'),
    );
  });

  test('un nouveau code de salle se lit à voix haute sans confusion', () {
    final codes = {for (var index = 0; index < 200; index++) newRoomCode()};
    expect(codes, hasLength(200));
    for (final code in codes) {
      expect(code, matches(RegExp(r'^[a-hjkmnp-z2-9]{10}$')));
    }
  });
}
