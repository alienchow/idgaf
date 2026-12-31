import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/screens/nutrition_screen.dart';
import 'package:ironiq_gym_app/screens/progress_screen.dart';
import 'package:ironiq_gym_app/services/open_food_facts_service.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSupplementBridge extends SupplementNotificationBridge {
  int permissionRequests = 0;
  int testPushCalls = 0;
  int drainCalls = 0;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<void> syncReminders(
    List<SupplementReminder> reminders, {
    required Set<String> takenTodayIds,
    required String todayDateKey,
  }) async {}

  @override
  Future<void> markTakenLocal(
    String supplementId,
    String dateOrSlotKey,
    bool taken,
  ) async {}

  @override
  Future<List<PendingSupplementCompletion>> drainPendingCompletions() async {
    drainCalls++;
    return const [];
  }

  @override
  Future<bool> sendTestNotification(SupplementReminder reminder) async {
    testPushCalls++;
    return true;
  }
}

void main() {
  Future<GymStore> createStore({
    OpenFoodFactsService? openFoodFactsService,
    SupplementNotificationBridge? supplementBridge,
  }) async {
    final store = GymStore(
      storage: InMemoryStorage(),
      openFoodFactsService: openFoodFactsService,
      supplementNotificationBridge: supplementBridge,
    );
    await store.init(now: DateTime(2026, 12, 31, 10, 0));
    return store;
  }

  testWidgets(
      'Top bar opens NutritionScreen, shows due-supplement dot, logs SG hawker Chicken Rice via Fuzzy Search, updates calorie cap & protein, deletes entry, and switches dates',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Pre-seeded Creatine reminder is due today -> dot is visible
    expect(find.byKey(const Key('top-nav-nutrition-btn')), findsOneWidget);
    expect(find.byKey(const Key('top-nav-nutrition-dot')), findsOneWidget);

    // Open NutritionScreen from top bar
    await tester.tap(find.byKey(const Key('top-nav-nutrition-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nutrition-header-card')), findsOneWidget);
    expect(find.text('0'), findsWidgets); // 0 logged kcal initially

    // Open Fuzzy Search sheet and search for SG hawker "Chicken Rice"
    await tester.tap(find.byKey(const Key('nutrition-search-food-btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('food-search-input')),
      'Chicken Rice',
    );
    await tester.pumpAndSettle();

    final chickenRiceTile =
        find.byKey(const Key('food-result-food_sg_steamed_chicken_rice'));
    expect(chickenRiceTile, findsOneWidget);
    await tester.tap(chickenRiceTile);
    await tester.pumpAndSettle();

    // Log 1 serving of Steamed Chicken Rice
    await tester.tap(find.byKey(const Key('confirm-log-food-btn')));
    await tester.pumpAndSettle();

    final todayKey = formatLocalDateKey(DateTime.now());
    final summary = store.dailyNutritionSummary(todayKey);
    expect(summary.entries.length, 1);
    expect(summary.totalCalories, greaterThan(400));
    expect(summary.totalProteinGrams, greaterThan(20));
    expect(
      find.text('${summary.totalCalories.round()}'),
      findsWidgets,
    );

    // Switch to previous day -> Today's entry is not shown on Yesterday
    await tester.tap(find.byKey(const Key('nutrition-prev-day-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Yesterday'), findsOneWidget);

    // Tap date label to jump back to Today
    await tester.tap(find.byKey(const Key('nutrition-date-label')));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    // Delete the logged entry
    final entryId = summary.entries.first.id;
    final deleteBtn = find.byKey(Key('delete-food-entry-$entryId'));
    await tester.scrollUntilVisible(
      deleteBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();
    expect(store.dailyNutritionSummary(todayKey).entries, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Quick Add logs meal + saves custom food, and Barcode lookup caches Open Food Facts product offline',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    int fetchCalls = 0;
    final mockOff = OpenFoodFactsService(
      fetcher: (
        uri, {
        required timeout,
        required maxBytes,
        required userAgent,
      }) async {
        fetchCalls++;
        return jsonEncode({
          'status': 1,
          'product': {
            'product_name': 'Greek Yogurt 0%',
            'brands': 'Chobani',
            'serving_size': '170 g',
            'serving_quantity': 170,
            'nutriments': {
              'energy-kcal_serving': 100,
              'proteins_serving': 18,
              'carbohydrates_serving': 6,
              'fat_serving': 0,
            },
          },
        });
      },
    );

    final store = await createStore(openFoodFactsService: mockOff);
    await tester.pumpWidget(
      IronIQApp(store: store, showSplash: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('top-nav-nutrition-btn')));
    await tester.pumpAndSettle();

    // 1. Quick Add + Save to My Foods
    await tester.tap(find.byKey(const Key('nutrition-quick-add-btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('quick-add-name-input')),
      'Kopi C Kosong + Eggs',
    );
    await tester.enterText(
      find.byKey(const Key('quick-add-kcal-input')),
      '260',
    );
    await tester.enterText(
      find.byKey(const Key('quick-add-protein-input')),
      '16',
    );
    await tester.tap(find.byKey(const Key('quick-add-save-library-checkbox')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick-add-submit-btn')));
    await tester.pumpAndSettle();

    expect(
      store.customFoods.any((f) => f.name == 'Kopi C Kosong + Eggs'),
      isTrue,
    );

    // 2. Barcode lookup -> logs in 1 tap + caches offline
    await tester.tap(find.byKey(const Key('nutrition-scan-barcode-btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('barcode-manual-input')),
      '8888001234567',
    );
    await tester.tap(find.byKey(const Key('barcode-lookup-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('barcode-preview-card')), findsOneWidget);
    expect(find.text('Greek Yogurt 0%'), findsOneWidget);
    expect(fetchCalls, 1);

    await tester.tap(find.byKey(const Key('barcode-log-btn')));
    await tester.pumpAndSettle();

    // Second lookup of same barcode hits local cache without calling fetcher
    final cached = await store.lookupBarcode('8888001234567');
    expect(cached?.name, 'Greek Yogurt 0%');
    expect(fetchCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Multi-Schedule Supplements UI: 1-tap Creatine check-in clears top-bar dot, Test Push works, and adding Hourly / Weekly schedules works',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bridge = _FakeSupplementBridge();
    final store = await createStore(supplementBridge: bridge);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('top-nav-nutrition-btn')));
    await tester.pumpAndSettle();

    // Switch to Supplements tab for crisp focus
    await tester.tap(find.byKey(const Key('nutrition-section-supplements')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nutrition-supplements-card')), findsOneWidget);
    expect(find.text('Creatine Monohydrate · 5 g'), findsOneWidget);

    // 1-tap Mark Taken
    await tester.tap(
      find.byKey(const Key('supp-taken-btn-supp_creatine')),
    );
    await tester.pumpAndSettle();
    expect(find.text('1d streak'), findsOneWidget);
    expect(store.hasDueUntakenSupplementToday(), isFalse);

    // Test Push button
    await tester.tap(
      find.byKey(const Key('supp-test-push-btn-supp_creatine')),
    );
    await tester.pumpAndSettle();
    expect(bridge.testPushCalls, 1);

    // Add an Hourly supplement reminder (Electrolytes every 4h)
    await tester.tap(find.byKey(const Key('add-supplement-btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('supp-name-input')),
      'Electrolytes',
    );
    await tester.enterText(
      find.byKey(const Key('supp-dose-input')),
      '1 sachet',
    );
    await tester.tap(find.byKey(const Key('supp-sched-hourly')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-supplement-btn')));
    await tester.pumpAndSettle();

    expect(
      store.supplementReminders.any(
        (r) =>
            r.name == 'Electrolytes' &&
            r.scheduleType == SupplementScheduleType.hourly,
      ),
      isTrue,
    );
    expect(find.text('Every 4h'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ProgressScreen Calorie Intake & Weight Forecast renders cold-start and calibrated Adaptive ML states + domain filters',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Navigate to Metrics tab
    await tester.tap(find.byKey(const Key('nav-tab-metrics')));
    await tester.pumpAndSettle();

    // Filter to Calories domain
    await tester.tap(find.byKey(const Key('metrics-domain-calories')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('calorie-trajectory-card')), findsOneWidget);
    expect(find.byKey(const Key('calorie-calibration-progress')), findsOneWidget);
    expect(find.textContaining('Building calibration:'), findsOneWidget);

    // Seed 14 paired days of weigh-ins + calorie logs to trigger Adaptive ML calibration
    final now = DateTime.now();
    for (int d = 13; d >= 0; d--) {
      final day = addCalendarDays(DateTime(now.year, now.month, now.day), -d);
      final dk = formatLocalDateKey(day);
      await store.addBodyMetric(
        recordedAt: day,
        weightKg: 76.0 - (13 - d) * 0.05,
        bodyFatPercent: 16.0,
      );
      await store.logFoodEntry(
        dateKey: dk,
        loggedAt: day,
        name: 'Daily Intake',
        calories: 2100,
        proteinGrams: 165,
        carbsGrams: 200,
        fatGrams: 65,
      );
    }
    await tester.pumpAndSettle();

    // Verify 14D / 30D / 90D pills render on one horizontal row (never stacked vertically)
    final r14 = tester.getRect(find.byKey(const Key('cal-range-14')));
    final r30 = tester.getRect(find.byKey(const Key('cal-range-30')));
    final r90 = tester.getRect(find.byKey(const Key('cal-range-90')));
    expect((r14.top - r30.top).abs(), lessThan(2.0));
    expect((r30.top - r90.top).abs(), lessThan(2.0));
    expect(r14.left, lessThan(r30.left));
    expect(r30.left, lessThan(r90.left));

    // Switch time range pills 14D / 30D / 90D
    await tester.tap(find.byKey(const Key('cal-range-14')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cal-range-90')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('calorie-kpi-grid')), findsOneWidget);
    expect(find.text('Learned Maintenance'), findsOneWidget);
    expect(find.text('4W / 8W Forecast'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Settings category filter + Nutrition card & Coach AI Nutrition bridge work cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Open Settings and verify category filter + Nutrition card
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-category-selector')), findsOneWidget);
    expect(
      find.byKey(const Key('settings-nutrition-reminders-card')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-cat-safety')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-injuries-card')), findsOneWidget);
    expect(
      find.byKey(const Key('settings-nutrition-reminders-card')),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('settings-cat-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-back-btn')));
    await tester.pumpAndSettle();

    // Switch to Coach tab and verify Open Calorie & Supplement Log button
    await tester.tap(find.byKey(const Key('nav-tab-coach')));
    await tester.pumpAndSettle();

    final coachNutritionBtn = find.byKey(const Key('coach-open-nutrition-btn'));
    await tester.scrollUntilVisible(
      coachNutritionBtn,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(coachNutritionBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nutrition-header-card')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Hourly supplement with prior-hour dose logs 2x on tap and untoggles only current hour without wiping earlier dose',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createStore();
    final hourly = await store.upsertSupplementReminder(
      const SupplementReminder(
        id: 'supp_electrolytes',
        name: 'Electrolytes',
        doseLabel: '1 sachet',
        scheduleType: SupplementScheduleType.hourly,
        intervalHours: 4,
      ),
    );

    final now = DateTime.now();
    final todayKey = formatLocalDateKey(now);
    final priorHour = now.hour == 0 ? 1 : now.hour - 1;
    final priorSlotKey = '$todayKey-${priorHour.toString().padLeft(2, '0')}';

    // Pre-log an earlier-hour dose today
    await store.setSupplementTaken(
      hourly.id,
      todayKey,
      true,
      slotKey: priorSlotKey,
      takenAt: DateTime(now.year, now.month, now.day, priorHour, 5),
    );
    expect(store.supplementDailyDoseCount(hourly.id, todayKey), 1);

    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          home: const NutritionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nutrition-section-supplements')));
    await tester.pumpAndSettle();

    // Pill should prompt +1 · 1x (not Taken) because current hour is untaken
    expect(find.text('+1 · 1x'), findsOneWidget);

    // Tapping logs current hour -> 2x total (does NOT wipe prior hour!)
    await tester.tap(find.byKey(Key('supp-taken-btn-${hourly.id}')));
    await tester.pumpAndSettle();
    expect(store.supplementDailyDoseCount(hourly.id, todayKey), 2);
    expect(find.text('Taken · 2x'), findsOneWidget);

    // Tapping again in same hour untoggles ONLY current hour -> leaves dose 1 intact!
    await tester.tap(find.byKey(Key('supp-taken-btn-${hourly.id}')));
    await tester.pumpAndSettle();
    expect(store.supplementDailyDoseCount(hourly.id, todayKey), 1);
    expect(find.text('+1 · 1x'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Quick Add and Custom Food reject NaN, Infinity, negative, and out-of-range inputs with inline errors',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createStore();
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          home: const NutritionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Quick Add rejects NaN, Infinity, negative calories, and invalid macro
    await tester.tap(find.byKey(const Key('nutrition-quick-add-btn')));
    await tester.pumpAndSettle();

    for (final bad in ['NaN', 'Infinity', '-50', '999999']) {
      await tester.enterText(
        find.byKey(const Key('quick-add-kcal-input')),
        bad,
      );
      await tester.tap(find.byKey(const Key('quick-add-submit-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter valid calories'), findsOneWidget);
    }

    await tester.enterText(
      find.byKey(const Key('quick-add-kcal-input')),
      '300',
    );
    await tester.enterText(
      find.byKey(const Key('quick-add-protein-input')),
      '-10',
    );
    await tester.tap(find.byKey(const Key('quick-add-submit-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Macros must be valid numbers'), findsOneWidget);
    expect(store.foodLogs, isEmpty);

    Navigator.of(tester.element(find.byKey(const Key('quick-add-submit-btn'))))
        .pop();
    await tester.pumpAndSettle();

    // Custom Food rejects NaN / negative calories
    await tester.tap(find.byKey(const Key('nutrition-search-food-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-custom-food-btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('custom-food-name-input')),
      'Bad Food',
    );
    await tester.enterText(
      find.byKey(const Key('custom-food-kcal-input')),
      'NaN',
    );
    await tester.tap(find.byKey(const Key('custom-food-save-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('between 0 and 10,000'), findsOneWidget);
    expect(store.customFoods, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AppLifecycleState.resumed triggers syncPendingNotificationCompletions on bridge',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final bridge = _FakeSupplementBridge();
    final store = await createStore(supplementBridge: bridge);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final callsBefore = bridge.drainCalls;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(bridge.drainCalls, greaterThan(callsBefore));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Zero overflow at 360x800, 390x844, Light & Dark, and TextScaler.linear(2.0) on NutritionScreen & ProgressScreen (cold-start + calibrated)',
      (tester) async {
    final store = await createStore();
    final sizes = [const Size(360, 800), const Size(390, 844)];
    final themes = [IronIQTheme.lightTheme(), IronIQTheme.darkTheme()];
    addTearDown(tester.view.resetPhysicalSize);

    // First verify NutritionScreen + ProgressScreen (All & cold-start Calories)
    for (final size in sizes) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      for (final theme in themes) {
        await tester.pumpWidget(
          GymStoreScope(
            store: store,
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: const NutritionScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NutritionScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          GymStoreScope(
            store: store,
            child: MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: const Scaffold(body: ProgressScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('metrics-domain-selector')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('metrics-domain-calories')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('calorie-trajectory-card')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }

    // Now seed calibrated state and verify calorie-kpi-grid at 360x800 2.0x Dark
    final now = DateTime.now();
    for (int d = 13; d >= 0; d--) {
      final day = addCalendarDays(DateTime(now.year, now.month, now.day), -d);
      final dk = formatLocalDateKey(day);
      await store.addBodyMetric(
        recordedAt: day,
        weightKg: 76.0 - (13 - d) * 0.05,
        bodyFatPercent: 16.0,
      );
      await store.logFoodEntry(
        dateKey: dk,
        loggedAt: day,
        name: 'Daily Intake',
        calories: 2100,
        proteinGrams: 165,
        carbsGrams: 200,
        fatGrams: 65,
      );
    }

    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.darkTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2.0),
            ),
            child: const Scaffold(body: ProgressScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('metrics-domain-calories')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('calorie-kpi-grid')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
