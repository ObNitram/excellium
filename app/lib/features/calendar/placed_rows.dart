import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/dates.dart';
import '../../shared/popover.dart';
import '../grid/cell_format.dart';

/// What the calendar and the timeline share about the rows they place in
/// time.

/// The value of a Date column is a period of a single whole day.
EventValue? placedPeriod(CellValue? value) => switch (value) {
  final DateValue day => EventValue.allDay(day, day),
  final EventValue event => event,
  _ => null,
};

/// A day, or an hour from [time] when one is given.
CellValue newRowValue(ColumnDef keyColumn, DateValue day, [Duration? time]) {
  if (keyColumn.type == ColumnType.date) return day;
  if (time == null) return EventValue.allDay(day, day);
  final start = day.date.add(time);
  final end = start.add(const Duration(hours: 1));
  final nextMidnight = day.date.add(const Duration(days: 1));
  return EventValue.timed(
    start,
    end.isAfter(nextMidnight) ? nextMidnight : end,
  );
}

/// The first Text column other than [keyColumn], or else the first other
/// column.
ColumnDef? titleColumnOf(List<ColumnDef> columns, ColumnDef keyColumn) {
  final others = [
    for (final column in columns)
      if (column.id != keyColumn.id) column,
  ];
  return others.where((column) => column.type == ColumnType.text).firstOrNull ??
      others.firstOrNull;
}

/// "Ligne 4" when the title column is empty.
String rowTitle(SheetRow row, ColumnDef? titleColumn) {
  final text = titleColumn == null
      ? ''
      : formatCell(
          row[titleColumn.id],
          titleColumn.type,
          quantityUnit: titleColumn.quantityUnit,
          categories: titleColumn.categories,
        );
  return text.isEmpty ? 'Ligne ${row.position + 1}' : text;
}

/// What the row is created with, then its title when the title column is a
/// Text column. Enter creates the row.
class NewRowPanel extends StatefulWidget {
  const NewRowPanel({
    super.key,
    required this.value,
    required this.typesTitle,
    this.needsTitle = false,
    required this.onClosed,
    required this.onCreate,
  });

  /// `null` for a row created without date.
  final CellValue? value;
  final bool typesTitle;

  /// The row would hold nothing else, and an empty row is not shown: it is
  /// only created with a title.
  final bool needsTitle;
  final VoidCallback onClosed;
  final ValueChanged<String> onCreate;

  @override
  State<NewRowPanel> createState() => _NewRowPanelState();
}

class _NewRowPanelState extends State<NewRowPanel> {
  final _title = TextEditingController();

  @override
  void dispose() {
    widget.onClosed();
    _title.dispose();
    super.dispose();
  }

  bool get _canCreate => !widget.needsTitle || _title.text.trim().isNotEmpty;

  void _create() {
    if (_canCreate) widget.onCreate(_title.text);
  }

  @override
  Widget build(BuildContext context) {
    final when = switch (widget.value) {
      final DateValue day => longDate(day.date),
      EventValue(hasTime: false, :final firstDay, :final lastDay) =>
        firstDay == lastDay
            ? longDate(firstDay.date)
            : periodLabel(firstDay.date, lastDay.date),
      EventValue(:final start, :final end) =>
        '${longDate(start)}, ${eventTimeText(start)} – ${eventTimeText(end)}',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Nouvelle ligne'),
        if (when != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Text(
              when,
              style: const TextStyle(fontSize: 13, color: AppColors.text),
            ),
          ),
        if (widget.typesTitle)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
              height: 32,
              child: TextField(
                key: const Key('new-row-title'),
                controller: _title,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                textAlignVertical: TextAlignVertical.center,
                decoration: const InputDecoration(
                  hintText: 'Titre',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                ),
                onSubmitted: (_) => _create(),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 2),
          child: Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: _title,
              builder: (context, _) => TextButton(
                onPressed: _canCreate ? _create : null,
                child: const Text('Créer'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
