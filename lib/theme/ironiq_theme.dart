import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../storage/app_storage.dart';

/// Convenience conversion & formatting helpers on [WeightUnit] (`kg`/`lb`).
extension WeightUnitFormatting on WeightUnit {
  static const double _kgToLb = 2.2046226218;

  double fromKg(double kg) => this == WeightUnit.lb ? kg * _kgToLb : kg;

  double toKg(double value) => this == WeightUnit.lb ? value / _kgToLb : value;

  String formatWeight(double kg) {
    final v = fromKg(kg);
    if ((v - v.roundToDouble()).abs() < 0.05) {
      return v.round().toString();
    }
    return v.toStringAsFixed(1);
  }
}

/// Static Light-mode Braun Paper Ledger palette constants (kept for legacy callers).
abstract final class IronIQColors {
  static const Color bgCanvas = Color(0xFFF4F3EF);
  static const Color surfaceCard = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFECEAE3);
  static const Color iconContainer = Color(0xFFEFECE6);
  static const Color darkPill = Color(0xFF171614);

  static const Color borderHairline = Color(0xFFE5E3DC);
  static const Color borderStrong = Color(0xFFCFCBC0);

  static const Color inkPrimary = Color(0xFF171614);
  static const Color inkSecondary = Color(0xFF57534E);
  static const Color inkMuted = Color(0xFF8A857D);

  static const Color accentSignal = Color(0xFFFF4F00);
  static const Color accentSignalHover = Color(0xFFE04500);
  static const Color accentSignalTint = Color(0xFFFFF0E8);

  static const Color semanticSuccess = Color(0xFF1F7A4D);
  static const Color semanticSuccessTint = Color(0xFFE8F5EE);

  static const Color semanticDanger = Color(0xFFC83A2B);
  static const Color semanticDangerTint = Color(0xFFFDECEB);

  static const Color semanticWarning = Color(0xFFB45309);
  static const Color semanticWarningTint = Color(0xFFFEF3C7);

  static const Color semanticInfo = Color(0xFF2563EB);
  static const Color semanticInfoTint = Color(0xFFEFF6FF);

  // Backwards-compatible aliases
  static const Color bg = bgCanvas;
  static const Color surface = surfaceCard;
  static const Color surfaceElevated = surfaceSubtle;
  static const Color surfaceHighlight = Color(0xFFE4E1D8);
  static const Color lcdBg = darkPill;
  static const Color lcdPanel = darkPill;
  static const Color lcdPanelAlt = Color(0xFF292724);
  static const Color lcdBorder = Color(0xFF3A3733);
  static const Color lcdInk = Color(0xFFFFFFFF);
  static const Color lcdInkMuted = Color(0xFFB6B1A8);
  static const Color border = borderHairline;
  static const Color borderSubtle = borderHairline;
  static const Color textPrimary = inkPrimary;
  static const Color textSecondary = inkSecondary;
  static const Color textMuted = inkMuted;
  static const Color accent = accentSignal;
  static const Color accentHover = accentSignalHover;
  static const Color accentSoft = accentSignalTint;
  static const Color accentBorder = accentSignal;
  static const Color success = semanticSuccess;
  static const Color successSoft = semanticSuccessTint;
  static const Color warning = semanticWarning;
  static const Color warningBadge = semanticWarningTint;
  static const Color warningSoft = semanticWarningTint;
  static const Color danger = semanticDanger;
  static const Color dangerSoft = semanticDangerTint;
  static const Color info = semanticInfo;
  static const Color infoSoft = semanticInfoTint;
}

