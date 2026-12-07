import 'package:material_ui/material_ui.dart';

/// Taken as is from the mockup.
abstract final class AppColors {
  static const accent = Color(0xFF3D4FD6);

  /// Accent mixed with white, like `color-mix(in srgb, accent N %, #FFFFFF)` in
  /// the mockup.
  static const accentTint8 = Color(0xFFEFF1FC);
  static const accentTint12 = Color(0xFFE8EAFA);
  static const accentTint = Color(0xFFE4E6F9); // 14 %
  static const accentTint16 = Color(0xFFE0E3F8);
  static const accentTint18 = Color(0xFFDCDFF8);
  static const accentTint30 = Color(0xFFC5CAF3);

  /// Cells of an entirely selected column.
  static const columnTint = accentTint8;

  static const text = Color(0xFF1C2026);
  static const textSubtle = Color(0xFF3A414C);
  static const textMuted = Color(0xFF5A6270);
  static const surface = Color(0xFFFFFFFF);

  /// Background of the headers, the view bar, the tabs and the groups.
  static const header = Color(0xFFF4F5F7);

  /// Background of the calc cells.
  static const calcSurface = Color(0xFFFAFBFC);

  /// Background of a segmented control and of a kanban column.
  static const track = Color(0xFFE6E9ED);

  static const hover = Color(0xFFE9ECF0);

  /// For a button laid on a colored background (header, kanban column).
  static const hoverOnTint = Color(0x141C2026);

  /// Between cells, under the title bar, between the entries of a menu.
  static const gridLine = Color(0xFFE3E6EA);

  /// Around headers, under bars, vertical separators, edge of the panels.
  static const headerLine = Color(0xFFD5D9DF);

  /// Also used for bordered buttons.
  static const fieldBorder = Color(0xFF7A828E);
  static const danger = Color(0xFFB3261E);

  /// A value that breaks a warning-level constraint. Missing from the mockup:
  /// an amber dark enough to read on white.
  static const warning = Color(0xFFB45309);

  static const disabled = Color(0xFFA9AFB8);

  /// Thumb of the scrollbars of the table at rest; it takes [fieldBorder] while
  /// hovered or dragged.
  static const scrollbarThumb = Color(0xFFCCD0D7);
}

abstract final class AppSizes {
  static const double rowHeight = 28;
  static const double rowHeaderWidth = 46;
  static const double titleBarHeight = 40;
  static const double styleBarHeight = 44;
  static const double barHeight = 48;
  static const double viewBarHeight = 40;
  static const double tabsHeight = 36;

  /// Height of the buttons and fields of the bars.
  static const double control = 32;

  /// Height of the view bar buttons, the pills and the segments.
  static const double smallControl = 28;
}

/// Taken as is from the mockup.
abstract final class AppShadows {
  /// `0 8px 24px rgba(28, 32, 38, 0.14)`
  static const panel = [
    BoxShadow(color: Color(0x241C2026), blurRadius: 24, offset: Offset(0, 8)),
  ];

  /// `0 1px 2px rgba(28, 32, 38, 0.18)`
  static const segment = [
    BoxShadow(color: Color(0x2E1C2026), blurRadius: 2, offset: Offset(0, 1)),
  ];

  /// `0 1px 2px rgba(28, 32, 38, 0.10)`
  static const card = [
    BoxShadow(color: Color(0x1A1C2026), blurRadius: 2, offset: Offset(0, 1)),
  ];
}

abstract final class AppText {
  static const panelTitle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.44,
    color: AppColors.textMuted,
  );

  static const help = TextStyle(
    fontSize: 12,
    height: 1.4,
    color: AppColors.textMuted,
  );

  /// Monospaced font of the formulas.
  static const mono = TextStyle(fontSize: 12, fontFamily: 'JetBrains Mono');
}

/// Font families available for cells.
abstract final class AppFonts {
  static const sans = 'Inter';
  static const serif = 'Liberation Serif';
  static const mono = 'JetBrains Mono';

  /// 10 points give the 13 px of the grid text.
  static double pixels(int points) => points * 1.3;
}

