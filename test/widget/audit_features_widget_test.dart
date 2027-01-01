import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/screens/agent_screen.dart';
import 'package:ironiq_gym_app/screens/nutrition_screen.dart';
import 'package:ironiq_gym_app/screens/routines_screen.dart';
import 'package:ironiq_gym_app/services/open_food_facts_service.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'Nutrition Search: latte/nutella/chicken rice quality, live Open Food Facts search + Online/Cached badges, RECENTLY LOGGED key dedupe, offline auto-cache, empty/error states, and 2.0x Search Foods sheet',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var fetchCalls = 0;
    final offService = OpenFoodFactsService(
      fetcher: (
        uri, {
        required Duration timeout,
        required int maxBytes,
        required String userAgent,
      }) async {
        fetchCalls++;
        final q =
            uri.queryParameters['q'] ?? uri.queryParameters['search_terms'] ?? '';
        if (q.contains('failmode')) {
          throw StateError('Simulated network error');
        }
        if (q.contains('zzzempty')) {
          return jsonEncode({'hits': []});
        }
        return jsonEncode({
          'hits': [
            {
              'code': '5055534301234',
              'product_name': 'Impact Whey Protein Vanilla',
              'brands': ['en:Myprotein'],
              'serving_quantity': 25,
              'serving_size': '1 scoop (25g)',
              'nutriments': {
                'energy-kcal_serving': 103,
                'proteins_serving': 21,
                'carbohydrates_serving': 1.5,
                'fat_serving': 1.8,
              },
            },
          ],
        });
      },
    );

    final store = GymStore(
      storage: InMemoryStorage(),
      openFoodFactsService: offService,
    );
    await store.init(now: DateTime(2026, 12, 24, 12, 0));

    await tester.pumpWidget(
      IronIQApp(
        store: store,
        showSplash: false,
      ),
    );
    await tester.pumpAndSettle();

    // Open NutritionScreen from persistent top bar.
    await tester.tap(find.byKey(const Key('top-nav-nutrition-btn')));
    await tester.pumpAndSettle();
    expect(find.byType(NutritionScreen), findsOneWidget);

    // Open Search Foods sheet.
    await tester.tap(find.byKey(const Key('nutrition-search-food-btn')));
    await tester.pumpAndSettle();

    final searchInput = find.byKey(const Key('food-search-input'));
    expect(searchInput, findsOneWidget);

    // 1. Searching "latte" surfaces real café lattes and NOT bogus protein powder.
    await tester.enterText(searchInput, 'latte');
    await tester.pumpAndSettle();
    expect(find.textContaining('Latte'), findsWidgets);
    expect(find.textContaining('Plant / Pea Protein Blend'), findsNothing);
    expect(find.textContaining('Atlantic Salmon'), findsNothing);

    // 2. Searching "nutella" and "chicken rice" surface instant offline matches.
    await tester.enterText(searchInput, 'nutella');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nutella'), findsWidgets);

    await tester.enterText(searchInput, 'chicken rice');
    await tester.pumpAndSettle();
    expect(find.textContaining('Chicken Rice'), findsWidgets);

    // 3. Empty online result displays clear notice.
    await tester.enterText(searchInput, 'zzzempty');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-search-online-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-online-notice')), findsOneWidget);
    expect(find.textContaining('No online matches for "zzzempty"'), findsOneWidget);

    // 4. Online search error recovers cleanly without stuck spinner.
    await tester.enterText(searchInput, 'failmode');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-search-online-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-online-notice')), findsOneWidget);
    expect(
      find.textContaining('No online matches for "failmode"'),
      findsOneWidget,
    );

    // 5. Niche branded query -> live Open Food Facts search -> Online badge -> log -> auto-caches offline!
    await tester.enterText(searchInput, 'myprotein impact');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('food-search-online-btn')));
    await tester.pumpAndSettle();

    expect(find.text('ONLINE · OPEN FOOD FACTS (1)'), findsOneWidget);
    final onlineTile = find.byKey(
      const Key('food-online-result-off_5055534301234'),
    );
    expect(onlineTile, findsOneWidget);
    expect(
      find.byKey(const Key('food-online-source-badge-off_5055534301234')),
      findsOneWidget,
    );
    expect(find.text('Online'), findsOneWidget);
    expect(find.textContaining('Myprotein'), findsOneWidget);

    // Select the online food -> verify auto-cache note -> log it.
    await tester.tap(onlineTile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('food-online-cache-note')), findsOneWidget);
    expect(
      find.text('Open Food Facts · auto-saves offline when logged'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('confirm-log-food-btn')));
    await tester.pumpAndSettle();

    // Verify daily calories updated on NutritionScreen.
    expect(find.text('103'), findsOneWidget);
    final callsAfterLog = fetchCalls;

    // 6. Re-open Search Foods with empty query -> verify RECENTLY LOGGED and OFFLINE FOOD BANK
    // both render the cached off_* item with DISTINCT keys (zero duplicate key error)!
    await tester.tap(find.byKey(const Key('nutrition-search-food-btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('food-recent-result-off_5055534301234')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('food-recent-source-badge-off_5055534301234')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Search "myprotein" -> appears OFFLINE with "Cached" badge without any network call!
    await tester.enterText(find.byKey(const Key('food-search-input')), 'myprotein');
    await tester.pumpAndSettle();
    expect(fetchCalls, callsAfterLog);
    final cachedTile = find.byKey(const Key('food-result-off_5055534301234'));
    expect(cachedTile, findsOneWidget);
    expect(find.text('Cached'), findsOneWidget);

    // Open already-cached off_* item -> verify accurate "Saved offline" banner.
    await tester.tap(cachedTile);
    await tester.pumpAndSettle();
    expect(find.text('Saved offline from Open Food Facts'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 7. Verify 2.0x text scale on NutritionScreen + OPEN Search Foods sheet + Serving Scaler
    // at 360x800 & 390x844 in Light & Dark using real IronIQTheme -> zero overflow!
    for (final size in const [Size(360, 800), Size(390, 844)]) {
      tester.view.physicalSize = size;
      for (final mode in const [AppThemeMode.light, AppThemeMode.dark]) {
        await store.setThemeMode(mode);
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(2.0),
            ),
            child: GymStoreScope(
              store: store,
              child: MaterialApp(
                key: UniqueKey(),
                themeMode:
                    mode == AppThemeMode.dark ? ThemeMode.dark : ThemeMode.light,
                theme: IronIQTheme.lightTheme(),
                darkTheme: IronIQTheme.darkTheme(),
                home: const NutritionScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open Search Foods sheet at 2.0x, type query so Online button renders, then open serving scaler.
        await tester.tap(find.byKey(const Key('nutrition-search-food-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('food-search-input')),
          'myprotein',
        );
        await tester.pumpAndSettle();
        final onlineBtn = find.byKey(const Key('food-search-online-btn'));
        await tester.scrollUntilVisible(
          onlineBtn,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(onlineBtn, findsOneWidget);
        expect(tester.takeException(), isNull);

        final cachedRes = find.byKey(const Key('food-result-off_5055534301234'));
        await tester.scrollUntilVisible(
          cachedRes,
          -150,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(cachedRes);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('confirm-log-food-btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
      'Proactive Safety Swaps & Cap Trims: Routines Day & Editor badges + Coach Inbox Approve & real UI 1-tap Revert + 2.0x text scale on RoutinesScreen & AgentScreen',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));

    final routine = store.activeRoutine;
    final day = routine.days.first;
    final firstExId = day.exercises.first.exerciseId;

    // 1. Add a severe shoulder injury, exclude an exercise, and set a tight session set cap.
    await store.upsertActiveInjury(
      ActiveInjury(
        id: 'inj_shoulder_audit',
        region: BodyRegion.shoulder,
        side: InjurySide.right,
        severity: 8,
        notes: 'Acute front-delt pain',
        startedAt: DateTime(2026, 12, 24),
      ),
    );
    await store.toggleExcludedExerciseId(firstExId);
    await store.setMaxSetsPerDay(6);

    final proposals = store.activeSafetySwapProposals();
    expect(proposals, isNotEmpty);

    await tester.pumpWidget(
      IronIQApp(
        store: store,
        showSplash: false,
      ),
    );
    await tester.pumpAndSettle();

    // 2. Navigate to Routines tab -> expand active routine -> verify Over Cap, Excluded, & Injury Guard badges on Day card.
    await tester.tap(find.text('Routines').last);
    await tester.pumpAndSettle();
    if (find.byKey(Key('routine-day-overcap-${day.id}')).evaluate().isEmpty) {
      await tester.tap(find.text(routine.name).first);
      await tester.pumpAndSettle();
    }
    expect(
      find.byKey(Key('routine-day-overcap-${day.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('routine-day-excluded-${day.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('routine-day-injury-${day.id}')),
      findsOneWidget,
    );

    // 3. Open Routine Day Editor -> verify per-exercise Excluded & Injury badges render cleanly!
    final editDayBtn = find.byTooltip('Edit training day ${day.name}');
    expect(editDayBtn, findsOneWidget);
    await tester.tap(editDayBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('day-ex-excluded-$firstExId')), findsOneWidget);
    final injuryAffectedEx = day.exercises.firstWhere(
      (e) => store.injuryAdjustmentForExercise(e.exerciseId).isAffected,
    );
    expect(
      find.byKey(Key('day-ex-injury-${injuryAffectedEx.exerciseId}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Close Routine Day Editor sheet.
    Navigator.of(tester.element(find.byKey(Key('day-ex-excluded-$firstExId'))))
        .pop();
    await tester.pumpAndSettle();

    // 4. Navigate to Coach AI tab -> verify safety swap proposal card appears in Inbox without Duplicate Key crash.
    await tester.tap(find.text('Coach').last);
    await tester.pumpAndSettle();

    final targetProposal = proposals.firstWhere(
      (p) => p.dayId == day.id && p.exerciseId == firstExId,
      orElse: () => proposals.first,
    );
    final proposalCardKey = Key(
      'inbox-safety-${targetProposal.dayId}-${targetProposal.exerciseId}-${targetProposal.actionType}',
    );
    final approveBtnKey = Key(
      'inbox-safety-approve-${targetProposal.dayId}-${targetProposal.exerciseId}-${targetProposal.actionType}',
    );

    expect(find.byKey(proposalCardKey), findsOneWidget);
    expect(find.byKey(approveBtnKey), findsOneWidget);

    // Record routine day exercises before approval.
    final beforeIds = store.activeRoutine.days
        .firstWhere((d) => d.id == targetProposal.dayId)
        .exercises
        .map((e) => '${e.exerciseId}:${e.targetSets}')
        .toList();

    // 5. Approve the safety proposal via real UI button -> verify routine mutates!
    await tester.scrollUntilVisible(
      find.byKey(approveBtnKey),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(approveBtnKey));
    await tester.pumpAndSettle();

    final afterIds = store.activeRoutine.days
        .firstWhere((d) => d.id == targetProposal.dayId)
        .exercises
        .map((e) => '${e.exerciseId}:${e.targetSets}')
        .toList();
    expect(afterIds, isNot(equals(beforeIds)));
    expect(store.agentAuditLog, isNotEmpty);

    // 6. Scroll down AgentScreen ListView to the real UI Revert Change button and tap it (NO bypass!).
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold).first),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    final latestAudit = store.agentAuditLog.first;
    final revertBtn = find.byKey(Key('revert-audit-${latestAudit.id}'));
    final agentListScrollable = find.descendant(
      of: find.byKey(const Key('agent-list-view')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      revertBtn,
      250,
      scrollable: agentListScrollable.first,
    );
    await tester.pumpAndSettle();
    expect(revertBtn, findsOneWidget);
    await tester.tap(revertBtn);
    await tester.pumpAndSettle();

    final revertedIds = store.activeRoutine.days
        .firstWhere((d) => d.id == targetProposal.dayId)
        .exercises
        .map((e) => '${e.exerciseId}:${e.targetSets}')
        .toList();
    expect(revertedIds, equals(beforeIds));
    expect(tester.takeException(), isNull);

    // 7. Verify zero overflow at 360x800 & 390x844 in Light & Dark + TextScaler.linear(2.0)
    // on BOTH RoutinesScreen (with active Over Cap/Excluded/Injury badges) and
    // AgentScreen (with active safety swap & cap-trim proposal cards) using real IronIQTheme!
    for (final size in const [Size(360, 800), Size(390, 844)]) {
      tester.view.physicalSize = size;
      for (final mode in const [AppThemeMode.light, AppThemeMode.dark]) {
        await store.setThemeMode(mode);

        // RoutinesScreen at 2.0x
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(2.0),
            ),
            child: GymStoreScope(
              store: store,
              child: MaterialApp(
                themeMode:
                    mode == AppThemeMode.dark ? ThemeMode.dark : ThemeMode.light,
                theme: IronIQTheme.lightTheme(),
                darkTheme: IronIQTheme.darkTheme(),
                home: const Scaffold(body: RoutinesScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (find.byKey(Key('routine-day-overcap-${day.id}')).evaluate().isEmpty) {
          await tester.tap(find.text(routine.name).first);
          await tester.pumpAndSettle();
        }
        expect(find.byKey(Key('routine-day-overcap-${day.id}')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // AgentScreen (Coach AI Inbox with active safety proposals) at 2.0x
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(2.0),
            ),
            child: GymStoreScope(
              store: store,
              child: MaterialApp(
                themeMode:
                    mode == AppThemeMode.dark ? ThemeMode.dark : ThemeMode.light,
                theme: IronIQTheme.lightTheme(),
                darkTheme: IronIQTheme.darkTheme(),
                home: const Scaffold(body: AgentScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(proposalCardKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });
}
