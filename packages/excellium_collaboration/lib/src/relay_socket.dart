/// One connection to the relay, carrying text messages both ways. The network
/// library lives in the application: this package only knows this interface.
abstract interface class RelaySocket {
  /// Ends when the connection closes, whoever closes it.
  Stream<String> get messages;

  /// Once [messages] has ended: the code of the close frame, `null` without
  /// one (a lost connection).
  int? get closeCode;

  void send(String message);

  Future<void> close();
}

/// Throws when the relay cannot be reached.
typedef RelaySocketOpener = Future<RelaySocket> Function(Uri address);

/// The codes the relay closes a connection with, when the room does not let
/// it in.
abstract final class RelayCloseCodes {
  static const roomNotFound = 4404;
  static const roomAlreadyHosted = 4409;
}

/// The address of the WebSocket of [room] on the relay at [relay] (`ws://` or
/// `wss://`, possibly with a path in front).
Uri roomAddress(Uri relay, String room, {required bool asHost}) =>
    relay.replace(
      pathSegments: [
        ...relay.pathSegments.where((segment) => segment.isNotEmpty),
        'rooms',
        room,
      ],
      queryParameters: asHost ? const {'role': 'host'} : null,
    );

/// The relay at the address [typed] by someone: `ws://` or `wss://`, or the
/// `http://` or `https://` address of the relay, whose WebSockets are at the
/// same place. Without any of them, `wss://`, the scheme of a relay on the
/// internet (`relais.exemple.fr`). `null` when [typed] names no server.
Uri? relayAddressFrom(String typed) {
  final trimmed = typed.trim();
  final parsed = Uri.tryParse(
    trimmed.contains('://') ? trimmed : '$_usualRelayScheme://$trimmed',
  );
  if (parsed == null || parsed.host.isEmpty) return null;
  final address = parsed.replace(
    path: parsed.path.replaceFirst(RegExp(r'/+$'), ''),
  );
  return switch (address.scheme) {
    'ws' || 'wss' => address,
    'http' => address.replace(scheme: 'ws'),
    'https' => address.replace(scheme: 'wss'),
    _ => null,
  };
}

const _usualRelayScheme = 'wss';

/// What someone needs to join the room [room] of the relay at [relay]:
/// `<room>@<relay>`, the relay without `wss://`, its usual scheme
/// (`hyc8388mez@relais.exemple.fr`, `hyc8388mez@ws://localhost:5180`). The
/// room alone without [relay].
String sharingCode(String room, Uri? relay) => switch (relay) {
  null => room,
  final relay when relay.scheme == _usualRelayScheme =>
    '$room@${relay.toString().substring('$_usualRelayScheme://'.length)}',
  final relay => '$room@$relay',
};

/// The room and the relay of a [sharingCode]. The relay is `null` when the
/// code gives the room alone. `null` when [code] names no room, or a relay
/// that is not an address.
({String room, Uri? relay})? roomAndRelayOf(String code) {
  final trimmed = code.trim();
  final separator = trimmed.indexOf('@');
  if (separator < 0) {
    return trimmed.isEmpty ? null : (room: trimmed, relay: null);
  }
  final room = trimmed.substring(0, separator).trim();
  final relay = relayAddressFrom(trimmed.substring(separator + 1));
  if (room.isEmpty || relay == null) return null;
  return (room: room, relay: relay);
}
