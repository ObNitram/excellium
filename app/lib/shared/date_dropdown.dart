import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'app_icons.dart';
import 'app_ink_well.dart';
import 'controls.dart';
import 'dates.dart';
import 'pixel_lines.dart';
import 'popover.dart';

/// Un bouton qui déroule un calendrier sous lui, comme le champ date d'un
/// navigateur (celui de la maquette). Choisir un jour le ferme.
class DateDropdown extends StatelessWidget {
  const DateDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    required this.anchorBuilder,
    this.initial,
    this.dx = 0,
  });

  final DateValue? value;

  /// Reçoit le jour choisi, ou `null` pour « Effacer ».
  final ValueChanged<DateValue?> onChanged;

  /// Construit le bouton ; `toggle` déroule ou referme le calendrier.
  final Widget Function(BuildContext context, VoidCallback toggle, bool isOpen)
  anchorBuilder;

  /// Le jour sur lequel s'ouvrir ; sans lui, [value] puis aujourd'hui. Il est
  /// demandé à l'ouverture : une date en train d'être tapée, par exemple.
  final DateValue? Function()? initial;

  /// Décalage du calendrier par rapport au bouton (voir [Popover.dx]).
  final double dx;

  @override
  Widget build(BuildContext context) => Popover(
    width: DateCalendar.width + 2 * Popover.padding,
    height: DateCalendar.height + 2 * Popover.padding,
    dx: dx,
    anchorBuilder: anchorBuilder,
    panelBuilder: (context, close) => DateCalendar(
      value: value,
      initial: initial?.call(),
      onChanged: (date) {
        close();
        onChanged(date);
      },
    ),
  );
}

/// Le calendrier d'un mois.
///
/// Il reprend la disposition du champ date de Chrome : le mois en haut, qui
/// ouvre la liste des années et de leurs mois, des flèches vers le mois
/// précédent et le suivant, six semaines à partir du lundi, « Effacer » et
/// « Aujourd'hui ».
///
/// Au clavier : flèches d'un jour ou d'une semaine, Page préc. et Page suiv.
/// d'un mois (d'une année avec Maj), Début et Fin dans le mois, Entrée ou
/// Espace pour choisir.
class DateCalendar extends StatefulWidget {
  const DateCalendar({
    super.key,
    required this.value,
    required this.onChanged,
    this.initial,
  });

  final DateValue? value;

  /// Le jour sur lequel s'ouvrir ; sans lui, [value] puis aujourd'hui.
  final DateValue? initial;
  final ValueChanged<DateValue?> onChanged;

  static const double _dayWidth = 30;
  static const double _dayHeight = 28;
  static const double _headerHeight = 32;

  /// Avec les six semaines, la hauteur exacte de quatre années et des mois de
  /// l'une d'elles : la dernière n'est pas coupée.
  static const double _weekdaysHeight = 28;
  static const double _bodyHeight = _weekdaysHeight + 6 * _dayHeight;
  static const double _footerHeight = 28;
  static const double _gap = 4;
  static const double _margin = 4;

  static const double width = 7 * _dayWidth + 2 * _margin;

  /// Toujours la même, quel que soit le mois : le calendrier ne bouge pas
  /// quand on en change.
  static const double height =
      _headerHeight + _bodyHeight + _footerHeight + 2 * _gap;

  @override
  State<DateCalendar> createState() => _DateCalendarState();
}

class _DateCalendarState extends State<DateCalendar> {
  // Les jours sont à minuit UTC, comme ceux de DateValue : ajouter un jour
  // ne dépend pas des changements d'heure.
  late final DateTime _today = DateValue.fromDateTime(DateTime.now()).date;

  /// Le jour d'où partent les flèches du clavier.
  late DateTime _cursor = (widget.initial ?? widget.value)?.date ?? _today;

  /// Le premier jour du mois affiché.
  late DateTime _month = DateTime.utc(_cursor.year, _cursor.month);

  /// Vrai dès qu'on s'est déplacé au clavier : le jour visé est encadré.
  bool _keyboard = false;

  /// L'année dépliée dans la liste des années ; `null` quand c'est le mois
  /// qui est affiché.
  int? _openYear;

  late final int _firstYear = _cursor.year < 1900 ? _cursor.year : 1900;
  late final int _lastYear = _cursor.year > 2200 ? _cursor.year : 2200;

  ScrollController? _years;

  static const double _yearHeight = 28;
  static const double _yearMonthsHeight = 3 * 28;

