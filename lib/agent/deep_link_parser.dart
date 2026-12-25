import 'agent_safety.dart';

/// Parsed and validated agent command extracted from an `idgaf://agent/...`
/// deep link or Android Intent extras.
class ParsedAgentDeepLink {
  const ParsedAgentDeepLink({
    required this.command,
    required this.args,
    this.actor = 'deep-link',
  });

  final String command;
  final Map<String, dynamic> args;
  final String actor;
}

class DeepLinkParseException implements Exception {
  const DeepLinkParseException(this.message);
  final String message;

  @override
  String toString() => 'DeepLinkParseException: $message';
}

/// Strictly parses `idgaf://agent/<command>?...` URIs and Android Intent maps.
///
/// Rejects unknown schemes/hosts, non-allowlisted commands, prototype-pollution
/// keys, control characters, wrong runtime types, fractional ints, and
/// malformed numeric parameters.
class AgentDeepLinkParser {
  AgentDeepLinkParser._();

  static const String expectedScheme = 'idgaf';
  static const String expectedHost = 'agent';

  static const Set<String> allowedCommands = {
    'get_schema',
    'get_state',
    'list_exercises',
    'get_history',
    'get_body_metrics',
    'get_prediction',
    'preview_rep_adjustment',
    'propose_adjustment',
    'apply_adjustment',
    'approve_proposal',
    'reject_proposal',
    'ignore_proposal',
    'revert_audit_entry',
    'switch_routine',
    'set_aggressiveness',
    'get_audit_log',
    'get_profile',
    'update_profile',
    'get_physique_targets',
    'import_qr_measurement',
    'evaluate_routine_evolution',
    'plan_day_adjustments',
    'apply_routine_swap',
    'update_settings',
    'update_routine_exercise',
    'add_routine_exercise',
    'remove_routine_exercise',
    'batch',
  };

  static const Set<String> _intParams = {
    'reps',
    'desiredReps',
    'fromReps',
    'toReps',
    'limit',
    'expiresAfterSessions',
    'age',
    'minTenureDays',
    'recentWindowDays',
    'targetSets',
    'targetReps',
    'restSeconds',
    'position',
  };

  static const Set<String> _doubleParams = {
    'weightKg',
    'currentWeightKg',
    'heightCm',
    'customTargetWeightKg',
    'customTargetBodyFatPercent',
    'customTargetSmmKg',
  };

  static ParsedAgentDeepLink parseUri(String rawUri) {
    if (rawUri.isEmpty || rawUri.length > AgentSafety.maxUriLength) {
      throw const DeepLinkParseException('URI is empty or exceeds max length.');
    }
    if (AgentSafety.containsControlChars(rawUri)) {
      throw const DeepLinkParseException(
        'URI must not contain control characters.',
      );
    }
    final uri = Uri.tryParse(rawUri.trim());
    if (uri == null) {
      throw const DeepLinkParseException('Malformed URI syntax.');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const DeepLinkParseException('URI must not contain userInfo.');
    }
    if (uri.hasPort) {
      throw const DeepLinkParseException('URI must not specify a port.');
    }
    if (uri.scheme.toLowerCase() != expectedScheme) {
      throw DeepLinkParseException(
        'Invalid scheme "${uri.scheme}". Expected "$expectedScheme".',
      );
    }
    if (uri.host.toLowerCase() != expectedHost) {
      throw DeepLinkParseException(
        'Invalid host "${uri.host}". Expected "$expectedHost".',
      );
    }
    if (uri.pathSegments.length != 1) {
      throw const DeepLinkParseException(
        'Expected exactly one command segment: idgaf://agent/<command>.',
      );
    }

    final command = uri.pathSegments.first.trim();
    if (!allowedCommands.contains(command)) {
      throw DeepLinkParseException('Unknown or disallowed command "$command".');
    }

    final args = <String, dynamic>{};
    var actor = 'deep-link';

    for (final entry in uri.queryParameters.entries) {
      final key = entry.key.trim();
      if (AgentSafety.containsControlChars(entry.key)) {
        throw const DeepLinkParseException(
          'Query parameter keys must not contain control characters.',
        );
      }
      if (key.isEmpty || AgentSafety.forbiddenKeys.contains(key)) {
        throw DeepLinkParseException('Forbidden query key "$key".');
      }
      final String value;
      if (key == 'rawQr') {
        if (AgentSafety.containsUnsafeQrControlChars(entry.value)) {
          throw const DeepLinkParseException(
            'rawQr must not contain unsafe control characters.',
          );
        }
        value = AgentSafety.sanitizeQrPayload(entry.value);
      } else if (key == 'ops') {
        if (AgentSafety.containsControlChars(entry.value)) {
          throw const DeepLinkParseException(
            'Query parameters must not contain control characters.',
          );
        }
        value = AgentSafety.sanitizeText(
          entry.value,
          maxLength: AgentSafety.maxUriLength,
        );
      } else {
        if (AgentSafety.containsControlChars(entry.value)) {
          throw const DeepLinkParseException(
            'Query parameters must not contain control characters.',
          );
        }
        value = AgentSafety.sanitizeText(entry.value);
      }
      if (key == 'actor') {
        if (value.isNotEmpty) actor = value;
        continue;
      }
      args[key] = _coerceStringValue(key, value);
    }

    return ParsedAgentDeepLink(command: command, args: args, actor: actor);
  }

