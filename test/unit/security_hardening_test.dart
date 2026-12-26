import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/data/preset_templates.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/storage/fitnotes_csv.dart';

void main() {
  group('Security hardening & parity checks', () {
    test('AgentPasteProtocol rejects forbidden keys, control-char keys, nested batch, and approve_proposal',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      final badPayloads = [
        '{"command":"get_state","args":{"__proto__":"polluted"}}',
        '{"command":"get_state","args":{"constructor":"bad"}}',
        '{"command":"get_state","args":{"prototype":"bad"}}',
        r'{"command":"get_state","args":{"evil\u0000key":"x"}}',
        '{"ops":[{"command":"batch","args":{"ops":[]}}]}',
        '{"ops":[{"command":"approve_proposal","args":{"auditId":"audit_1234"}}]}',
      ];
      for (final payload in badPayloads) {
        final res = await AgentPasteProtocol.executePastedInput(
          store.agentController,
          payload,
        );
        expect(res.ok, isFalse, reason: 'Expected rejection for: $payload');
      }
    });

    test(
        'executeCommand preserves >256-char multi-line rawQr payloads up to 8192 bytes',
        () async {
      final padding = 'NOTE:${'A' * 300}';
      final multiLineQr = 'InBody 570\nWT:78.4\nSMM:36.2\nPBF:15.4\n$padding';
      expect(multiLineQr.length, greaterThan(320));

      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();
      final res = await store.agentController.executeCommand(
        'import_qr_measurement',
        {
          'rawQr': multiLineQr,
          'dryRun': true,
        },
      );
      expect(res.ok, isTrue);
      expect(res.data?['weightKg'], closeTo(78.4, 0.01));
      expect(res.data?['skeletalMuscleMassKg'], closeTo(36.2, 0.01));
      expect(res.data?['bodyFatPercent'], closeTo(15.4, 0.01));

      // Also verify via AgentPasteProtocol (queues in Inbox, zero silent mutation)
      final pasted = jsonEncode({
        'command': 'import_qr_measurement',
        'args': {'rawQr': multiLineQr, 'dryRun': true},
      });
      final pasteRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        pasted,
      );
      expect(pasteRes.ok, isTrue);
      expect(pasteRes.hasQueuedMutations, isTrue);
      expect(store.bodyMetrics, isEmpty);
    });

    test('FitNotesCsvCodec neutralizes leading space and tab formula triggers',
        () {
      final ex = Exercise(
        id: 'ex_test_csv',
        name: ' =CMD("calc")',
        primaryMuscle: MuscleGroup.chest,
        equipment: EquipmentType.barbell,
      );
      final session = WorkoutSession(
        id: 'sess_csv_1',
        routineId: 'r1',
        trainingDayId: 'd1',
        dayName: 'Push',
        startedAt: DateTime.utc(2026, 6, 1),
        completedAt: DateTime.utc(2026, 6, 1, 1),
        exercises: [
          WorkoutExerciseLog(
            id: 'log_1',
            exerciseId: ex.id,
            desiredReps: 8,
            sets: const [
              SetEntry(
                id: 's1',
                setNumber: 1,
                weightKg: 80.0,
                targetReps: 8,
                actualReps: 8,
                completed: true,
                comment: '\t=1+1',
              ),
              SetEntry(
                id: 's2',
                setNumber: 2,
                weightKg: 80.0,
                targetReps: 8,
                actualReps: 8,
                completed: true,
                comment: '  +SUM(A1:A5)',
              ),
            ],
          ),
        ],
      );

      final csv = FitNotesCsvCodec.exportCsv([session], {ex.id: ex});
      expect(csv, contains('"\' =CMD(""calc"")"'));
      expect(csv, contains('"\' =1+1"'));
      expect(csv, contains('"\'  +SUM(A1:A5)"'));
      expect(csv.contains('\t'), isFalse);
    });

    test(
        'AppStateSnapshot.tryFromJson caps imported lists retaining newest tail and rejects invalid IDs',
        () {
      final baseRoutine = PresetTemplates.builtInRoutines().first;
      final hugeRoutines = List.generate(
        250,
        (i) => baseRoutine
            .copyWith(id: 'r_$i', name: 'Routine $i\x00\x07')
            .toJson(),
      );
      final hugeMetrics = List.generate(
        2100,
        (i) => BodyMetricEntry(
          id: 'bm_$i',
          recordedAt: DateTime.utc(2026, 1, 1).add(Duration(hours: i)),
          weightKg: 80.0,
        ).toJson(),
      );
      // Add an invalid ID routine that must be dropped.
      hugeRoutines.insert(
        0,
        baseRoutine.copyWith(id: 'bad id with spaces!').toJson(),
      );

      final snapshot = AppStateSnapshot.tryFromJson({
        'schemaVersion': 1,
        'routines': hugeRoutines,
        'activeRoutineId': 'bad id!',
        'bodyMetrics': hugeMetrics,
        'sessions': const [],
        'customExercises': const [],
        'agentOverrides': {
          'ex_barbell_bench_press': {
            'exerciseId': 'ex_different_id',
            'weightKg': 85.0,
            'reps': 8,
            'reason': 'mismatched key',
            'actor': 'test',
            'createdAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
        },
        'agentAuditLog': const [],
      });

      expect(snapshot, isNotNull);
      expect(snapshot!.routines.length, equals(AppStateSnapshot.maxImportedRoutines));
      expect(snapshot.routines.first.id, equals('r_0'));
      expect(snapshot.routines.first.name, equals('Routine 0'));
      expect(snapshot.activeRoutineId, equals('r_0'));
      expect(
        snapshot.bodyMetrics.length,
        equals(AppStateSnapshot.maxImportedBodyMetrics),
      );
      // Must retain newest tail (bm_100 .. bm_2099), NOT oldest head.
      expect(snapshot.bodyMetrics.first.id, equals('bm_100'));
      expect(snapshot.bodyMetrics.last.id, equals('bm_2099'));
      // Mismatched override key/exerciseId dropped.
      expect(snapshot.agentOverrides, isEmpty);
    });

    test(
        'GymStore.init never overwrites non-empty persisted storage with SeedData when decode fails',
        () async {
      const corruptRaw = '{"schemaVersion": 999, "corrupt": true}';
      final storage = InMemoryStorage(initialRaw: corruptRaw);
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init();

      expect(storage.saveCount, equals(0));
      expect(storage.rawPayload, equals(corruptRaw));
      expect(store.sessions, isEmpty);
    });

    test(
        'AgentController exposes themeMode in get_state and blocks tampered audit revert overrides',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init();
      await store.setThemeMode(AppThemeMode.dark);

      final stateRes =
          await store.agentController.executeCommand('get_state', const {});
      expect(stateRes.ok, isTrue);
      expect(stateRes.data?['themeMode'], equals('dark'));

      // Import a snapshot containing a tampered applied audit entry with an unsafe
      // previousOverride (999 kg exceeds 500 kg safety ceiling).
      final snap = store.createSnapshot().toJson();
      snap['agentAuditLog'] = [
        {
          'id': 'audit_tampered_1',
          'timestamp': DateTime.utc(2026, 6, 1).toIso8601String(),
          'actor': 'tampered-backup',
          'action': 'apply_adjustment',
          'payload': {'exerciseId': 'ex_barbell_bench_press'},
          'previousState': {
            'exerciseId': 'ex_barbell_bench_press',
            'previousOverride': {
              'exerciseId': 'ex_barbell_bench_press',
              'weightKg': 999.0,
              'reps': 6,
              'reason': 'unsafe tampered load',
              'actor': 'attacker',
              'createdAt': DateTime.utc(2026, 6, 1).toIso8601String(),
            },
          },
          'status': 'applied',
          'summary': 'Tampered audit entry',
        },
      ];
      final imported = await store.importStateJson(
        AppStateSnapshot.tryFromJson(snap)!.encode(),
      );
      expect(imported, isTrue);

      final revertRes = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': 'audit_tampered_1'},
      );
      expect(revertRes.ok, isFalse);
      expect(revertRes.error, contains('exceeds safety ceiling'));
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isFalse);
    });
  });
}