/// Brightness-aware Braun Paper Ledger (Light) & Braun Matte Charcoal (Dark)
/// theme palette extension.
class IronIQPalette extends ThemeExtension<IronIQPalette> {
  const IronIQPalette({
    required this.isDark,
    required this.bgCanvas,
    required this.surfaceCard,
    required this.surfaceSubtle,
    required this.iconContainer,
    required this.darkPill,
    required this.darkPillInk,
    required this.selectedPillBg,
    required this.selectedPillFg,
    required this.borderHairline,
    required this.borderStrong,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.accentSignal,
    required this.accentSignalTint,
    required this.semanticSuccess,
    required this.semanticSuccessTint,
    required this.semanticDanger,
    required this.semanticDangerTint,
    required this.semanticWarning,
    required this.semanticWarningTint,
    required this.semanticInfo,
    required this.semanticInfoTint,
    required this.frameBackdrop,
  });

  final bool isDark;
  final Color bgCanvas;
  final Color surfaceCard;
  final Color surfaceSubtle;
  final Color iconContainer;
  final Color darkPill;
  final Color darkPillInk;
  final Color selectedPillBg;
  final Color selectedPillFg;
  final Color borderHairline;
  final Color borderStrong;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color accentSignal;
  final Color accentSignalTint;
  final Color semanticSuccess;
  final Color semanticSuccessTint;
  final Color semanticDanger;
  final Color semanticDangerTint;
  final Color semanticWarning;
  final Color semanticWarningTint;
  final Color semanticInfo;
  final Color semanticInfoTint;
  final Color frameBackdrop;

