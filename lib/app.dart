import 'package:material_ui/material_ui.dart';

import 'models/models.dart';
import 'screens/agent_screen.dart';
import 'screens/exercises_screen.dart';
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
  });

  final GymStore store;
  final bool showSplash;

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
              child: const IronIQShell(),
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
  const IronIQShell({super.key});

  @override
  State<IronIQShell> createState() => _IronIQShellState();
}

class _IronIQShellState extends State<IronIQShell> {
  // Center Workout tab is default on app launch.
  int _selectedIndex = 2;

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
    TrainScreen(onNavigateToTab: _navigateToTab),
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

    final hasPendingInbox = store.agentAuditLog
        .any((e) => e.status == AgentAuditStatus.proposed);

    final scaffold = Scaffold(
      backgroundColor: p.bgCanvas,
      extendBody: false,
      body: Column(
        children: [
          // Persistent Top Navbar across all 5 tabs
          Material(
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

          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: _screens,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _CenterBulgeBottomNav(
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

/// Custom 5-tab bottom navigation bar with a raised circular `Workout` CTA
/// in the exact center (index 2).
///
/// Uses an 80dp hit-safe Stack (64dp deck + 16dp upward bulge) inside
/// `SafeArea(top: false)` so 100% of the protruding disc is inside the
/// `RenderBox` bounds for Flutter hit-testing and zero clipping.
class _CenterBulgeBottomNav extends StatelessWidget {
  const _CenterBulgeBottomNav({
    required this.selectedIndex,
    required this.hasPendingCoachInbox,
    required this.isDark,
    required this.onSelect,
  });

  final int selectedIndex;
  final bool hasPendingCoachInbox;
  final bool isDark;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);

    return ColoredBox(
      color: Colors.transparent,
      child: SafeArea(
        top: false,
        child: SizedBox(
          key: const Key('ironiq-bottom-nav'),
          height: 80,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Bottom Deck (64dp)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 64,
                child: Container(
                  decoration: BoxDecoration(
                    color: p.surfaceCard,
                    border: Border(
                      top: BorderSide(color: p.borderHairline, width: 1.0),
                    ),
                  ),
                ),
              ),

              // 5-Column Row (72dp each on 360px, all >= 44dp touch targets)
              Positioned.fill(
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
                        onTap: () => onSelect(0),
                      ),
                      _FlankingNavTab(
                        tabKey: const Key('nav-tab-library'),
                        label: 'Library',
                        icon: Icons.menu_book_outlined,
                        selectedIcon: Icons.menu_book_rounded,
                        selected: selectedIndex == 1,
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
                        onTap: () => onSelect(3),
                      ),
                      _FlankingNavTab(
                        tabKey: const Key('nav-tab-coach'),
                        label: 'Coach',
                        icon: Icons.chat_bubble_outline_rounded,
                        selectedIcon: Icons.chat_bubble_rounded,
                        selected: selectedIndex == 4,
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
      ),
    );
  }
}

class _FlankingNavTab extends StatelessWidget {
  const _FlankingNavTab({
    required this.tabKey,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
    this.showBadgeDot = false,
  });

  final Key tabKey;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;
  final bool showBadgeDot;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);

    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: InkWell(
            key: tabKey,
            onTap: onTap,
            splashColor: p.accentSignalTint,
            highlightColor: Colors.transparent,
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
                const SizedBox(height: 3),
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
                const SizedBox(height: 6),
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
        child: GestureDetector(
          key: const Key('nav-tab-workout'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              // Outer Cradle (56x56dp) protruding 16dp above 64dp deck
              Container(
                width: 56,
                height: 56,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.surfaceCard,
                  border: Border.all(
                    color: selected
                        ? p.accentSignal.withValues(alpha: 0.35)
                        : p.borderHairline,
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? const Color(0x55000000)
                          : const Color(0x22171614),
                      blurRadius: isDark ? 14 : 12,
                      offset: Offset(0, isDark ? 4 : 3),
                    ),
                  ],
                ),
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? p.accentSignal : p.darkPill,
                    border: selected
                        ? null
                        : Border.all(color: p.borderStrong, width: 1.2),
                  ),
                  child: Icon(
                    selected
                        ? Icons.fitness_center_rounded
                        : Icons.fitness_center_outlined,
                    size: selected ? 23 : 22,
                    color: selected ? Colors.white : p.darkPillInk,
                  ),
                ),
              ),
              const Spacer(),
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
              const SizedBox(height: 6),
            ],
          ),
        ),
      ),
    );
  }
}
