import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
