import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'screens/agent_screen.dart';
import 'screens/exercises_screen.dart';
import 'screens/nutrition_screen.dart';
import 'screens/progress_screen.dart';
import 'screens/routines_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/train_screen.dart';
import 'state/gym_store.dart';
import 'storage/app_storage.dart';
import 'theme/ironiq_theme.dart';
import 'widgets/idgaf_splash_overlay.dart';
import 'widgets/store_scope.dart';

/// Root IDGAF Flutter application widget (Braun Paper Ledger Light +
/// Braun Matte Charcoal Dark + Coach AI).
class IronIQApp extends StatelessWidget {
  const IronIQApp({
    super.key,
    required this.store,
    this.showSplash = true,
    this.clock,
  });

  final GymStore store;
  final bool showSplash;
  final DateTime Function()? clock;

  ThemeMode _toFlutterThemeMode(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
      case AppThemeMode.system:
        return ThemeMode.system;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GymStoreScope(
      store: store,
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          return MaterialApp(
            title: 'IDGAF',
            debugShowCheckedModeBanner: false,
            theme: IronIQTheme.lightTheme(),
            darkTheme: IronIQTheme.darkTheme(),
            themeMode: _toFlutterThemeMode(store.themeMode),
            home: IdgafSplashOverlay(
              enabled: showSplash,
              child: IronIQShell(clock: clock),
            ),
          );
        },
      ),
    );
  }
}

/// Mobile-first 5-tab navigation shell with a persistent top IDGAF + Settings
/// navbar and a raised center-bulge `Workout` bottom bar (`Routines`,
/// `Library`, `Workout`, `Metrics`, `Coach`).
class IronIQShell extends StatefulWidget {
  const IronIQShell({super.key, this.clock});

  final DateTime Function()? clock;

  @override
  State<IronIQShell> createState() => _IronIQShellState();
}

