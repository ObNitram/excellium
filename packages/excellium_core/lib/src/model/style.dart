import 'package:meta/meta.dart';

enum TextAlignment { left, center, right }

enum BoolDisplay { checkbox, toggle, text }

enum PercentDisplay { value, bar }

/// The parts a duration is written in, from the largest.
enum DurationPart { days, hours, minutes, seconds }

enum DurationPartDisplay {
  /// Its amount is counted in the next smaller part shown: without the days,
  /// 1 j 2 h is written 26 h. Below the smallest part shown, the rest is cut
  /// off.
  hidden,
  whenNotZero,
  always,
}

/// How a duration is shown, part by part; it is always entered the same way.
@immutable
final class DurationDisplay {
  const DurationDisplay({
    this.days = DurationPartDisplay.whenNotZero,
    this.hours = DurationPartDisplay.whenNotZero,
    this.minutes = DurationPartDisplay.whenNotZero,
    this.seconds = DurationPartDisplay.whenNotZero,
  });

  /// `1 j 2 h 30 min 15 s`: hours below 24, minutes and seconds below 60, the
  /// parts that are zero left out.
  static const automatic = DurationDisplay();

  /// `null` when [json] is not written by [toJson]; a part it lacks is shown
  /// when it is not zero.
  static DurationDisplay? fromJson(Object? json) {
    if (json is! Map) return null;
    DurationPartDisplay part(DurationPart part) =>
        DurationPartDisplay.values.asNameMap()[json[part.name]] ??
        DurationPartDisplay.whenNotZero;
    return DurationDisplay(
      days: part(DurationPart.days),
      hours: part(DurationPart.hours),
      minutes: part(DurationPart.minutes),
      seconds: part(DurationPart.seconds),
    );
  }

  final DurationPartDisplay days;
  final DurationPartDisplay hours;
  final DurationPartDisplay minutes;
  final DurationPartDisplay seconds;

  DurationPartDisplay of(DurationPart part) => switch (part) {
    DurationPart.days => days,
    DurationPart.hours => hours,
    DurationPart.minutes => minutes,
    DurationPart.seconds => seconds,
  };

  DurationDisplay withPart(DurationPart part, DurationPartDisplay display) =>
      DurationDisplay(
        days: part == DurationPart.days ? display : days,
        hours: part == DurationPart.hours ? display : hours,
        minutes: part == DurationPart.minutes ? display : minutes,
        seconds: part == DurationPart.seconds ? display : seconds,
      );

  /// `{"days": "hidden", "hours": "always", …}`, as files and the database
  /// store it.
  Map<String, String> toJson() => {
    for (final part in DurationPart.values) part.name: of(part).name,
  };

  @override
  bool operator ==(Object other) =>
      other is DurationDisplay &&
      other.days == days &&
      other.hours == hours &&
      other.minutes == minutes &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(days, hours, minutes, seconds);

  @override
  String toString() =>
      'DurationDisplay(days: ${days.name}, hours: ${hours.name}, '
      'minutes: ${minutes.name}, seconds: ${seconds.name})';
}

/// The application maps each one to a font family.
enum CellFont {
  /// The font of the interface.
  sans,
  serif,
  mono,
}

enum CellBorder { none, bottom, box }

enum NumberDisplay {
  /// As entered, without trailing zeros.
  automatic,

  /// Followed by the € symbol.
  currency,
}

/// Every property is optional: `null` means "unspecified". A cell style
/// complements the style of its column (see [merge]).
@immutable
final class CellStyle {
  const CellStyle({
    this.bold,
    this.italic,
    this.underline,
    this.align,
    this.boolDisplay,
    this.percentDisplay,
    this.durationDisplay,
    this.font,
    this.fontSize,
    this.textColor,
    this.fillColor,
    this.border,
    this.wrap,
    this.numberFormat,
    this.decimals,
  });

  static const CellStyle none = CellStyle();

  /// In points.
  static const fontSizes = [8, 9, 10, 11, 12, 14, 18, 24];

