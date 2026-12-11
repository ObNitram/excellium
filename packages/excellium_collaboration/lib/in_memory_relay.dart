/// Kept out of `excellium_collaboration.dart`: only tests need this relay.
library;

import 'dart:async';
import 'dart:convert';

import 'src/relay_socket.dart';

/// A relay kept in memory, that behaves like the one in `relay/` at the root
/// of the repository: the peers of a room are numbered `p1`, `p2`… in their
/// order of arrival, the first one left becomes the host when the host
/// leaves, and the data of a message goes to its recipients as it came.
final class InMemoryRelay {
  final Map<String, _Room> _rooms = {};

  /// While false, connecting fails, as with a relay out of reach.
  bool isReachable = true;

  int get roomCount => _rooms.length;

  /// The peers of the room [roomId], in their order of arrival.
  List<String> peersOf(String roomId) => [
    for (final socket
        in _rooms[roomId]?._peersInJoinOrder ?? const <InMemoryRelaySocket>[])
      socket.peerId!,
  ];

  /// The host of the room [roomId], `null` without the room.
  String? hostOf(String roomId) => _rooms[roomId]?._host?.peerId;

  /// Opens `<relay>/rooms/<room>`, with `?role=host` to open the room: a
  /// [RelaySocketOpener].
  Future<InMemoryRelaySocket> openSocket(Uri address) async {
    await Future<void>.delayed(Duration.zero);
    final segments = address.pathSegments;
    final roomId =
        segments.length >= 2 && segments[segments.length - 2] == 'rooms'
        ? segments.last
        : '';
    if (!isReachable) throw StateError('Relais injoignable : $address');
    // The relay answers 400 to such an address, which fails the connection.
    if (!_roomIdPattern.hasMatch(roomId)) {
      throw ArgumentError.value(address, 'address', 'Salle invalide');
    }
    final socket = InMemoryRelaySocket._(this);
    final asHost = address.queryParameters['role'] == 'host';
    switch ((_rooms[roomId], asHost)) {
      case (_?, true):
        socket._end(closeCode: RelayCloseCodes.roomAlreadyHosted);
      case (null, false):
        socket._end(closeCode: RelayCloseCodes.roomNotFound);
      case (final room?, false):
        room._add(socket, asHost: false);
      case (null, true):
        (_rooms[roomId] = _Room(roomId))._add(socket, asHost: true);
    }
    return socket;
  }

  /// Ends the connection of the peer [peerId] of the room [roomId] without a
  /// close frame, as a lost network does: the room sees it leave.
  void loseConnection(String roomId, String peerId) {
    for (final socket in [...?_rooms[roomId]?._peersInJoinOrder]) {
      if (socket.peerId == peerId) socket._end(closeCode: null);
    }
  }

  void _leave(InMemoryRelaySocket socket) {
    final room = socket._room;
    if (room == null) return;
    socket._room = null;
    room._remove(socket);
    if (room._peersInJoinOrder.isEmpty) _rooms.remove(room.id);
  }
}

final _roomIdPattern = RegExp(r'^[A-Za-z0-9_-]{4,64}$');

/// One connection to an [InMemoryRelay].
final class InMemoryRelaySocket implements RelaySocket {
  InMemoryRelaySocket._(this._relay);

  final InMemoryRelay _relay;
  final _messages = StreamController<String>();
  _Room? _room;
  int? _closeCode;

  /// Given by the room when the peer joins it.
  String? peerId;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  int? get closeCode => _closeCode;

  /// `{"to": "host" | "all" | "<peer>", "data": …}`, as to the relay; anything
  /// else is dropped.
  @override
  void send(String message) {
    final room = _room;
    if (room == null) return;
    final Object? envelope;
    try {
      envelope = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (envelope case {'to': final String to, 'data': final data}) {
      room._relay(this, to, data);
    }
  }

  @override
  Future<void> close() async => _end(closeCode: _normalClosure);

  static const _normalClosure = 1000;

  void _receive(Map<String, Object?> message) {
    if (!_messages.isClosed) _messages.add(jsonEncode(message));
  }

  void _end({required int? closeCode}) {
    if (_messages.isClosed) return;
    _relay._leave(this);
    _closeCode = closeCode;
    unawaited(_messages.close());
  }
}

final class _Room {
  _Room(this.id);

  final String id;
  final List<InMemoryRelaySocket> _peersInJoinOrder = [];
  InMemoryRelaySocket? _host;
  int _lastPeerNumber = 0;

  void _add(InMemoryRelaySocket socket, {required bool asHost}) {
    final peerId = 'p${++_lastPeerNumber}';
    socket
      ..peerId = peerId
      .._room = this;
    if (asHost) _host = socket;
    socket._receive({
      'type': 'welcome',
      'you': peerId,
      'host': _host!.peerId,
      'peers': [for (final other in _peersInJoinOrder) other.peerId],
    });
    for (final other in _peersInJoinOrder) {
      other._receive({'type': 'joined', 'peer': peerId});
    }
    _peersInJoinOrder.add(socket);
  }

  void _remove(InMemoryRelaySocket socket) {
    if (!_peersInJoinOrder.remove(socket)) return;
    for (final other in _peersInJoinOrder) {
      other._receive({'type': 'left', 'peer': socket.peerId});
    }
    if (!identical(_host, socket)) return;
    _host = _peersInJoinOrder.firstOrNull;
    final host = _host;
    if (host == null) return;
    for (final other in _peersInJoinOrder) {
      other._receive({'type': 'host', 'peer': host.peerId});
    }
  }

  void _relay(InMemoryRelaySocket sender, String recipient, Object? data) {
    if (!_peersInJoinOrder.contains(sender)) return;
    final message = {'type': 'message', 'from': sender.peerId, 'data': data};
    final recipients = switch (recipient) {
      'host' => [
        if (_host case final host? when !identical(host, sender)) host,
      ],
      'all' => [
        for (final peer in _peersInJoinOrder)
          if (!identical(peer, sender)) peer,
      ],
      _ => [
        for (final peer in _peersInJoinOrder)
          if (peer.peerId == recipient && !identical(peer, sender)) peer,
      ],
    };
    for (final peer in recipients) {
      peer._receive(message);
    }
  }
}