  @override
  void dispose() {
    _years?.dispose();
    super.dispose();
  }

  /// Le même jour [months] mois plus loin, ou le dernier du mois s'il est
  /// trop court : un mois après le 31 janvier, le 28 février.
  DateTime _shifted(DateTime day, int months) {
    final last = DateTime.utc(day.year, day.month + months + 1, 0);
    return DateTime.utc(
      last.year,
      last.month,
      day.day > last.day ? last.day : day.day,
    );
  }

  bool _inRange(DateTime day) =>
      day.year >= _firstYear && day.year <= _lastYear;

  void _showMonth(int offset) {
    final month = DateTime.utc(_month.year, _month.month + offset);
    if (!_inRange(month)) return;
    setState(() {
      _month = month;
      _cursor = _shifted(_cursor, offset);
      _keyboard = false;
    });
  }

  void _moveTo(DateTime day) {
    if (!_inRange(day)) return;
    setState(() {
      _cursor = day;
      _month = DateTime.utc(day.year, day.month);
      _keyboard = true;
    });
  }

  void _pick(DateTime day) => widget.onChanged(DateValue.fromDateTime(day));

  void _openYears() {
    _years?.dispose();
    // L'année affichée est en haut de la liste.
    _years = ScrollController(
      initialScrollOffset: (_month.year - _firstYear) * _yearHeight,
    );
    setState(() => _openYear = _month.year);
  }

