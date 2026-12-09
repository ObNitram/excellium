import 'package:web/web.dart' as web;

import '../features/workbooks/workbook_catalog.dart';

/// In the local storage of the site, which every tab shares, and which is
/// erased with the databases when the data of the site are erased. A change
/// reads and writes it without waiting in between: no other code of the tab
/// can run there.
final class SystemWorkbookCatalog implements WorkbookCatalog {
  const SystemWorkbookCatalog();

  static const _key = 'excellium-classeurs';

  List<WorkbookEntry> _read() =>
      decodeWorkbookCatalog(web.window.localStorage.getItem(_key) ?? '');

  @override
  Future<List<WorkbookEntry>> read() async => _read();

  @override
  Future<void> update(
    List<WorkbookEntry> Function(List<WorkbookEntry> workbooks) change,
  ) async {
    web.window.localStorage.setItem(
      _key,
      encodeWorkbookCatalog(change(_read())),
    );
  }
}
