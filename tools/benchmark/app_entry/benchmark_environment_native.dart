import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A setting of the run, such as `rows`. The driver passes them in the
/// environment: the macOS application does not hand its command line to Dart.
String? benchmarkSetting(String name) =>
    Platform.environment['EXCELLIUM_BENCHMARK_${name.toUpperCase()}'];

/// The database file and its write-ahead log, where `openStore` puts them.
Future<int?> databaseSizeInBytes(String workbookId) async {
  final directory = await getApplicationSupportDirectory();
  var bytes = 0;
  for (final suffix in const ['.sqlite', '.sqlite-wal']) {
    final file = File('${directory.path}/$workbookId$suffix');
    if (await file.exists()) bytes += await file.length();
  }
  return bytes;
}

/// The most resident memory the application ever held.
Future<int?> memoryInBytes() async => ProcessInfo.maxRss;
