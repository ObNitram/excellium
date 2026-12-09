import 'dart:io';
import 'dart:typed_data';

/// Written to another file beside it, then renamed over it: a write that fails
/// midway (a full disk, a removed key) leaves the file as it was.
Future<void> replaceFileContent(String location, Uint8List bytes) async {
  final written = File('$location.tmp');
  try {
    await written.writeAsBytes(bytes, flush: true);
    await written.rename(location);
  } on Object {
    if (await written.exists()) await written.delete();
    rethrow;
  }
}
