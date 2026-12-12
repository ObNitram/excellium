import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../features/collaboration/collaboration.dart';
import 'workbook_windows.dart';

/// The relay that connects the people editing a workbook together (`relay/`
/// at the root of the repository), until someone types another one. Chosen
/// at build time: `--dart-define=EXCELLIUM_RELAY=wss://relais.example.org`.
const _defaultRelayAddress = String.fromEnvironment(
  'EXCELLIUM_RELAY',
  defaultValue: 'ws://localhost:5180',
);

/// With the address of the tabs (`workbook_windows.dart`), the only file of
/// the application that knows the WebSocket library.
RelayAccess systemRelayAccess() => (
  defaultAddress: Uri.parse(_defaultRelayAddress),
  openSocket: _openRelaySocket,
  invitationAddress: invitationAddress,
);

Future<RelaySocket> _openRelaySocket(Uri address) async {
  final channel = WebSocketChannel.connect(address);
  await channel.ready;
  return _ChannelRelaySocket(channel);
}

final class _ChannelRelaySocket implements RelaySocket {
  _ChannelRelaySocket(this._channel);

  final WebSocketChannel _channel;

  @override
  late final Stream<String> messages = _channel.stream
      .where((message) => message is String)
      .cast<String>();

  @override
  int? get closeCode => _channel.closeCode;

  @override
  void send(String message) => _channel.sink.add(message);

  @override
  Future<void> close() => _channel.sink.close();
}
