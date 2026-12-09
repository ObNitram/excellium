import 'dart:typed_data';

import 'package:excellium_core/excellium_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../features/files/file_dialogs.dart';
import 'file_replacement.dart';

/// GTK dialogs on Linux, Finder ones on macOS, Explorer ones on Windows; in a
/// browser, its file picker and a download.
///
/// This is the only file that knows the `file_selector` package.
final class SystemFileDialogs implements FileDialogs {
  const SystemFileDialogs();

  static const _workbooks = XTypeGroup(
    label: 'Classeur Excellium',
    extensions: [workbookFileExtension],
  );

  /// Lets the user find a workbook saved under another name.
  static const _anyFile = XTypeGroup(label: 'Tous les fichiers');

  @override
  Future<PickedFile?> open() async {
    final file = await openFile(
      // A browser no longer filters anything as soon as one group accepts
      // everything.
      acceptedTypeGroups: const [_workbooks, if (!kIsWeb) _anyFile],
    );
    if (file == null) return null;
    return (
      name: file.name,
      // In a browser, `path` is a blob address that means nothing to the user.
      location: kIsWeb ? file.name : file.path,
      bytes: await file.readAsBytes(),
    );
  }

  @override
  Future<String?> save({required String name, required Uint8List bytes}) async {
    final file = XFile.fromData(
      bytes,
      name: name,
      // Not application/gzip, although it is: a browser may add ".gz" to the
      // name of the download, or uncompress it.
      mimeType: 'application/octet-stream',
    );
    if (kIsWeb) {
      // A browser has no "Save" dialog: the file is downloaded under its name.
      await file.saveTo(name);
      return name;
    }
    final location = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [_workbooks],
    );
    if (location == null) return null;
    await file.saveTo(location.path);
    return location.path;
  }

  @override
  Future<void> overwrite({
    required String location,
    required Uint8List bytes,
  }) => replaceFileContent(location, bytes);
}
