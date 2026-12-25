import 'package:material_ui/material_ui.dart';

import 'screens/agent_screen.dart';
import 'screens/exercises_screen.dart';
import 'screens/progress_screen.dart';
import 'screens/routines_screen.dart';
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

/// Mobile-first 5-tab navigation shell with a calm 66dp bottom bar
/// and 1dp hairline (`Workout`, `Routines`, `Library`, `Metrics`, `Coach`).
class IronIQShell extends StatefulWidget {
  const IronIQShell({super.key});

  @override
  State<IronIQShell> createState() => _IronIQShellState();
}

class _IronIQShellState extends State<IronIQShell> {
  int _selectedIndex = 0;

  void _navigateToTab(int index) {
    if (index >= 0 && index < _screens.length && index != _selectedIndex) {
      setState(() => _selectedIndex = index);
    }
  }

  late final List<Widget> _screens = [
    TrainScreen(onNavigateToTab: _navigateToTab),
    RoutinesScreen(onStartRoutine: () => _navigateToTab(0)),
    const ExercisesScreen(),
    const ProgressScreen(),
    const AgentScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final usePhoneFrame = screenWidth > 540;

    final scaffold = Scaffold(
      backgroundColor: p.bgCanvas,
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.surfaceCard,
          border: Border(
            top: BorderSide(color: p.borderHairline, width: 1.0),
          ),
        ),
        child: NavigationBar(
          key: const Key('ironiq-bottom-nav'),
          selectedIndex: _selectedIndex,
          height: 66,
          onDestinationSelected: _navigateToTab,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.fitness_center_outlined, size: 22),
              selectedIcon: Icon(Icons.fitness_center_rounded, size: 22),
              label: 'Workout',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_today_outlined, size: 21),
              selectedIcon: Icon(Icons.calendar_today_rounded, size: 21),
              label: 'Routines',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined, size: 22),
              selectedIcon: Icon(Icons.menu_book_rounded, size: 22),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined, size: 23),
              selectedIcon: Icon(Icons.bar_chart_rounded, size: 23),
              label: 'Metrics',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded, size: 21),
              selectedIcon: Icon(Icons.chat_bubble_rounded, size: 21),
              label: 'Coach',
            ),
          ],
        ),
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
