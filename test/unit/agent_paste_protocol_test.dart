import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('AgentPasteProtocol extraction & read/write splitting', () {
    late GymStore store;

    setUp(() async {
      store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));
    });

    test('extracts JSON from Markdown ```json``` fences embedded in AI prose',
        () async {
      const aiReply = '''
Sure! Let me check your full training snapshot and active workout first.

```json
{
  "ops": [
    { "command": "get_full_snapshot", "args": { "historyLimit": 5, "metricsLimit": 5 } },
    { "command": "get_active_workout" }
  ]
}
```

Paste the JSON output back to me and I will build your next block!
''';

      final res = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        aiReply,
      );
      expect(res.ok, isTrue);
      expect(res.totalOps, equals(2));
      expect(res.readResults.length, equals(2));
      expect(res.hasReadOutput, isTrue);
      expect(res.hasQueuedMutations, isFalse);

      final decoded = jsonDecode(res.readOutputJson!) as Map<String, dynamic>;
      expect(decoded['protocol'], equals(AgentPasteProtocol.protocolVersion));
      expect(decoded['ok'], isTrue);
      final results = decoded['results'] as List<dynamic>;
      expect(results.length, equals(2));
      final snapshotData =
          (results[0] as Map<String, dynamic>)['data'] as Map<String, dynamic>;
      expect(snapshotData['activeRoutineId'], equals(store.activeRoutineId));
      expect(snapshotData['routines'], isA<List<dynamic>>());
      expect(snapshotData['profile'], isA<Map<String, dynamic>>());
      expect(snapshotData['physiqueTargets'], isA<Map<String, dynamic>>());
      expect(snapshotData['settings'], isA<Map<String, dynamic>>());
      expect(
        (results[1] as Map<String, dynamic>)['data']['activeWorkout'],
        isNull,
      );
    });

    test('supports plain single JSON object, raw JSON array, and get_all_history / get_active_workout',
        () async {
      // Start an active workout so get_active_workout returns non-null data
      await store.startWorkout(
        store.activeRoutine.days.first,
        now: DateTime.utc(2026, 6, 15, 9, 0),
      );

      // Plain single command
      final single = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        '{"command":"get_active_workout"}',
      );
      expect(single.ok, isTrue);
      expect(single.hasReadOutput, isTrue);
      final singleDecoded =
          jsonDecode(single.readOutputJson!) as Map<String, dynamic>;
      final activeWorkout =
          singleDecoded['results'][0]['data']['activeWorkout']
              as Map<String, dynamic>;
      expect(
        activeWorkout['trainingDayId'],
        equals(store.activeRoutine.days.first.id),
      );
      expect(activeWorkout['totalWorkingSets'], greaterThan(0));

      // Raw JSON array with filtered get_all_history
      final arr = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        jsonEncode([
          {
            'command': 'get_all_history',
            'args': {'limit': 10, 'sinceDate': '2026-01-01'},
          },
          {'command': 'get_state'},
        ]),
      );
      expect(arr.ok, isTrue);
      expect(arr.readResults.length, equals(2));
      final histData = arr.readResults.first.data!;
      expect(histData['count'], isA<int>());
      expect(histData['sessions'], isA<List<dynamic>>());
    });

    test(
        'EVERY mutating op (even a single write) ALWAYS queues in Inbox with ZERO silent mutation',
        () async {
      final origTheme = store.themeMode;
      final origRoutine = store.activeRoutineId;

      final singleWrite = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        '{"command":"update_settings","args":{"themeMode":"dark"}}',
      );
      expect(singleWrite.ok, isTrue);
      expect(singleWrite.hasReadOutput, isFalse);
      expect(singleWrite.hasQueuedMutations, isTrue);
      expect(singleWrite.queuedMutationCount, equals(1));
      expect(singleWrite.queuedProposalAuditId, isNotNull);
      expect(singleWrite.queuedSummaries, isNotEmpty);

      // Must NOT have mutated state silently before Approve!
      expect(store.themeMode, equals(origTheme));
      expect(store.activeRoutineId, equals(origRoutine));

      // Pending proposal exists in Coach AI Inbox
      final pending = store.agentAuditLog
          .firstWhere((e) => e.id == singleWrite.queuedProposalAuditId);
      expect(pending.status, equals(AgentAuditStatus.proposed));

      // Approve applies it, then 1-tap revert restores it
      final approve = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': singleWrite.queuedProposalAuditId},
      );
      expect(approve.ok, isTrue);
      expect(store.themeMode, equals(AppThemeMode.dark));

      final revert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': singleWrite.queuedProposalAuditId},
      );
      expect(revert.ok, isTrue);
      expect(store.themeMode, equals(origTheme));
    });

    test('mixed read + write packet returns copyable readOutputJson AND queues writes in Inbox',
        () async {
      final origAgg = store.aggressiveness;
      const mixed = '''
Here is a quick status check plus my suggested adjustment:
```json
{
  "actor": "gemini-coach",
  "ops": [
    { "command": "get_profile" },
    { "command": "get_physique_targets" },
    { "command": "set_aggressiveness", "args": { "aggressiveness": "conservative" } },
    { "command": "update_settings", "args": { "trainingPhase": "Bulk Phase" } }
  ]
}
```
''';

      final res = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        mixed,
      );
      expect(res.ok, isTrue);
      expect(res.totalOps, equals(4));
      expect(res.readResults.length, equals(2));
      expect(res.hasReadOutput, isTrue);
      expect(res.hasQueuedMutations, isTrue);
      expect(res.queuedMutationCount, equals(2));
      expect(res.queuedSummaries.length, equals(2));

      // No silent mutation before user approves!
      expect(store.aggressiveness, equals(origAgg));
      expect(store.trainingPhase, isNot(equals('Bulk Phase')));

      // Output JSON references the queued Inbox proposal
      final output = jsonDecode(res.readOutputJson!) as Map<String, dynamic>;
      expect(output['queuedForApproval']['auditId'],
          equals(res.queuedProposalAuditId));
      expect(output['queuedForApproval']['mutationCount'], equals(2));
    });

    test('buildSnapshotPrompt generates complete copyable context bundle',
        () async {
      final prompt = await AgentPasteProtocol.buildSnapshotPrompt(
        store.agentController,
        historyLimit: 5,
        metricsLimit: 5,
      );
      expect(prompt, contains(AgentPasteProtocol.protocolVersion));
      expect(prompt, contains('get_full_snapshot'));
      expect(prompt, contains('create_routine'));
      expect(prompt, contains('```json'));
    });
  });

  group('All 11 new write commands: execute, approve, and 1-tap revert', () {
    late GymStore store;

    setUp(() async {
      store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));
    });

    test('create_routine, rename_routine, add_routine_day, reorder_routine_days, reorder_routine_exercises, remove_routine_day, delete_routine + individual reverts',
        () async {
      final initialRoutineCount = store.routines.length;

      // 1. create_routine
      final createRes = await store.agentController.executeCommand(
        'create_routine',
        {
          'name': 'AI Hypertrophy Split',
          'description': 'Generated by Coach',
          'environment': 'gym',
          'days': [
            {
              'name': 'Day 1 Push',
              'focus': 'Chest & Shoulders',
              'exercises': [
                {
                  'exerciseId': 'ex_barbell_bench_press',
                  'targetSets': 3,
                  'targetReps': 8,
                  'restSeconds': 120,
                },
                {
                  'exerciseId': 'ex_cable_lateral_raise',
                  'targetSets': 3,
                  'targetReps': 15,
                  'restSeconds': 60,
                },
              ],
            },
            {
              'name': 'Day 2 Pull',
              'focus': 'Back & Biceps',
              'exercises': [
                {
                  'exerciseId': 'ex_lat_pulldown',
                  'targetSets': 3,
                  'targetReps': 10,
                  'restSeconds': 90,
                },
              ],
            },
          ],
        },
      );
      expect(createRes.ok, isTrue);
      expect(store.routines.length, equals(initialRoutineCount + 1));
      final createdRoutineId = createRes.data!['routine']['id'] as String;
      final createdDays =
          (createRes.data!['routine']['days'] as List<dynamic>);
      final day1Id = createdDays[0]['id'] as String;
      final day2Id = createdDays[1]['id'] as String;

      // 2. rename_routine + revert
      final renameRes = await store.agentController.executeCommand(
        'rename_routine',
        {
          'routineId': createdRoutineId,
          'name': 'Renamed Split',
          'description': 'Updated desc',
        },
      );
      expect(renameRes.ok, isTrue);
      expect(
        store.routines.firstWhere((r) => r.id == createdRoutineId).name,
        equals('Renamed Split'),
      );
      final revertRename = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': renameRes.auditId},
      );
      expect(revertRename.ok, isTrue);
      expect(
        store.routines.firstWhere((r) => r.id == createdRoutineId).name,
        equals('AI Hypertrophy Split'),
      );

      // 3. add_routine_day + revert
      final addDayRes = await store.agentController.executeCommand(
        'add_routine_day',
        {
          'routineId': createdRoutineId,
          'name': 'Day 3 Legs',
          'focus': 'Quads & Hams',
          'exercises': [
            {'exerciseId': 'ex_leg_press', 'targetSets': 3, 'targetReps': 10},
          ],
        },
      );
      expect(addDayRes.ok, isTrue);
      expect(
        store.routines.firstWhere((r) => r.id == createdRoutineId).days.length,
        equals(3),
      );
      final revertAddDay = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': addDayRes.auditId},
      );
      expect(revertAddDay.ok, isTrue);
      expect(
        store.routines.firstWhere((r) => r.id == createdRoutineId).days.length,
        equals(2),
      );

      // 4. reorder_routine_days + revert
      final reorderDaysRes = await store.agentController.executeCommand(
        'reorder_routine_days',
        {
          'routineId': createdRoutineId,
          'dayIds': [day2Id, day1Id],
        },
      );
      expect(reorderDaysRes.ok, isTrue);
      expect(
        store.routines
            .firstWhere((r) => r.id == createdRoutineId)
            .days
            .map((d) => d.id)
            .toList(),
        equals([day2Id, day1Id]),
      );
      final revertReorderDays = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': reorderDaysRes.auditId},
      );
      expect(revertReorderDays.ok, isTrue);
      expect(
        store.routines
            .firstWhere((r) => r.id == createdRoutineId)
            .days
            .map((d) => d.id)
            .toList(),
        equals([day1Id, day2Id]),
      );

      // 5. reorder_routine_exercises + revert
      final reorderExRes = await store.agentController.executeCommand(
        'reorder_routine_exercises',
        {
          'routineId': createdRoutineId,
          'dayId': day1Id,
          'exerciseIds': ['ex_cable_lateral_raise', 'ex_barbell_bench_press'],
        },
      );
      expect(reorderExRes.ok, isTrue);
      expect(
        store.routines
            .firstWhere((r) => r.id == createdRoutineId)
            .days
            .first
            .exercises
            .map((e) => e.exerciseId)
            .toList(),
        equals(['ex_cable_lateral_raise', 'ex_barbell_bench_press']),
      );
      final revertReorderEx = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': reorderExRes.auditId},
      );
      expect(revertReorderEx.ok, isTrue);
      expect(
        store.routines
            .firstWhere((r) => r.id == createdRoutineId)
            .days
            .first
            .exercises
            .map((e) => e.exerciseId)
            .toList(),
        equals(['ex_barbell_bench_press', 'ex_cable_lateral_raise']),
      );

      // 6. remove_routine_day (keeps >=1 day) + revert
      final removeDayRes = await store.agentController.executeCommand(
        'remove_routine_day',
        {'routineId': createdRoutineId, 'dayId': day2Id},
      );
      expect(removeDayRes.ok, isTrue);
      expect(
        store.routines.firstWhere((r) => r.id == createdRoutineId).days.length,
        equals(1),
      );
      // Trying to remove the last remaining day must fail
      final removeLastDay = await store.agentController.executeCommand(
        'remove_routine_day',
        {'routineId': createdRoutineId, 'dayId': day1Id},
      );
      expect(removeLastDay.ok, isFalse);

      final revertRemoveDay = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': removeDayRes.auditId},
      );
      expect(revertRemoveDay.ok, isTrue);
      expect(
        store.routines.firstWhere((r) => r.id == createdRoutineId).days.length,
        equals(2),
      );

      // 7. delete_routine + revert
      final deleteRes = await store.agentController.executeCommand(
        'delete_routine',
        {'routineId': createdRoutineId},
      );
      expect(deleteRes.ok, isTrue);
      expect(store.routines.any((r) => r.id == createdRoutineId), isFalse);

      final revertDelete = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': deleteRes.auditId},
      );
      expect(revertDelete.ok, isTrue);
      expect(store.routines.any((r) => r.id == createdRoutineId), isTrue);

      // Revert original create_routine
      final revertCreate = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': createRes.auditId},
      );
      expect(revertCreate.ok, isTrue);
      expect(store.routines.length, equals(initialRoutineCount));
    });

    test('delete_routine rejects deleting the last remaining routine', () async {
      while (store.routines.length > 1) {
        final ok = await store.deleteRoutine(store.routines.last.id);
        expect(ok, isTrue);
      }
      final res = await store.agentController.executeCommand(
        'delete_routine',
        {'routineId': store.routines.first.id},
      );
      expect(res.ok, isFalse);
      expect(store.routines.length, equals(1));
    });

    test('log_body_measurement, delete_body_measurement, add_custom_exercise, delete_workout_session via paste -> Inbox Approve -> 1-tap Revert',
        () async {
      final origMetricsCount = store.bodyMetrics.length;
      final origCustomExCount = store.customExercises.length;
      final origSessionsCount = store.sessions.length;
      final metricToDeleteId = store.bodyMetrics.first.id;
      final sessionToDeleteId = store.sessions.first.id;

      final pasteJson = jsonEncode({
        'ops': [
          {
            'command': 'log_body_measurement',
            'args': {
              'weightKg': 81.2,
              'bodyFatPercent': 14.5,
              'skeletalMuscleMassKg': 38.0,
              'date': '2026-06-16T08:00:00Z',
              'notes': 'Morning fasted weigh-in',
            },
          },
          {
            'command': 'delete_body_measurement',
            'args': {'measurementId': metricToDeleteId},
          },
          {
            'command': 'add_custom_exercise',
            'args': {
              'name': 'Seal Row',
              'primaryMuscle': 'back',
              'equipment': 'dumbbell',
              'secondaryMuscles': ['biceps'],
              'notes': 'Chest-supported strict pull',
            },
          },
          {
            'command': 'delete_workout_session',
            'args': {'sessionId': sessionToDeleteId},
          },
        ],
      });

      final pasteRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        pasteJson,
      );
      expect(pasteRes.ok, isTrue);
      expect(pasteRes.hasQueuedMutations, isTrue);
      expect(pasteRes.queuedMutationCount, equals(4));

      // Zero silent mutation before Approve
      expect(store.bodyMetrics.length, equals(origMetricsCount));
      expect(store.customExercises.length, equals(origCustomExCount));
      expect(store.sessions.length, equals(origSessionsCount));
      expect(store.bodyMetrics.any((m) => m.id == metricToDeleteId), isTrue);
      expect(store.sessions.any((s) => s.id == sessionToDeleteId), isTrue);

      // Approve queued batch
      final approve = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': pasteRes.queuedProposalAuditId},
      );
      expect(approve.ok, isTrue);
      expect(store.bodyMetrics.any((m) => m.id == metricToDeleteId), isFalse);
      expect(store.bodyMetrics.any((m) => m.weightKg == 81.2), isTrue);
      expect(store.customExercises.length, equals(origCustomExCount + 1));
      expect(store.customExercises.any((e) => e.name == 'Seal Row'), isTrue);
      expect(store.sessions.length, equals(origSessionsCount - 1));
      expect(store.sessions.any((s) => s.id == sessionToDeleteId), isFalse);

      // Log an unrelated post-batch body metric to verify batch revert preserves it
      final postBatchMetric = await store.addBodyMetric(
        weightKg: 80.5,
        recordedAt: DateTime.utc(2026, 6, 17),
      );

      // 1-tap Revert restores all 4 mutations AND keeps postBatchMetric!
      final revert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': pasteRes.queuedProposalAuditId},
      );
      expect(revert.ok, isTrue);
      expect(store.bodyMetrics.any((m) => m.id == metricToDeleteId), isTrue);
      expect(store.bodyMetrics.any((m) => m.weightKg == 81.2), isFalse);
      expect(store.bodyMetrics.any((m) => m.id == postBatchMetric.id), isTrue);
      expect(store.customExercises.length, equals(origCustomExCount));
      expect(store.sessions.length, equals(origSessionsCount));
      expect(store.sessions.any((s) => s.id == sessionToDeleteId), isTrue);
    });
  });

  group('AgentPasteProtocol security & fuzz tests', () {
    late GymStore store;

    setUp(() async {
      store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));
    });

    test('rejects forbidden keys, nested batch, approve_proposal, >100 ops, oversized & malformed inputs',
        () async {
      final tooManyOps = List.generate(
        101,
        (i) => {'command': 'get_state'},
      );
      final cases = <String>[
        '',
        '   ',
        'not json at all',
        '```json\n{invalid}\n```',
        '{"ops":[]}',
        jsonEncode({'ops': tooManyOps}),
        '{"command":"batch","args":{"ops":[{"command":"get_state"}]}}',
        '{"ops":[{"command":"batch","args":{"ops":[]}}]}',
        '{"command":"approve_proposal","args":{"auditId":"audit_1234"}}',
        '{"ops":[{"command":"approve_proposal","args":{"auditId":"audit_1234"}}]}',
        '{"command":"get_state","args":{"__proto__":{"polluted":true}}}',
        '{"command":"get_state","args":{"nested":{"constructor":"evil"}}}',
        '{"command":"get_state","args":{"prototype":"evil"}}',
        '{"command":"unknown_cmd","args":{}}',
        '{"command":"get_state","extraKey":1}',
        '{"ops":[{"command":"get_state"}],"evilEnvelope":true}',
        'a' * (AgentPasteProtocol.maxInputLength + 10),
      ];

      for (final raw in cases) {
        final res = await AgentPasteProtocol.executePastedInput(
          store.agentController,
          raw,
        );
        expect(res.ok, isFalse, reason: 'Expected rejection for: ${raw.substring(0, min(60, raw.length))}');
      }
    });

    test('fuzzes 100 adversarial pasted payloads without throwing or silent mutation',
        () async {
      final rng = Random(20261226);
      final origTheme = store.themeMode;
      final origRoutine = store.activeRoutineId;
      const tokens = [
        'get_state',
        'update_settings',
        'batch',
        'approve_proposal',
        '__proto__',
        'constructor',
        'prototype',
        'drop_db',
        '```json',
        '```',
        '{',
        '}',
        '[',
        ']',
        '"',
        r'\u0000',
      ];

      for (var i = 0; i < 100; i++) {
        final len = 1 + rng.nextInt(8);
        final buf = StringBuffer();
        for (var j = 0; j < len; j++) {
          buf.write(tokens[rng.nextInt(tokens.length)]);
          buf.write(' ');
        }
        final res = await AgentPasteProtocol.executePastedInput(
          store.agentController,
          buf.toString(),
        );
        expect(res.totalOps, lessThanOrEqualTo(25));
      }

      // Zero silent state mutations across all 100 fuzz runs
      expect(store.themeMode, equals(origTheme));
      expect(store.activeRoutineId, equals(origRoutine));
    });

    test('fast-rejects 128 KiB adversarial brace flood, oversized whitespace padding, and selects command JSON over prose/non-command blocks',
        () async {
      // 1. O(N^2) DoS guard: 131072 opening braces must reject fast (< 500ms)
      final sw = Stopwatch()..start();
      final braceFlood = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        '{' * AgentPasteProtocol.maxInputLength,
      );
      sw.stop();
      expect(braceFlood.ok, isFalse);
      expect(sw.elapsedMilliseconds, lessThan(500));

      // 2. Oversized whitespace-padded payload rejected BEFORE trim
      final padded =
          '${' ' * AgentPasteProtocol.maxInputLength}{"command":"get_state"}';
      final paddedRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        padded,
      );
      expect(paddedRes.ok, isFalse);

      // 3. Multi-fenced AI reply: explanatory JSON precedes mixed-case ```Json command block
      const multiFence = '''
Here is your estimated 1RM summary:
```json
{"current1RM": 105, "unit": "kg"}
```
Now run this command:
```Json
{"command": "get_state"}
```
''';
      final multiRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        multiFence,
      );
      expect(multiRes.ok, isTrue);
      expect(multiRes.readResults.length, equals(1));
      expect(multiRes.readResults.first.command, equals('get_state'));

      // 4. Unfenced prose with [Day 1] and [1, 2] before JSON command
      const proseWithBrackets =
          'For [Day 1] and sets [1, 2], run: {"command":"get_state"} right now.';
      final proseRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        proseWithBrackets,
      );
      expect(proseRes.ok, isTrue);
      expect(proseRes.readResults.length, equals(1));
      expect(proseRes.readResults.first.command, equals('get_state'));
    });

    test('stopOnError=true skips queuing writes when a read op fails',
        () async {
      final beforeAuditCount = store.agentAuditLog.length;
      final res = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        jsonEncode({
          'stopOnError': true,
          'ops': [
            {
              'command': 'get_history',
              'args': {'exerciseId': 'ex_does_not_exist'},
            },
            {
              'command': 'update_settings',
              'args': {'themeMode': 'dark'},
            },
          ],
        }),
      );
      expect(res.ok, isFalse);
      expect(res.hasQueuedMutations, isFalse);
      expect(store.agentAuditLog.length, equals(beforeAuditCount));
    });

    test('pasted propose_adjustment + update_settings queues 1 Inbox card, applies both on single Approve, and reverts both in 1 tap',
        () async {
      final origTheme = store.themeMode;
      final res = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        jsonEncode({
          'ops': [
            {
              'command': 'propose_adjustment',
              'args': {
                'exerciseId': 'ex_barbell_bench_press',
                'weightKg': 82.5,
                'reps': 8,
                'reason': 'Coach suggestion',
              },
            },
            {
              'command': 'update_settings',
              'args': {'themeMode': 'dark'},
            },
          ],
        }),
      );
      expect(res.ok, isTrue);
      expect(res.hasQueuedMutations, isTrue);
      expect(res.queuedMutationCount, equals(2));
      expect(
        store.agentAuditLog
            .where((e) => e.status == AgentAuditStatus.proposed)
            .length,
        equals(1),
      );
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isFalse);

      // Single Approve applies BOTH with zero leftover pending proposals!
      final approve = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': res.queuedProposalAuditId},
      );
      expect(approve.ok, isTrue);
      expect(store.themeMode, equals(AppThemeMode.dark));
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isTrue);
      expect(
        store.agentAuditLog
            .where((e) => e.status == AgentAuditStatus.proposed)
            .isEmpty,
        isTrue,
      );

      // 1-tap Revert restores BOTH
      final revert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': res.queuedProposalAuditId},
      );
      expect(revert.ok, isTrue);
      expect(store.themeMode, equals(origTheme));
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isFalse);
    });

    test('blocks governance commands (approve/reject/ignore/revert) in paste, batch, and buildSnapshotPrompt',
        () async {
      const blocked = [
        'approve_proposal',
        'reject_proposal',
        'ignore_proposal',
        'revert_audit_entry',
      ];
      for (final cmd in blocked) {
        final pasteRes = await AgentPasteProtocol.executePastedInput(
          store.agentController,
          jsonEncode({
            'command': cmd,
            'args': {'auditId': 'audit_1234'},
          }),
        );
        expect(pasteRes.ok, isFalse, reason: 'Paste must block $cmd');

        final batchRes = await store.agentController.executeCommand('batch', {
          'ops': [
            {
              'command': cmd,
              'args': {'auditId': 'audit_1234'},
            },
          ],
        });
        expect(batchRes.ok, isFalse, reason: 'Batch must block $cmd');
      }

      final prompt = await AgentPasteProtocol.buildSnapshotPrompt(
        store.agentController,
      );
      for (final cmd in blocked) {
        expect(prompt, isNot(contains(cmd)));
      }
    });

    test('negative bounds & filtering tests for all new read/write commands',
        () async {
      // get_full_snapshot out-of-bounds limits
      expect(
        (await store.agentController
                .executeCommand('get_full_snapshot', {'historyLimit': 0}))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController
                .executeCommand('get_full_snapshot', {'metricsLimit': 101}))
            .ok,
        isFalse,
      );

      // get_all_history out-of-bounds limit, bad sinceDate, bad exerciseId, and trainingDayId parity
      expect(
        (await store.agentController
                .executeCommand('get_all_history', {'limit': 0}))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController
                .executeCommand('get_all_history', {'limit': 500}))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController
                .executeCommand('get_all_history', {'sinceDate': 'not-a-date'}))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController
                .executeCommand('get_all_history', {'exerciseId': 'bad id!'}))
            .ok,
        isFalse,
      );
      final unfilteredHist =
          await store.agentController.executeCommand('get_all_history', const {});
      final filteredHist = await store.agentController.executeCommand(
        'get_all_history',
        {
          'exerciseId': 'ex_barbell_bench_press',
          'sinceDate': '2020-01-01',
        },
      );
      expect(unfilteredHist.ok, isTrue);
      expect(filteredHist.ok, isTrue);
      final filteredSessions = filteredHist.data!['sessions'] as List<dynamic>;
      expect(filteredSessions, isNotEmpty);
      expect(
        (filteredSessions.first as Map<String, dynamic>)
            .containsKey('trainingDayId'),
        isTrue,
      );

      // create_routine negative bounds
      expect(
        (await store.agentController
                .executeCommand('create_routine', {'name': 'Empty', 'days': []}))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('create_routine', {
          'name': 'TooManyDays',
          'days': List.generate(
            15,
            (i) => {
              'name': 'Day $i',
              'exercises': [
                {'exerciseId': 'ex_leg_press'},
              ],
            },
          ),
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('create_routine', {
          'name': 'DupEx',
          'days': [
            {
              'name': 'Day 1',
              'exercises': [
                {'exerciseId': 'ex_leg_press'},
                {'exerciseId': 'ex_leg_press'},
              ],
            },
          ],
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('create_routine', {
          'name': 'BadEnv',
          'environment': 'mars',
          'days': [
            {
              'name': 'Day 1',
              'exercises': [
                {'exerciseId': 'ex_leg_press'},
              ],
            },
          ],
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('create_routine', {
          'name': 'BadSets',
          'days': [
            {
              'name': 'Day 1',
              'exercises': [
                {'exerciseId': 'ex_leg_press', 'targetSets': 99},
              ],
            },
          ],
        }))
            .ok,
        isFalse,
      );

      // reorder_routine_days & reorder_routine_exercises non-permutations
      expect(
        (await store.agentController.executeCommand('reorder_routine_days', {
          'dayIds': ['day_nonexistent'],
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController
                .executeCommand('reorder_routine_exercises', {
          'dayId': store.activeRoutine.days.first.id,
          'exerciseIds': ['ex_leg_press'],
        }))
            .ok,
        isFalse,
      );

      // log_body_measurement negative & physiological SMM bounds
      expect(
        (await store.agentController
                .executeCommand('log_body_measurement', {'weightKg': 10.0}))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('log_body_measurement', {
          'weightKg': 75.0,
          'bodyFatPercent': 80.0,
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('log_body_measurement', {
          'weightKg': 60.0,
          'skeletalMuscleMassKg': 50.0, // > 60 * 0.75 = 45
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('log_body_measurement', {
          'weightKg': 200.0,
          'skeletalMuscleMassKg': 125.0, // > 120 ceiling
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('log_body_measurement', {
          'weightKg': 75.0,
          'date': 'not-iso',
        }))
            .ok,
        isFalse,
      );

      // add_custom_exercise, rename_routine, delete_body_measurement, delete_workout_session invalid inputs
      expect(
        (await store.agentController.executeCommand('add_custom_exercise', {
          'name': '',
          'primaryMuscle': 'chest',
          'equipment': 'barbell',
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('add_custom_exercise', {
          'name': 'Weird Lift',
          'primaryMuscle': 'wings',
          'equipment': 'barbell',
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('rename_routine', {
          'routineId': 'routine_missing',
          'name': 'New',
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('delete_body_measurement', {
          'measurementId': 'missing_id',
        }))
            .ok,
        isFalse,
      );
      expect(
        (await store.agentController.executeCommand('delete_workout_session', {
          'sessionId': 'missing_session',
        }))
            .ok,
        isFalse,
      );
    });

    test('individual revert_audit_entry for log_body_measurement, delete_body_measurement, add_custom_exercise, delete_workout_session, add_routine_day 1-day guard, and inactive delete_routine',
        () async {
      // 1. log_body_measurement individual revert
      final logRes = await store.agentController.executeCommand(
        'log_body_measurement',
        {'weightKg': 77.7, 'skeletalMuscleMassKg': 35.0},
      );
      expect(logRes.ok, isTrue);
      final loggedId = logRes.data!['entry']['id'] as String;
      expect(store.bodyMetrics.any((m) => m.id == loggedId), isTrue);
      expect(
        (await store.agentController
                .executeCommand('revert_audit_entry', {'auditId': logRes.auditId}))
            .ok,
        isTrue,
      );
      expect(store.bodyMetrics.any((m) => m.id == loggedId), isFalse);

      // 2. delete_body_measurement individual revert
      final delMetricId = store.bodyMetrics.first.id;
      final delMetricRes = await store.agentController.executeCommand(
        'delete_body_measurement',
        {'measurementId': delMetricId},
      );
      expect(delMetricRes.ok, isTrue);
      expect(store.bodyMetrics.any((m) => m.id == delMetricId), isFalse);
      expect(
        (await store.agentController.executeCommand(
          'revert_audit_entry',
          {'auditId': delMetricRes.auditId},
        ))
            .ok,
        isTrue,
      );
      expect(store.bodyMetrics.any((m) => m.id == delMetricId), isTrue);

      // 3. add_custom_exercise individual revert
      final addExRes = await store.agentController.executeCommand(
        'add_custom_exercise',
        {
          'name': 'Pendlay Row',
          'primaryMuscle': 'back',
          'equipment': 'barbell',
        },
      );
      expect(addExRes.ok, isTrue);
      final customId = addExRes.data!['exercise']['id'] as String;
      expect(store.customExercises.any((e) => e.id == customId), isTrue);
      expect(
        (await store.agentController.executeCommand(
          'revert_audit_entry',
          {'auditId': addExRes.auditId},
        ))
            .ok,
        isTrue,
      );
      expect(store.customExercises.any((e) => e.id == customId), isFalse);

      // 4. delete_workout_session individual revert
      final delSessId = store.sessions.first.id;
      final delSessRes = await store.agentController.executeCommand(
        'delete_workout_session',
        {'sessionId': delSessId},
      );
      expect(delSessRes.ok, isTrue);
      expect(store.sessions.any((s) => s.id == delSessId), isFalse);
      expect(
        (await store.agentController.executeCommand(
          'revert_audit_entry',
          {'auditId': delSessRes.auditId},
        ))
            .ok,
        isTrue,
      );
      expect(store.sessions.any((s) => s.id == delSessId), isTrue);

      // 5. add_routine_day revert guard when routine drops to 1 day
      final cr = await store.agentController.executeCommand('create_routine', {
        'name': 'Guard Test',
        'days': [
          {
            'name': 'Day 1',
            'exercises': [
              {'exerciseId': 'ex_leg_press'},
            ],
          },
        ],
      });
      final rId = cr.data!['routine']['id'] as String;
      final origDayId =
          (cr.data!['routine']['days'] as List).first['id'] as String;
      final addDay = await store.agentController.executeCommand(
        'add_routine_day',
        {'routineId': rId, 'name': 'Day 2'},
      );
      expect(addDay.ok, isTrue);
      // Remove original Day 1 so Day 2 is the only remaining day
      expect(
        (await store.agentController.executeCommand(
          'remove_routine_day',
          {'routineId': rId, 'dayId': origDayId},
        ))
            .ok,
        isTrue,
      );
      // Reverting add_routine_day must fail rather than leaving 0 days
      final revertLastDay = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': addDay.auditId},
      );
      expect(revertLastDay.ok, isFalse);
      expect(store.routines.firstWhere((r) => r.id == rId).days.length, equals(1));

      // 6. Deleting an INACTIVE routine, switching active routine, then reverting must NOT clobber activeRoutineId
      await store.switchRoutine('routine_ppl_gym');
      final delInactive = await store.agentController.executeCommand(
        'delete_routine',
        {'routineId': rId},
      );
      expect(delInactive.ok, isTrue);
      await store.switchRoutine('routine_full_body');
      final revertInactive = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': delInactive.auditId},
      );
      expect(revertInactive.ok, isTrue);
      expect(store.activeRoutineId, equals('routine_full_body'));
    });
  });
}
