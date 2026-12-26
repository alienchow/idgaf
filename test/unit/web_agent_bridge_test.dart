@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/web_agent_bridge.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:web/web.dart' as web;

void main() {
  test('window.IronIQAgent handles JSON strings, plain JS objects, and errors',
      () async {
    final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
    await store.init(now: DateTime.utc(2026, 6, 15));
    registerWebAgentBridge(store.agentController);

    final agent = (web.window as JSObject).getProperty('IronIQAgent'.toJS)
        as JSObject;

    // 1. getSchema()
    final schemaJson =
        (agent.callMethod('getSchema'.toJS) as JSString).toDart;
    final schema = jsonDecode(schemaJson) as List<dynamic>;
    expect(schema.length, greaterThanOrEqualTo(14));

    // 2. execute() with JSON string
    final strPromise = agent.callMethod(
      'execute'.toJS,
      'apply_adjustment'.toJS,
      jsonEncode({
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 85.0,
        'reps': 6,
      }).toJS,
    ) as JSPromise<JSString>;
    final strRes = jsonDecode((await strPromise.toDart).toDart)
        as Map<String, dynamic>;
    expect(strRes['ok'], isTrue);

    // 3. execute() with plain JS Object (Playwright-style)
    final jsObj = JSObject();
    jsObj.setProperty('exerciseId'.toJS, 'ex_barbell_bench_press'.toJS);
    jsObj.setProperty('desiredReps'.toJS, 8.toJS);
    final objPromise = agent.callMethod(
      'execute'.toJS,
      'get_prediction'.toJS,
      jsObj,
    ) as JSPromise<JSString>;
    final objRes = jsonDecode((await objPromise.toDart).toDart)
        as Map<String, dynamic>;
    expect(objRes['ok'], isTrue);
    expect(objRes['data']['recommendedWeightKg'], isA<num>());

    // 4. execute() with invalid JSON string resolves to structured JSON error (not undefined!)
    final badJsonPromise = agent.callMethod(
      'execute'.toJS,
      'get_state'.toJS,
      '{bad json'.toJS,
    ) as JSPromise<JSString>;
    final badJsonRes = jsonDecode((await badJsonPromise.toDart).toDart)
        as Map<String, dynamic>;
    expect(badJsonRes['ok'], isFalse);

    // 5. execute() with non-object JSON ("[]") resolves to structured error
    final arrayJsonPromise = agent.callMethod(
      'execute'.toJS,
      'get_state'.toJS,
      '[]'.toJS,
    ) as JSPromise<JSString>;
    final arrayRes = jsonDecode((await arrayJsonPromise.toDart).toDart)
        as Map<String, dynamic>;
    expect(arrayRes['ok'], isFalse);

    // 6. executePastedInput() queues mutating ops in Inbox (no silent mutation)
    final pastePromise = agent.callMethod(
      'executePastedInput'.toJS,
      '{"command":"switch_routine","args":{"routineId":"routine_hotel_travel"}}'
          .toJS,
    ) as JSPromise<JSString>;
    final pasteRes = jsonDecode((await pastePromise.toDart).toDart)
        as Map<String, dynamic>;
    expect(pasteRes['ok'], isTrue);
    expect(pasteRes['queuedMutationCount'], equals(1));
    expect(store.activeRoutineId, isNot(equals('routine_hotel_travel')));
  });
}
