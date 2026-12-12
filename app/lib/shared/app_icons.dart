import 'package:material_ui/material_ui.dart';
import 'package:path_drawing/path_drawing.dart';

/// An SVG stroke path, on a grid of [viewBox] × [viewBox] (usually 16 × 16, 10
/// × 10 for arrows).
@immutable
final class AppIconData {
  const AppIconData(
    this.path, {
    this.viewBox = 16,
    this.strokeWidth = 1.5,
    this.filled = false,
  });

  /// The `d` attribute of the path, copied from the mockup.
  final String path;
  final double viewBox;
  final double strokeWidth;

  /// Whether the inside of the path is filled (the funnel of an active filter).
  final bool filled;
}

/// The paths come from the mockup (`Main.dc.html`); those it lacks (delete,
/// rename, move, error) follow the same drawing style: 1.5 stroke, round caps.
abstract final class AppIcons {
  // Arrows, on a 10 × 10 grid.
  static const chevronDown = AppIconData('M2 3.5l3 3 3-3', viewBox: 10);
  static const chevronLeft = AppIconData('M6.5 2l-3 3 3 3', viewBox: 10);
  static const chevronRight = AppIconData('M3.5 2l3 3-3 3', viewBox: 10);
  static const arrowUp = AppIconData('M5 8.5v-7M2 4.5l3-3 3 3', viewBox: 10);
  static const arrowDown = AppIconData('M5 1.5v7M2 5.5l3 3 3-3', viewBox: 10);

  static const logo = AppIconData(
    'M4 2.5h8a1.5 1.5 0 011.5 1.5v8a1.5 1.5 0 01-1.5 1.5H4a1.5 1.5 0 '
    '01-1.5-1.5V4A1.5 1.5 0 014 2.5zM2.5 6.5h11M6.5 6.5v7',
  );
  static const close = AppIconData('M4 4l8 8M12 4l-8 8');
  static const closeBold = AppIconData('M4 4l8 8M12 4l-8 8', strokeWidth: 1.75);
  static const plus = AppIconData('M8 3v10M3 8h10');
  static const minus = AppIconData('M3 8h10');
  static const check = AppIconData('M3.5 8.5l3 3 6-7', strokeWidth: 1.75);
  static const search = AppIconData(
    'M7 3a4 4 0 100 8 4 4 0 000-8zM10 10l3.5 3.5',
  );
  static const filter = AppIconData('M2.5 3.5h11l-4.2 5v4.5l-2.6-1.5v-3z');
  static const filterFilled = AppIconData(
    'M2.5 3.5h11l-4.2 5v4.5l-2.6-1.5v-3z',
    filled: true,
  );
  static const columns = AppIconData(
    'M3.5 3h9a1 1 0 011 1v8a1 1 0 01-1 1h-9a1 1 0 01-1-1V4a1 1 0 011-1z'
    'M6.2 3v10M9.8 3v10',
  );
  static const group = AppIconData('M2.5 4h11M6 8h7.5M6 12h7.5M3 7v5');
  static const groupBold = AppIconData(
    'M2.5 4h11M6 8h7.5M6 12h7.5M3 7v5',
    strokeWidth: 2,
  );
  static const hide = AppIconData(
    'M2 8s2.2-4 6-4 6 4 6 4-2.2 4-6 4-6-4-6-4zM8 6.5a1.5 1.5 0 100 3 1.5 1.5 '
    '0 000-3zM3 13L13 3',
  );
  static const bookmark = AppIconData('M4.5 2.5h7v11L8 11l-3.5 2.5z');