  /// Light Mode — Braun Paper Ledger (Storyboard A).
  static const IronIQPalette light = IronIQPalette(
    isDark: false,
    bgCanvas: Color(0xFFF4F3EF),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFECEAE3),
    iconContainer: Color(0xFFEFECE6),
    darkPill: Color(0xFF171614),
    darkPillInk: Color(0xFFFFFFFF),
    selectedPillBg: Color(0xFF171614),
    selectedPillFg: Color(0xFFFFFFFF),
    borderHairline: Color(0xFFE5E3DC),
    borderStrong: Color(0xFFCFCBC0),
    inkPrimary: Color(0xFF171614),
    inkSecondary: Color(0xFF57534E),
    inkMuted: Color(0xFF8A857D),
    accentSignal: Color(0xFFFF4F00),
    accentSignalTint: Color(0xFFFFF0E8),
    semanticSuccess: Color(0xFF1F7A4D),
    semanticSuccessTint: Color(0xFFE8F5EE),
    semanticDanger: Color(0xFFC83A2B),
    semanticDangerTint: Color(0xFFFDECEB),
    semanticWarning: Color(0xFFB45309),
    semanticWarningTint: Color(0xFFFEF3C7),
    semanticInfo: Color(0xFF2563EB),
    semanticInfoTint: Color(0xFFEFF6FF),
    frameBackdrop: Color(0xFFEAE8E1),
  );

  /// Dark Mode — Braun Matte Charcoal (zero neon glow, warm hairline surfaces).
  static const IronIQPalette dark = IronIQPalette(
    isDark: true,
    bgCanvas: Color(0xFF121210),
    surfaceCard: Color(0xFF1B1B18),
    surfaceSubtle: Color(0xFF262521),
    iconContainer: Color(0xFF262521),
    darkPill: Color(0xFF2B2A26),
    darkPillInk: Color(0xFFF4F3EF),
    selectedPillBg: Color(0xFFF4F3EF),
    selectedPillFg: Color(0xFF171614),
    borderHairline: Color(0xFF2E2D28),
    borderStrong: Color(0xFF47453E),
    inkPrimary: Color(0xFFF4F3EF),
    inkSecondary: Color(0xFFA8A59D),
    inkMuted: Color(0xFF7B7870),
    accentSignal: Color(0xFFFF4F00),
    accentSignalTint: Color(0xFF331C12),
    semanticSuccess: Color(0xFF22C55E),
    semanticSuccessTint: Color(0xFF15291E),
    semanticDanger: Color(0xFFEF4444),
    semanticDangerTint: Color(0xFF2F1716),
    semanticWarning: Color(0xFFF59E0B),
    semanticWarningTint: Color(0xFF2D2212),
    semanticInfo: Color(0xFF60A5FA),
    semanticInfoTint: Color(0xFF172436),
    frameBackdrop: Color(0xFF0A0A09),
  );

  static IronIQPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<IronIQPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  BoxDecoration cardDecoration({
    Color? color,
    Color? borderColor,
    double radius = 16,
  }) {
    return BoxDecoration(
      color: color ?? surfaceCard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? borderHairline, width: 1.0),
    );
  }

  Widget iconBadge(
    IconData icon, {
    double size = 38,
    double iconSize = 19,
    Color? backgroundColor,
    Color? iconColor,
    double radius = 10,
  }) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor ?? iconContainer,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: iconSize, color: iconColor ?? inkPrimary),
    );
  }

  Widget equipmentBadge(
    EquipmentType equipment, {
    double size = 38,
    Color? backgroundColor,
    Color? strokeColor,
    double radius = 10,
  }) {
    return IronIQTheme.equipmentBadge(
      equipment,
      size: size,
      backgroundColor: backgroundColor ?? iconContainer,
      strokeColor: strokeColor ?? inkPrimary,
      radius: radius,
    );
  }

  @override
  IronIQPalette copyWith({
    bool? isDark,
    Color? bgCanvas,
    Color? surfaceCard,
    Color? surfaceSubtle,
    Color? iconContainer,
    Color? darkPill,
    Color? darkPillInk,
    Color? selectedPillBg,
    Color? selectedPillFg,
    Color? borderHairline,
    Color? borderStrong,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? accentSignal,
    Color? accentSignalTint,
    Color? semanticSuccess,
    Color? semanticSuccessTint,
    Color? semanticDanger,
    Color? semanticDangerTint,
    Color? semanticWarning,
    Color? semanticWarningTint,
    Color? semanticInfo,
    Color? semanticInfoTint,
    Color? frameBackdrop,
  }) {
    return IronIQPalette(
      isDark: isDark ?? this.isDark,
      bgCanvas: bgCanvas ?? this.bgCanvas,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      iconContainer: iconContainer ?? this.iconContainer,
      darkPill: darkPill ?? this.darkPill,
      darkPillInk: darkPillInk ?? this.darkPillInk,
      selectedPillBg: selectedPillBg ?? this.selectedPillBg,
      selectedPillFg: selectedPillFg ?? this.selectedPillFg,
      borderHairline: borderHairline ?? this.borderHairline,
      borderStrong: borderStrong ?? this.borderStrong,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      accentSignal: accentSignal ?? this.accentSignal,
      accentSignalTint: accentSignalTint ?? this.accentSignalTint,
      semanticSuccess: semanticSuccess ?? this.semanticSuccess,
      semanticSuccessTint: semanticSuccessTint ?? this.semanticSuccessTint,
      semanticDanger: semanticDanger ?? this.semanticDanger,
      semanticDangerTint: semanticDangerTint ?? this.semanticDangerTint,
      semanticWarning: semanticWarning ?? this.semanticWarning,
      semanticWarningTint: semanticWarningTint ?? this.semanticWarningTint,
      semanticInfo: semanticInfo ?? this.semanticInfo,
      semanticInfoTint: semanticInfoTint ?? this.semanticInfoTint,
      frameBackdrop: frameBackdrop ?? this.frameBackdrop,
    );
  }

  @override
  IronIQPalette lerp(ThemeExtension<IronIQPalette>? other, double t) {
    if (other is! IronIQPalette) return this;
    return IronIQPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      iconContainer: Color.lerp(iconContainer, other.iconContainer, t)!,
      darkPill: Color.lerp(darkPill, other.darkPill, t)!,
      darkPillInk: Color.lerp(darkPillInk, other.darkPillInk, t)!,
      selectedPillBg: Color.lerp(selectedPillBg, other.selectedPillBg, t)!,
      selectedPillFg: Color.lerp(selectedPillFg, other.selectedPillFg, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accentSignal: Color.lerp(accentSignal, other.accentSignal, t)!,
      accentSignalTint:
          Color.lerp(accentSignalTint, other.accentSignalTint, t)!,
      semanticSuccess: Color.lerp(semanticSuccess, other.semanticSuccess, t)!,
      semanticSuccessTint:
          Color.lerp(semanticSuccessTint, other.semanticSuccessTint, t)!,
      semanticDanger: Color.lerp(semanticDanger, other.semanticDanger, t)!,
      semanticDangerTint:
          Color.lerp(semanticDangerTint, other.semanticDangerTint, t)!,
      semanticWarning: Color.lerp(semanticWarning, other.semanticWarning, t)!,
      semanticWarningTint:
          Color.lerp(semanticWarningTint, other.semanticWarningTint, t)!,
      semanticInfo: Color.lerp(semanticInfo, other.semanticInfo, t)!,
      semanticInfoTint:
          Color.lerp(semanticInfoTint, other.semanticInfoTint, t)!,
      frameBackdrop: Color.lerp(frameBackdrop, other.frameBackdrop, t)!,
    );
  }
}

