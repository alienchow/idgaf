import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('Busy gym day-only swap & restore integration', () {
    test(
        'swapExerciseForToday mutates only activeSession at same index, seeds ML weights, persists, and keeps routine untouched',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage);
      await store.init();

      final routineBefore = store.activeRoutine;
      final day = routineBefore.days.first;
      final templateExerciseIdsBefore =
          day.exercises.map((e) => e.exerciseId).toList();

      final session = await store.startWorkout(day);
      const slotIndex = 0;
      final originalLog = session.exercises[slotIndex];
      final alternatives =
          store.getBusyGymAlternatives(originalLog.exerciseId, limit: 5);
      expect(alternatives, isNotEmpty);

      final backup = alternatives.first;
      final swapped = await store.swapExerciseForToday(
        fromExerciseId: originalLog.exerciseId,
        toExerciseId: backup.exercise.id,
      );
      expect(swapped, isTrue);

      // Same slot index, same set count & desired reps, fresh uncompleted sets.
      final updatedSession = store.activeSession!;
      expect(updatedSession.exercises.length, session.exercises.length);
      final replacedLog = updatedSession.exercises[slotIndex];
      expect(replacedLog.exerciseId, backup.exercise.id);
      expect(replacedLog.swappedFromExerciseId, originalLog.exerciseId);
      expect(replacedLog.isSwappedForToday, isTrue);
      expect(replacedLog.sets.length, originalLog.totalWorkingSets);
      expect(replacedLog.desiredReps, originalLog.desiredReps);
      expect(replacedLog.sets.first.weightKg, backup.prediction.recommendedWeightKg);
      expect(replacedLog.sets.first.targetReps, backup.prediction.recommendedReps);
      final seqTargets = store.activeSessionSetTargets[backup.exercise.id];
      expect(seqTargets, isNotNull);
      expect(seqTargets!.length, replacedLog.sets.length);
      for (var i = 0; i < replacedLog.sets.length; i++) {
        final set = replacedLog.sets[i];
        expect(set.completed, isFalse);
        expect(set.weightKg, seqTargets[i].weightKg);
        expect(set.targetReps, seqTargets[i].targetReps);
      }

      // Saved routine template is 100% untouched.
      final templateExerciseIdsAfter = store.activeRoutine.days
          .firstWhere((d) => d.id == day.id)
          .exercises
          .map((e) => e.exerciseId)
          .toList();
      expect(templateExerciseIdsAfter, templateExerciseIdsBefore);

      // Persisted across reload.
      final reloaded = GymStore(storage: storage);
      await reloaded.init();
      expect(reloaded.activeSession, isNotNull);
      expect(
        reloaded.activeSession!.exercises[slotIndex].exerciseId,
        backup.exercise.id,
      );
      expect(
        reloaded.activeSession!.exercises[slotIndex].swappedFromExerciseId,
        originalLog.exerciseId,
      );

      // Chained swap preserves original routine exercise ID, and restore brings it back.
      final secondAlts =
          reloaded.getBusyGymAlternatives(backup.exercise.id, limit: 5);
      final secondBackup = secondAlts
          .firstWhere((a) => a.exercise.id != originalLog.exerciseId);
      final chained = await reloaded.swapExerciseForToday(
        fromExerciseId: backup.exercise.id,
        toExerciseId: secondBackup.exercise.id,
      );
      expect(chained, isTrue);
      expect(
        reloaded.activeSession!.exercises[slotIndex].swappedFromExerciseId,
        originalLog.exerciseId,
      );

      final restored =
          await reloaded.restoreSwappedExercise(secondBackup.exercise.id);
      expect(restored, isTrue);
      final restoredLog = reloaded.activeSession!.exercises[slotIndex];
      expect(restoredLog.exerciseId, originalLog.exerciseId);
      expect(restoredLog.swappedFromExerciseId, isNull);
      expect(restoredLog.isSwappedForToday, isFalse);
    });

    test('rejects invalid swaps safely without mutating state', () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      // No active session yet.
      expect(
        await store.swapExerciseForToday(
          fromExerciseId: 'ex_bench_press',
          toExerciseId: 'ex_db_bench_press',
        ),
        isFalse,
      );

      final day = store.activeRoutine.days.first;
      final session = await store.startWorkout(day);
      final firstId = session.exercises.first.exerciseId;

      // Self-swap rejected.
      expect(
        await store.swapExerciseForToday(
          fromExerciseId: firstId,
          toExerciseId: firstId,
        ),
        isFalse,
      );

      // Unknown target rejected.
      expect(
        await store.swapExerciseForToday(
          fromExerciseId: firstId,
          toExerciseId: 'ex_does_not_exist',
        ),
        isFalse,
      );

      // Duplicate already in active session rejected.
      if (session.exercises.length >= 2) {
        final secondId = session.exercises[1].exerciseId;
        expect(
          await store.swapExerciseForToday(
            fromExerciseId: firstId,
            toExerciseId: secondId,
          ),
          isFalse,
        );
      }

      // Restore on non-swapped exercise returns false.
      expect(await store.restoreSwappedExercise(firstId), isFalse);
    });
  });
}