  /// The default view of a sheet.
  static const star = AppIconData(_starPath, strokeWidth: 1.25);
  static const starFilled = AppIconData(
    _starPath,
    strokeWidth: 1.25,
    filled: true,
  );
  static const _starPath =
      'M8 2.4l1.5 3.9 4.2.2-3.2 2.7 1 4.1L8 11l-3.5 2.3 1-4.1-3.2-2.7 4.2-.2z';
  static const sortAscending = AppIconData('M8 13V3M4 7l4-4 4 4');
  static const sortDescending = AppIconData('M8 3v10M4 9l4 4 4-4');
  static const sortAscendingBold = AppIconData(
    'M8 13V3M4 7l4-4 4 4',
    strokeWidth: 2,
  );
  static const sortDescendingBold = AppIconData(
    'M8 3v10M4 9l4 4 4-4',
    strokeWidth: 2,
  );
  static const alignLeft = AppIconData('M3 4h10M3 8h6M3 12h8');
  static const alignCenter = AppIconData('M3 4h10M5 8h6M4 12h8');
  static const alignRight = AppIconData('M3 4h10M7 8h6M5 12h8');

  static const grid = AppIconData('M2.5 3h11v10h-11zM2.5 6.5h11M6.5 6.5V13');
  static const kanban = AppIconData(
    'M3 3h2.5v9H3zM6.8 3h2.5v6H6.8zM10.5 3H13v7.5h-2.5z',
  );
  static const calendar = AppIconData(
    'M3 4.5h10v8.5H3zM3 7.5h10M5.5 2.5v3M10.5 2.5v3',
  );

  /// An axis, and the bars of three periods along it.
  static const timeline = AppIconData(
    'M2.5 2.5v11M4.5 4.5h5M6.5 8h7M4.5 11.5h4',
  );

  static const progressBar = AppIconData(
    'M4 5.5h8a2.5 2.5 0 010 5H4a2.5 2.5 0 010-5zM4.5 8h4',
  );
  static const toggle = AppIconData(
    'M5 4.5h6a3.5 3.5 0 010 7H5a3.5 3.5 0 010-7zM11 6.5a1.5 1.5 0 100 3 1.5 '
    '1.5 0 000-3z',
  );

  static const text = AppIconData('M3.5 4h9M8 4v8.5');
  static const number = AppIconData(
    'M6.2 2.5L5 13.5M11 2.5L9.8 13.5M3 6h10.5M2.5 10H13',
  );
  static const percent = AppIconData(
    'M4 12l8-8M5 3.5a1.5 1.5 0 100 3 1.5 1.5 0 000-3zM11 9.5a1.5 1.5 0 100 '
    '3 1.5 1.5 0 000-3z',
  );

  /// A ruler.
  static const quantity = AppIconData(
    'M2 5h12a.5.5 0 01.5.5v5a.5.5 0 01-.5.5H2a.5.5 0 01-.5-.5v-5A.5.5 0 012 5z'
    'M4.5 5v2.5M8 5v3.5M11.5 5v2.5',
  );
  static const date = calendar;

  /// A calendar crossed by the bar of a period.
  static const event = AppIconData(
    'M3 4.5h10v8.5H3zM3 7.5h10M5.5 2.5v3M10.5 2.5v3M5 10.25h6',
  );
  static const duration = AppIconData(
    'M8 2.5a5.5 5.5 0 100 11 5.5 5.5 0 000-11zM8 5v3l2 1.5',
  );
  static const singleCategory = AppIconData(
    'M5.5 5.5h5a2.5 2.5 0 010 5h-5a2.5 2.5 0 010-5z',
  );
  static const multiCategory = AppIconData(
    'M5 2.8h6a2 2 0 010 4H5a2 2 0 010-4zM5 9.2h6a2 2 0 010 4H5a2 2 0 010-4z',
  );
  static const boolean = AppIconData('M3.5 3.5h9v9h-9zM5.8 8.2l1.6 1.6 3-3.4');
  static const reference = AppIconData(
    'M6.5 9.5l3-3M7.2 4.8l1-1a2.5 2.5 0 013.5 3.5l-1 1M8.8 11.2l-1 1a2.5 2.5 '
    '0 01-3.5-3.5l1-1',
  );
  static const formula = AppIconData(
    'M10.5 3.2c-1.6-.6-2.7.2-3 1.9L6.3 12c-.3 1.6-1.4 2.2-2.8 1.6M4.8 7.5h4.4'
    'M10 9.5l3.5 4M13.5 9.5l-3.5 4',
  );