class _IronIQShellState extends State<IronIQShell> with WidgetsBindingObserver {
  // Center Workout tab is default on app launch.
  int _selectedIndex = 2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      GymStoreScope.maybeRead(context)?.syncPendingNotificationCompletions();
    }
  }

  void _navigateToTab(int index) {
    if (index >= 0 && index < _screens.length && index != _selectedIndex) {
      setState(() => _selectedIndex = index);
    }
  }

  void _openCoachInbox() {
    _navigateToTab(4);
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _openNutrition() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NutritionScreen(onOpenCoachInbox: _openCoachInbox),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(onOpenCoachInbox: _openCoachInbox),
      ),
    );
  }

  late final List<Widget> _screens = [
    RoutinesScreen(onStartRoutine: () => _navigateToTab(2)),
    const ExercisesScreen(),
    TrainScreen(onNavigateToTab: _navigateToTab, clock: widget.clock),
    const ProgressScreen(),
    AgentScreen(onOpenCoachInbox: _openCoachInbox),
  ];

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final p = IronIQPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final usePhoneFrame = screenWidth > 540;

    final hasPendingInbox = store.hasPendingInbox;

    final scaffold = Scaffold(
      backgroundColor: p.bgCanvas,
      extendBody: true,
      body: Column(
        children: [
          // Persistent Top Navbar across all 5 tabs
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.35,
            child: Material(
              color: p.surfaceCard,
              child: SafeArea(
                bottom: false,
                child: Container(
                  key: const Key('ironiq-top-nav'),
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: p.borderHairline, width: 1.0),
                  ),
                ),
                child: Row(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          key: const Key('top-nav-app-icon'),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: p.borderHairline,
                              width: 1.0,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset(
                            'assets/images/idgaf_icon.png',
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: p.iconContainer,
                              child: Icon(
                                Icons.fitness_center_rounded,
                                size: 17,
                                color: p.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'IDGAF',
                          key: const Key('top-nav-brand-title'),
                          style: TextStyle(
                            fontFamily: IronIQTheme.fontFamily,
                            fontSize: 18.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: p.inkPrimary,
                            height: 1.0,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Semantics(
                      button: true,
                      label: 'Nutrition and Supplements',
                      child: Tooltip(
                        message: 'Nutrition & Supplements',
                        child: InkWell(
                          key: const Key('top-nav-nutrition-btn'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _openNutrition,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: p.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: p.borderHairline,
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.restaurant_menu_rounded,
                                      size: 18,
                                      color: p.inkPrimary,
                                    ),
                                  ),
                                  if (store.hasDueUntakenSupplementToday())
                                    Positioned(
                                      top: -2,
                                      right: -2,
                                      child: Container(
                                        key: const Key('top-nav-nutrition-dot'),
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: p.accentSignal,
                                          border: Border.all(
                                            color: p.surfaceCard,
                                            width: 1.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Semantics(
                      button: true,
                      label: 'Settings',
                      child: Tooltip(
                        message: 'Settings',
                        child: InkWell(
                          key: const Key('top-nav-settings-btn'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _openSettings,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: p.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: p.borderHairline,
                                    width: 1.0,
                                  ),
                                ),
                                child: Icon(
                                  Icons.settings_outlined,
                                  size: 19,
                                  color: p.inkPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ),

          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: _screens,
            ),
          ),
        ],
      ),
      bottomNavigationBar: IronIQBottomNav(
        selectedIndex: _selectedIndex,
        hasPendingCoachInbox: hasPendingInbox,
        isDark: isDark,
        onSelect: _navigateToTab,
      ),
    );

    if (!usePhoneFrame) {
      return scaffold;
    }

    return ColoredBox(
      color: p.frameBackdrop,
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 430),
          decoration: BoxDecoration(
            color: p.bgCanvas,
            border: Border.symmetric(
              vertical: BorderSide(color: p.borderHairline, width: 1.0),
            ),
            boxShadow: IronIQTheme.floatingShadow,
          ),
          child: scaffold,
        ),
      ),
    );
  }
}

/// Custom 5-tab bottom navigation bar with a smooth, continuous cubic-Bézier
/// wavy curve rising around the center `Workout` button (index 2).
///
/// The wave crest (`18dp` rise above the `64dp` deck) and the bottom system
/// gesture inset are painted as one seamless `surfaceCard` silhouette with a
/// continuous `1dp` top hairline contour—zero straight-line cuts behind the
/// center button and zero dark gap below the gesture bar.
class IronIQBottomNav extends StatelessWidget {
  const IronIQBottomNav({
    super.key,
    required this.selectedIndex,
    required this.hasPendingCoachInbox,
    required this.isDark,
    required this.onSelect,
  });

  static const double _waveRise = 18.0;
  static const double _deckHeight = 64.0;
  static const double _barHeight = _waveRise + _deckHeight; // 82dp

  final int selectedIndex;
  final bool hasPendingCoachInbox;
  final bool isDark;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: SizedBox(
        key: const Key('ironiq-bottom-nav'),
        height: _barHeight + bottomInset,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Continuous wavy-curve navbar surface + top hairline contour
            // extending seamlessly behind the bottom system gesture bar.
            Positioned.fill(
              child: CustomPaint(
                key: const Key('ironiq-bottom-nav-wave'),
                painter: _WavyCenterBulgeNavPainter(
                  fillColor: p.surfaceCard,
                  borderColor: p.borderHairline,
                  deckTop: _waveRise,
                  isDark: isDark,
                ),
              ),
            ),

            // 5-Column Row positioned inside the 82dp interactive area above
            // the system gesture inset.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: _barHeight,
              child: Material(
                type: MaterialType.transparency,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FlankingNavTab(
                      tabKey: const Key('nav-tab-routines'),
                      label: 'Routines',
                      icon: Icons.calendar_today_outlined,
                      selectedIcon: Icons.calendar_today_rounded,
                      selected: selectedIndex == 0,
                      topOffset: _waveRise,
                      onTap: () => onSelect(0),
                    ),
                    _FlankingNavTab(
                      tabKey: const Key('nav-tab-library'),
                      label: 'Library',
                      icon: Icons.menu_book_outlined,
                      selectedIcon: Icons.menu_book_rounded,
                      selected: selectedIndex == 1,
                      topOffset: _waveRise,
                      onTap: () => onSelect(1),
                    ),
                    _CenterWorkoutBulgeTab(
                      selected: selectedIndex == 2,
                      isDark: isDark,
                      onTap: () => onSelect(2),
                    ),
                    _FlankingNavTab(
                      tabKey: const Key('nav-tab-metrics'),
                      label: 'Metrics',
                      icon: Icons.bar_chart_outlined,
                      selectedIcon: Icons.bar_chart_rounded,
                      selected: selectedIndex == 3,
                      topOffset: _waveRise,
                      onTap: () => onSelect(3),
                    ),
                    _FlankingNavTab(
                      tabKey: const Key('nav-tab-coach'),
                      label: 'Coach',
                      icon: Icons.chat_bubble_outline_rounded,
                      selectedIcon: Icons.chat_bubble_rounded,
                      selected: selectedIndex == 4,
                      topOffset: _waveRise,
                      showBadgeDot: hasPendingCoachInbox,
                      onTap: () => onSelect(4),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paints a smooth, C1-continuous convex wavy hill in the center of the bottom
/// navigation bar so the top border flows organically up and over the center
/// `Workout` button instead of cutting behind it.
class _WavyCenterBulgeNavPainter extends CustomPainter {
  const _WavyCenterBulgeNavPainter({
    required this.fillColor,
    required this.borderColor,
    required this.deckTop,
    required this.isDark,
  });

  final Color fillColor;
  final Color borderColor;
  final double deckTop;
  final bool isDark;

  Path _buildTopContourPath(Size size) {
    if (size.width <= 0 || size.height <= 0) return Path();
    final cx = size.width / 2;
    // Wide, gentle S-curve shoulders cradling the 48dp center button, capped at cx
    // so narrow widths (< 112dp) never produce negative coordinates.
    final halfSpan = math.min((size.width * 0.175).clamp(56.0, 68.0), cx);
    const peakY = 1.0;

    final leftStart = cx - halfSpan;
    final rightEnd = cx + halfSpan;

    return Path()
      ..moveTo(0, deckTop)
      ..lineTo(leftStart, deckTop)
      // Smooth upward S-curve from left flat edge to crest
      ..cubicTo(
        cx - halfSpan * 0.56,
        deckTop,
        cx - halfSpan * 0.46,
        peakY,
        cx,
        peakY,
      )
      // Mirror smooth downward S-curve from crest to right flat edge
      ..cubicTo(
        cx + halfSpan * 0.46,
        peakY,
        cx + halfSpan * 0.56,
        deckTop,
        rightEnd,
        deckTop,
      )
      ..lineTo(size.width, deckTop);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final topContour = _buildTopContourPath(size);
    final fillPath = Path.from(topContour)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    // Two-layer subtle upward shadow following the exact wavy contour so
    // scrolling content glides naturally underneath into the navbar drawer.
    final ambientShadowPaint = Paint()
      ..color = isDark ? const Color(0x4A000000) : const Color(0x12171614)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.save();
    canvas.translate(0, -3.5);
    canvas.drawPath(fillPath, ambientShadowPaint);
    canvas.restore();

    final edgeShadowPaint = Paint()
      ..color = isDark ? const Color(0x36000000) : const Color(0x0D171614)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.save();
    canvas.translate(0, -1.0);
    canvas.drawPath(fillPath, edgeShadowPaint);
    canvas.restore();

    // Seamless surface fill down to the bottom edge (including gesture inset).
    final surfacePaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, surfacePaint);

    // Continuous 1dp hairline border following the exact wavy contour.
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(topContour, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _WavyCenterBulgeNavPainter oldDelegate) {
    return oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.deckTop != deckTop ||
        oldDelegate.isDark != isDark;
  }
}

class _FlankingNavTab extends StatelessWidget {
  const _FlankingNavTab({
    required this.tabKey,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.topOffset,
    required this.onTap,
    this.showBadgeDot = false,
  });

  final Key tabKey;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final double topOffset;
  final VoidCallback onTap;
  final bool showBadgeDot;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);

    return Expanded(
      child: Padding(
        padding: EdgeInsets.only(top: topOffset),
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            key: tabKey,
            onTap: onTap,
            splashColor: p.accentSignalTint,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 46,
                      height: 28,
                      decoration: BoxDecoration(
                        color: selected
                            ? p.accentSignalTint
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        selected ? selectedIcon : icon,
                        size: 21,
                        color: selected ? p.accentSignal : p.inkSecondary,
                      ),
                    ),
                    if (showBadgeDot)
                      Positioned(
                        top: 2,
                        right: 7,
                        child: Container(
                          key: const Key('nav-coach-unread-dot'),
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.accentSignal,
                            border: Border.all(
                              color: p.surfaceCard,
                              width: 1.0,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: IronIQTheme.fontFamily,
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? p.accentSignal : p.inkSecondary,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 9),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CenterWorkoutBulgeTab extends StatelessWidget {
  const _CenterWorkoutBulgeTab({
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Workout',
        excludeSemantics: true,
        child: InkWell(
          key: const Key('nav-tab-workout'),
          onTap: onTap,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              // Nestled organically inside the smooth wavy crest (48x48dp disc).
              Container(
                key: const Key('nav-workout-disc'),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? p.accentSignal : p.darkPill,
                  border: selected
                      ? null
                      : Border.all(color: p.borderStrong, width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: selected
                          ? p.accentSignal.withValues(alpha: isDark ? 0.35 : 0.28)
                          : (isDark
                              ? const Color(0x44000000)
                              : const Color(0x1C171614)),
                      blurRadius: selected ? 12 : 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(
                  selected
                      ? Icons.fitness_center_rounded
                      : Icons.fitness_center_outlined,
                  size: 22,
                  color: selected ? Colors.white : p.darkPillInk,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Workout',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: IronIQTheme.fontFamily,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.accentSignal : p.inkSecondary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 9),
            ],
          ),
        ),
      ),
    );
  }
}
