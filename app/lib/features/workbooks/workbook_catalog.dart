import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The file of a workbook on Google Drive. Drive finds it by [id], wherever
/// the user moves it and whatever they rename it; [name] is the one it had
/// when the application last read or wrote it. [revision] names the content
/// the application last read or wrote: another one on Drive means that the
/// file was changed elsewhere.
typedef WorkbookDriveFile = ({String id, String name, String revision});

/// A workbook of the application: a database of its own, open in one tab or
/// window at a time.
final class WorkbookEntry {
  const WorkbookEntry({
    required this.id,
    required this.name,
    required this.lastOpenedAt,
    this.fileLocation,
    this.driveFile,
    this.autoSave = false,
  }) : assert(
         fileLocation == null || driveFile == null,
         'a workbook has one file: on the disk or on Google Drive',
       );

  /// The name of its database and of its lock; never shown.
  final String id;
  final String name;
  final DateTime lastOpenedAt;

  /// The file it was opened from, or last saved to: its full path on a
  /// computer, its name in a browser. The workbook does not follow the changes
  /// of the file, nor the file those of the workbook.
  final String? fileLocation;

  /// Its file on Google Drive, when it was opened from there or last saved
  /// there; it then has no [fileLocation].
  final WorkbookDriveFile? driveFile;

  /// Whether every change is written to its file too, a moment later.
  final bool autoSave;

  WorkbookEntry copyWith({
    String? name,
    DateTime? lastOpenedAt,
    bool? autoSave,
  }) => WorkbookEntry(
    id: id,
    name: name ?? this.name,
    lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    fileLocation: fileLocation,
    driveFile: driveFile,
    autoSave: autoSave ?? this.autoSave,
  );

  /// The file given replaces the one the workbook had, on the disk or on
  /// Google Drive.
  WorkbookEntry withFile({
    String? fileLocation,
    WorkbookDriveFile? driveFile,
  }) => WorkbookEntry(
    id: id,
    name: name,
    lastOpenedAt: lastOpenedAt,
    fileLocation: fileLocation,
    driveFile: driveFile,
    autoSave: autoSave,
  );

  @override
  bool operator ==(Object other) =>
      other is WorkbookEntry &&
      other.id == id &&
      other.name == name &&
      other.lastOpenedAt == lastOpenedAt &&
      other.fileLocation == fileLocation &&
      other.driveFile == driveFile &&
      other.autoSave == autoSave;

  @override
  int get hashCode =>
      Object.hash(id, name, lastOpenedAt, fileLocation, driveFile, autoSave);

  @override
  String toString() =>
      'WorkbookEntry($id, $name, $lastOpenedAt, $fileLocation, $driveFile, '
      'autoSave: $autoSave)';
}

/// What a tab or a window opens, before the catalog records the opening.
typedef WorkbookIdentity = ({String id, String name});

/// The list of the workbooks, shared by every tab or window of the application.
/// The actual implementation is in `bootstrap/workbook_catalog.dart`; tests
/// replace it with a fake one.
abstract interface class WorkbookCatalog {
  /// In no particular order.
  Future<List<WorkbookEntry>> read();

  /// [change] receives the list as saved now, even if another tab or window
  /// changed it since [read]; what it returns replaces it.
  Future<void> update(
    List<WorkbookEntry> Function(List<WorkbookEntry> workbooks) change,
  );
}

/// Provided at startup, like the store.
final workbookCatalogProvider = Provider<WorkbookCatalog>(
  (ref) => throw UnimplementedError(
    'workbookCatalogProvider doit être surchargé au démarrage de '
    'l\'application.',
  ),
);

/// The database of the workbook of the versions that had only one: it keeps
/// its name, and so its content.
const firstWorkbook = (id: 'excellium', name: 'Classeur');

/// The name a new empty workbook starts from.
const newWorkbookName = 'Classeur';

String newWorkbookId() => 'classeur-${newId()}';

List<WorkbookEntry> byMostRecentlyOpened(Iterable<WorkbookEntry> workbooks) =>
    [...workbooks]..sort((a, b) => b.lastOpenedAt.compareTo(a.lastOpenedAt));

/// [name] if no workbook has it yet, otherwise "[name] 2", "[name] 3"…: the
/// windows and the list of the workbooks tell them apart.
String uniqueWorkbookName(Iterable<WorkbookEntry> workbooks, String name) {
  final taken = {for (final workbook in workbooks) workbook.name};
  if (!taken.contains(name)) return name;
  for (var number = 2; ; number++) {
    final candidate = '$name $number';
    if (!taken.contains(candidate)) return candidate;
  }
}

