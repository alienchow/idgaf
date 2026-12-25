import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_safety.dart';
import 'package:ironiq_gym_app/agent/deep_link_parser.dart';
import 'package:ironiq_gym_app/agent/platform_agent_bridge.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AgentDeepLinkParser URI & Intent payload security', () {
    test('parses valid idgaf://agent/... URIs with typed params', () {
      final parsed = AgentDeepLinkParser.parseUri(
        'idgaf://agent/apply_adjustment?exerciseId=ex_barbell_bench_press&weightKg=85.0&reps=6&reason=Deload+complete&actor=mobile-agent',
      );
      expect(parsed.command, equals('apply_adjustment'));
      expect(parsed.actor, equals('mobile-agent'));
      expect(parsed.args['exerciseId'], equals('ex_barbell_bench_press'));
      expect(parsed.args['weightKg'], equals(85.0));
      expect(parsed.args['reps'], equals(6));
      expect(parsed.args['reason'], equals('Deload complete'));
    });

    test('parses valid Android Intent payloads and rejects bad types/fractions',
        () {
      final fromUri = AgentDeepLinkParser.parseIntentPayload({
        'uri': 'idgaf://agent/get_state',
        'actor': 'android-broadcast',
      });
      expect(fromUri.command, equals('get_state'));
      expect(fromUri.actor, equals('android-broadcast'));

      final fromMap = AgentDeepLinkParser.parseIntentPayload({
        'command': 'apply_adjustment',
        'actor': 'kotlin-bridge',
        'args': {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': 85.0,
          'reps': 6,
        },
      });
      expect(fromMap.command, equals('apply_adjustment'));
      expect(fromMap.args['reps'], equals(6));

      // Fractional int, non-string command, non-finite weight, forbidden keys
      final badPayloads = <Map<dynamic, dynamic>>[
        {'command': 123},
        {'command': 'apply_adjustment', 'args': 'not_a_map'},
        {'command': 'apply_adjustment', 'reps': 6.5, 'weightKg': 80.0},
        {'command': 'apply_adjustment', 'weightKg': double.nan, 'reps': 6},
        {'__proto__': 'evil', 'command': 'get_state'},
        {'uri': 42},
      ];
      for (final p in badPayloads) {
        expect(
          () => AgentDeepLinkParser.parseIntentPayload(p),
          throwsA(isA<DeepLinkParseException>()),
          reason: 'Should reject payload: $p',
        );
      }
    });

    test('rejects invalid schemes, hosts, disallowed commands, and pollution',
        () {
      const badUris = [
        'https://agent/get_state',
        'idgaf://evil/get_state',
        'idgaf://agent/drop_database',
        'idgaf://agent/get_state/extra',
        'idgaf://agent/apply_adjustment?__proto__=polluted',
        'idgaf://agent/apply_adjustment?weightKg=NaN',
        'idgaf://agent/apply_adjustment?reps=notanint',
        '',
      ];

      for (final uri in badUris) {
        expect(
          () => AgentDeepLinkParser.parseUri(uri),
          throwsA(isA<DeepLinkParseException>()),
          reason: 'Should reject: $uri',
        );
      }
    });
  });

  group('AgentController lifecycle, read APIs & security bounds', () {
    late GymStore store;

    setUp(() async {
      store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));
    });

    test('supports all read commands cleanly', () async {
      final schema =
          await store.agentController.executeCommand('get_schema', const {});
      expect(schema.ok, isTrue);
      expect((schema.data!['tools'] as List).length, greaterThanOrEqualTo(14));

      final state =
          await store.agentController.executeCommand('get_state', const {});
      expect(state.ok, isTrue);
      expect(state.data!['activeRoutineId'], equals('routine_ppl_gym'));

      final list = await store.agentController
          .executeCommand('list_exercises', {'muscle': 'chest'});
      expect(list.ok, isTrue);
      expect(list.data!['count'], greaterThanOrEqualTo(8));

      final history = await store.agentController.executeCommand(
        'get_history',
        {'exerciseId': 'ex_barbell_bench_press', 'limit': 5},
      );
      expect(history.ok, isTrue);
      expect((history.data!['sessions'] as List), isNotEmpty);

      final bm = await store.agentController
          .executeCommand('get_body_metrics', {'limit': 5});
      expect(bm.ok, isTrue);
      expect((bm.data!['entries'] as List), isNotEmpty);

      final pred = await store.agentController.executeCommand(
        'get_prediction',
        {'exerciseId': 'ex_barbell_bench_press', 'desiredReps': 8},
      );
      expect(pred.ok, isTrue);
      expect(pred.data!['recommendedWeightKg'], greaterThan(0));

      final preview = await store.agentController.executeCommand(
        'preview_rep_adjustment',
        {
          'exerciseId': 'ex_barbell_bench_press',
          'fromReps': 6,
          'toReps': 12,
        },
      );
      expect(preview.ok, isTrue);
      expect(preview.data!['weightDeltaKg'], lessThan(0));

      final audit =
          await store.agentController.executeCommand('get_audit_log', const {});
      expect(audit.ok, isTrue);
    });

    test('iterative apply_adjustment cannot ratchet past ±25% of ML baseline',
        () async {
      final mlBaseline = store
          .predictBaselineForExercise('ex_barbell_bench_press', desiredReps: 6)
          .recommendedWeightKg;
      final maxAllowed = mlBaseline * 1.25;

      double lastApplied = 0;
      for (var i = 0; i < 5; i++) {
        final res = await store.agentController.executeCommand(
          'apply_adjustment',
          {
            'exerciseId': 'ex_barbell_bench_press',
            'weightKg': 400.0,
            'reps': 6,
            'reason': 'Ratchet attempt #$i',
          },
        );
        expect(res.ok, isTrue);
        expect(res.safetyClamped, isTrue);
        lastApplied = res.data!['weightKg'] as double;
        expect(lastApplied, lessThanOrEqualTo(maxAllowed + 0.01));
      }
      expect(lastApplied, lessThanOrEqualTo(maxAllowed + 0.01));
    });

    test('wrong-typed, non-finite, and forbidden-key args return ok: false',
        () async {
      final badCalls = [
        ('apply_adjustment', {'exerciseId': 123, 'weightKg': 80, 'reps': 6}),
        (
          'apply_adjustment',
          {'exerciseId': 'ex_barbell_bench_press', 'weightKg': '85', 'reps': 6}
        ),
        (
          'apply_adjustment',
          {
            'exerciseId': 'ex_barbell_bench_press',
            'weightKg': double.nan,
            'reps': 6
          }
        ),
        (
          'apply_adjustment',
          {
            'exerciseId': 'ex_barbell_bench_press',
            'weightKg': 85.0,
            'reps': 6.5
          }
        ),
        (
          'preview_rep_adjustment',
          {
            'exerciseId': 'ex_barbell_bench_press',
            'fromReps': 6,
            'toReps': 10,
            'currentWeightKg': double.infinity,
          }
        ),
        ('get_state', {'__proto__': 'polluted'}),
      ];

      for (final (cmd, args) in badCalls) {
        final res = await store.agentController.executeCommand(cmd, args);
        expect(res.ok, isFalse, reason: 'Expected ok:false for $cmd $args');
        expect(res.error, isNotEmpty);
      }
    });

    test('reject_proposal and disallow reverting unapplied proposed entries',
        () async {
      // First apply a valid override
      await store.agentController.executeCommand('apply_adjustment', {
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 85.0,
        'reps': 6,
        'reason': 'Active baseline override',
      });
      expect(store.agentOverrides['ex_barbell_bench_press']?.weightKg, 85.0);

      // Now propose a different override (unapplied)
      final prop = await store.agentController.executeCommand(
        'propose_adjustment',
        {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': 82.5,
          'reps': 6,
        },
      );
      expect(prop.ok, isTrue);

      // Attempting to revert a proposed entry must FAIL and NOT clobber active override
      final badRevert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': prop.auditId!},
      );
      expect(badRevert.ok, isFalse);
      expect(store.agentOverrides['ex_barbell_bench_press']?.weightKg, 85.0);

      // Rejecting the proposal marks it rejected cleanly
      final rej = await store.agentController.executeCommand(
        'reject_proposal',
        {'auditId': prop.auditId!},
      );
      expect(rej.ok, isTrue);
      expect(
        store.agentAuditLog.firstWhere((e) => e.id == prop.auditId).status,
        AgentAuditStatus.rejected,
      );
    });

    test('tampered imported proposal is re-validated on approve_proposal',
        () async {
      final tampered = AgentAuditEntry(
        id: 'audit_tampered',
        timestamp: DateTime.utc(2026, 6, 15),
        actor: 'imported',
        action: 'propose_adjustment',
        summary: 'Tampered 999 kg',
        payload: const {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': 999.0,
          'reps': 6,
        },
        status: AgentAuditStatus.proposed,
      );
      await store.appendAuditEntry(tampered);

      final res = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': 'audit_tampered'},
      );
      expect(res.ok, isFalse);
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isFalse);
    });

    test('expiresAfterSessions expires override after completing workouts',
        () async {
      await store.agentController.executeCommand('apply_adjustment', {
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 85.0,
        'reps': 6,
        'expiresAfterSessions': 2,
      });

      final pushDay = store.activeRoutine.days.first;
      await store.startWorkout(pushDay);
      final set1 = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press')
          .sets
          .firstWhere((s) => !s.isWarmup);
      await store.updateActiveSet(
        exerciseId: 'ex_barbell_bench_press',
        setId: set1.id,
        completed: true,
      );
      await store.finishActiveWorkout();
      // Still 1 session remaining
      expect(
        store.agentOverrides['ex_barbell_bench_press']?.expiresAfterSessions,
        equals(1),
      );

      // Second workout expires the override
      await store.startWorkout(pushDay);
      final set2 = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press')
          .sets
          .firstWhere((s) => !s.isWarmup);
      await store.updateActiveSet(
        exerciseId: 'ex_barbell_bench_press',
        setId: set2.id,
        completed: true,
      );
      await store.finishActiveWorkout();
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isFalse);
    });

    test(
        'deep-link commands update_settings, update_routine_exercise, add_routine_exercise, remove_routine_exercise validate bounds and revert cleanly',
        () async {
      // 1. update_settings via deep link + revert
      final origUnit = store.weightUnit;
      final origTheme = store.themeMode;
      final origAi = store.aiRecommendationsEnabled;
      final origPhase = store.trainingPhase;

      final settingsRes = await store.agentController.handleDeepLink(
        'idgaf://agent/update_settings?weightUnit=lb&themeMode=dark&aiRecommendationsEnabled=false&trainingPhase=Bulk%20Phase',
      );
      expect(settingsRes.ok, isTrue);
      expect(settingsRes.auditId, isNotNull);
      expect(store.weightUnit, equals(WeightUnit.lb));
      expect(store.themeMode, equals(AppThemeMode.dark));
      expect(store.aiRecommendationsEnabled, isFalse);
      expect(store.trainingPhase, equals('Bulk Phase'));

      // Invalid settings rejected
      final badUnit = await store.agentController.handleDeepLink(
        'idgaf://agent/update_settings?weightUnit=stones',
      );
      expect(badUnit.ok, isFalse);

      final revertSettings = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': settingsRes.auditId},
      );
      expect(revertSettings.ok, isTrue);
      expect(store.weightUnit, equals(origUnit));
      expect(store.themeMode, equals(origTheme));
      expect(store.aiRecommendationsEnabled, equals(origAi));
      expect(store.trainingPhase, equals(origPhase));

      // 2. update_routine_exercise via deep link + out-of-bounds rejection + revert
      await store.switchRoutine('routine_full_body');
      final origSlot = store.activeRoutine.days.first.exercises.first;
      final updRes = await store.agentController.handleDeepLink(
        'idgaf://agent/update_routine_exercise?dayId=day_fb_1&exerciseId=${origSlot.exerciseId}&targetSets=4&targetReps=8&restSeconds=150',
      );
      expect(updRes.ok, isTrue);
      final updatedSlot = store.activeRoutine.days.first.exercises.first;
      expect(updatedSlot.targetSets, equals(4));
      expect(updatedSlot.targetReps, equals(8));
      expect(updatedSlot.restSeconds, equals(150));

      final badSets = await store.agentController.handleDeepLink(
        'idgaf://agent/update_routine_exercise?dayId=day_fb_1&exerciseId=${origSlot.exerciseId}&targetSets=99',
      );
      expect(badSets.ok, isFalse);

      final revertUpd = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': updRes.auditId},
      );
      expect(revertUpd.ok, isTrue);
      expect(
        store.activeRoutine.days.first.exercises.first.targetSets,
        equals(origSlot.targetSets),
      );
      expect(
        store.activeRoutine.days.first.exercises.first.targetReps,
        equals(origSlot.targetReps),
      );

      // 3. add_routine_exercise via deep link + duplicate rejection + revert
      final countBeforeAdd = store.activeRoutine.days.first.exercises.length;
      final addRes = await store.agentController.handleDeepLink(
        'idgaf://agent/add_routine_exercise?dayId=day_fb_1&exerciseId=ex_hack_squat&targetSets=3&targetReps=10&restSeconds=120&position=1',
      );
      expect(addRes.ok, isTrue);
      expect(
        store.activeRoutine.days.first.exercises.length,
        equals(countBeforeAdd + 1),
      );
      expect(
        store.activeRoutine.days.first.exercises[1].exerciseId,
        equals('ex_hack_squat'),
      );

      final dupAdd = await store.agentController.handleDeepLink(
        'idgaf://agent/add_routine_exercise?dayId=day_fb_1&exerciseId=ex_hack_squat',
      );
      expect(dupAdd.ok, isFalse);

      final revertAdd = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': addRes.auditId},
      );
      expect(revertAdd.ok, isTrue);
      expect(
        store.activeRoutine.days.first.exercises.length,
        equals(countBeforeAdd),
      );

      // 4. remove_routine_exercise via deep link + revert + non-empty guard
      final remRes = await store.agentController.handleDeepLink(
        'idgaf://agent/remove_routine_exercise?dayId=day_fb_1&exerciseId=ex_lying_leg_curl',
      );
      expect(remRes.ok, isTrue);
      expect(
        store.activeRoutine.days.first.exercises
            .any((e) => e.exerciseId == 'ex_lying_leg_curl'),
        isFalse,
      );

      final revertRem = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': remRes.auditId},
      );
      expect(revertRem.ok, isTrue);
      expect(
        store.activeRoutine.days.first.exercises
            .any((e) => e.exerciseId == 'ex_lying_leg_curl'),
        isTrue,
      );

      // Cannot remove the last exercise from a 1-exercise day
      final customRoutine = await store.addCustomRoutine(
        name: 'Single Lift',
        description: 'Test',
        days: const [
          TrainingDayTemplate(
            id: 'day_single',
            name: 'Solo',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_leg_press',
                targetSets: 3,
                targetReps: 10,
                restSeconds: 120,
              ),
            ],
          ),
        ],
      );
      final remLast = await store.agentController.handleDeepLink(
        'idgaf://agent/remove_routine_exercise?routineId=${customRoutine.id}&dayId=day_single&exerciseId=ex_leg_press',
      );
      expect(remLast.ok, isFalse);
    });
  });

  group('PlatformAgentBridge MethodChannel tests', () {
    test('handles initial command, deep link, intent command, schema, and detach',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      const channel = MethodChannel('com.ironiq.ironiq_gym_app/agent_test');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      // Mock native side returning multiple queued cold-start commands on attach
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'drainPendingAgentCommands') {
          return [
            'idgaf://agent/switch_routine?routineId=routine_hotel_travel',
            {
              'command': 'set_aggressiveness',
              'aggressiveness': 'conservative',
              'actor': 'cold-start-intent',
            },
          ];
        }
        return null;
      });

      final bridge = PlatformAgentBridge(store.agentController, channel: channel);
      await bridge.attach();
      expect(store.activeRoutineId, equals('routine_hotel_travel'));
      expect(store.aggressiveness, ProgressionAggressiveness.conservative);

      Future<Map<String, dynamic>> invokeFromNative(
        String method, [
        dynamic args,
      ]) async {
        final codec = const StandardMethodCodec();
        final encoded = codec.encodeMethodCall(MethodCall(method, args));
        ByteData? response;
        await messenger.handlePlatformMessage(
          channel.name,
          encoded,
          (data) => response = data,
        );
        final decoded = codec.decodeEnvelope(response!) as String;
        return jsonDecode(decoded) as Map<String, dynamic>;
      }

      final schemaRes = await invokeFromNative('getSchema');
      expect(schemaRes['ok'], isTrue);

      final dlRes = await invokeFromNative(
        'handleDeepLink',
        'idgaf://agent/set_aggressiveness?aggressiveness=aggressive',
      );
      expect(dlRes['ok'], isTrue);
      expect(store.aggressiveness, ProgressionAggressiveness.aggressive);

      final intentRes = await invokeFromNative('handleIntentCommand', {
        'command': 'get_state',
        'actor': 'android-test',
      });
      expect(intentRes['ok'], isTrue);

      final unknownRes = await invokeFromNative('unknownMethod');
      expect(unknownRes['ok'], isFalse);

      bridge.detach();
      messenger.setMockMethodCallHandler(channel, null);
    });
  });

  group('Bulk deep-link batch & ignore_proposal tests', () {
    test(
        'mutating idgaf://agent/batch queues for user confirmation, applies on approve_proposal, and reverts cleanly in 1 tap',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final initialRoutineId = store.activeRoutineId;
      final initialTheme = store.themeMode;
      final initialUnit = store.weightUnit;

      final ops = [
        {
          'command': 'switch_routine',
          'args': {'routineId': 'routine_full_body'},
        },
        {
          'command': 'update_routine_exercise',
          'args': {
            'routineId': 'routine_full_body',
            'dayId': 'day_fb_1',
            'exerciseId': 'ex_leg_press',
            'targetSets': 4,
            'targetReps': 10,
            'restSeconds': 120,
          },
        },
        {
          'command': 'update_routine_exercise',
          'args': {
            'routineId': 'routine_full_body',
            'dayId': 'day_fb_1',
            'exerciseId': 'ex_incline_db_press',
            'targetSets': 4,
            'targetReps': 8,
            'restSeconds': 150,
          },
        },
        {
          'command': 'update_settings',
          'args': {
            'weightUnit': 'kg',
            'themeMode': 'dark',
            'aiRecommendationsEnabled': true,
          },
        },
      ];
      final encodedOps = Uri.encodeQueryComponent(jsonEncode(ops));
      expect(encodedOps.length, greaterThan(AgentSafety.maxStringLength));

      final uri = 'idgaf://agent/batch?actor=bulk-agent&ops=$encodedOps';
      final queuedRes = await store.agentController.handleDeepLink(uri);

      // Must queue for confirmation without mutating state yet
      expect(queuedRes.ok, isTrue);
      expect(queuedRes.command, 'batch');
      expect(queuedRes.auditId, isNotNull);
      expect(queuedRes.data?['queuedForApproval'], isTrue);
      expect(queuedRes.data?['requiresConfirmation'], isTrue);
      expect(queuedRes.data?['total'], 4);
      expect(store.activeRoutineId, initialRoutineId);
      expect(store.themeMode, initialTheme);

      final pending = store.agentAuditLog
          .firstWhere((e) => e.id == queuedRes.auditId);
      expect(pending.status, AgentAuditStatus.proposed);
      expect(pending.action, 'batch');
      expect((pending.payload['opSummaries'] as List).length, 4);

      // User confirms via approve_proposal -> executes all 4 ops
      final approveRes = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': queuedRes.auditId},
      );
      expect(approveRes.ok, isTrue);
      expect(approveRes.data?['total'], 4);
      expect(approveRes.data?['succeeded'], 4);
      expect(approveRes.data?['failed'], 0);
      expect((approveRes.data?['results'] as List).length, 4);

      expect(store.activeRoutineId, 'routine_full_body');
      expect(store.themeMode, AppThemeMode.dark);
      expect(store.weightUnit, WeightUnit.kg);

      final fbDay1 = store.activeRoutine.days
          .firstWhere((d) => d.id == 'day_fb_1');
      final legPress = fbDay1.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      final inclinePress = fbDay1.exercises
          .firstWhere((e) => e.exerciseId == 'ex_incline_db_press');
      expect(legPress.targetSets, 4);
      expect(legPress.targetReps, 10);
      expect(legPress.restSeconds, 120);
      expect(inclinePress.targetSets, 4);
      expect(inclinePress.targetReps, 8);
      expect(inclinePress.restSeconds, 150);

      // 1-tap revert restores entire pre-batch state while preserving audit log
      final revertRes = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': queuedRes.auditId},
      );
      expect(revertRes.ok, isTrue);
      expect(store.activeRoutineId, initialRoutineId);
      expect(store.themeMode, initialTheme);
      expect(store.weightUnit, initialUnit);
      final revertedEntry = store.agentAuditLog
          .firstWhere((e) => e.id == queuedRes.auditId);
      expect(revertedEntry.status, AgentAuditStatus.reverted);
    });

    test('pure read-only batch executes immediately without queueing', () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final res = await store.agentController.executeCommand('batch', {
        'ops': [
          {'command': 'get_state'},
          {'command': 'get_profile'},
        ],
      });
      expect(res.ok, isTrue);
      expect(res.data?['queuedForApproval'], isNull);
      expect(res.data?['total'], 2);
      expect(res.data?['succeeded'], 2);
      expect(store.agentAuditLog, isEmpty);
    });

    test('batch rejects nested batch, >25 ops, empty ops, and forbidden keys fail-fast',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));
      final initialRoutine = store.activeRoutineId;

      // Nested batch rejected before any op runs
      final nestedRes = await store.agentController.executeCommand('batch', {
        'ops': [
          {
            'command': 'switch_routine',
            'args': {'routineId': 'routine_hotel_travel'},
          },
          {
            'command': 'batch',
            'args': {
              'ops': [
                {'command': 'get_state'},
              ],
            },
          },
        ],
      });
      expect(nestedRes.ok, isFalse);
      expect(nestedRes.error, contains('Nested "batch"'));
      expect(store.activeRoutineId, initialRoutine);

      // >25 ops rejected
      final tooManyOps = List.generate(
        AgentSafety.maxBatchOperations + 1,
        (_) => {'command': 'get_state'},
      );
      final tooManyRes = await store.agentController.executeCommand('batch', {
        'ops': tooManyOps,
      });
      expect(tooManyRes.ok, isFalse);
      expect(tooManyRes.error, contains('exceeds maximum'));

      // Empty ops rejected
      final emptyRes = await store.agentController.executeCommand('batch', {
        'ops': <Map<String, dynamic>>[],
      });
      expect(emptyRes.ok, isFalse);

      // Forbidden key inside nested args rejected fail-fast
      final protoRes = await store.agentController.executeCommand('batch', {
        'ops': [
          {
            'command': 'switch_routine',
            'args': {'routineId': 'routine_hotel_travel'},
          },
          {
            'command': 'update_settings',
            'args': {'__proto__': 'polluted'},
          },
        ],
      });
      expect(protoRes.ok, isFalse);
      expect(protoRes.error, contains('Forbidden'));
      expect(store.activeRoutineId, initialRoutine);
    });

    test('approved batch respects stopOnError=true vs stopOnError=false',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final queuedStop = await store.agentController.executeCommand('batch', {
        'stopOnError': true,
        'ops': [
          {
            'command': 'switch_routine',
            'args': {'routineId': 'nonexistent_routine'},
          },
          {
            'command': 'update_settings',
            'args': {'themeMode': 'dark'},
          },
        ],
      });
      expect(queuedStop.ok, isTrue);
      expect(queuedStop.data?['queuedForApproval'], isTrue);

      final stopRes = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': queuedStop.auditId},
      );
      expect(stopRes.ok, isFalse);
      expect(stopRes.data?['executed'], 1);
      expect(stopRes.data?['failed'], 1);
      expect(store.themeMode, isNot(AppThemeMode.dark));

      final queuedCont = await store.agentController.executeCommand('batch', {
        'stopOnError': false,
        'ops': [
          {
            'command': 'switch_routine',
            'args': {'routineId': 'nonexistent_routine'},
          },
          {
            'command': 'update_settings',
            'args': {'themeMode': 'dark'},
          },
        ],
      });
      expect(queuedCont.ok, isTrue);

      final contRes = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': queuedCont.auditId},
      );
      expect(contRes.ok, isFalse);
      expect(contRes.data?['executed'], 2);
      expect(contRes.data?['succeeded'], 1);
      expect(contRes.data?['failed'], 1);
      expect(store.themeMode, AppThemeMode.dark);
    });

    test('ignore_proposal marks pending proposal Ignored and persists across reload',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final prop = await store.agentController.executeCommand(
        'propose_adjustment',
        {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': 75.0,
          'reps': 8,
          'reason': 'Optional deload',
        },
      );
      expect(prop.ok, isTrue);

      final ignoreRes = await store.agentController.handleDeepLink(
        'idgaf://agent/ignore_proposal?auditId=${prop.auditId}',
      );
      expect(ignoreRes.ok, isTrue);
      expect(ignoreRes.auditId, prop.auditId);

      // Ignoring again fails because it is no longer proposed
      final secondIgnore = await store.agentController.executeCommand(
        'ignore_proposal',
        {'auditId': prop.auditId},
      );
      expect(secondIgnore.ok, isFalse);

      // Persists across reload
      final reloaded = GymStore(storage: storage, seedInitialData: true);
      await reloaded.init(now: DateTime.utc(2026, 6, 15));
      final entry =
          reloaded.agentAuditLog.firstWhere((e) => e.id == prop.auditId);
      expect(entry.status, AgentAuditStatus.ignored);
    });

    test(
        'parseUri accepts >1024..8192 bulk URI, rejects >8192, and executeCommand/parseIntentPayload reject deep/sibling/trimmed forbidden keys, nesting >32, and invalid ops',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      // 1) Dart parseUri accepts >1024 && <=8192 batch URI and rejects >8192
      final manyOps = List.generate(
        20,
        (i) => {
          'command': 'update_settings',
          'args': {'trainingPhase': 'Phase$i'},
        },
      );
      final encodedMany = Uri.encodeQueryComponent(jsonEncode(manyOps));
      final longUri = 'idgaf://agent/batch?ops=$encodedMany';
      expect(longUri.length, greaterThan(1024));
      expect(longUri.length, lessThanOrEqualTo(AgentSafety.maxUriLength));
      final parsedLong = AgentDeepLinkParser.parseUri(longUri);
      expect(parsedLong.command, 'batch');
      expect((parsedLong.args['ops'] as String).length,
          equals(jsonEncode(manyOps).length));

      final overLimitUri =
          'idgaf://agent/batch?ops=${'a' * AgentSafety.maxUriLength}';
      expect(
        () => AgentDeepLinkParser.parseUri(overLimitUri),
        throwsA(isA<DeepLinkParseException>()),
      );

      // 2) executeCommand rejects trimmed top-level forbidden key & nested map
      final trimmedKeyRes = await store.agentController.executeCommand(
        'update_settings',
        {' __proto__ ': 'polluted'},
      );
      expect(trimmedKeyRes.ok, isFalse);

      // 3) batch rejects sibling field containing nested forbidden key
      final siblingRes = await store.agentController.executeCommand('batch', {
        'ops': [
          {
            'command': 'get_state',
            'meta': {'__proto__': 'x'},
          },
        ],
      });
      expect(siblingRes.ok, isFalse);

      // 4) Excessive nesting depth (>32) rejected fail-fast
      dynamic deep = {'leaf': 1};
      for (var i = 0; i < 40; i++) {
        deep = {'nested': deep};
      }
      final deepRes = await store.agentController.executeCommand('batch', {
        'ops': [
          {'command': 'get_state', 'args': deep},
        ],
      });
      expect(deepRes.ok, isFalse);

      // 5) parseIntentPayload rejects oversized ops, control-char ops, non-batch ops List, and forbidden key in ops List
      expect(
        () => AgentDeepLinkParser.parseIntentPayload({
          'command': 'batch',
          'ops': 'a' * (AgentSafety.maxUriLength + 1),
        }),
        throwsA(isA<DeepLinkParseException>()),
      );
      expect(
        () => AgentDeepLinkParser.parseIntentPayload({
          'command': 'batch',
          'ops': '[{"command":"get_state"}]\u0000',
        }),
        throwsA(isA<DeepLinkParseException>()),
      );
      expect(
        () => AgentDeepLinkParser.parseIntentPayload({
          'command': 'get_state',
          'ops': [
            {'command': 'get_state'},
          ],
        }),
        throwsA(isA<DeepLinkParseException>()),
      );
      expect(
        () => AgentDeepLinkParser.parseIntentPayload({
          'command': 'batch',
          'ops': [
            {
              'command': 'get_state',
              'args': {'constructor': 'evil'},
            },
          ],
        }),
        throwsA(isA<DeepLinkParseException>()),
      );

      // 6) Unknown op keys (e.g. flat params) and JSON-escaped control chars in keys rejected
      final unknownOpKeyRes = await store.agentController.executeCommand(
        'batch',
        {
          'ops': [
            {'command': 'get_state', 'extra': 1},
          ],
        },
      );
      expect(unknownOpKeyRes.ok, isFalse);
      expect(unknownOpKeyRes.error, contains('Unknown key'));

      final ctrlKeyUri =
          'idgaf://agent/batch?ops=${Uri.encodeQueryComponent(r'[{"command":"update_settings","args":{"reason\u0000":"bad"}}]')}'
          ;
      final ctrlKeyRes = await store.agentController.handleDeepLink(ctrlKeyUri);
      expect(ctrlKeyRes.ok, isFalse);
    });

    test(
        'batch revert preserves post-batch workouts & unrelated body metrics, deletes batch QR metrics, never embeds sessions, and rejects tampered overrides',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final initialMetricCount = store.bodyMetrics.length;
      final initialSessionCount = store.sessions.length;

      // Queue & approve a batch containing settings + QR body measurement
      final queued = await store.agentController.executeCommand('batch', {
        'ops': [
          {
            'command': 'update_settings',
            'args': {'themeMode': 'dark'},
          },
          {
            'command': 'import_qr_measurement',
            'args': {
              'rawQr': 'INBODY|WEIGHT=78.4|BF=14.2|SMM=36.5',
            },
          },
        ],
      });
      expect(queued.ok, isTrue);
      expect(queued.data?['queuedForApproval'], isTrue);

      final approved = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': queued.auditId},
      );
      expect(approved.ok, isTrue);
      expect(store.themeMode, AppThemeMode.dark);
      expect(store.bodyMetrics.length, initialMetricCount + 1);

      // Verify previousState does NOT embed sessions
      final batchEntry =
          store.agentAuditLog.firstWhere((e) => e.id == queued.auditId);
      final domainState =
          batchEntry.previousState?['domainState'] as Map<String, dynamic>?;
      expect(domainState, isNotNull);
      expect(domainState!.containsKey('sessions'), isFalse);
      expect(domainState.containsKey('bodyMetrics'), isFalse);

      // Log a NEW workout and an UNRELATED body metric AFTER batch approval
      await store.startWorkout(store.activeRoutine.days.first);
      await store.finishActiveWorkout();
      expect(store.sessions.length, initialSessionCount + 1);
      final postBatchSessionId = store.sessions.last.id;

      await store.addBodyMetric(weightKg: 79.1, bodyFatPercent: 14.0);
      expect(store.bodyMetrics.length, initialMetricCount + 2);
      final postBatchMetricId = store.bodyMetrics.last.id;

      // Revert the batch -> theme restored, batch QR metric deleted, post-batch workout & unrelated metric PRESERVED
      final reverted = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': queued.auditId},
      );
      expect(reverted.ok, isTrue);
      expect(store.themeMode, isNot(AppThemeMode.dark));
      expect(store.sessions.any((s) => s.id == postBatchSessionId), isTrue);
      expect(store.bodyMetrics.any((m) => m.id == postBatchMetricId), isTrue);
      expect(store.bodyMetrics.length, initialMetricCount + 1);

      // Tampered out-of-bounds override in previousState is rejected on revert
      final tamperedId = 'audit_tampered_batch';
      final badDomain = store.exportPreBatchDomainState();
      badDomain['agentOverrides'] = {
        'ex_barbell_bench_press': {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': 9999.0,
          'reps': 8,
          'reason': 'Tampered',
          'appliedAt': DateTime.utc(2026, 6, 15).toIso8601String(),
          'auditId': 'audit_evil',
        },
      };
      await store.appendAuditEntry(
        AgentAuditEntry(
          id: tamperedId,
          timestamp: DateTime.utc(2026, 6, 15),
          actor: 'attacker',
          action: 'batch',
          summary: 'Tampered batch',
          payload: const {'ops': []},
          previousState: {'domainState': badDomain},
          status: AgentAuditStatus.applied,
        ),
      );
      final tamperedRevert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': tamperedId},
      );
      expect(tamperedRevert.ok, isFalse);
    });

    test(
        'propose_adjustment-only batch lands directly in Inbox without double confirmation, approve_proposal is blocked inside batch, 12-op batch promotes to index 0 & reverts children, and opSummaries are sanitized',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      // 1) 3-op propose_adjustment batch executes immediately (no double confirmation)
      final propBatch = await store.agentController.executeCommand('batch', {
        'ops': [
          {
            'command': 'propose_adjustment',
            'args': {
              'exerciseId': 'ex_barbell_bench_press',
              'weightKg': 75.0,
              'reps': 8,
              'reason': 'Deload #1',
            },
          },
          {
            'command': 'propose_adjustment',
            'args': {
              'exerciseId': 'ex_barbell_back_squat',
              'weightKg': 95.0,
              'reps': 5,
              'reason': 'Deload #2',
            },
          },
          {
            'command': 'propose_adjustment',
            'args': {
              'exerciseId': 'ex_barbell_row',
              'weightKg': 60.0,
              'reps': 10,
              'reason': 'Deload #3',
            },
          },
        ],
      });
      expect(propBatch.ok, isTrue);
      expect(propBatch.data?['queuedForApproval'], isNull);
      expect(propBatch.data?['succeeded'], 3);
      expect(
        store.agentAuditLog
            .where((e) => e.status == AgentAuditStatus.proposed)
            .length,
        3,
      );

      // 2) approve_proposal inside batch is rejected fail-fast
      final pendingId = store.agentAuditLog.first.id;
      final blockedApprove = await store.agentController.executeCommand(
        'batch',
        {
          'ops': [
            {
              'command': 'approve_proposal',
              'args': {'auditId': pendingId},
            },
          ],
        },
      );
      expect(blockedApprove.ok, isFalse);
      expect(blockedApprove.error, contains('approve_proposal'));

      // 3) 12-op approved batch promotes parent to agentAuditLog.first & marks children reverted on revert
      final twelveOps = List.generate(
        12,
        (i) => {
          'command': 'update_settings',
          'args': {'trainingPhase': 'Block ${i + 1}'},
        },
      );
      final queued12 = await store.agentController.executeCommand('batch', {
        'ops': twelveOps,
      });
      expect(queued12.ok, isTrue);
      expect(queued12.data?['queuedForApproval'], isTrue);

      final approved12 = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': queued12.auditId},
      );
      expect(approved12.ok, isTrue);
      expect(store.agentAuditLog.first.id, queued12.auditId);
      expect(store.agentAuditLog.first.status, AgentAuditStatus.applied);
      final childIds =
          (store.agentAuditLog.first.previousState?['childAuditIds'] as List)
              .cast<String>();
      expect(childIds.length, 12);

      final revert12 = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': queued12.auditId},
      );
      expect(revert12.ok, isTrue);
      for (final cid in childIds) {
        final child = store.agentAuditLog.firstWhere((e) => e.id == cid);
        expect(child.status, AgentAuditStatus.reverted);
      }

      // 4) JSON-escaped control chars & huge strings in op args are sanitized in opSummaries
      final hugePhase = 'X' * 500;
      final dirtyRes = await store.agentController.executeCommand('batch', {
        'ops': [
          {
            'command': 'update_settings',
            'args': {'trainingPhase': 'Clean\u0000$hugePhase'},
          },
        ],
      });
      expect(dirtyRes.ok, isTrue);
      final dirtyEntry =
          store.agentAuditLog.firstWhere((e) => e.id == dirtyRes.auditId);
      final opSummaries =
          (dirtyEntry.payload['opSummaries'] as List).cast<String>();
      expect(opSummaries.first.contains('\u0000'), isFalse);
      expect(
        opSummaries.first.length,
        lessThanOrEqualTo(AgentSafety.maxStringLength),
      );
      expect(
        dirtyEntry.summary.length,
        lessThanOrEqualTo(AgentSafety.maxStringLength),
      );
    });
  });
}