  /// In points.
  static const defaultFontSize = 10;

  static const maxDecimals = 6;

  final bool? bold;
  final bool? italic;
  final bool? underline;
  final TextAlignment? align;
  final BoolDisplay? boolDisplay;
  final PercentDisplay? percentDisplay;
  final DurationDisplay? durationDisplay;
  final CellFont? font;

  /// In points.
  final int? fontSize;

  /// In 32-bit ARGB (`0xFF1C2026`); 0 goes back to the default color, even when
  /// the column specifies one.
  final int? textColor;

  /// In 32-bit ARGB; 0 means no fill.
  final int? fillColor;
  final CellBorder? border;

  /// Text that is too long wraps instead of being clipped.
  final bool? wrap;
  final NumberDisplay? numberFormat;

  /// -1 goes back to the display without trailing zeros, even when the column
  /// specifies a number of decimals.
  final int? decimals;

  bool get isEmpty => this == none;

  /// The properties specified by [over] take precedence.
  CellStyle merge(CellStyle? over) => over == null
      ? this
      : CellStyle(
          bold: over.bold ?? bold,
          italic: over.italic ?? italic,
          underline: over.underline ?? underline,
          align: over.align ?? align,
          boolDisplay: over.boolDisplay ?? boolDisplay,
          percentDisplay: over.percentDisplay ?? percentDisplay,
          durationDisplay: over.durationDisplay ?? durationDisplay,
          font: over.font ?? font,
          fontSize: over.fontSize ?? fontSize,
          textColor: over.textColor ?? textColor,
          fillColor: over.fillColor ?? fillColor,
          border: over.border ?? border,
          wrap: over.wrap ?? wrap,
          numberFormat: over.numberFormat ?? numberFormat,
          decimals: over.decimals ?? decimals,
        );

  /// Clears the properties that [patch] specifies.
  CellStyle without(CellStyle patch) => CellStyle(
    bold: patch.bold != null ? null : bold,
    italic: patch.italic != null ? null : italic,
    underline: patch.underline != null ? null : underline,
    align: patch.align != null ? null : align,
    boolDisplay: patch.boolDisplay != null ? null : boolDisplay,
    percentDisplay: patch.percentDisplay != null ? null : percentDisplay,
    durationDisplay: patch.durationDisplay != null ? null : durationDisplay,
    font: patch.font != null ? null : font,
    fontSize: patch.fontSize != null ? null : fontSize,
    textColor: patch.textColor != null ? null : textColor,
    fillColor: patch.fillColor != null ? null : fillColor,
    border: patch.border != null ? null : border,
    wrap: patch.wrap != null ? null : wrap,
    numberFormat: patch.numberFormat != null ? null : numberFormat,
    decimals: patch.decimals != null ? null : decimals,
  );

  @override
  bool operator ==(Object other) =>
      other is CellStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.align == align &&
      other.boolDisplay == boolDisplay &&
      other.percentDisplay == percentDisplay &&
      other.durationDisplay == durationDisplay &&
      other.font == font &&
      other.fontSize == fontSize &&
      other.textColor == textColor &&
      other.fillColor == fillColor &&
      other.border == border &&
      other.wrap == wrap &&
      other.numberFormat == numberFormat &&
      other.decimals == decimals;

  @override
  int get hashCode => Object.hash(
    bold,
    italic,
    underline,
    align,
    boolDisplay,
    percentDisplay,
    durationDisplay,
    font,
    fontSize,
    textColor,
    fillColor,
    border,
    wrap,
    numberFormat,
    decimals,
  );

  @override
  String toString() =>
      'CellStyle(bold: $bold, italic: $italic, underline: $underline, '
      'align: $align, bool: $boolDisplay, percent: $percentDisplay, '
      'duration: $durationDisplay, '
      'font: $font, size: $fontSize, text: $textColor, fill: $fillColor, '
      'border: $border, wrap: $wrap, number: $numberFormat, '
      'decimals: $decimals)';
}
