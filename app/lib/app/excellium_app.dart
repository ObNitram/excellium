import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/workbook/workbook_screen.dart';
import '../features/workbooks/current_workbook.dart';
import '../features/workbooks/workbook_title.dart';
import '../features/workbooks/workbook_windows.dart';
import '../shared/right_click_keeps_typing.dart';
import 'theme.dart';

class ExcelliumApp extends ConsumerStatefulWidget {
  const ExcelliumApp({super.key});

  @override
  ConsumerState<ExcelliumApp> createState() => _ExcelliumAppState();
}

class _ExcelliumAppState extends ConsumerState<ExcelliumApp> {
  @override
  void initState() {
    super.initState();
    // The title of a desktop window; a browser takes that of MaterialApp.
    ref.listenManual(
      workbookNameProvider,
      (_, name) =>
          ref.read(workbookWindowsProvider).setTitle(windowTitleFor(name)),
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: windowTitleFor(ref.watch(workbookNameProvider)),
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) => RightClickKeepsTyping(child: child!),
      home: const WorkbookScreen(),
    );
  }
}
