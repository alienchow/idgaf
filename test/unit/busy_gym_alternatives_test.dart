import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('Busy gym alternatives ranking', () {
    test('every built-in catalog exercise returns valid ranked alternatives',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      for (final exercise in ExerciseCatalog.builtInExercises) {
        final alts = store.getBusyGymAlternatives(exercise.id, limit: 5);
        expect(
          alts,
          isNotEmpty,
          reason: '${exercise.name} (${exercise.id}) should have backups',
        );
        expect(alts.length, lessThanOrEqualTo(5));
        expect(
          alts.any((a) => a.exercise.id == exercise.id),
          isFalse,
          reason: '${exercise.id} must not suggest itself',
        );
        for (final alt in alts) {
          expect(alt.tag.trim(), isNotEmpty);
          expect(alt.prediction.recommendedWeightKg.isFinite, isTrue);
          expect(alt.prediction.recommendedWeightKg, greaterThanOrEqualTo(0.0));
          expect(alt.prediction.recommendedReps, greaterThanOrEqualTo(1));
        }
      }
    });

    test(
        'prioritizes different-equipment same-primary-muscle compound backups for Barbell Bench Press',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final bench = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            e.primaryMuscle == MuscleGroup.chest &&
            e.equipment == EquipmentType.barbell,
      );
      final alts = store.getBusyGymAlternatives(bench.id, limit: 5);
      expect(alts, isNotEmpty);
      expect(alts.first.exercise.primaryMuscle, MuscleGroup.chest);
      expect(alts.first.exercise.equipment, isNot(EquipmentType.barbell));
      expect(alts.first.isDifferentEquipment, isTrue);
      expect(alts.first.isSamePrimaryMuscle, isTrue);
      expect(alts.first.tag, contains(alts.first.exercise.equipment.label));
    });

    test('excludes exercises already present in the active session', () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final day = store.activeRoutine.days.first;
      final session = await store.startWorkout(day);
      final activeIds = session.exercises.map((e) => e.exerciseId).toSet();

      for (final log in session.exercises) {
        final alts = store.getBusyGymAlternatives(log.exerciseId, limit: 5);
        for (final alt in alts) {
          expect(
            activeIds.contains(alt.exercise.id),
            isFalse,
            reason:
                '${alt.exercise.id} is already in active session and must be excluded',
          );
        }
      }
    });

    test('WorkoutExerciseLog serializes and clears swappedFromExerciseId', () {
      const base = WorkoutExerciseLog(
        id: 'log_1',
        exerciseId: 'ex_bench_press',
        sets: [],
        desiredReps: 8,
      );
      expect(base.isSwappedForToday, isFalse);

      final swapped = base.copyWith(
        exerciseId: 'ex_db_bench_press',
        swappedFromExerciseId: 'ex_bench_press',
      );
      expect(swapped.isSwappedForToday, isTrue);
      final roundTrip = WorkoutExerciseLog.fromJson(swapped.toJson());
      expect(roundTrip.swappedFromExerciseId, 'ex_bench_press');
      expect(roundTrip.isSwappedForToday, isTrue);

      final cleared = roundTrip.copyWith(clearSwappedFrom: true);
      expect(cleared.swappedFromExerciseId, isNull);
      expect(cleared.isSwappedForToday, isFalse);
    });

    test(
        'AI Coach uses backup own historical ML progression when history exists',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      // Seed data includes history for barbell bench press AND incline dumbbell press.
      final bench = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            e.primaryMuscle == MuscleGroup.chest &&
            e.equipment == EquipmentType.barbell,
      );
      final dbWithHistory = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            e.id != bench.id &&
            e.primaryMuscle == MuscleGroup.chest &&
            store.historyForExercise(e.id).isNotEmpty,
      );

      final direct = store.predictForExercise(dbWithHistory.id, desiredReps: 8);
      final backupPred = store.predictBackupForExercise(
        fromExerciseId: bench.id,
        toExerciseId: dbWithHistory.id,
        desiredReps: 8,
      );

      expect(direct.dataPointsUsed, greaterThan(0));
      expect(backupPred.dataPointsUsed, direct.dataPointsUsed);
      expect(backupPred.recommendedWeightKg, direct.recommendedWeightKg);
      expect(backupPred.recommendedReps, direct.recommendedReps);
      expect(backupPred.rationale, direct.rationale);
    });

    test(
        'AI Coach transfers conservative load from original exercise history for cold-start backups and supports rep adjustment',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final bench = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            e.primaryMuscle == MuscleGroup.chest &&
            e.equipment == EquipmentType.barbell &&
            store.historyForExercise(e.id).isNotEmpty,
      );

      // Create a brand-new custom dumbbell chest backup with ZERO history.
      final coldDb = await store.addCustomExercise(
        name: 'Neutral-Grip Dumbbell Bench Press',
        primaryMuscle: MuscleGroup.chest,
        secondaryMuscles: const [MuscleGroup.triceps, MuscleGroup.shoulders],
        equipment: EquipmentType.dumbbell,
      );
      expect(store.historyForExercise(coldDb.id), isEmpty);

      final benchPred = store.predictForExercise(bench.id, desiredReps: 8);
      final transferPred = store.predictBackupForExercise(
        fromExerciseId: bench.id,
        toExerciseId: coldDb.id,
        desiredReps: 8,
      );

      expect(transferPred.source, PredictionSource.priorBlend);
      expect(transferPred.rationale, contains('AI Coach: estimated from'));
      expect(transferPred.rationale, contains(bench.name));
      // Barbell -> Dumbbell per-hand ~0.40x of bench 1RM, snapped to commercial
      // dumbbell rack increment (2.0 kg < 10 kg, 2.5 kg >= 10 kg).
      expect(transferPred.estimated1RmKg,
          closeTo(benchPred.estimated1RmKg * 0.40, 0.2));
      expect(transferPred.recommendedWeightKg, greaterThan(0.0));
      final expectedInc = weightIncrementKgFor(
        coldDb,
        referenceWeightKg: transferPred.recommendedWeightKg,
      );
      expect(transferPred.recommendedWeightKg % expectedInc, closeTo(0.0, 1e-6));

      // Swap it into an active workout and verify One-Thumb rep adjustment works smoothly.
      final day = store.activeRoutine.days.firstWhere(
        (d) => d.exercises.any((e) => e.exerciseId == bench.id),
      );
      await store.startWorkout(day);
      final ok = await store.swapExerciseForToday(
        fromExerciseId: bench.id,
        toExerciseId: coldDb.id,
      );
      expect(ok, isTrue);

      final preview = store.previewRepChange(
        exerciseId: coldDb.id,
        fromReps: 8,
        toReps: 12,
      );
      expect(preview.toWeightKg, lessThanOrEqualTo(preview.fromWeightKg));
      expect(preview.toWeightKg, greaterThan(0.0));
      expect(preview.rationale, contains('AI Coach: estimated from'));
    });
  });
}
