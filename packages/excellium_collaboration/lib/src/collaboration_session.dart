import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:excellium_core/excellium_core.dart';
import 'package:meta/meta.dart';

import 'presence.dart';
import 'relay_socket.dart';
import 'shared_store.dart';
import 'store_operations.dart';

enum CollaborationStatus {
  /// Waiting for the relay to let this device into the room.
  connecting,

  /// A guest waiting for the copy of the host.
  synchronizing,

  /// In the room, with a copy up to date.
  connected,

  /// The connection was lost; the session tries again every few seconds. The
  /// edits made meanwhile wait to be sent.
  reconnecting,

  /// For good: the workbook is again edited here only. See
  /// [CollaborationState.end].
  ended,
}

enum CollaborationEnd {
  /// This device left the room.
  left,

  /// The host stopped sharing the workbook.
  stoppedByHost,

  /// No room has this code, or the room closed while this device was away.
  roomNotFound,

  /// The host sent an edit this version of the application cannot apply: the
  /// copy here would no longer be the same as the others.
  incompatibleVersion,
}

@immutable
final class CollaborationState {
  const CollaborationState({
    required this.room,
    required this.status,
    required this.isHost,
    required this.me,
    required this.others,
    this.end,
  });

  final String room;
  final CollaborationStatus status;
  final bool isHost;

  /// `null` until the relay lets this device in.
  final Participant? me;

  /// In the order of their arrival in the room.
  final List<Participant> others;

  /// Why the session ended, once [status] is [CollaborationStatus.ended].
  final CollaborationEnd? end;
}

/// Thrown by an edit of a guest that the host could not apply, because it was
/// made on a copy that missed the latest edits of the others (a row deleted
/// meanwhile, for instance). Nothing of it was written anywhere.
final class SharedEditRefused implements Exception {
  const SharedEditRefused();

  @override
  String toString() =>
      'SharedEditRefused(la modification croisait celle d\'un autre '
      'participant)';
}

/// Thrown by an edit of a guest still waiting for the host when the session
/// ended: it was not written anywhere.
final class SharedEditLost implements Exception {
  const SharedEditLost();

  @override
  String toString() => 'SharedEditLost(le partage s\'est arrêté avant)';
}

/// A code nobody guesses, easy to read aloud: no 0 and O, no 1, I and l.
String newRoomCode() {
  const alphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
  final random = Random.secure();
  return [
    for (var index = 0; index < 10; index++)
      alphabet[random.nextInt(alphabet.length)],
  ].join();
}

/// This device in a room of the relay, for one shared workbook.
///
/// The relay only passes the messages on. The consistency of the copies is
/// the job of the host, one of the participants: every edit goes to it, it
/// writes the edits one after the other and numbers them, and every guest
/// applies them in that order (see [SharedStore]). A guest that joins first
/// receives the whole workbook from the host, with the number of the last edit
/// it holds.
///
/// When the host leaves, the relay hands its role to the participant that
/// arrived first among the others, whose copy holds every edit the host sent
/// before leaving. The guests then send it the edits that were still waiting.
///
/// The messages between participants, in the `data` of the relay:
/// - `presence`: a participant's name, sheet and selection, to all;
/// - `sync`: a guest asks the host for the workbook; `snapshot` answers;
/// - `edits`: the writes of an edit of a guest, to the host;
/// - `ordered`: an edit as the host wrote it, with its number, to all;
/// - `refused`: the host could not apply an edit, to its author;
/// - `known`: the host already applied this edit, to its author, which sent
///   it again after losing its connection;
/// - `closing`: the host stops sharing, to all.
final class CollaborationSession implements WorkbookSharing {
  CollaborationSession._({
    required this.room,
    required this._store,
    required this._relay,
    required this._openSocket,
    required this._name,
    required bool asHost,
    required this._workbookName,
    required this._onWorkbookNameOfHost,
  }) : _asksToBeHost = asHost,
       _holdsSharedWorkbook = asHost {
    _state = CollaborationState(
      room: room,
      status: CollaborationStatus.connecting,
      isHost: asHost,
      me: null,
      others: const [],
    );
    unawaited(_connect());
  }

