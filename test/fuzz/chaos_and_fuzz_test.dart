import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/deep_link_parser.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/engine/progression_engine.dart';
import 'package:ironiq_gym_app/engine/qr_equipment_parser.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('ProgressionEngine fuzz invariants', () {
    test('500 randomized histories satisfy bounds and directional monotonicity',
        () {
      final rng = Random(42);
      const engine = ProgressionEngine();
      final exercises = ExerciseCatalog.builtInExercises
          .where((e) => !e.isBodyweight)
          .toList();
      final now = DateTime.utc(2026, 6, 20);

      for (var trial = 0; trial < 500; trial++) {
        final ex = exercises[rng.nextInt(exercises.length)];
        final sessionCount = rng.nextInt(6);
        final sessions = <WorkoutSession>[];

        for (var s = 0; s < sessionCount; s++) {
          final daysAgo = (sessionCount - s) * (1 + rng.nextInt(7));
          final weight = (10.0 + rng.nextDouble() * 180.0);
          final targetReps = 1 + rng.nextInt(25);
          final actualReps = max(1, targetReps + rng.nextInt(5) - 2);
          final rpe = 6.0 + rng.nextDouble() * 4.0;
          final completed = rng.nextDouble() > 0.15;

          sessions.add(
            WorkoutSession(
              id: 'fz_${trial}_$s',
              routineId: 'routine_ppl_gym',
              trainingDayId: 'day_fz',
              dayName: 'Fuzz Day',
              startedAt: now.subtract(Duration(days: daysAgo, hours: 1)),
              completedAt: now.subtract(Duration(days: daysAgo)),
              exercises: [
                WorkoutExerciseLog(
                  id: 'l_${trial}_$s',
                  exerciseId: ex.id,
                  desiredReps: targetReps,
                  sets: [
                    SetEntry(
                      id: 'st_${trial}_$s',
                      setNumber: 1,
                      weightKg: weight,
                      targetReps: targetReps,
                      actualReps: actualReps,
                      rpe: rpe,
                      completed: completed,
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        final desiredReps = 1 + rng.nextInt(30);
        final agg = ProgressionAggressiveness
            .values[rng.nextInt(ProgressionAggressiveness.values.length)];

        final pred = engine.predict(
          exercise: ex,
          sessions: sessions,
          desiredReps: desiredReps,
          aggressiveness: agg,
          now: now,
        );

        expect(pred.recommendedWeightKg.isFinite, isTrue);
        expect(pred.recommendedWeightKg, greaterThanOrEqualTo(0.0));
        expect(pred.recommendedWeightKg, lessThanOrEqualTo(500.0));
        expect(pred.completionProbability, inInclusiveRange(0.05, 0.99));
        expect(pred.fatigueScore, inInclusiveRange(0.0, 1.0));
        expect(pred.modelConfidence, inInclusiveRange(0.0, 1.0));
        expect(pred.rationale, isNotEmpty);

        final fromReps = 3 + rng.nextInt(15);
        final higherReps = fromReps + 4;
        final previewHigher = engine.previewRepAdjustment(
          exercise: ex,
          sessions: sessions,
          fromReps: fromReps,
          toReps: higherReps,
          currentWeightKg: max(20.0, pred.recommendedWeightKg),
          now: now,
        );
        expect(
          previewHigher.toWeightKg,
          lessThanOrEqualTo(previewHigher.fromWeightKg),
        );
      }
    });
  });

  group('Storage corruption, shadowing & schemaVersion chaos recovery', () {
    test('recovers safely from corrupted, oversized, and unsupported schemas',
        () async {
      final corruptedPayloads = [
        '',
        '{not valid json',
        '[]',
        '{"routines": []}',
        '{"routines": "wrong_type"}',
        '{"schemaVersion": 99, "routines": [{"id": "r1", "name": "R"}]}',
        '{"schemaVersion": 0, "routines": [{"id": "r1", "name": "R"}]}',
        'x' * (AppStateSnapshot.maxImportBytes + 100),
      ];

      for (final raw in corruptedPayloads) {
        expect(AppStateSnapshot.tryDecode(raw), isNull);

        final store = GymStore(
          storage: InMemoryStorage(initialRaw: raw),
          seedInitialData: true,
        );
        await store.init();
        expect(store.isInitialized, isTrue);
        expect(store.routines, isNotEmpty);
      }
    });

    test('blocks imported customExercises from shadowing built-in catalog IDs',
        () {
      final payload = jsonEncode({
        'schemaVersion': 1,
        'routines': [
          {
            'id': 'r1',
            'name': 'R1',
            'description': '',
            'environment': 'gym',
            'days': [],
            'createdAt': '2026-06-15T00:00:00Z',
          }
        ],
        'activeRoutineId': 'r1',
        'customExercises': [
          {
            'id': 'ex_barbell_bench_press', // built-in ID shadow attempt!
            'name': 'Shadowed Evil Bench',
            'primaryMuscle': 'chest',
            'secondaryMuscles': [123, 'triceps'],
            'equipment': 'barbell',
          },
          {
            'id': 'ex_custom_ok_1',
            'name': 'Valid Custom',
            'primaryMuscle': 'chest',
            'secondaryMuscles': [42, 'shoulders'],
            'equipment': 'dumbbell',
          },
        ],
      });

      final snap = AppStateSnapshot.tryDecode(payload);
      expect(snap, isNotNull);
      expect(snap!.customExercises.length, equals(1));
      expect(snap.customExercises.first.id, equals('ex_custom_ok_1'));
    });
  });

  group('Deep-link, Intent & AgentController adversarial fuzzing', () {
    test('handles 200 adversarial URIs, Intent payloads & wrong-type commands',
        () async {
      final rng = Random(1337);
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      const tokens = [
        'idgaf',
        'http',
        'javascript',
        'agent',
        'admin',
        'get_state',
        'apply_adjustment',
        '__proto__',
        'constructor',
        '../..',
        'NaN',
        'Infinity',
        '-9999',
        '999999',
        '\x00\x07',
        '%00',
        '<script>',
        'ex_barbell_bench_press',
      ];
      final weirdValues = <dynamic>[
        null,
        true,
        false,
        0,
        -1,
        6.5,
        double.nan,
        double.infinity,
        'bad',
        ['list'],
        {'nested': 1},
      ];

      for (var i = 0; i < 200; i++) {
        final scheme = tokens[rng.nextInt(tokens.length)];
        final host = tokens[rng.nextInt(tokens.length)];
        final cmd = tokens[rng.nextInt(tokens.length)];
        final k = tokens[rng.nextInt(tokens.length)];
        final v = tokens[rng.nextInt(tokens.length)];
        final uri = '$scheme://$host/$cmd?$k=$v';

        try {
          final parsed = AgentDeepLinkParser.parseUri(uri);
          expect(AgentDeepLinkParser.allowedCommands, contains(parsed.command));
          expect(parsed.args.containsKey('__proto__'), isFalse);
          expect(parsed.args.containsKey('constructor'), isFalse);
        } on DeepLinkParseException {
          // Expected rejection
        }

        // Also fuzz parseIntentPayload & executeCommand with mixed runtime types
        final payload = <dynamic, dynamic>{
          'command': weirdValues[rng.nextInt(weirdValues.length)],
          k: weirdValues[rng.nextInt(weirdValues.length)],
        };
        try {
          AgentDeepLinkParser.parseIntentPayload(payload);
        } on DeepLinkParseException {
          // Expected rejection
        }

        final res = await store.agentController.executeCommand(
          cmd,
          {
            'exerciseId': weirdValues[rng.nextInt(weirdValues.length)],
            'weightKg': weirdValues[rng.nextInt(weirdValues.length)],
            'reps': weirdValues[rng.nextInt(weirdValues.length)],
          },
        );
        expect(res.command, equals(cmd));
      }
    });

    test('QR parser handles 200 adversarial payloads safely without throwing',
        () {
      final rng = Random(2026);
      final registry = BodyScannerQrRegistry();
      const parts = [
        'INBODY',
        'https://inbody.com/r?',
        'javascript:alert(1)',
        '<script>',
        'WT:',
        'SMM:',
        'PBF:',
        'VFL:',
        'NaN',
        'Infinity',
        '-50',
        '9999',
        '78.5',
        '15.0',
        '36.2',
        '|',
        ';',
        '{"weight":',
        '}',
        '\x00\x07',
      ];
      for (var i = 0; i < 200; i++) {
        final len = 1 + rng.nextInt(8);
        final raw = List.generate(len, (_) => parts[rng.nextInt(parts.length)])
            .join();
        final res = registry.parse(raw);
        if (res.hasUsableMeasurement) {
          expect(res.weightKg, inInclusiveRange(20.0, 350.0));
          if (res.bodyFatPercent != null) {
            expect(res.bodyFatPercent, inInclusiveRange(2.0, 70.0));
          }
          if (res.skeletalMuscleMassKg != null) {
            expect(res.skeletalMuscleMassKg, inInclusiveRange(5.0, 120.0));
          }
        }
      }
    });
  });
}