  void _pickMonth(int year, int month) => setState(() {
    _cursor = _shifted(
      _cursor,
      (year - _cursor.year) * 12 + month - _cursor.month,
    );
    _month = DateTime.utc(year, month);
    _keyboard = false;
    _openYear = null;
  });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_openYear != null) {
      // Échap revient d'abord au mois.
      if (key != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      setState(() => _openYear = null);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      _pick(_cursor);
      return KeyEventResult.handled;
    }
    final page = HardwareKeyboard.instance.isShiftPressed ? 12 : 1;
    final day = _cursor.day;
    final next = switch (key) {
      LogicalKeyboardKey.arrowLeft => _cursor.add(const Duration(days: -1)),
      LogicalKeyboardKey.arrowRight => _cursor.add(const Duration(days: 1)),
      LogicalKeyboardKey.arrowUp => _cursor.add(const Duration(days: -7)),
      LogicalKeyboardKey.arrowDown => _cursor.add(const Duration(days: 7)),
      LogicalKeyboardKey.pageUp => _shifted(_cursor, -page),
      LogicalKeyboardKey.pageDown => _shifted(_cursor, page),
      LogicalKeyboardKey.home => _cursor.add(Duration(days: 1 - day)),
      LogicalKeyboardKey.end => DateTime.utc(
        _cursor.year,
        _cursor.month + 1,
        0,
      ),
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    _moveTo(next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final choosing = _openYear != null;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      // Le clavier passe par le calendrier entier : Tab n'a pas à parcourir
      // les jours un à un.
      descendantsAreFocusable: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DateCalendar._margin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: DateCalendar._headerHeight,
              child: Row(
                children: [
                  _MonthButton(
                    label: monthLabel(_month),
                    open: choosing,
                    onTap: choosing
                        ? () => setState(() => _openYear = null)
                        : _openYears,
                  ),
                  const Spacer(),
                  if (!choosing) ...[
                    _arrow('Mois précédent', AppIcons.arrowUp, -1),
                    const SizedBox(width: 2),
                    _arrow('Mois suivant', AppIcons.arrowDown, 1),
                  ],
                ],
              ),
            ),
            const SizedBox(height: DateCalendar._gap),
            SizedBox(
              height: DateCalendar._bodyHeight,
              child: choosing ? _yearList() : _days(),
            ),
            const SizedBox(height: DateCalendar._gap),
            SizedBox(
              height: DateCalendar._footerHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  PanelAction(
                    label: 'Effacer',
                    onPressed: () => widget.onChanged(null),
                  ),
                  PanelAction(
                    label: 'Aujourd\'hui',
                    onPressed: () => _pick(_today),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _arrow(String tooltip, AppIconData icon, int offset) => IconBtn(
    tooltip: tooltip,
    icon: icon,
    iconSize: 14,
    size: 28,
    onPressed: _inRange(DateTime.utc(_month.year, _month.month + offset))
        ? () => _showMonth(offset)
        : null,
  );

  Widget _days() {
    // Du lundi qui précède le premier du mois, ou de ce jour-là.
    final first = _month.add(Duration(days: 1 - _month.weekday));
    return Column(
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: DateCalendar._weekdaysHeight,
            child: Row(
              children: [
                for (final name in weekdayNames)
                  SizedBox(
                    width: DateCalendar._dayWidth,
                    child: Text(
                      name[0].toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        for (var week = 0; week < 6; week++)
          Row(
            children: [
              for (var day = 0; day < 7; day++)
                _day(first.add(Duration(days: week * 7 + day))),
            ],
          ),
      ],
    );
  }

  Widget _day(DateTime day) {
    final selected = day == widget.value?.date;
    final aimed = _keyboard && day == _cursor;
    final today = day == _today;
    return _Choice(
      key: ValueKey(day),
      width: DateCalendar._dayWidth,
      height: DateCalendar._dayHeight,
      label: '${day.day}',
      semanticLabel: longDate(day),
      selected: selected,
      color: day.month == _month.month ? AppColors.text : AppColors.fieldBorder,
      // Le jour visé au clavier, sinon aujourd'hui, est encadré.
      border: aimed
          ? const BorderSide(color: AppColors.accent, width: 2)
          : (today
                ? const BorderSide(color: AppColors.fieldBorder)
                : BorderSide.none),
      onTap: () => _pick(day),
    );
  }

  Widget _yearList() {
    final open = _openYear!;
    return ListView.builder(
      controller: _years,
      itemCount: _lastYear - _firstYear + 1,
      itemExtentBuilder: (index, _) =>
          _yearHeight + (_firstYear + index == open ? _yearMonthsHeight : 0),
      itemBuilder: (context, index) {
        final year = _firstYear + index;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _YearRow(
              year: year,
              open: year == open,
              onTap: () {
                setState(() => _openYear = year);
                // L'année dépliée vient en haut : ses mois sont visibles.
                _years!.jumpTo(index * _yearHeight);
              },
            ),
            if (year == open)
              for (var row = 0; row < 3; row++)
                Row(
                  children: [
                    for (var month = row * 4 + 1; month <= row * 4 + 4; month++)
                      Expanded(
                        child: _Choice(
                          height: _yearMonthsHeight / 3,
                          label: shortMonthNames[month - 1],
                          semanticLabel: '${monthNames[month - 1]} $year',
                          selected:
                              year == _month.year && month == _month.month,
                          onTap: () => _pickMonth(year, month),
                        ),
                      ),
                  ],
                ),
          ],
        );
      },
    );
  }
}

/// « Décembre 2026 ▾ », qui ouvre la liste des années.
class _MonthButton extends StatelessWidget {
  const _MonthButton({
    required this.label,
    required this.open,
    required this.onTap,
  });

  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    child: AppInkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 6),
            AppIcon(
              AppIcons.chevronDown,
              size: 10,
              color: AppColors.text,
              turns: open ? 2 : 0,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Une année de la liste, sur fond gris pour se détacher de ses mois, avec une
/// flèche qui pointe vers le bas s'ils sont dépliés.
class _YearRow extends StatelessWidget {
  const _YearRow({required this.year, required this.open, required this.onTap});

  final int year;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    child: Lined(
      color: AppColors.track,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      // Sans ce Material, le survol serait peint sous le fond gris.
      child: Material(
        type: MaterialType.transparency,
        child: AppInkWell(
          onTap: onTap,
          hoverColor: AppColors.hoverOnTint,
          child: Container(
            height: _DateCalendarState._yearHeight,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.chevronDown,
                  size: 10,
                  color: AppColors.textMuted,
                  turns: open ? 0 : 3,
                ),
                const SizedBox(width: 8),
                Text(
                  '$year',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: open ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Un jour ou un mois à choisir : sur fond d'accent s'il est celui en cours.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    this.width,
    required this.height,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
    this.color = AppColors.text,
    this.border = BorderSide.none,
  });

  final double? width;
  final double height;
  final String label;
  final String semanticLabel;
  final bool selected;
  final Color color;
  final BorderSide border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: Padding(
      padding: const EdgeInsets.all(1),
      child: Semantics(
        button: true,
        selected: selected,
        label: semanticLabel,
        excludeSemantics: true,
        child: Material(
          color: selected ? AppColors.accent : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: border,
          ),
          child: AppInkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            hoverColor: selected ? AppColors.hoverOnTint : null,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.surface : color,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