/// Adds [workbook] if the catalog does not know it yet, under a name no other
/// workbook has.
List<WorkbookEntry> withWorkbookOpened(
  List<WorkbookEntry> workbooks,
  WorkbookIdentity workbook, {
  required DateTime at,
}) {
  final known = workbooks.any((entry) => entry.id == workbook.id);
  if (!known) {
    return [
      ...workbooks,
      WorkbookEntry(
        id: workbook.id,
        name: uniqueWorkbookName(workbooks, workbook.name),
        lastOpenedAt: at,
      ),
    ];
  }
  return [
    for (final entry in workbooks)
      entry.id == workbook.id ? entry.copyWith(lastOpenedAt: at) : entry,
  ];
}

List<WorkbookEntry> withWorkbookRenamed(
  List<WorkbookEntry> workbooks,
  String id,
  String name,
) => [
  for (final entry in workbooks)
    entry.id == id ? entry.copyWith(name: name) : entry,
];

/// The file on the disk becomes the file of the workbook, in place of the one
/// it had on Google Drive.
List<WorkbookEntry> withWorkbookFile(
  List<WorkbookEntry> workbooks,
  String id,
  String fileLocation,
) => [
  for (final entry in workbooks)
    entry.id == id ? entry.withFile(fileLocation: fileLocation) : entry,
];

/// The file on Google Drive becomes the file of the workbook, in place of the
/// one it had on the disk. Also records the revision of a file it already had.
List<WorkbookEntry> withWorkbookDriveFile(
  List<WorkbookEntry> workbooks,
  String id,
  WorkbookDriveFile driveFile,
) => [
  for (final entry in workbooks)
    entry.id == id ? entry.withFile(driveFile: driveFile) : entry,
];

List<WorkbookEntry> withWorkbookAutoSave(
  List<WorkbookEntry> workbooks,
  String id, {
  required bool autoSave,
}) => [
  for (final entry in workbooks)
    entry.id == id ? entry.copyWith(autoSave: autoSave) : entry,
];

List<WorkbookEntry> withoutWorkbook(List<WorkbookEntry> workbooks, String id) =>
    [
      for (final entry in workbooks)
        if (entry.id != id) entry,
    ];

const _catalogVersion = 1;

/// `{"version": 1, "workbooks": [{"id": …, "name": …, "lastOpenedAt": …,
/// "file": …, "driveFile": {"id": …, "name": …, "revision": …},
/// "autoSave": true}]}`, the date in milliseconds since the Unix epoch, "file"
/// or "driveFile" only for a workbook that has one, "autoSave" only when it is
/// on.
String encodeWorkbookCatalog(List<WorkbookEntry> workbooks) => jsonEncode({
  'version': _catalogVersion,
  'workbooks': [
    for (final workbook in workbooks)
      {
        'id': workbook.id,
        'name': workbook.name,
        'lastOpenedAt': workbook.lastOpenedAt.millisecondsSinceEpoch,
        'file': ?workbook.fileLocation,
        if (workbook.driveFile case final driveFile?)
          'driveFile': {
            'id': driveFile.id,
            'name': driveFile.name,
            'revision': driveFile.revision,
          },
        if (workbook.autoSave) 'autoSave': true,
      },
  ],
});

/// Unreadable text gives an empty list, and an unreadable entry is left out:
/// the databases stay where they are, and the first workbook reappears at the
/// next opening.
List<WorkbookEntry> decodeWorkbookCatalog(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return [];
  }
  if (json case {'workbooks': final List<Object?> workbooks}) {
    return [for (final workbook in workbooks) ?_decodeWorkbookEntry(workbook)];
  }
  return [];
}

WorkbookEntry? _decodeWorkbookEntry(Object? workbook) {
  if (workbook case {
    'id': final String id,
    'name': final String name,
    'lastOpenedAt': final int lastOpenedAt,
  }) {
    final WorkbookDriveFile? driveFile = switch (workbook) {
      {
        'driveFile': {
          'id': final String id,
          'name': final String name,
          'revision': final String revision,
        },
      } =>
        (id: id, name: name, revision: revision),
      _ => null,
    };
    return WorkbookEntry(
      id: id,
      name: name,
      lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(lastOpenedAt),
      fileLocation: switch (workbook) {
        {'file': final String fileLocation} when driveFile == null =>
          fileLocation,
        _ => null,
      },
      driveFile: driveFile,
      autoSave: switch (workbook) {
        {'autoSave': true} => true,
        _ => false,
      },
    );
  }
  return null;
}