  /// A floppy disk.
  static const save = AppIconData(
    'M3.5 2.5h7l3 3v7a1 1 0 01-1 1h-9a1 1 0 01-1-1v-9a1 1 0 011-1zM5.5 '
    '2.5v3H10v-3M5 13.5v-4h6v4',
  );

  // The file of a workbook on Google Drive: nothing to tell, saved, changes
  // not saved yet, being saved, and something the user has to deal with.
  static const _cloudPath =
      'M11.6 6.6h-.76A4.8 4.8 0 106.2 12.6h5.4a3 3 0 000-6z';
  static const cloud = AppIconData(_cloudPath);
  static const cloudSaved = AppIconData('${_cloudPath}M5.9 9.2l1.6 1.6 3-3.2');
  static const cloudUnsaved = AppIconData('${_cloudPath}M8.2 9.4h.01');
  static const cloudSaving = AppIconData(
    '${_cloudPath}M8.2 11V7.6M6.6 9.1l1.6-1.6 1.6 1.6',
  );
  static const cloudWarning = AppIconData(
    '${_cloudPath}M8.2 6.7v2.3M8.2 10.7h.01',
  );
  static const undo = AppIconData(
    'M6 3.5L3 6.5l3 3M3 6.5h6.5a3.5 3.5 0 010 7H7',
  );
  static const redo = AppIconData(
    'M10 3.5l3 3-3 3M13 6.5H6.5a3.5 3.5 0 000 7H9',
  );
  static const cut = AppIconData(
    'M2.5 11.5a2 2 0 104 0 2 2 0 10-4 0zM9.5 11.5a2 2 0 104 0 2 2 0 10-4 '
    '0zM5.7 9.9L11.5 2.5M10.3 9.9L4.5 2.5',
  );
  static const copy = AppIconData(
    'M7 5.5h5a1.5 1.5 0 011.5 1.5v5a1.5 1.5 0 01-1.5 1.5H7A1.5 1.5 0 015.5 '
    '12V7A1.5 1.5 0 017 5.5zM10.5 5.5V4A1.5 1.5 0 009 2.5H4A1.5 1.5 0 002.5 '
    '4v5A1.5 1.5 0 004 10.5h1.5',
  );
  static const paste = AppIconData(
    'M6 3.5H5A1.5 1.5 0 003.5 5v7A1.5 1.5 0 005 13.5h6a1.5 1.5 0 001.5-1.5V5A1.5 '
    '1.5 0 0011 3.5h-1M6.5 2.5h3a.5.5 0 01.5.5v1.5a.5.5 0 01-.5.5h-3a.5.5 0 '
    '01-.5-.5V3a.5.5 0 01.5-.5z',
  );
  static const fill = AppIconData(
    'M8 2c2.4 2.8 3.8 4.9 3.8 6.7a3.8 3.8 0 01-7.6 0C4.2 6.9 5.6 4.8 8 2z',
  );
  static const borders = AppIconData('M2.5 2.5h11v11h-11zM8 2.5v11M2.5 8h11');
  static const wrap = AppIconData(
    'M3 4h10M3 8h8a2 2 0 010 4H9M3 12h3M10.2 10.8L9 12l1.2 1.2',
  );

  // Missing from the mockup, drawn in the same style.
  /// A part of a duration that is always shown, even when it is zero.
  static const lock = AppIconData(
    'M4.5 7.5h7a1 1 0 011 1v4a1 1 0 01-1 1h-7a1 1 0 01-1-1v-4a1 1 0 011-1zM5.5 '
    '7.5v-2a2.5 2.5 0 015 0v2',
    strokeWidth: 2,
  );

