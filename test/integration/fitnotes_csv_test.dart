import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/storage/fitnotes_csv.dart';

const String _syntheticFitNotesCsv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-01-10,Running (Treadmill),Cardio,,,,1500.0,m,0:12:00,"Warm-up jog"
2026-01-10,Flat Barbell Bench Press,Chest,60.0,kgs,8,,,,
2026-01-10,Flat Barbell Bench Press,Chest,60.0,kgs,8,,,,
2026-01-10,Flat Barbell Bench Press,Chest,60.0,kgs,8,,,,
2026-01-10,Seated Cable Row,Back,50.0,kgs,8,,,,"Top working set"
2026-01-10,Seated Cable Row,Back,45.0,kgs,10,,,,"Drop set 1"
2026-01-10,Seated Cable Row,Back,37.5,kgs,12,,,,"Drop set 2"
2026-01-10,Seated Cable Row,Back,30.0,kgs,14,,,,"Drop set 3"
2026-01-10,Seated Cable Row,Back,20.0,kgs,16,,,,"Finisher"
2026-01-17,Running (Treadmill),Cardio,,,,2.4,km,0:15:00,"Steady pace"
2026-01-17,Leg Press,Legs,120.0,kgs,10,,,,
2026-01-17,Leg Press,Legs,120.0,kgs,10,,,,
2026-01-17,Leg Press,Legs,120.0,kgs,10,,,,
2026-01-17,Seated Cable Row,Back,40.0,kgs,10,,,,
2026-01-17,Seated Cable Row,Back,40.0,kgs,10,,,,
2026-01-17,Seated Cable Row,Back,40.0,kgs,10,,,,
2026-01-24,Seated Cable Row,Back,40.0,kgs,10,,,,
2026-01-24,Seated Cable Row,Back,40.0,kgs,10,,,,
2026-01-24,Seated Cable Row,Back,40.0,kgs,10,,,,
2026-01-24,Lat Pulldown,Back,55.0,kgs,10,,,,
2026-01-24,Lat Pulldown,Back,55.0,kgs,10,,,,
2026-01-24,Lat Pulldown,Back,55.0,kgs,10,,,,
''';

void main() {
  group('FitNotesCsvCodec import, export, drop-sets & synthetic CSV', () {
    test('imports synthetic multi-session FitNotes CSV, handles cardio m/km, drop-sets, fractional cables & round-trip',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      final result = await store.importFitNotesCsv(_syntheticFitNotesCsv);
      expect(result.rowsImported, equals(22));
      expect(result.rowsSkipped, equals(0));
      expect(result.sessions.length, equals(3));

      // Verify cardio row in meters imported with distanceMeters=1500.0 and durationSeconds=720 (0:12:00)
      final jan10Session = result.sessions.firstWhere(
        (s) => s.startedAt.year == 2026 && s.startedAt.month == 1 && s.startedAt.day == 10,
      );
      expect(jan10Session.warmupCardio, isNotNull);
      expect(jan10Session.warmupCardio!.distanceMeters, closeTo(1500.0, 0.1));
      expect(jan10Session.warmupCardio!.durationSeconds, equals(720));

      // Verify cardio row in km converted to meters (2.4 km -> 2400.0 m, 0:15:00 -> 900s)
      final jan17Session = result.sessions.firstWhere(
        (s) => s.startedAt.year == 2026 && s.startedAt.month == 1 && s.startedAt.day == 17,
      );
      expect(jan17Session.warmupCardio, isNotNull);
      expect(jan17Session.warmupCardio!.distanceMeters, closeTo(2400.0, 0.1));
      expect(jan17Session.warmupCardio!.durationSeconds, equals(900));

      // Two clean 40.0 kg x 10 Seated Cable Row sessions -> AI snaps cleanly to 1.25 kg cable increment
      final cableRowPred = store.predictForExercise(
        'ex_seated_cable_row',
        desiredReps: 8,
        now: DateTime.utc(2026, 1, 28),
      );
      expect(cableRowPred.recommendedWeightKg, inInclusiveRange(40.0, 45.0));
      expect(cableRowPred.recommendedWeightKg % 1.25, closeTo(0.0, 0.01));

      // Verify drop-set resilience on the Jan 10 pyramid/drop-set session
      // (50 -> 45 -> 37.5 -> 30 -> 20 kg): top working set anchors prediction >= 47.5 kg.
      final dropSetPred = store.engine.predict(
        exercise: store.exerciseById('ex_seated_cable_row')!,
        sessions: [jan10Session],
        desiredReps: 8,
        now: DateTime.utc(2026, 1, 13),
      );
      expect(dropSetPred.recommendedWeightKg, greaterThanOrEqualTo(47.5));

      // Re-importing the exact same CSV must be idempotent (no duplicate sessions)
      final countAfterFirst = store.sessions.length;
      await store.importFitNotesCsv(_syntheticFitNotesCsv);
      expect(store.sessions.length, equals(countAfterFirst));

      // Export back to FitNotes CSV and re-import into a fresh store to verify full round-trip
      final exported = store.exportFitNotesCsv();
      expect(exported, startsWith(FitNotesCsvCodec.header));
      expect(exported, contains('1500.0,m,0:12:00'));
      expect(exported, contains('2400.0,m,0:15:00'));

      final roundTripStore =
          GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await roundTripStore.init();
      final rtResult = await roundTripStore.importFitNotesCsv(exported);
      expect(rtResult.rowsImported, equals(22));
      expect(roundTripStore.sessions.length, equals(countAfterFirst));
    });

    test('converts lbs -> kg, skips blank-rep strength rows, preserves set comments, and neutralizes CSV formula injection',
        () async {
      const sampleCsv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-02-01,Flat Barbell Bench Press,Chest,225.0,lbs,5,,,,"=CMD('calc') felt strong"
2026-02-01,Flat Barbell Bench Press,Chest,,kgs,,,,,"malformed blank reps"
2026-02-01,Running (Treadmill),Cardio,,,,2.5,km,0:15:30,"Easy zone 2"
''';

      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      final imported = await store.importFitNotesCsv(sampleCsv);
      expect(imported.rowsImported, equals(2));
      expect(imported.rowsSkipped, equals(1));
      final session = imported.sessions.first;
      final benchSet = session.exercises.first.sets.first;
      expect(benchSet.weightKg, closeTo(102.06, 0.05));
      expect(benchSet.comment, contains('felt strong'));
      expect(session.warmupCardio?.distanceMeters, closeTo(2500.0, 0.1));
      expect(session.warmupCardio?.durationSeconds, equals(930));

      final exported = store.exportFitNotesCsv();
      // Formula injection cell must be prefixed with leading apostrophe
      expect(exported, contains('"\'=CMD('));
    });
  });
}