/// Also used for bordered buttons.
OutlineInputBorder fieldBorder({Color color = AppColors.fieldBorder}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: color),
    );

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    primary: AppColors.accent,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    error: AppColors.danger,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Inter');
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.surface,
    visualDensity: VisualDensity.compact,
    // Desktop dimensions whatever the platform: otherwise buttons would be
    // larger on mobile, and in tests, which run with the mobile settings by
    // default.
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    // As in the mockup: a hovered button gets a gray background, without a
    // ripple on click.
    hoverColor: AppColors.hover,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    focusColor: AppColors.hover,
    dividerColor: AppColors.headerLine,
    textTheme: _tabular(
      base.textTheme.copyWith(
        bodyMedium: const TextStyle(fontSize: 13, color: AppColors.text),
        bodyLarge: const TextStyle(fontSize: 13, color: AppColors.text),
        bodySmall: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        labelLarge: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        titleMedium: const TextStyle(fontSize: 13, color: AppColors.text),
      ),
    ),
    // 32 px fields: 20 px of text plus 6 px of padding above and below. The
    // compact density of the rest of the interface would take 4 px off this
    // padding, so fields keep the standard density.
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: AppColors.surface,
      visualDensity: VisualDensity.standard,
      hintStyle: const TextStyle(fontSize: 13, color: AppColors.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      border: fieldBorder(),
      enabledBorder: fieldBorder(),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: AppColors.accent, width: 2),
      ),
      errorBorder: fieldBorder(color: AppColors.danger),
    ),
    textButtonTheme: TextButtonThemeData(
      style:
          TextButton.styleFrom(
            foregroundColor: AppColors.accent,
            // Exact height, without the reduction of the compact density.
            visualDensity: VisualDensity.standard,
            minimumSize: const Size(0, AppSizes.smallControl),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontFamily: 'Inter',
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
          ).copyWith(
            overlayColor: const WidgetStatePropertyAll(AppColors.hover),
            mouseCursor: _buttonCursor,
          ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        // Exact height, without the reduction of the compact density.
        visualDensity: VisualDensity.standard,
        foregroundColor: AppColors.surface,
        minimumSize: const Size(0, AppSizes.smallControl),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontFamily: 'Inter',
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ).copyWith(mouseCursor: _buttonCursor),
    ),
    outlinedButtonTheme: const OutlinedButtonThemeData(
      style: ButtonStyle(mouseCursor: _buttonCursor),
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(mouseCursor: _buttonCursor),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        side: BorderSide(color: AppColors.headerLine),
      ),
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
      ),
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 600),
      textStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: AppColors.surface,
      ),
      decoration: BoxDecoration(
        color: AppColors.text,
        borderRadius: BorderRadius.all(Radius.circular(6)),
      ),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    ),
  );
}

/// On desktop, Material buttons keep the arrow cursor without this. Clickable
/// areas that are not Material buttons use `AppInkWell`, which does the same.
const _buttonCursor = WidgetStateMouseCursor.clickable;

/// Tabular figures everywhere, like `font-variant-numeric: tabular-nums` in the
/// mockup, so that numbers line up in columns.
TextTheme _tabular(TextTheme theme) {
  TextStyle? fix(TextStyle? style) => style?.copyWith(
    fontFamily: 'Inter',
    fontFeatures: const [FontFeature.tabularFigures()],
  );
  return theme.copyWith(
    displayLarge: fix(theme.displayLarge),
    displayMedium: fix(theme.displayMedium),
    displaySmall: fix(theme.displaySmall),
    headlineLarge: fix(theme.headlineLarge),
    headlineMedium: fix(theme.headlineMedium),
    headlineSmall: fix(theme.headlineSmall),
    titleLarge: fix(theme.titleLarge),
    titleMedium: fix(theme.titleMedium),
    titleSmall: fix(theme.titleSmall),
    bodyLarge: fix(theme.bodyLarge),
    bodyMedium: fix(theme.bodyMedium),
    bodySmall: fix(theme.bodySmall),
    labelLarge: fix(theme.labelLarge),
    labelMedium: fix(theme.labelMedium),
    labelSmall: fix(theme.labelSmall),
  );
}
