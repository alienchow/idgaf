import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'agent_controller.dart';
import 'agent_paste_protocol.dart';
import 'agent_safety.dart';

/// Exposes `window.IronIQAgent` on Flutter Web via `dart:js_interop`.
///
/// Methods return JS Promises resolving to JSON strings so Playwright and
/// browser agents can call `await window.IronIQAgent.execute(...)` with
/// either a JSON string or a plain JS object.
void registerWebAgentBridgeImpl(AgentController controller) {
  final bridge = JSObject();

  bridge.setProperty(
    'getSchema'.toJS,
    (() {
      return jsonEncode(
        controller.getToolSchemas().map((t) => t.toJson()).toList(),
      ).toJS;
    }).toJS,
  );

  bridge.setProperty(
    'execute'.toJS,
    ((JSString command, [JSAny? rawArgs]) {
      final cmd = command.toDart;
      final parsed = _parseJsArgs(rawArgs);
      if (parsed.error != null) {
        final errorJson = jsonEncode({
          'ok': false,
          'command': cmd,
          'error': parsed.error,
          'safetyClamped': false,
        });
        return Future<JSString>.value(errorJson.toJS).toJS;
      }

      return controller
          .executeCommand(cmd, parsed.args, actor: 'web-agent')
          .then<JSString>((res) => jsonEncode(res.toJson()).toJS)
          .toJS;
    }).toJS,
  );

  bridge.setProperty(
    'executePastedInput'.toJS,
    ((JSString rawText) {
      return AgentPasteProtocol.executePastedInput(
        controller,
        rawText.toDart,
        actor: 'web-agent',
      ).then<JSString>((res) => jsonEncode(res.toJson()).toJS).toJS;
    }).toJS,
  );

  bridge.setProperty(
    'getState'.toJS,
    (() {
      return controller
          .executeCommand('get_state', const {}, actor: 'web-agent')
          .then<JSString>((res) => jsonEncode(res.toJson()).toJS)
          .toJS;
    }).toJS,
  );

  (web.window as JSObject).setProperty('IronIQAgent'.toJS, bridge);
}

({Map<String, dynamic> args, String? error}) _parseJsArgs(JSAny? rawArgs) {
  if (rawArgs == null || rawArgs.isUndefinedOrNull) {
    return (args: const {}, error: null);
  }

  if (rawArgs.isA<JSString>()) {
    final text = (rawArgs as JSString).toDart.trim();
    if (text.isEmpty) return (args: const {}, error: null);
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        return (
          args: const {},
          error: 'argsJson must decode to a JSON object.',
        );
      }
      return _validateMapKeys(decoded);
    } catch (_) {
      return (args: const {}, error: 'Invalid JSON passed in argsJson.');
    }
  }

  final dartified = rawArgs.dartify();
  if (dartified is Map) {
    final converted = <String, dynamic>{};
    for (final entry in dartified.entries) {
      if (entry.key is! String) {
        return (args: const {}, error: 'All argument keys must be strings.');
      }
      final key = entry.key as String;
      if (AgentSafety.forbiddenKeys.contains(key.trim())) {
        return (args: const {}, error: 'Forbidden argument key "$key".');
      }
      converted[key] = entry.value;
    }
    return (args: converted, error: null);
  }

  return (
    args: const {},
    error: 'Arguments must be a JSON object string or plain JS object.',
  );
}

({Map<String, dynamic> args, String? error}) _validateMapKeys(
  Map<String, dynamic> map,
) {
  for (final key in map.keys) {
    if (AgentSafety.forbiddenKeys.contains(key.trim())) {
      return (args: const {}, error: 'Forbidden argument key "$key".');
    }
  }
  return (args: map, error: null);
}
