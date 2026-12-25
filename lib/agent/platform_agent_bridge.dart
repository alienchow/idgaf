import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'agent_controller.dart';

/// Connects the Dart [AgentController] to the native Android Kotlin
/// `MainActivity` / `AgentIntentReceiver` over a [MethodChannel].
class PlatformAgentBridge {
  PlatformAgentBridge(
    this._controller, {
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.ironiq.ironiq_gym_app/agent';

  final AgentController _controller;
  final MethodChannel _channel;
  bool _attached = false;

  /// Attaches the method call handler and drains ALL cold-start deep links
  /// or intents queued by Android before Flutter initialized.
  Future<void> attach() async {
    if (_attached || kIsWeb) return;
    _attached = true;

    _channel.setMethodCallHandler(_handleMethodCall);

    try {
      final drained =
          await _channel.invokeMethod<dynamic>('drainPendingAgentCommands');
      if (drained is List) {
        for (final item in drained) {
          await _dispatchNativePayload(item);
        }
        return;
      }
      if (drained != null) {
        await _dispatchNativePayload(drained);
        return;
      }
    } on MissingPluginException {
      // Safe fallback in headless unit tests or non-Android platforms.
      return;
    } on PlatformException {
      // Fall through to legacy single-item method if needed.
    }

    try {
      final initialPayload =
          await _channel.invokeMethod<dynamic>('getInitialAgentCommand');
      if (initialPayload != null) {
        await _dispatchNativePayload(initialPayload);
      }
    } on MissingPluginException {
      // Safe fallback in headless unit tests or non-Android platforms.
    }
  }

  Future<void> _dispatchNativePayload(dynamic payload) async {
    if (payload is String && payload.isNotEmpty) {
      await _controller.handleDeepLink(
        payload,
        actorOverride: 'android-intent',
      );
    } else if (payload is Map) {
      await _controller.handleIntentPayload(
        Map<dynamic, dynamic>.from(payload),
      );
    }
  }

  Future<String> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'handleDeepLink':
        final uri = call.arguments as String? ?? '';
        final result = await _controller.handleDeepLink(
          uri,
          actorOverride: 'android-intent',
        );
        return jsonEncode(result.toJson());

      case 'handleIntentCommand':
        final rawArgs = call.arguments;
        final payload = rawArgs is Map
            ? Map<dynamic, dynamic>.from(rawArgs)
            : <dynamic, dynamic>{};
        final result = await _controller.handleIntentPayload(payload);
        return jsonEncode(result.toJson());

      case 'getSchema':
        final result = await _controller.executeCommand(
          'get_schema',
          const {},
          actor: 'android-intent',
        );
        return jsonEncode(result.toJson());

      default:
        return jsonEncode({
          'ok': false,
          'command': call.method,
          'error': 'Unsupported platform agent method "${call.method}".',
        });
    }
  }

  void detach() {
    if (!_attached) return;
    _channel.setMethodCallHandler(null);
    _attached = false;
  }
}
