import 'package:material_ui/material_ui.dart';

import '../features/workbook/workbook_screen.dart';
import '../shared/right_click_keeps_typing.dart';
import 'theme.dart';

class ExcelliumApp extends StatelessWidget {
  const ExcelliumApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Excellium',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) => RightClickKeepsTyping(child: child!),
      home: const WorkbookScreen(),
    );
  }
}
