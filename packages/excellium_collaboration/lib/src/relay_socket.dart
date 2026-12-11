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
/// same place. `null` when [typed] names no server that way.
Uri? relayAddressFrom(String typed) {
  final address = Uri.tryParse(typed.trim());
  if (address == null || address.host.isEmpty) return null;
  return switch (address.scheme) {
    'ws' || 'wss' => address,
    'http' => address.replace(scheme: 'ws'),
    'https' => address.replace(scheme: 'wss'),
    _ => null,
  };
}
