import 'package:material_ui/material_ui.dart';

/// Colour tokens from PRODUCT-SPEC.md ("Look and feel").
///
/// Teal and Coral have fixed meanings: Teal = habits, progress, "done";
/// Coral = creative prompt, voice. They are accents for marks, rings and
/// fills (non-text, ≥ 3:1), never for body text on Paper/Card.
@immutable
class JpColors extends ThemeExtension<JpColors> {
  const JpColors({
    required this.paper,
    required this.card,
    required this.ink,
    required this.inkMuted,
    required this.hairline,
    required this.teal,
    required this.coral,
  });

  final Color paper;
  final Color card;
  final Color ink;

  /// Secondary text (labels, empty states). Still ≥ 4.5:1 on Paper and Card.
  final Color inkMuted;

  /// 1 px borders on cards and dividers.
  final Color hairline;
  final Color teal;
  final Color coral;

  static const light = JpColors(
    paper: Color(0xFFFAF8F3),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF2C2C2A),
    inkMuted: Color(0xFF66655F),
    hairline: Color(0xFFE4E1D8),
    teal: Color(0xFF1D9E75),
    coral: Color(0xFFD85A30),
  );

  static const dark = JpColors(
    paper: Color(0xFF1C1B19),
    card: Color(0xFF262522),
    ink: Color(0xFFEDEBE4),
    inkMuted: Color(0xFFA9A79F),
    hairline: Color(0xFF3A3935),
    teal: Color(0xFF5DCAA5),
    coral: Color(0xFFF0997B),
  );

  @override
  JpColors copyWith({
    Color? paper,
    Color? card,
    Color? ink,
    Color? inkMuted,
    Color? hairline,
    Color? teal,
    Color? coral,
  }) => JpColors(
    paper: paper ?? this.paper,
    card: card ?? this.card,
    ink: ink ?? this.ink,
    inkMuted: inkMuted ?? this.inkMuted,
    hairline: hairline ?? this.hairline,
    teal: teal ?? this.teal,
    coral: coral ?? this.coral,
  );

  @override
  JpColors lerp(JpColors? other, double t) {
    if (other == null) return this;
    return JpColors(
      paper: Color.lerp(paper, other.paper, t)!,
      card: Color.lerp(card, other.card, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      teal: Color.lerp(teal, other.teal, t)!,
      coral: Color.lerp(coral, other.coral, t)!,
    );
  }
}

/// Shape and motion tokens.
abstract final class JpTokens {
  static const double radius = 12;
  static const double hairlineWidth = 1;

  /// Smallest tap target on Mac and iPad (Apple's 44 pt). Android uses
  /// Material's 48 dp; read [JpThemeX.tapTarget] rather than this.
  static const double minTapTarget = 44;
  static const double minTapTargetAndroid = 48;
  static const Duration motionShort = Duration(milliseconds: 150);
  static const Duration motionMedium = Duration(milliseconds: 250);
  static const Curve motionCurve = Curves.easeOut;
}

/// Font families. The files are bundled in assets/fonts (see pubspec.yaml);
/// until they are present Flutter falls back to the platform font.
abstract final class JpFonts {
  static const serif = 'SourceSerif4';
  static const sans = 'Inter';
}

extension JpThemeX on BuildContext {
  JpColors get jp => Theme.of(this).extension<JpColors>()!;

  /// Smallest tap target for this platform: 48 on Android, 44 elsewhere.
  double get tapTarget => Theme.of(this).platform == TargetPlatform.android
      ? JpTokens.minTapTargetAndroid
      : JpTokens.minTapTarget;
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.light ? JpColors.light : JpColors.dark;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.teal,
    onPrimary: c.paper,
    secondary: c.coral,
    onSecondary: c.paper,
    error: brightness == Brightness.light
        ? const Color(0xFFB3261E)
        : const Color(0xFFF2B8B5),
    onError: c.paper,
    surface: c.card,
    onSurface: c.ink,
    onSurfaceVariant: c.inkMuted,
    outline: c.hairline,
    outlineVariant: c.hairline,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: JpFonts.sans,
  );

  TextStyle serif(TextStyle? s) => (s ?? const TextStyle()).copyWith(
    fontFamily: JpFonts.serif,
    color: c.ink,
  );

  final text = base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink);

  return base.copyWith(
    scaffoldBackgroundColor: c.paper,
    canvasColor: c.paper,
    dividerColor: c.hairline,
    extensions: [c],
    textTheme: text.copyWith(
      // Dates and journal text use the serif; interface labels the sans.
      displaySmall: serif(text.displaySmall),
      headlineMedium: serif(text.headlineMedium),
      headlineSmall: serif(text.headlineSmall),
      bodyLarge: serif(text.bodyLarge),
      labelMedium: text.labelMedium?.copyWith(color: c.inkMuted),
      bodySmall: text.bodySmall?.copyWith(color: c.inkMuted),
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(JpTokens.radius),
        side: BorderSide(color: c.hairline, width: JpTokens.hairlineWidth),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );
}
