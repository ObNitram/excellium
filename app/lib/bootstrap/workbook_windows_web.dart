import 'package:web/web.dart' as web;

import '../features/workbooks/workbook_windows.dart';

const _workbookParameter = 'classeur';

/// `null` when the address of the tab names no workbook.
String? requestedWorkbookId(List<String> arguments) {
  final id = Uri.base.queryParameters[_workbookParameter];
  return id == null || id.isEmpty ? null : id;
}

/// Puts the workbook in the address of the tab, without reloading it: a reload
/// or a bookmark comes back to it.
void showWorkbookAddress(String workbookId) {
  if (Uri.base.queryParameters[_workbookParameter] == workbookId) return;
  web.window.history.replaceState(null, '', _addressOf(workbookId).toString());
}

Uri _addressOf(String workbookId) => Uri.base.replace(
  queryParameters: {
    ...Uri.base.queryParameters,
    _workbookParameter: workbookId,
  },
);

final class SystemWorkbookWindows implements WorkbookWindows {
  const SystemWorkbookWindows();

  @override
  bool get opensTabs => true;

  /// Opens the tab right away, without waiting: a browser blocks a tab opened
  /// a few seconds after the click.
  @override
  Future<bool> open(String workbookId) => Future.value(
    web.window.open(_addressOf(workbookId).toString(), '_blank') != null,
  );

  /// The tab takes the title of `MaterialApp`.
  @override
  void setTitle(String title) {}
}
