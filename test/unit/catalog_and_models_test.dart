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

  group('Scientific Synergist Audit & 14-Exercise Hypertrophy Expansion', () {
    test('zero non-core exercises grant 0.5x MuscleGroup.core synergist credit',
        () {
      expect(ExerciseCatalog.builtInExercises.length, equals(77));
      for (final ex in ExerciseCatalog.builtInExercises) {
        expect(
          ex.secondaryMuscles.contains(MuscleGroup.core),
          isFalse,
          reason:
              '${ex.id} must not grant bogus isometric core synergist credit',
        );
      }

      expect(
        ExerciseCatalog.byId['ex_barbell_back_squat']!.secondaryMuscles,
        isEmpty,
      );
      expect(
        ExerciseCatalog.byId['ex_plank']!.secondaryMuscles,
        isEmpty,
      );
      expect(
        ExerciseCatalog.byId['ex_ab_wheel_rollout']!.secondaryMuscles,
        equals([MuscleGroup.back]),
      );
    });

    test('all horizontal rows grant 0.5x biceps and rear-delt (shoulders) credit',
        () {
      const horizontalRowIds = [
        'ex_barbell_row',
        'ex_seated_cable_row',
        'ex_single_arm_db_row',
        'ex_chest_supported_row',
        'ex_t_bar_row',
        'ex_iso_lateral_back_row',
      ];
      for (final id in horizontalRowIds) {
        final ex = ExerciseCatalog.byId[id];
        expect(ex, isNotNull, reason: 'Missing row $id');
        expect(ex!.primaryMuscle, equals(MuscleGroup.back), reason: id);
        expect(
          ex.secondaryMuscles,
          unorderedEquals([MuscleGroup.biceps, MuscleGroup.shoulders]),
          reason: '$id must grant biceps & rear-delt synergist credit',
        );
      }
    });

    test(
        'all 14 new science-backed exercises exist with realistic equipment increments and FitNotes alias resolution',
        () {
      const expectedExercises = <String, ({
        MuscleGroup primary,
        List<MuscleGroup> secondary,
        EquipmentType equipment,
        double incrementKg,
        bool isUnilateral,
        bool isBodyweight,
        String alias,
      })>{
        'ex_seated_leg_curl': (
          primary: MuscleGroup.legs,
          secondary: [],
          equipment: EquipmentType.machine,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Seated Leg Curl Machine',
        ),
        'ex_pendulum_squat': (
          primary: MuscleGroup.legs,
          secondary: [],
          equipment: EquipmentType.machine,
          incrementKg: 5.0,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Pendulum Squat Machine',
        ),
        'ex_barbell_hip_thrust': (
          primary: MuscleGroup.legs,
          secondary: [],
          equipment: EquipmentType.barbell,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Hip Thrust',
        ),
        'ex_nordic_hamstring_curl': (
          primary: MuscleGroup.legs,
          secondary: [],
          equipment: EquipmentType.bodyweight,
          incrementKg: 0.0,
          isUnilateral: false,
          isBodyweight: true,
          alias: 'Nordic Curl',
        ),
        'ex_copenhagen_adduction': (
          primary: MuscleGroup.legs,
          secondary: [],
          equipment: EquipmentType.bodyweight,
          incrementKg: 0.0,
          isUnilateral: true,
          isBodyweight: true,
          alias: 'Copenhagen Plank',
        ),
        'ex_machine_shoulder_press': (
          primary: MuscleGroup.shoulders,
          secondary: [MuscleGroup.triceps],
          equipment: EquipmentType.machine,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Shoulder Press Machine',
        ),
        'ex_machine_lateral_raise': (
          primary: MuscleGroup.shoulders,
          secondary: [],
          equipment: EquipmentType.machine,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Lateral Raise Machine',
        ),
        'ex_reverse_pec_deck': (
          primary: MuscleGroup.shoulders,
          secondary: [MuscleGroup.back],
          equipment: EquipmentType.machine,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Rear Delt Machine Fly',
        ),
        'ex_bayesian_cable_curl': (
          primary: MuscleGroup.biceps,
          secondary: [],
          equipment: EquipmentType.cable,
          incrementKg: 1.25,
          isUnilateral: true,
          isBodyweight: false,
          alias: 'Bayesian Curl',
        ),
        'ex_ez_bar_curl': (
          primary: MuscleGroup.biceps,
          secondary: [],
          equipment: EquipmentType.barbell,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'EZ Bar Curl',
        ),
        'ex_incline_machine_press': (
          primary: MuscleGroup.chest,
          secondary: [MuscleGroup.triceps, MuscleGroup.shoulders],
          equipment: EquipmentType.machine,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Incline Chest Press Machine',
        ),
        'ex_incline_barbell_bench': (
          primary: MuscleGroup.chest,
          secondary: [MuscleGroup.triceps, MuscleGroup.shoulders],
          equipment: EquipmentType.barbell,
          incrementKg: 2.5,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Incline Barbell Press',
        ),
        'ex_wrist_curl': (
          primary: MuscleGroup.biceps,
          secondary: [],
          equipment: EquipmentType.dumbbell,
          incrementKg: 2.0,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Wrist Curl',
        ),
        'ex_reverse_wrist_curl': (
          primary: MuscleGroup.biceps,
          secondary: [],
          equipment: EquipmentType.dumbbell,
          incrementKg: 2.0,
          isUnilateral: false,
          isBodyweight: false,
          alias: 'Reverse Wrist Curl',
        ),
      };

      for (final entry in expectedExercises.entries) {
        final id = entry.key;
        final spec = entry.value;
        final ex = ExerciseCatalog.byId[id];
        expect(ex, isNotNull, reason: 'Missing new exercise $id');
        expect(ex!.primaryMuscle, equals(spec.primary), reason: id);
        expect(
          ex.secondaryMuscles,
          unorderedEquals(spec.secondary),
          reason: id,
        );
        expect(ex.equipment, equals(spec.equipment), reason: id);
        expect(ex.weightIncrementKg, equals(spec.incrementKg), reason: id);
        expect(ex.isUnilateral, equals(spec.isUnilateral), reason: id);
        expect(ex.isBodyweight, equals(spec.isBodyweight), reason: id);
        expect(
          ExerciseCatalog.matchByNameOrAlias(spec.alias)?.id,
          equals(id),
          reason: 'Alias "${spec.alias}" should resolve to $id',
        );
      }

      // Verify dumbbell HSR wrist curls step by 2.5 kg at >= 10 kg.
      expect(
        ExerciseCatalog.byId['ex_wrist_curl']!.weightIncrementKgAt(12.5),
        equals(2.5),
      );
    });
  });
}
