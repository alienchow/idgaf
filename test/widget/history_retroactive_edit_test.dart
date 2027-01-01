import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/screens/progress_screen.dart';
import 'package:ironiq_gym_app/screens/train_screen.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('GymStore retroactive edit & delete', () {
    test('updateBodyMetric edits fields, clears optional fields, and re-sorts',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();

      final e1 = await store.addBodyMetric(
        weightKg: 70.0,
        bodyFatPercent: 20.0,
        skeletalMuscleMassKg: 31.0,
        visceralFatLevel: 7,
        recordedAt: DateTime(2027, 1, 1, 8, 0),
        notes: 'Initial',
      );
      final e2 = await store.addBodyMetric(
        weightKg: 69.0,
        recordedAt: DateTime(2027, 1, 5, 8, 0),
      );
      expect(store.bodyMetrics.map((m) => m.id).toList(), [e1.id, e2.id]);

      // Edit e1 to a later date, new weight, and clear optional BF/SMM/notes
      final updated = await store.updateBodyMetric(
        entryId: e1.id,
        weightKg: 68.4,
        bodyFatPercent: null,
        skeletalMuscleMassKg: null,
        visceralFatLevel: null,
        recordedAt: DateTime(2027, 1, 10, 9, 0),
        notes: null,
      );
      expect(updated, isNotNull);
      expect(updated!.weightKg, closeTo(68.4, 0.01));
      expect(updated.bodyFatPercent, isNull);
      expect(updated.skeletalMuscleMassKg, isNull);
      expect(updated.visceralFatLevel, isNull);
      expect(updated.notes, isNull);
      // Chronological re-sort puts e2 before e1 now
      expect(store.bodyMetrics.map((m) => m.id).toList(), [e2.id, e1.id]);

      // Persists across reload
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      final found = reloaded.bodyMetrics.firstWhere((m) => m.id == e1.id);
      expect(found.weightKg, closeTo(68.4, 0.01));
      expect(found.bodyFatPercent, isNull);
    });

    test('updateWorkoutSession edits title, sets, and persists across reload',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init();
      expect(store.sessions, isNotEmpty);

      final original = store.sessions.last;
      final firstEx = original.exercises.first;
      final editedSet = firstEx.sets.first.copyWith(
        weightKg: 112.5,
        actualReps: 9,
        completed: true,
      );
      final editedEx = firstEx.copyWith(
        sets: [editedSet, ...firstEx.sets.skip(1)],
      );
      final edited = original.copyWith(
        dayName: 'Updated Heavy Push',
        notes: 'Fixed set 1 weight',
        exercises: [editedEx, ...original.exercises.skip(1)],
      );

      final saved = await store.updateWorkoutSession(edited);
      expect(saved, isNotNull);
      expect(saved!.dayName, 'Updated Heavy Push');
      expect(saved.notes, 'Fixed set 1 weight');
      expect(saved.exercises.first.sets.first.weightKg, closeTo(112.5, 0.01));
      expect(saved.exercises.first.sets.first.actualReps, 9);

      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      final found = reloaded.sessions.firstWhere((s) => s.id == original.id);
      expect(found.dayName, 'Updated Heavy Push');
      expect(found.exercises.first.sets.first.weightKg, closeTo(112.5, 0.01));
    });
  });

  group('ProgressScreen & TrainScreen retroactive edit/delete UI', () {
    testWidgets('ProgressScreen edits and confirm+undo deletes a body metric',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();
      final metric = await store.addBodyMetric(
        weightKg: 72.0,
        bodyFatPercent: 18.0,
        recordedAt: DateTime(2027, 1, 1, 8, 0),
      );

      await tester.pumpWidget(
        GymStoreScope(
          store: store,
          child: MaterialApp(
            theme: IronIQTheme.lightTheme(),
            home: const Scaffold(body: ProgressScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Body domain so Measurement History is right in view
      await tester.tap(find.byKey(const Key('metrics-domain-body')));
      await tester.pumpAndSettle();

      final editBtn = find.byKey(Key('edit-body-metric-${metric.id}'));
      await tester.scrollUntilVisible(
        editBtn,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      expect(find.text('Edit Measurement'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('log-metric-weight-input')),
        '70.5',
      );
      await tester.tap(find.byKey(const Key('save-metric-btn')));
      await tester.pumpAndSettle();

      expect(store.bodyMetrics.single.weightKg, closeTo(70.5, 0.01));

      // Delete with confirmation + Undo
      final deleteBtn = find.byKey(Key('delete-body-metric-${metric.id}'));
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('delete-body-metric-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-body-metric-confirm')));
      await tester.pumpAndSettle();
      expect(store.bodyMetrics, isEmpty);

      // Tap Undo in SnackBar
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.bodyMetrics.length, 1);
      expect(store.bodyMetrics.single.weightKg, closeTo(70.5, 0.01));
    });

    testWidgets('ProgressScreen edits and confirm+undo deletes a workout',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init();
      final session = store.sessions.last;

      await tester.pumpWidget(
        GymStoreScope(
          store: store,
          child: MaterialApp(
            theme: IronIQTheme.lightTheme(),
            home: const Scaffold(body: ProgressScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Lifts domain to view Workout History
      await tester.tap(find.byKey(const Key('metrics-domain-lifts')));
      await tester.pumpAndSettle();

      final editBtn = find.byKey(Key('edit-workout-session-${session.id}'));
      await tester.scrollUntilVisible(
        editBtn,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      expect(find.text('Edit Workout'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('edit-workout-title-input')),
        'Retro Fixed Session',
      );
      await tester.tap(find.byKey(const Key('save-workout-session-btn')));
      await tester.pumpAndSettle();

      expect(
        store.sessions.firstWhere((s) => s.id == session.id).dayName,
        'Retro Fixed Session',
      );

      // Delete with confirmation + Undo
      final countBefore = store.sessions.length;
      final deleteBtn = find.byKey(Key('delete-workout-session-${session.id}'));
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('delete-workout-session-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('delete-workout-session-confirm')));
      await tester.pumpAndSettle();
      expect(store.sessions.length, countBefore - 1);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(store.sessions.length, countBefore);
    });

    testWidgets('TrainScreen Recent Activity rows open workout & metric editors',
        (tester) async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init();
      final latestSession = store.sessions.last;

      await tester.pumpWidget(
        GymStoreScope(
          store: store,
          child: MaterialApp(
            theme: IronIQTheme.lightTheme(),
            home: const Scaffold(body: TrainScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final recentWorkout =
          find.byKey(Key('recent-workout-${latestSession.id}'));
      await tester.scrollUntilVisible(
        recentWorkout,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(recentWorkout);
      await tester.pumpAndSettle();
      expect(find.text('Edit Workout'), findsOneWidget);
    });
  });
}
