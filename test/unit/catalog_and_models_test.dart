import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/data/preset_templates.dart';
import 'package:ironiq_gym_app/engine/body_metrics_analyzer.dart';
import 'package:ironiq_gym_app/models/models.dart';

void main() {
  group('ExerciseCatalog & YouTube security validation', () {
    test('contains 45+ unique exercises covering all muscles and equipment',
        () {
      final exercises = ExerciseCatalog.builtInExercises;
      expect(exercises.length, greaterThanOrEqualTo(45));

      final ids = exercises.map((e) => e.id).toSet();
      expect(ids.length, equals(exercises.length));

      final muscles = exercises.map((e) => e.primaryMuscle).toSet();
      expect(
        muscles,
        containsAll([
          MuscleGroup.chest,
          MuscleGroup.back,
          MuscleGroup.legs,
          MuscleGroup.shoulders,
          MuscleGroup.biceps,
          MuscleGroup.triceps,
          MuscleGroup.core,
          MuscleGroup.cardio,
        ]),
      );

      final equipment = exercises.map((e) => e.equipment).toSet();
      expect(
        equipment,
        containsAll([
          EquipmentType.barbell,
          EquipmentType.dumbbell,
          EquipmentType.cable,
          EquipmentType.machine,
          EquipmentType.bodyweight,
          EquipmentType.kettlebell,
          EquipmentType.band,
        ]),
      );

      for (final ex in exercises) {
        expect(ex.instructions, isNotEmpty, reason: ex.id);
        expect(ex.formCues, isNotEmpty, reason: ex.id);
        expect(isValidYoutubeVideoId(ex.youtubeVideoId), isTrue, reason: ex.id);
        expect(
          ex.embedUrl,
          startsWith('https://www.youtube-nocookie.com/embed/'),
        );
      }
    });

    test('sanitizeYoutubeVideoId accepts valid URLs and rejects injections',
        () {
      expect(sanitizeYoutubeVideoId('rT7DgCr-3pg'), equals('rT7DgCr-3pg'));
      expect(
        sanitizeYoutubeVideoId('https://www.youtube.com/watch?v=rT7DgCr-3pg'),
        equals('rT7DgCr-3pg'),
      );
      expect(
        sanitizeYoutubeVideoId('https://youtu.be/rT7DgCr-3pg?t=30'),
        equals('rT7DgCr-3pg'),
      );
      expect(
        sanitizeYoutubeVideoId(
          'https://www.youtube-nocookie.com/embed/rT7DgCr-3pg',
        ),
        equals('rT7DgCr-3pg'),
      );

      // Injection / untrusted host attempts must be rejected
      expect(sanitizeYoutubeVideoId('javascript:alert(1)'), isNull);
      expect(
        sanitizeYoutubeVideoId('https://evil.example.com/watch?v=rT7DgCr-3pg'),
        isNull,
      );
      expect(sanitizeYoutubeVideoId('rT7DgCr-3pg"><script>'), isNull);
      expect(sanitizeYoutubeVideoId('../../../etc/passwd'), isNull);
      expect(sanitizeYoutubeVideoId('short'), isNull);
    });
  });

  group('PresetTemplates', () {
    test(
        'includes all 8 curated science-backed splits with matching N-Day counts, unique day IDs, no duplicate exercises per day, and valid catalog IDs',
        () {
      final routines = PresetTemplates.builtInRoutines();
      final byId = {for (final r in routines) r.id: r};
      const expectedDays = <String, int>{
        'routine_ppl_gym': 3,
        'routine_home_ul': 4,
        'routine_hotel_travel': 3,
        'routine_5x5_strength': 3,
        'routine_full_body': 3,
        'routine_phul_4day': 4,
        'routine_pplul_5day': 5,
        'routine_arnold_6day': 6,
      };
      expect(byId.length, equals(expectedDays.length));
      expect(byId.keys, containsAll(expectedDays.keys));
      for (final entry in expectedDays.entries) {
        expect(
          byId[entry.key]!.days.length,
          equals(entry.value),
          reason: '${entry.key} should have ${entry.value} training days',
        );
      }

      expect(
        byId['routine_full_body']!.days.map((d) => d.name).toList(),
        equals(['Full Body A', 'Full Body B', 'Full Body C']),
      );

      final allDayIds = <String>{};
      final dayCountRe = RegExp(r'(\d+)-Day', caseSensitive: false);
      for (final routine in routines) {
        expect(
          routine.days.length,
          greaterThanOrEqualTo(2),
          reason: '${routine.name} must have at least 2 days',
        );
        final match = dayCountRe.firstMatch(routine.name);
        if (match != null) {
          expect(
            routine.days.length,
            equals(int.parse(match.group(1)!)),
            reason: '${routine.name} day count must match its title',
          );
        }
        for (final day in routine.days) {
          expect(
            allDayIds.add(day.id),
            isTrue,
            reason: 'Duplicate training day id ${day.id}',
          );
          expect(day.exercises, isNotEmpty);
          final seenInDay = <String>{};
          for (final ex in day.exercises) {
            expect(
              ExerciseCatalog.byId.containsKey(ex.exerciseId),
              isTrue,
              reason: 'Missing catalog exercise ${ex.exerciseId} in ${day.id}',
            );
            expect(
              seenInDay.add(ex.exerciseId),
              isTrue,
              reason: 'Duplicate exercise ${ex.exerciseId} inside ${day.id}',
            );
          }
        }
      }

      // Hotel Traveling Routine must only use dumbbell, bodyweight, or band equipment.
      const allowedHotelEquipment = {
        EquipmentType.dumbbell,
        EquipmentType.bodyweight,
        EquipmentType.band,
      };
      for (final day in byId['routine_hotel_travel']!.days) {
        for (final exRef in day.exercises) {
          final ex = ExerciseCatalog.byId[exRef.exerciseId]!;
          expect(
            allowedHotelEquipment.contains(ex.equipment),
            isTrue,
            reason:
                '${ex.id} (${ex.equipment.name}) is not allowed in Hotel Traveling Routine (${day.name})',
          );
        }
      }

      expect(
        PresetTemplates.standaloneDayTemplates().length,
        equals(allDayIds.length),
      );
    });
  });

  group('BodyMetrics & BodyMetricsAnalyzer', () {
    test('derives lean body mass, fat mass, deltas, and rolling averages', () {
      const analyzer = BodyMetricsAnalyzer();
      final now = DateTime.utc(2026, 6, 20);
      final entries = [
        BodyMetricEntry(
          id: 'm1',
          recordedAt: now.subtract(const Duration(days: 20)),
          weightKg: 82.0,
          bodyFatPercent: 20.0,
          skeletalMuscleMassKg: 37.0,
        ),
        BodyMetricEntry(
          id: 'm2',
          recordedAt: now.subtract(const Duration(days: 5)),
          weightKg: 81.0,
          bodyFatPercent: 18.0,
          skeletalMuscleMassKg: 37.5,
        ),
        BodyMetricEntry(
          id: 'm3',
          recordedAt: now,
          weightKg: 80.0,
          bodyFatPercent: 16.0,
          skeletalMuscleMassKg: 38.0,
        ),
      ];

      expect(entries.last.leanBodyMassKg, closeTo(67.2, 0.01));
      expect(entries.last.fatMassKg, closeTo(12.8, 0.01));

      final trend = analyzer.analyze(entries, now: now);
      expect(trend.weightDeltaKg, closeTo(-1.0, 0.01));
      expect(trend.bodyFatDeltaPercent, closeTo(-2.0, 0.01));
      expect(trend.muscleMassDeltaKg, closeTo(0.5, 0.01));
      expect(trend.leanMassDeltaKg, closeTo(67.2 - 66.42, 0.02));
      expect(trend.sevenDayAvgWeightKg, closeTo(80.5, 0.01));
      expect(trend.thirtyDayAvgWeightKg, closeTo(81.0, 0.01));
    });
  });

  group('45-Degree Calf Press catalog & aliases', () {
    test('includes ex_calf_press and resolves calf press FitNotes aliases', () {
      final ex = ExerciseCatalog.byId['ex_calf_press'];
      expect(ex, isNotNull);
      expect(ex!.name, '45-Degree Calf Press');
      expect(ex.primaryMuscle, MuscleGroup.legs);
      expect(ex.equipment, EquipmentType.machine);
      expect(ex.defaultRepRangeMin, 12);
      expect(ex.defaultRepRangeMax, 20);

      for (final alias in [
        'Calf Press',
        '45 Degree Calf Press',
        '45-Degree Calf Press',
        'Leg Press Calf Raise',
      ]) {
        final matched = ExerciseCatalog.matchByNameOrAlias(alias);
        expect(matched?.id, 'ex_calf_press', reason: 'Alias "$alias" failed');
      }
    });
  });
}