  /// Opens a new room, whose host is this device: [store] holds the reference
  /// copy of the workbook.
  factory CollaborationSession.host({
    required SharedStore store,
    required Uri relay,
    required RelaySocketOpener openSocket,
    required String name,
    required String Function() workbookName,
    String? room,
  }) => CollaborationSession._(
    room: room ?? newRoomCode(),
    store: store,
    relay: relay,
    openSocket: openSocket,
    name: name,
    asHost: true,
    workbookName: workbookName,
    onWorkbookNameOfHost: (_) {},
  );

  /// Joins [room] as a guest: [store] becomes a copy of the host's workbook,
  /// whatever it held. [onWorkbookNameOfHost] receives the name the host gives
  /// it.
  factory CollaborationSession.join({
    required String room,
    required SharedStore store,
    required Uri relay,
    required RelaySocketOpener openSocket,
    required String name,
    required String Function() workbookName,
    required void Function(String name) onWorkbookNameOfHost,
  }) => CollaborationSession._(
    room: room,
    store: store,
    relay: relay,
    openSocket: openSocket,
    name: name,
    asHost: false,
    workbookName: workbookName,
    onWorkbookNameOfHost: onWorkbookNameOfHost,
  );

  final String room;
  final SharedStore _store;
  final Uri _relay;
  final RelaySocketOpener _openSocket;
  final String Function() _workbookName;
  final void Function(String name) _onWorkbookNameOfHost;
  String _name;