/// Braun Paper Ledger (Light) & Braun Matte Charcoal (Dark) Theme, Typography &
/// Architectural Card Helpers.
class IronIQTheme {
  /// Proven ultra-legible UI font bundled 100% offline in `assets/fonts/`.
  static const String fontFamily = 'Inter';

  /// Tabular numeric style (inherits theme ink color when color not overridden).
  static const TextStyle tabularNumeric = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
    letterSpacing: -0.2,
  );

  /// Alias preserved for compatibility.
  static const TextStyle monoNumeric = tabularNumeric;

  /// High-contrast white tabular digits for the floating dark rest timer pill.
  static const TextStyle lcdDigits = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
    color: IronIQColors.lcdInk,
    letterSpacing: 0.2,
  );

  /// Display metric (32sp w600 tabular).
  static const TextStyle displayMetric = TextStyle(
    fontFamily: fontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
    letterSpacing: -0.6,
    height: 1.1,
  );

  /// Screen title (25sp w600).
  static const TextStyle screenTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.4,
    height: 1.15,
  );

  /// Card title (17.5sp w600).
  static const TextStyle cardTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 17.5,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.25,
  );

  /// Body primary (15.5sp w500).
  static const TextStyle bodyPrimary = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15.5,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  /// Body secondary (13.5sp w400; inherits theme ink or uses IronIQPalette.of(context).inkSecondary).
  static const TextStyle bodySecondary = TextStyle(
    fontFamily: fontFamily,
    fontSize: 13.5,
    fontWeight: FontWeight.w400,
    height: 1.35,
  );

  /// Subtle eyebrow / section label (11.5sp w600; inherits theme ink or uses IronIQPalette.of(context).inkMuted).
  static const TextStyle eyebrowLabel = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.7,
  );

  /// Alias for eyebrowLabel.
  static const TextStyle sectionLabel = eyebrowLabel;

  /// Ultra-soft diffuse ambient shadow ONLY for floating pill & modal surfaces.
  static const List<BoxShadow> floatingShadow = [
    BoxShadow(
      color: Color(0x18171614),
      blurRadius: 20,
      offset: Offset(0, 6),
    ),
  ];

  /// Flat Braun Paper Ledger card (light default).
  static BoxDecoration cardDecoration({
    Color color = IronIQColors.surfaceCard,
    Color borderColor = IronIQColors.borderHairline,
    double radius = 16,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: 1.0),
    );
  }

  static BoxDecoration panelDecoration({
    Color color = IronIQColors.surfaceCard,
    Color borderColor = IronIQColors.borderHairline,
    double radius = 16,
    bool hardShadow = false,
  }) {
    return cardDecoration(
      color: color,
      borderColor: borderColor,
      radius: radius,
    );
  }

  static BoxDecoration subtleDecoration({
    Color color = IronIQColors.surfaceSubtle,
    Color? borderColor,
    double radius = 12,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: borderColor != null
          ? Border.all(color: borderColor, width: 1.0)
          : null,
    );
  }

  /// Flighty-style dark pill decoration for floating rest timer only.
  static BoxDecoration darkPillDecoration({
    Color color = IronIQColors.darkPill,
    double radius = 999,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      boxShadow: floatingShadow,
    );
  }

  /// Clean minimalist architectural vector icon badge.
  static Widget iconBadge(
    IconData icon, {
    double size = 38,
    double iconSize = 19,
    Color backgroundColor = IronIQColors.iconContainer,
    Color iconColor = IronIQColors.inkPrimary,
    double radius = 10,
  }) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: iconSize, color: iconColor),
    );
  }

  /// Clean minimalist architectural vector badge for [EquipmentType] using
  /// crisp 1.8dp rounded monochrome strokes.
  static Widget equipmentBadge(
    EquipmentType equipment, {
    double size = 38,
    Color backgroundColor = IronIQColors.iconContainer,
    Color strokeColor = IronIQColors.inkPrimary,
    double radius = 10,
  }) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: SizedBox(
        width: size * 0.56,
        height: size * 0.56,
        child: CustomPaint(
          painter: _EquipmentGlyphPainter(
            equipment: equipment,
            color: strokeColor,
          ),
        ),
      ),
    );
  }

  static IconData equipmentIcon(EquipmentType equipment) {
    switch (equipment) {
      case EquipmentType.barbell:
      case EquipmentType.dumbbell:
      case EquipmentType.kettlebell:
        return Icons.fitness_center_rounded;
      case EquipmentType.cable:
      case EquipmentType.machine:
        return Icons.tune_rounded;
      case EquipmentType.bodyweight:
        return Icons.accessibility_new_rounded;
      case EquipmentType.band:
        return Icons.all_inclusive_rounded;
      case EquipmentType.cardioMachine:
        return Icons.directions_run_rounded;
    }
  }

  static IconData environmentIcon(RoutineEnvironment env) {
    switch (env) {
      case RoutineEnvironment.gym:
        return Icons.fitness_center_rounded;
      case RoutineEnvironment.home:
        return Icons.home_rounded;
      case RoutineEnvironment.hotel:
        return Icons.luggage_rounded;
      case RoutineEnvironment.custom:
        return Icons.tune_rounded;
    }
  }

  static IconData cardioIcon(CardioType type) {
    switch (type) {
      case CardioType.inclineWalk:
      case CardioType.treadmill:
        return Icons.directions_run_rounded;
      case CardioType.cycling:
        return Icons.pedal_bike_rounded;
      case CardioType.rowing:
        return Icons.rowing_rounded;
      case CardioType.stairmaster:
        return Icons.stairs_rounded;
      case CardioType.elliptical:
        return Icons.directions_walk_rounded;
      case CardioType.jumpRope:
      case CardioType.hiit:
      case CardioType.other:
        return Icons.timer_outlined;
    }
  }

  static ThemeData _buildTheme(IronIQPalette p, Brightness brightness) {
    final colorScheme = brightness == Brightness.dark
        ? ColorScheme.dark(
            primary: p.accentSignal,
            onPrimary: Colors.white,
            secondary: p.inkPrimary,
            onSecondary: p.bgCanvas,
            surface: p.surfaceCard,
            onSurface: p.inkPrimary,
            error: p.semanticDanger,
            onError: Colors.white,
            outline: p.borderStrong,
            outlineVariant: p.borderHairline,
          )
        : ColorScheme.light(
            primary: p.accentSignal,
            onPrimary: Colors.white,
            secondary: p.inkPrimary,
            onSecondary: Colors.white,
            surface: p.surfaceCard,
            onSurface: p.inkPrimary,
            error: p.semanticDanger,
            onError: Colors.white,
            outline: p.borderStrong,
            outlineVariant: p.borderHairline,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.bgCanvas,
      canvasColor: p.bgCanvas,
      extensions: [p],
      textTheme: TextTheme(
        headlineMedium: screenTitle.copyWith(color: p.inkPrimary),
        titleLarge: TextStyle(
          fontFamily: fontFamily,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: p.inkPrimary,
          letterSpacing: -0.3,
        ),
        titleMedium: cardTitle.copyWith(color: p.inkPrimary),
        bodyLarge: bodyPrimary.copyWith(color: p.inkPrimary),
        bodyMedium: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14.5,
          fontWeight: FontWeight.w400,
          color: p.inkPrimary,
        ),
        labelLarge: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: p.inkPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surfaceCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.borderHairline, width: 1.0),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bgCanvas,
        foregroundColor: p.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surfaceCard,
        indicatorColor: p.accentSignalTint,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: fontFamily,
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.accentSignal : p.inkSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: selected ? p.accentSignal : p.inkSecondary,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accentSignal,
          foregroundColor: Colors.white,
          minimumSize: const Size(52, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 15,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: p.surfaceCard,
          foregroundColor: p.inkPrimary,
          side: BorderSide(color: p.borderStrong, width: 1.0),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.inkSecondary,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: p.inkPrimary,
          minimumSize: const Size(48, 48),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceCard,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.borderHairline, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.borderHairline, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.borderStrong, width: 1.5),
        ),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          color: p.inkSecondary,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: TextStyle(
          fontFamily: fontFamily,
          color: p.inkMuted,
          fontSize: 14.5,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceSubtle,
        selectedColor: p.selectedPillBg,
        checkmarkColor: p.selectedPillFg,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.selected)
                ? p.selectedPillBg
                : p.borderHairline,
            width: 1.0,
          ),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? p.selectedPillFg
                : p.inkPrimary,
          ),
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: fontFamily,
          color: p.selectedPillFg,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: p.surfaceSubtle,
          foregroundColor: p.inkSecondary,
          selectedBackgroundColor: p.selectedPillBg,
          selectedForegroundColor: p.selectedPillFg,
          side: BorderSide(color: p.borderHairline, width: 1.0),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: p.borderHairline,
        thickness: 1.0,
        space: 1,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.borderHairline, width: 1.0),
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: p.inkPrimary,
        ),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          color: p.inkSecondary,
          height: 1.4,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.isDark ? p.surfaceSubtle : p.darkPill,
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: p.darkPillInk,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        showCloseIcon: true,
        closeIconColor: p.inkMuted,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: p.isDark
              ? BorderSide(color: p.borderHairline, width: 1.0)
              : BorderSide.none,
        ),
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((_) => Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? p.accentSignal
              : p.borderStrong,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }

  /// Light Braun Paper Ledger Theme.
  static ThemeData ledgerTheme() =>
      _buildTheme(IronIQPalette.light, Brightness.light);

  /// Light theme alias.
  static ThemeData lightTheme() => ledgerTheme();

  /// Dark Braun Matte Charcoal Theme.
  static ThemeData darkTheme() =>
      _buildTheme(IronIQPalette.dark, Brightness.dark);

  /// Compatibility alias.
  static ThemeData hardwareTheme() => ledgerTheme();
}