  static const borderNone = AppIconData('M2.5 2.5h11v11h-11zM3 13L13 3');
  static const borderBottom = AppIconData('M2.5 13.5h11M2.5 3v7M13.5 3v7');
  static const borderBox = AppIconData('M2.5 2.5h11v11h-11z');
  static const rename = AppIconData('M10.5 3l2.5 2.5L6 12.5H3.5V10z');
  static const moveLeft = AppIconData('M13 8H3M7 4L3 8l4 4');
  static const moveRight = AppIconData('M3 8h10M9 4l4 4-4 4');
  static const delete = AppIconData(
    'M3 4.5h10M6.5 4.5V3h3v1.5M4.5 4.5l.6 8.5h5.8l.6-8.5',
  );
  static const error = AppIconData(
    'M8 2.5a5.5 5.5 0 100 11 5.5 5.5 0 000-11zM8 5.2v3.3M8 10.8v.01',
  );

  /// A shield with a check: the constraints of a column.
  static const constraints = AppIconData(
    'M8 2.2l5 1.9v3.8c0 3-2.1 5.1-5 5.9-2.9-.8-5-2.9-5-5.9V4.1zM5.9 8l1.5 '
    '1.5 2.8-3',
  );
  static const warning = AppIconData('M8 2.5l5.8 10.5H2.2zM8 6.5v3M8 11.3v.01');

  /// Two people: a workbook edited together.
  static const people = AppIconData(
    'M6 7.5a2.25 2.25 0 100-4.5 2.25 2.25 0 000 4.5zM2 13c0-2.2 1.8-3.5 '
    '4-3.5s4 1.3 4 3.5M10.5 7.4a2 2 0 100-4.1M11.7 9.6c1.4.3 2.3 1.5 2.3 3.4',
  );
  static const assistant = AppIconData(
    'M7 2.5l1.3 3.7L12 7.5 8.3 8.8 7 12.5 5.7 8.8 2 7.5l3.7-1.3zM12.5 '
    '10.5v3M11 12h3',
  );
  static const schema = AppIconData(
    'M2.5 2.5h5v4h-5zM8.5 9.5h5v4h-5zM5 6.5v5h3.5',
  );
  static const fitToWindow = AppIconData(
    'M2.5 6V2.5H6M10 2.5h3.5V6M13.5 10v3.5H10M6 13.5H2.5V10',
  );
  static const send = AppIconData('M8 13V3M4 7l4-4 4 4', strokeWidth: 1.75);
  static const stop = AppIconData('M5 5h6v6H5z', filled: true);

  /// A clock wound back, drawn like [duration].
  static const history = AppIconData(
    'M2.5 8a5.5 5.5 0 105.5-5.5A5.6 5.6 0 004 4.1L2.5 5.6M2.5 2.6v3h3M8 '
    '5v3.2l2.2 1.3',
  );
}

/// [color] defaults to the one of the icon theme, like an [Icon].
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size = 16,
    this.color,
    this.semanticLabel,
    this.turns = 0,
  });

  final AppIconData icon;
  final double size;
  final Color? color;
  final String? semanticLabel;

  /// In clockwise quarter turns.
  final int turns;

  @override
  Widget build(BuildContext context) {
    final color =
        this.color ?? IconTheme.of(context).color ?? const Color(0xFF3A414C);
    Widget child = CustomPaint(
      size: Size.square(size),
      painter: _IconPainter(icon, color),
    );
    if (turns != 0) child = RotatedBox(quarterTurns: turns, child: child);
    return Semantics(
      container: semanticLabel != null,
      label: semanticLabel,
      excludeSemantics: semanticLabel == null,
      child: SizedBox.square(dimension: size, child: child),
    );
  }
}

/// Parsed once and for all.
final Map<String, Path> _parsedPathsBySvgData = {};

class _IconPainter extends CustomPainter {
  _IconPainter(this.icon, this.color);

  final AppIconData icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _parsedPathsBySvgData.putIfAbsent(
      icon.path,
      () => parseSvgPathData(icon.path),
    );
    final scale = size.width / icon.viewBox;
    canvas.save();
    canvas.scale(scale);
    if (icon.filled) {
      canvas.drawPath(path, Paint()..color = color);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = icon.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.icon != icon || old.color != color;
}
