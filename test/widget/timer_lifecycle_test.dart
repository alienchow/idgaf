import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/screens/train_screen.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/cardio_timer_card.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    return store;
  }

  /// Creates a deterministic single-exercise day with an explicit 90s rest timer.
  TrainingDayTemplate make90sRestDay() => const TrainingDayTemplate(
        id: 'day_timer_test',
        name: 'Timer Test Day',
        focus: 'Rest & Cardio Timer Lifecycle',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_incline_db_press',
            targetSets: 3,
            targetReps: 10,
            restSeconds: 90,
          ),
        ],
      );

  testWidgets(
      'Rest timer logs wall-clock start time: 90s -> 45s background -> 00:45; 150s background -> clamps at 00:00 and stops',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var fakeNow = DateTime(2026, 12, 24, 10, 0, 0);
    final store = await createSeededStore();
    await store.startWorkout(make90sRestDay());

    final exLog = store.activeSession!.exercises.first;
    final workingSet = exLog.sets.firstWhere((s) => !s.isWarmup);

    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(
            body: TrainScreen(clock: () => fakeNow),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Complete working set 1 -> starts 90s (01:30) rest timer
    final checkBtn = find.byKey(
      Key('set-check-${exLog.exerciseId}-${workingSet.setNumber}'),
    );
    await tester.ensureVisible(checkBtn);
    await tester.tap(checkBtn);
    await tester.pump();

    expect(find.byKey(const Key('rest-timer-bar')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:30',
    );

    // App goes into background for 45s -> resumes immediately at 00:45
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 45));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:45',
    );

    // App goes into background for another 150s -> clamps to 00:00 (min 0) and stops running
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 150));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:00',
    );
    expect(find.byIcon(Icons.check_rounded), findsWidgets);

    // Advancing clock further stays cleanly at 00:00 (never negative)
    fakeNow = fakeNow.add(const Duration(seconds: 60));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:00',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Rest timer +15s/-15s adjustments, pause/resume, and backward NTP clock jump preserve exact wall-clock delta',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var fakeNow = DateTime(2026, 12, 24, 11, 0, 0);
    final store = await createSeededStore();
    await store.startWorkout(make90sRestDay());

    final exLog = store.activeSession!.exercises.first;
    final workingSet = exLog.sets.firstWhere((s) => !s.isWarmup);

    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(
            body: TrainScreen(clock: () => fakeNow),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Start 90s rest timer
    final checkBtn = find.byKey(
      Key('set-check-${exLog.exerciseId}-${workingSet.setNumber}'),
    );
    await tester.ensureVisible(checkBtn);
    await tester.tap(checkBtn);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:30',
    );

    // 10s elapse on wall clock, then user taps +15s -> 90 - 10 + 15 = 95s (01:35)
    fakeNow = fakeNow.add(const Duration(seconds: 10));
    await tester.tap(find.byKey(const Key('rest-timer-add-15')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:35',
    );

    // 5s elapse, then user taps -15s -> 95 - 5 - 15 = 75s (01:15)
    fakeNow = fakeNow.add(const Duration(seconds: 5));
    await tester.tap(find.byKey(const Key('rest-timer-sub-15')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:15',
    );

    // 10s elapse, then Pause -> locks at 65s (01:05)
    fakeNow = fakeNow.add(const Duration(seconds: 10));
    await tester.tap(find.byKey(const Key('rest-timer-toggle')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:05',
    );

    // 60s in background while paused -> MUST remain frozen at 01:05
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 60));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:05',
    );

    // Resume timer, run 20s -> 65 - 20 = 45s (00:45)
    await tester.tap(find.byKey(const Key('rest-timer-toggle')));
    await tester.pump();
    fakeNow = fakeNow.add(const Duration(seconds: 20));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:45',
    );

    // Mid-run backward NTP clock jump (-30s) -> stays 00:45 (never jumps back up!)
    fakeNow = fakeNow.subtract(const Duration(seconds: 30));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:45',
    );

    // Immediately continues after re-anchor: +10s -> 00:35 (ZERO freeze!)
    fakeNow = fakeNow.add(const Duration(seconds: 10));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:35',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'CardioTimerCard logs wall-clock start time: 0s -> 75s background -> 01:15, post-resume tick non-ratchet, pause/resume, mid-run backward NTP re-anchor, and log completion',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var fakeNow = DateTime(2026, 12, 24, 12, 0, 0);
    int? lastDurationSeconds;
    bool? lastCompleted;

    await tester.pumpWidget(
      MaterialApp(
        theme: IronIQTheme.lightTheme(),
        home: Scaffold(
          body: CardioTimerCard(
            phase: CardioPhase.warmup,
            block: const CardioBlock(
              id: 'cardio_test_1',
              phase: CardioPhase.warmup,
              type: CardioType.inclineWalk,
              targetMinutes: 10,
            ),
            clock: () => fakeNow,
            onUpdate: ({
              type,
              targetMinutes,
              actualMinutes,
              durationSeconds,
              distanceMeters,
              completed,
              notes,
            }) async {
              lastDurationSeconds = durationSeconds;
              lastCompleted = completed;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '00:00',
    );

    // Start cardio timer -> background 75.1s -> resumes at 01:15
    await tester.tap(find.byKey(const Key('cardio-start-warmup')));
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 75, milliseconds: 100));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '01:15',
    );

    // Post-resume periodic tick 100ms later (75.2s total) MUST NOT ratchet to 01:16!
    fakeNow = fakeNow.add(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '01:15',
    );

    // 10 more seconds elapse before user taps Pause -> preserves 85s (01:25)
    fakeNow = fakeNow.add(const Duration(seconds: 10));
    await tester.tap(find.byKey(const Key('cardio-start-warmup')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '01:25',
    );
    expect(lastDurationSeconds, 85);

    // 120s in background while paused -> stays 01:25
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 120));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '01:25',
    );

    // Resume, run 20s -> 105s (01:45), then mid-run backward NTP clock jump (-30s) -> stays 01:45
    await tester.tap(find.byKey(const Key('cardio-start-warmup')));
    await tester.pump();
    fakeNow = fakeNow.add(const Duration(seconds: 20));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '01:45',
    );

    fakeNow = fakeNow.subtract(const Duration(seconds: 30));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '01:45',
    );

    // Immediately continues after re-anchor: +15s -> tap Log -> logs 120s (02:00)
    fakeNow = fakeNow.add(const Duration(seconds: 15));
    await tester.tap(find.byKey(const Key('cardio-log-warmup')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('cardio-clock-warmup'))).data,
      '02:00',
    );
    expect(lastDurationSeconds, 120);
    expect(lastCompleted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Rest timer does not ratchet on post-resume tick and active workout elapsed clock updates immediately on resume',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.startWorkout(make90sRestDay());
    // Align fakeNow to the active session's startedAt so header elapsed starts at 00:00
    var fakeNow = store.activeSession!.startedAt;

    final exLog = store.activeSession!.exercises.first;
    final workingSet = exLog.sets.firstWhere((s) => !s.isWarmup);

    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(
            body: TrainScreen(clock: () => fakeNow),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Complete set -> starts 90s rest timer
    final checkBtn = find.byKey(
      Key('set-check-${exLog.exerciseId}-${workingSet.setNumber}'),
    );
    await tester.ensureVisible(checkBtn);
    await tester.tap(checkBtn);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '01:30',
    );

    // Background 45.1s -> resumes at 00:45
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 45, milliseconds: 100));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:45',
    );

    // Post-resume periodic tick 100ms later (45.2s wall time) MUST NOT ratchet to 00:44!
    fakeNow = fakeNow.add(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:45',
    );

    // Background another 80s (total 125.2s from workout start -> 02:05 elapsed in header)
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    fakeNow = fakeNow.add(const Duration(seconds: 80));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.textContaining('02:05'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('rest-timer-display'))).data,
      '00:00',
    );
    expect(tester.takeException(), isNull);
  });
}
