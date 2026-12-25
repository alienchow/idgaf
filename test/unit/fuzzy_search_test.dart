import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/engine/fuzzy_search.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('FuzzySearch & multi-select Library search', () {
    test('matches exact substrings, out-of-order tokens, and fuzzy subsequences with accurate indices',
        () {
      final exact = FuzzySearch.match('Bench', 'Barbell Bench Press');
      expect(exact, isNotNull);
      expect(exact!.matchedIndices, equals({8, 9, 10, 11, 12}));

      final multiToken = FuzzySearch.match('db inc', 'Incline Dumbbell Press');
      expect(multiToken, isNotNull);
      expect(multiToken!.matchedIndices.isNotEmpty, isTrue);

      final fuzzy = FuzzySearch.match('bnch prs', 'Barbell Bench Press');
      expect(fuzzy, isNotNull);
      expect(fuzzy!.matchedIndices.length, greaterThanOrEqualTo(7));

      final miss = FuzzySearch.match('zzzzq', 'Barbell Bench Press');
      expect(miss, isNull);
    });

    test('GymStore.searchExercises supports multi-select muscles & equipments plus fuzzy ranking',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init();

      final multiMuscle = store.searchExercises(
        muscles: {MuscleGroup.chest, MuscleGroup.biceps},
        equipments: {EquipmentType.cable, EquipmentType.dumbbell},
      );
      expect(multiMuscle, isNotEmpty);
      for (final ex in multiMuscle) {
        expect(
          {EquipmentType.cable, EquipmentType.dumbbell}.contains(ex.equipment),
          isTrue,
        );
        final hitsMuscle =
            {MuscleGroup.chest, MuscleGroup.biceps}.contains(ex.primaryMuscle) ||
                ex.secondaryMuscles
                    .any({MuscleGroup.chest, MuscleGroup.biceps}.contains);
        expect(hitsMuscle, isTrue);
      }

      final fuzzyHits = store.searchExercises(query: 'cbl lat');
      expect(
        fuzzyHits.any((e) => e.id == 'ex_cable_lateral_raise'),
        isTrue,
      );
    });

    test('clearWorkoutHistory and importFitNotesCsv(replaceExisting: true) wipe old history cleanly',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init();
      expect(store.sessions, isNotEmpty);

      await store.clearWorkoutHistory();
      expect(store.sessions, isEmpty);

      const csv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-12-20,Barbell Bench Press,Chest,80.0,kgs,8,,,,""''';
      final res = await store.importFitNotesCsv(csv, replaceExisting: true);
      expect(res.sessions.length, equals(1));
      expect(store.sessions.length, equals(1));
      expect(store.sessions.first.trainingDayId, equals('fitnotes_import'));
    });
  });
}