  static const _reconnectionDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];

  /// The presence is sent at most this often while the selection moves.
  static const _presenceInterval = Duration(milliseconds: 60);

  final _changes = StreamController<CollaborationState>.broadcast();
  final _refusals = StreamController<void>.broadcast();
  late CollaborationState _state;

  RelaySocket? _socket;
  StreamSubscription<String>? _subscription;
  bool _asksToBeHost;
  bool _isHost = false;
  bool _hasBeenInTheRoom = false;
  String? _myPeerId;
  String? _hostPeerId;
  int _failedConnections = 0;
  Timer? _reconnection;
  bool _isEnded = false;

  /// The number of the last edit written here.
  int _lastSequence = 0;

  /// A guest's copy is up to date once the host's workbook has been written
  /// here; the edits ordered before that wait in [_orderedBeforeSnapshot].
  bool _hasSnapshot = false;
  final List<Map<String, Object?>> _orderedBeforeSnapshot = [];

  /// From the start on the host, and on a guest from its first snapshot on:
  /// the edits of this device are then shared.
  bool _holdsSharedWorkbook;

  /// The edits the host has ordered, to recognize those a guest sends again.
  final Set<String> _orderedBatchIds = {};

  /// The edits of this guest sent to the host and not yet ordered, oldest
  /// first.
  final LinkedHashMap<String, _PendingEdit> _pendingEdits = LinkedHashMap();

  /// The edits this host wrote while its connection was lost: if a guest took
  /// over meanwhile, they are sent to it once this device is back as a guest.
  final List<List<Map<String, Object?>>> _publishedWhileAway = [];

  /// The relay's messages, handled one at a time and in order.
  Future<void> _handling = Future.value();

  final Map<String, Participant> _others = {};
  SheetId? _mySheetId;
  SharedSelection? _mySelection;
  Timer? _presenceThrottle;
  bool _presenceToSend = false;

  CollaborationState get state => _state;

  Stream<CollaborationState> get changes => _changes.stream;

  /// An event for each edit of this device that the host refused: its author
  /// gets a [SharedEditRefused], but whoever made it should be told too.
  Stream<void> get refusedEdits => _refusals.stream;

  // ---------------------------------------------------------------------------
  // WorkbookSharing

  @override
  bool get ordersEdits => _isHost;

  @override
  bool get holdsSharedWorkbook => _holdsSharedWorkbook;

  @override
  void published(List<StoreOperation> operations) {
    _lastSequence++;
    final batchId = newId();
    _orderedBatchIds.add(batchId);
    final encoded = [for (final operation in operations) operation.toJson()];
    final sent = _send('all', {
      'kind': 'ordered',
      'sequence': _lastSequence,
      'author': _myPeerId,
      'batch': batchId,
      'operations': encoded,
    });
    if (!sent) _publishedWhileAway.add(encoded);
  }

  @override
  Future<void> submitted(List<StoreOperation> operations) {
    if (_isEnded) return Future.error(const SharedEditLost());
    final batchId = newId();
    final pending = _PendingEdit([
      for (final operation in operations) operation.toJson(),
    ]);
    _pendingEdits[batchId] = pending;
    if (_isHost) {
      // This guest became the host while the edit was being made.
      _handling = _handling.then((_) => _orderPendingEditsAsHost());
    } else if (_canSendEdits) {
      _sendEdits(batchId, pending);
    }
    return pending.done.future;
  }

  bool get _canSendEdits =>
      _socket != null && _hasSnapshot && !_isHost && _hostPeerId != null;

  void _sendEdits(String batchId, _PendingEdit pending) => _send('host', {
    'kind': 'edits',
    'batch': batchId,
    'operations': pending.operations,
  });

  // ---------------------------------------------------------------------------
  // Presence

  /// What this device shows the others: the sheet it looks at and what is
  /// selected in it.
  void showPosition(SheetId? sheetId, SharedSelection? selection) {
    if (sheetId == _mySheetId && selection == _mySelection) return;
    _mySheetId = sheetId;
    _mySelection = selection;
    _updateState();
    _presenceToSend = true;
    if (_presenceThrottle?.isActive ?? false) return;
    _sendPresence();
    _presenceThrottle = Timer(_presenceInterval, () {
      if (_presenceToSend) _sendPresence();
    });
  }

  void rename(String name) {
    if (name == _name) return;
    _name = name;
    _updateState();
    _sendPresence();
  }

  void _sendPresence({String to = 'all'}) {
    _presenceToSend = false;
    _send(to, {
      'kind': 'presence',
      'name': _name,
      'sheet': _mySheetId?.value,
      'selection': _mySelection?.toJson(),
    });
  }

  // ---------------------------------------------------------------------------
  // Leaving

  /// The host closes the room for everyone; a guest leaves it alone. The copy
  /// of the workbook stays on this device, edited here only from then on.
  Future<void> leave() async {
    if (_isEnded) return;
    if (_isHost) _send('all', {'kind': 'closing'});
    await _end(CollaborationEnd.left);
  }

  Future<void> _end(CollaborationEnd end) async {
    if (_isEnded) return;
    _isEnded = true;
    _reconnection?.cancel();
    _presenceThrottle?.cancel();
    _store.sharing = null;
    for (final pending in _pendingEdits.values) {
      pending.done.completeError(const SharedEditLost());
    }
    _pendingEdits.clear();
    _state = CollaborationState(
      room: room,
      status: CollaborationStatus.ended,
      isHost: _isHost,
      me: _state.me,
      others: const [],
      end: end,
    );
    _changes.add(_state);
    final socket = _socket;
    _socket = null;
    await _subscription?.cancel();
    await socket?.close();
    await _changes.close();
    await _refusals.close();
  }

  void _refuse(_PendingEdit pending) {
    pending.done.completeError(const SharedEditRefused());
    _refusals.add(null);
  }

  // ---------------------------------------------------------------------------
  // Connection

  Future<void> _connect() async {
    if (_isEnded) return;
    final RelaySocket socket;
    try {
      socket = await _openSocket(
        roomAddress(_relay, room, asHost: _asksToBeHost),
      );
    } on Object {
      _scheduleReconnection();
      return;
    }
    if (_isEnded) {
      await socket.close();
      return;
    }
    _socket = socket;
    _subscription = socket.messages.listen(
      // A message that fails is reported, and does not stop the next ones.
      (message) => _handling = _handling
          .then((_) => _handle(message))
          .catchError(Zone.current.handleUncaughtError),
      // A failing connection ends its stream afterwards, which reconnects.
      onError: (Object _) {},
      onDone: () => _handling = _handling.then((_) => _closed(socket)),
    );
  }

  Future<void> _closed(RelaySocket socket) async {
    if (_isEnded || !identical(socket, _socket)) return;
    _socket = null;
    _hostPeerId = null;
    switch (socket.closeCode) {
      case RelayCloseCodes.roomAlreadyHosted:
        // A guest took over while this host was away: it comes back as a
        // guest, and gets the workbook as the room has it now.
        _asksToBeHost = false;
        unawaited(_connect());
      case RelayCloseCodes.roomNotFound:
        await _end(CollaborationEnd.roomNotFound);
      default:
        _scheduleReconnection();
    }
  }

  void _scheduleReconnection() {
    if (_isEnded) return;
    final delay =
        _reconnectionDelays[min(
          _failedConnections,
          _reconnectionDelays.length - 1,
        )];
    _failedConnections++;
    _others.clear();
    _updateState(
      status: _hasBeenInTheRoom
          ? CollaborationStatus.reconnecting
          : CollaborationStatus.connecting,
    );
    _reconnection?.cancel();
    _reconnection = Timer(delay, _connect);
  }

  /// False when the connection is lost, even if the session does not know it
  /// yet.
  bool _send(String to, Map<String, Object?> data) {
    final socket = _socket;
    if (socket == null) return false;
    try {
      socket.send(jsonEncode({'to': to, 'data': data}));
      return true;
    } on Object {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Messages of the relay

  Future<void> _handle(String message) async {
    if (_isEnded) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message);
    } on FormatException {
      return;
    }
    switch (decoded) {
      case {
        'type': 'welcome',
        'you': final String you,
        'host': final String host,
        'peers': final List<Object?> peers,
      }:
        await _welcomed(you, host, peers.whereType<String>());
      case {'type': 'joined', 'peer': final String peer}:
        _others[peer] = Participant(
          peerId: peer,
          name: '',
          isHost: peer == _hostPeerId,
        );
        _updateState();
        _sendPresence(to: peer);
      case {'type': 'left', 'peer': final String peer}:
        _others.remove(peer);
        _updateState();
      case {'type': 'host', 'peer': final String peer}:
        await _hostChanged(peer);
      case {
        'type': 'message',
        'from': final String from,
        'data': final Map<String, Object?> data,
      }:
        await _received(from, data);
    }
  }

  Future<void> _welcomed(String me, String host, Iterable<String> peers) async {
    _failedConnections = 0;
    _hasBeenInTheRoom = true;
    _myPeerId = me;
    _hostPeerId = host;
    _isHost = me == host;
    _others
      ..clear()
      ..addAll({
        for (final peer in peers)
          peer: Participant(peerId: peer, name: '', isHost: peer == host),
      });
    _store.sharing = this;
    if (_isHost) {
      // Back in a room nobody else kept: the edits written while away have no
      // one to go to.
      _publishedWhileAway.clear();
      _hasSnapshot = true;
      _holdsSharedWorkbook = true;
      _updateState(status: CollaborationStatus.connected);
    } else {
      _hasSnapshot = false;
      _orderedBeforeSnapshot.clear();
      _updateState(status: CollaborationStatus.synchronizing);
      _send('host', {'kind': 'sync'});
    }
    _sendPresence();
  }

  Future<void> _hostChanged(String host) async {
    _hostPeerId = host;
    for (final MapEntry(:key, :value) in _others.entries.toList()) {
      _others[key] = value.copyWith(isHost: key == host);
    }
    if (host != _myPeerId) {
      _updateState();
      // What was sent to the former host may have been lost with it; the new
      // host recognizes what it already has.
      if (_socket != null && !_hasSnapshot) _send('host', {'kind': 'sync'});
      if (_canSendEdits) {
        for (final MapEntry(:key, :value) in _pendingEdits.entries) {
          _sendEdits(key, value);
        }
      }
      return;
    }
    _isHost = true;
    _asksToBeHost = true;
    _hasSnapshot = true;
    _holdsSharedWorkbook = true;
    _updateState(status: CollaborationStatus.connected);
    await _orderPendingEditsAsHost();
  }

  /// This copy is now the reference: the edits of this device that the former
  /// host had not ordered are written here, in the order they were made.
  Future<void> _orderPendingEditsAsHost() async {
    for (final MapEntry(key: batchId, value: pending)
        in _pendingEdits.entries.toList()) {
      _pendingEdits.remove(batchId);
      await _orderAsHost(
        author: _myPeerId!,
        batchId: batchId,
        encodedOperations: pending.operations,
        onRefused: () => _refuse(pending),
      );
      if (!pending.done.isCompleted) pending.done.complete();
    }
  }

  Future<void> _received(String from, Map<String, Object?> data) async {
    switch (data['kind']) {
      case 'presence':
        _others[from] =
            (_others[from] ??
                    Participant(
                      peerId: from,
                      name: '',
                      isHost: from == _hostPeerId,
                    ))
                .copyWith(
                  name: data['name'] is String ? data['name']! as String : '',
                  sheetId: data['sheet'] is String
                      ? SheetId(data['sheet']! as String)
                      : null,
                  selection: SharedSelection.fromJson(data['selection']),
                  clearPosition: data['sheet'] is! String,
                );
        _updateState();
      case 'sync' when _isHost:
        await _sendSnapshot(to: from);
      case 'snapshot' when !_isHost && from == _hostPeerId:
        await _receivedSnapshot(data);
      case 'edits' when _isHost:
        await _receivedEditsOfGuest(from, data);
      case 'ordered' when !_isHost && from == _hostPeerId:
        if (_hasSnapshot) {
          await _applyOrdered(data);
        } else {
          _orderedBeforeSnapshot.add(data);
        }
      case 'refused':
        if (_pendingEdits.remove(data['batch']) case final pending?) {
          _refuse(pending);
        }
      case 'known':
        _pendingEdits.remove(data['batch'])?.done.complete();
      case 'closing' when from == _hostPeerId:
        await _end(CollaborationEnd.stoppedByHost);
    }
  }

  // ---------------------------------------------------------------------------
  // Host

  Future<void> _sendSnapshot({required String to}) async {
    late int sequence;
    final content = await _store.readWholeWorkbook(
      whenRead: () => sequence = _lastSequence,
    );
    _send(to, {
      'kind': 'snapshot',
      'sequence': sequence,
      'name': _workbookName(),
      'workbook': base64Encode(encodeWorkbookFile(content)),
    });
  }

  Future<void> _receivedEditsOfGuest(
    String author,
    Map<String, Object?> data,
  ) async {
    final batchId = data['batch'];
    final operations = data['operations'];
    if (batchId is! String || operations is! List<Object?>) return;
    if (_orderedBatchIds.contains(batchId)) {
      _send(author, {'kind': 'known', 'batch': batchId});
      return;
    }
    await _orderAsHost(
      author: author,
      batchId: batchId,
      encodedOperations: operations,
      onRefused: () => _send(author, {'kind': 'refused', 'batch': batchId}),
    );
  }

  Future<void> _orderAsHost({
    required String author,
    required String batchId,
    required List<Object?> encodedOperations,
    required void Function() onRefused,
  }) async {
    final List<StoreOperation> operations;
    try {
      operations = [
        for (final operation in encodedOperations)
          StoreOperation.fromJson(operation),
      ];
    } on FormatException {
      onRefused();
      return;
    }
    final written = await _store.applyEditOfGuest(
      operations,
      whenWritten: () {
        _lastSequence++;
        _orderedBatchIds.add(batchId);
        _send('all', {
          'kind': 'ordered',
          'sequence': _lastSequence,
          'author': author,
          'batch': batchId,
          'operations': encodedOperations,
        });
      },
    );
    if (!written) onRefused();
  }

  // ---------------------------------------------------------------------------
  // Guest

  Future<void> _receivedSnapshot(Map<String, Object?> data) async {
    final sequence = data['sequence'];
    final workbook = data['workbook'];
    if (sequence is! int || workbook is! String) return;
    final WorkbookContent content;
    try {
      content = decodeWorkbookFile(base64Decode(workbook));
    } on Object {
      await _end(CollaborationEnd.incompatibleVersion);
      return;
    }
    await _store.replaceWholeWorkbook(
      content,
      whenReplaced: () {
        _lastSequence = sequence;
        _hasSnapshot = true;
        _holdsSharedWorkbook = true;
      },
    );
    if (data['name'] case final String name when name.isNotEmpty) {
      _onWorkbookNameOfHost(name);
    }
    final waiting = [..._orderedBeforeSnapshot];
    _orderedBeforeSnapshot.clear();
    for (final ordered in waiting) {
      await _applyOrdered(ordered);
      if (!_hasSnapshot || _isEnded) return;
    }
    _updateState(status: CollaborationStatus.connected);
    for (final MapEntry(:key, :value) in _pendingEdits.entries) {
      _sendEdits(key, value);
    }
    // Back as a guest after a guest took over this host's room.
    for (final operations in _publishedWhileAway) {
      final batchId = newId();
      final pending = _PendingEdit(operations);
      _pendingEdits[batchId] = pending;
      pending.done.future.ignore();
      _sendEdits(batchId, pending);
    }
    _publishedWhileAway.clear();
  }

  Future<void> _applyOrdered(Map<String, Object?> data) async {
    final sequence = data['sequence'];
    final operations = data['operations'];
    if (sequence is! int || operations is! List<Object?>) return;
    if (sequence <= _lastSequence) return;
    if (sequence != _lastSequence + 1) {
      // An edit went missing: the whole workbook again is the safe way back.
      _hasSnapshot = false;
      _orderedBeforeSnapshot.clear();
      _updateState(status: CollaborationStatus.synchronizing);
      _send('host', {'kind': 'sync'});
      return;
    }
    final List<StoreOperation> decoded;
    try {
      decoded = [
        for (final operation in operations) StoreOperation.fromJson(operation),
      ];
    } on FormatException {
      await _end(CollaborationEnd.incompatibleVersion);
      return;
    }
    await _store.applyOrderedEdit(decoded);
    _lastSequence = sequence;
    if (data['batch'] case final String batchId) {
      _orderedBatchIds.add(batchId);
      _pendingEdits.remove(batchId)?.done.complete();
    }
  }

  // ---------------------------------------------------------------------------

  void _updateState({CollaborationStatus? status}) {
    if (_isEnded) return;
    _state = CollaborationState(
      room: room,
      status: status ?? _state.status,
      isHost: _isHost,
      me: _myPeerId == null
          ? null
          : Participant(
              peerId: _myPeerId!,
              name: _name,
              isHost: _isHost,
              sheetId: _mySheetId,
              selection: _mySelection,
            ),
      others: [..._others.values]
        ..sort((a, b) => a.arrivalNumber.compareTo(b.arrivalNumber)),
    );
    _changes.add(_state);
  }
}

final class _PendingEdit {
  _PendingEdit(this.operations);

  /// As JSON, ready to be sent again.
  final List<Map<String, Object?>> operations;
  final Completer<void> done = Completer();
}