/// Crisp 1.8dp rounded-stroke architectural vector glyphs for gym equipment.
class _EquipmentGlyphPainter extends CustomPainter {
  const _EquipmentGlyphPainter({
    required this.equipment,
    required this.color,
  });

  final EquipmentType equipment;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (equipment) {
      case EquipmentType.barbell:
        canvas.drawLine(
          Offset(w * 0.06, h * 0.5),
          Offset(w * 0.94, h * 0.5),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.24, h * 0.5),
              width: w * 0.12,
              height: h * 0.62,
            ),
            const Radius.circular(1.8),
          ),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.76, h * 0.5),
              width: w * 0.12,
              height: h * 0.62,
            ),
            const Radius.circular(1.8),
          ),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.12, h * 0.30),
          Offset(w * 0.12, h * 0.70),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.88, h * 0.30),
          Offset(w * 0.88, h * 0.70),
          stroke,
        );

      case EquipmentType.dumbbell:
        canvas.drawLine(
          Offset(w * 0.32, h * 0.5),
          Offset(w * 0.68, h * 0.5),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.21, h * 0.5),
              width: w * 0.20,
              height: h * 0.54,
            ),
            const Radius.circular(2.5),
          ),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w * 0.79, h * 0.5),
              width: w * 0.20,
              height: h * 0.54,
            ),
            const Radius.circular(2.5),
          ),
          stroke,
        );

      case EquipmentType.cable:
        canvas.drawCircle(Offset(w * 0.5, h * 0.22), w * 0.14, stroke);
        canvas.drawLine(
          Offset(w * 0.5, h * 0.36),
          Offset(w * 0.5, h * 0.62),
          stroke,
        );
        final handle = Path()
          ..moveTo(w * 0.28, h * 0.84)
          ..lineTo(w * 0.5, h * 0.62)
          ..lineTo(w * 0.72, h * 0.84)
          ..close();
        canvas.drawPath(handle, stroke);

      case EquipmentType.machine:
        for (var i = 0; i < 3; i++) {
          final top = h * (0.16 + i * 0.24);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(w * 0.16, top, w * 0.56, h * 0.17),
              const Radius.circular(2.0),
            ),
            stroke,
          );
        }
        canvas.drawLine(
          Offset(w * 0.72, h * 0.485),
          Offset(w * 0.90, h * 0.485),
          stroke,
        );
        canvas.drawCircle(Offset(w * 0.90, h * 0.485), 1.4, stroke);

      case EquipmentType.kettlebell:
        final arch = Path()
          ..moveTo(w * 0.34, h * 0.40)
          ..arcToPoint(
            Offset(w * 0.66, h * 0.40),
            radius: Radius.circular(w * 0.18),
          );
        canvas.drawPath(arch, stroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.20, h * 0.38, w * 0.60, h * 0.48),
            Radius.circular(w * 0.24),
          ),
          stroke,
        );

      case EquipmentType.band:
        canvas.save();
        canvas.translate(w * 0.5, h * 0.5);
        canvas.rotate(-0.65);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: w * 0.78,
              height: h * 0.34,
            ),
            Radius.circular(h * 0.17),
          ),
          stroke,
        );
        canvas.restore();

      case EquipmentType.bodyweight:
        canvas.drawLine(
          Offset(w * 0.22, h * 0.16),
          Offset(w * 0.22, h * 0.86),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.78, h * 0.16),
          Offset(w * 0.78, h * 0.86),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.12, h * 0.20),
          Offset(w * 0.88, h * 0.20),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.22, h * 0.56),
          Offset(w * 0.42, h * 0.56),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.58, h * 0.56),
          Offset(w * 0.78, h * 0.56),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.14, h * 0.86),
          Offset(w * 0.30, h * 0.86),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.70, h * 0.86),
          Offset(w * 0.86, h * 0.86),
          stroke,
        );

      case EquipmentType.cardioMachine:
        canvas.drawLine(
          Offset(w * 0.12, h * 0.80),
          Offset(w * 0.84, h * 0.80),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.74, h * 0.80),
          Offset(w * 0.86, h * 0.26),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.68, h * 0.26),
          Offset(w * 0.86, h * 0.26),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _EquipmentGlyphPainter oldDelegate) {
    return oldDelegate.equipment != equipment || oldDelegate.color != color;
  }
}