  /// Parses an Android Intent extras map (either containing a `uri` string or
  /// explicit `command` + scalar extras) without unsafe casts.
  static ParsedAgentDeepLink parseIntentPayload(Map<dynamic, dynamic> payload) {
    for (final k in payload.keys) {
      if (k is! String || AgentSafety.forbiddenKeys.contains(k.trim())) {
        throw DeepLinkParseException('Forbidden or non-string payload key "$k".');
      }
    }

    final rawUri = payload['uri'];
    if (rawUri != null) {
      if (rawUri is! String || rawUri.isEmpty) {
        throw const DeepLinkParseException('Intent "uri" must be a non-empty string.');
      }
      final parsed = parseUri(rawUri);
      final rawActor = payload['actor'];
      final actor = rawActor is String
          ? AgentSafety.sanitizeText(rawActor, fallback: 'android-intent')
          : 'android-intent';
      return ParsedAgentDeepLink(
        command: parsed.command,
        args: parsed.args,
        actor: actor,
      );
    }

    final rawCommand = payload['command'];
    if (rawCommand is! String) {
      throw const DeepLinkParseException('Intent "command" must be a string.');
    }
    final command = rawCommand.trim();
    if (!allowedCommands.contains(command)) {
      throw DeepLinkParseException('Unknown or disallowed command "$command".');
    }

    final rawArgs = payload['args'];
    final Map<dynamic, dynamic> sourceMap;
    if (rawArgs != null) {
      if (rawArgs is! Map) {
        throw const DeepLinkParseException('Intent "args" must be a map.');
      }
      sourceMap = rawArgs;
    } else {
      sourceMap = payload;
    }

    final args = <String, dynamic>{};
    for (final entry in sourceMap.entries) {
      if (entry.key is! String) {
        throw const DeepLinkParseException('All intent argument keys must be strings.');
      }
      final key = (entry.key as String).trim();
      if (key == 'command' || key == 'actor' || key == 'uri') continue;
      if (key.isEmpty || AgentSafety.forbiddenKeys.contains(key)) {
        throw DeepLinkParseException('Forbidden key "$key".');
      }
      final val = entry.value;
      if (val == null) continue;
      if (val is num) {
        if (!val.isFinite) {
          throw DeepLinkParseException('Non-finite numeric value for "$key".');
        }
        if (_intParams.contains(key)) {
          if (val is double && val != val.truncateToDouble()) {
            throw DeepLinkParseException(
              'Parameter "$key" must be a whole integer, got $val.',
            );
          }
          args[key] = val.toInt();
        } else if (_doubleParams.contains(key)) {
          args[key] = val.toDouble();
        } else {
          args[key] = val;
        }
      } else if (val is bool) {
        if (_intParams.contains(key) || _doubleParams.contains(key)) {
          throw DeepLinkParseException('Parameter "$key" must be numeric.');
        }
        args[key] = val;
      } else if (val is String) {
        final String cleaned;
        if (key == 'rawQr') {
          cleaned = AgentSafety.sanitizeQrPayload(val);
        } else if (key == 'ops') {
          if (val.length > AgentSafety.maxUriLength) {
            throw const DeepLinkParseException(
              'Parameter "ops" exceeds maximum length.',
            );
          }
          if (AgentSafety.containsControlChars(val)) {
            throw const DeepLinkParseException(
              'Parameter "ops" must not contain control characters.',
            );
          }
          cleaned = val.trim();
        } else {
          cleaned = AgentSafety.sanitizeText(val);
        }
        args[key] = _coerceStringValue(key, cleaned);
      } else if (key == 'ops' && val is List && command == 'batch') {
        if (_containsForbiddenKeyOrExcessiveDepth(val)) {
          throw const DeepLinkParseException(
            'Forbidden key, non-string key, or excessive nesting in "ops".',
          );
        }
        args[key] = val;
      } else {
        throw DeepLinkParseException(
          'Unsupported value type for parameter "$key".',
        );
      }
    }

    final rawActor = payload['actor'];
    if (rawActor != null && rawActor is! String) {
      throw const DeepLinkParseException('Intent "actor" must be a string.');
    }
    final actor = AgentSafety.sanitizeText(
      rawActor as String?,
      fallback: 'android-intent',
    );
    return ParsedAgentDeepLink(command: command, args: args, actor: actor);
  }

  static bool _containsForbiddenKeyOrExcessiveDepth(
    dynamic value, {
    int depth = 0,
  }) {
    if (depth > 32) return true;
    if (value is Map) {
      for (final entry in value.entries) {
        final k = entry.key;
        if (k is! String || AgentSafety.forbiddenKeys.contains(k.trim())) {
          return true;
        }
        if (_containsForbiddenKeyOrExcessiveDepth(
          entry.value,
          depth: depth + 1,
        )) {
          return true;
        }
      }
    } else if (value is List) {
      for (final item in value) {
        if (_containsForbiddenKeyOrExcessiveDepth(item, depth: depth + 1)) {
          return true;
        }
      }
    }
    return false;
  }

  static const Set<String> _boolParams = {
    'dryRun',
    'aiRecommendationsEnabled',
    'stopOnError',
  };

  static dynamic _coerceStringValue(String key, String value) {
    if (_boolParams.contains(key)) {
      final lower = value.toLowerCase();
      if (lower == 'true') return true;
      if (lower == 'false') return false;
      throw DeepLinkParseException(
        'Parameter "$key" must be a boolean ("true" or "false").',
      );
    }
    if (_intParams.contains(key)) {
      final parsed = int.tryParse(value);
      if (parsed == null) {
        throw DeepLinkParseException('Parameter "$key" must be an integer.');
      }
      return parsed;
    }
    if (_doubleParams.contains(key)) {
      final parsed = double.tryParse(value);
      if (parsed == null || !parsed.isFinite) {
        throw DeepLinkParseException(
          'Parameter "$key" must be a finite number.',
        );
      }
      return parsed;
    }
    return value;
  }
}
