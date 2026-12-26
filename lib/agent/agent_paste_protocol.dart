import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'agent_controller.dart';
import 'agent_safety.dart';
import '../models/agent_models.dart';

/// Typed result of executing raw text pasted from an external AI agent.
@immutable
class AgentPasteExecutionResult {
  const AgentPasteExecutionResult({
    required this.ok,
    this.error,
    this.readResults = const [],
    this.readOutputJson,
    this.queuedProposalAuditId,
    this.queuedMutationCount = 0,
    this.queuedSummaries = const [],
    this.totalOps = 0,
  });

  final bool ok;
  final String? error;

  /// Results from any read-only commands executed immediately.
  final List<AgentCommandResult> readResults;

  /// Pretty-printed JSON response for read-only commands, ready to copy back
  /// to the external AI agent in 1 tap. Null if no read commands ran.
  final String? readOutputJson;

  /// Audit ID of the pending Coach AI Inbox proposal queued for any mutating
  /// commands in the pasted payload. Null if no mutating commands were present.
  final String? queuedProposalAuditId;

  /// Number of mutating operations queued into the Coach AI Inbox.
  final int queuedMutationCount;

  /// Human-readable bullet summaries of the queued mutating operations.
  final List<String> queuedSummaries;

  /// Total number of operations parsed from the pasted payload.
  final int totalOps;

  bool get hasReadOutput =>
      readOutputJson != null && readOutputJson!.isNotEmpty;

  bool get hasQueuedMutations =>
      queuedProposalAuditId != null && queuedMutationCount > 0;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        if (error != null) 'error': error,
        'totalOps': totalOps,
        'readCount': readResults.length,
        if (readOutputJson != null) 'readOutputJson': readOutputJson,
        if (queuedProposalAuditId != null)
          'queuedProposalAuditId': queuedProposalAuditId,
        'queuedMutationCount': queuedMutationCount,
        if (queuedSummaries.isNotEmpty) 'queuedSummaries': queuedSummaries,
      };
}

/// Universal Copy-Paste JSON protocol engine for external AI agents (ChatGPT,
/// Claude, Gemini, local LLMs, etc.).
///
/// Security invariant:
/// - Read-only commands execute immediately and return copyable JSON.
/// - EVERY mutating command (even a single write op) ALWAYS queues as a
///   pending approval card in the Coach AI Inbox — nothing mutates silently
///   on paste.
/// - Forbidden keys (`__proto__`, `constructor`, `prototype`), nested `batch`,
///   `approve_proposal`, unknown keys, and >25 ops are rejected fail-fast.
class AgentPasteProtocol {
  AgentPasteProtocol._();

  static const String protocolVersion = 'idgaf-agent-v2';
  static const int maxInputLength = 131072; // 128 KiB
  static const int _maxNestingDepth = 32;
  static const Set<String> _allowedOpKeys = {'command', 'args'};
  static const Set<String> _allowedEnvelopeKeys = {
    'ops',
    'stopOnError',
    'actor',
  };

  static const Set<String> _blockedPasteCommands = {
    'batch',
    'approve_proposal',
    'reject_proposal',
    'ignore_proposal',
    'revert_audit_entry',
  };

  static final RegExp _fencedBlockRegex = RegExp(
    r'```(?:json)?\s*\r?\n([\s\S]*?)```',
    multiLine: true,
    caseSensitive: false,
  );

  /// Parses raw pasted text (plain JSON object, `{"ops": [...]}`, raw JSON
  /// array, or Markdown ```` ```json ... ``` ```` code block inside prose),
  /// executes read-only operations immediately, and queues ALL mutating
  /// operations into the Coach AI Inbox for explicit user confirmation.
  static Future<AgentPasteExecutionResult> executePastedInput(
    AgentController controller,
    String rawText, {
    String actor = 'pasted-agent',
  }) async {
    if (rawText.length > maxInputLength) {
      return const AgentPasteExecutionResult(
        ok: false,
        error: 'Pasted input exceeds maximum allowed size (128 KiB).',
      );
    }
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const AgentPasteExecutionResult(
        ok: false,
        error: 'Pasted input is empty. Paste a JSON command or AI response.',
      );
    }

    final extracted = _extractJsonPayload(trimmed);
    if (extracted.error != null || extracted.decoded == null) {
      return AgentPasteExecutionResult(
        ok: false,
        error: extracted.error ??
            'Could not find a valid JSON command block in the pasted text.',
      );
    }

    final decoded = extracted.decoded;
    if (_containsForbiddenKeyDeep(decoded)) {
      return const AgentPasteExecutionResult(
        ok: false,
        error:
            'Rejected payload: forbidden key (__proto__, constructor, prototype), control character key, or excessive nesting depth.',
      );
    }

    final parsedOps = _normalizeToOps(
      decoded,
      allowedCommands: controller.allowedCommands,
      defaultActor: actor,
    );
    if (parsedOps.error != null || parsedOps.ops == null) {
      return AgentPasteExecutionResult(
        ok: false,
        error: parsedOps.error ?? 'Invalid command payload.',
      );
    }

    final ops = parsedOps.ops!;
    final effectiveActor = AgentSafety.sanitizeText(
      parsedOps.actor,
      fallback: 'pasted-agent',
    );
    final stopOnError = parsedOps.stopOnError;

    // Split into read-only ops (execute immediately) vs mutating ops (ALWAYS queue in Inbox).
    final readOps = <({String command, Map<String, dynamic> args})>[];
    final writeOps = <({String command, Map<String, dynamic> args})>[];
    for (final op in ops) {
      if (controller.isMutatingCommand(op.command)) {
        writeOps.add(op);
      } else {
        readOps.add(op);
      }
    }

    // 1. Execute all read-only ops immediately.
    final readResults = <AgentCommandResult>[];
    var readFailed = 0;
    for (final op in readOps) {
      final res = await controller.executeCommand(
        op.command,
        op.args,
        actor: effectiveActor,
      );
      readResults.add(res);
      if (!res.ok) {
        readFailed++;
        if (stopOnError) break;
      }
    }

    // 2. Queue ALL mutating ops into Coach AI Inbox via `batch` (zero silent mutation).
    // When stopOnError is true and a read op failed, skip queuing writes.
    String? queuedAuditId;
    var queuedSummaries = const <String>[];
    var queuedCount = 0;
    String? writeQueueError;

    if (writeOps.isNotEmpty && !(stopOnError && readFailed > 0)) {
      // Normalize pasted `propose_adjustment` to `apply_adjustment` before
      // queuing via `batch`, so EVERY pasted mutation packet (including
      // single/multi `propose_adjustment` or mixed writes) queues as ONE
      // pending Coach AI Inbox card, applies in 1 tap on Approve (no double
      // approval), and reverts in 1 tap.
      final normalizedWriteOps = writeOps
          .map(
            (op) => {
              'command': op.command == 'propose_adjustment'
                  ? 'apply_adjustment'
                  : op.command,
              'args': op.args,
            },
          )
          .toList();
      final batchRes = await controller.executeCommand(
        'batch',
        {
          'ops': normalizedWriteOps,
          'stopOnError': stopOnError,
        },
        actor: effectiveActor,
      );

      if (batchRes.data?['queuedForApproval'] == true && batchRes.ok) {
        queuedAuditId = batchRes.auditId;
        queuedCount = writeOps.length;
        final auditEntry = batchRes.data?['auditEntry'];
        if (auditEntry is Map &&
            auditEntry['payload'] is Map &&
            auditEntry['payload']['opSummaries'] is List) {
          queuedSummaries = (auditEntry['payload']['opSummaries'] as List)
              .whereType<String>()
              .toList();
        }
      } else {
        // E.g. propose_adjustment-only batch creates pending Inbox proposal(s) directly.
        // Inspect results even on partial failure so counts accurately match Inbox state.
        final resultsList = batchRes.data?['results'];
        if (resultsList is List && resultsList.isNotEmpty) {
          final summaries = <String>[];
          var succeededProposals = 0;
          for (final item in resultsList) {
            if (item is Map && item['ok'] == true) {
              succeededProposals++;
              queuedAuditId ??= item['auditId'] as String?;
              final auditEntry = item['data'] is Map
                  ? (item['data'] as Map)['auditEntry']
                  : null;
              if (auditEntry is Map && auditEntry['summary'] is String) {
                summaries.add(auditEntry['summary'] as String);
              }
            }
          }
          queuedCount = succeededProposals;
          queuedSummaries = summaries;
        }
        if (!batchRes.ok) {
          writeQueueError = batchRes.error ??
              'Failed to queue mutating operations for Coach AI Inbox approval.';
        }
      }
    }

    // 3. Build copyable JSON output if any read ops ran.
    String? readOutputJson;
    if (readResults.isNotEmpty) {
      final responsePayload = <String, dynamic>{
        'protocol': protocolVersion,
        'ok': readFailed == 0 && writeQueueError == null,
        'results': readResults.map((r) => r.toJson()).toList(),
        if (queuedAuditId != null)
          'queuedForApproval': {
            'auditId': queuedAuditId,
            'mutationCount': queuedCount,
            'status': 'proposed',
          },
      };
      readOutputJson =
          const JsonEncoder.withIndent('  ').convert(responsePayload);
    }

    final overallOk = readFailed == 0 && writeQueueError == null;
    final errorMsg = writeQueueError ??
        (readFailed > 0
            ? '$readFailed of ${readOps.length} read command(s) failed.'
            : null);

    return AgentPasteExecutionResult(
      ok: overallOk,
      error: errorMsg,
      readResults: readResults,
      readOutputJson: readOutputJson,
      queuedProposalAuditId: queuedAuditId,
      queuedMutationCount: queuedCount,
      queuedSummaries: queuedSummaries,
      totalOps: ops.length,
    );
  }

  /// Generates a ready-to-paste context bundle containing the live full app
  /// snapshot and the copy-paste JSON command protocol for any external AI.
  static Future<String> buildSnapshotPrompt(
    AgentController controller, {
    int historyLimit = 30,
    int metricsLimit = 30,
  }) async {
    final snapshotRes = await controller.executeCommand(
      'get_full_snapshot',
      {
        'historyLimit': historyLimit,
        'metricsLimit': metricsLimit,
      },
      actor: 'user-copy-context',
    );
    final schemas = controller.getToolSchemas();
    final readNames =
        schemas.where((s) => !s.mutatesState).map((s) => s.name).toList();
    final writeNames = schemas
        .where(
          (s) => s.mutatesState && !_blockedPasteCommands.contains(s.name),
        )
        .map((s) => s.name)
        .toList();

    final prettySnapshot = const JsonEncoder.withIndent('  ')
        .convert(snapshotRes.data ?? const {});

    final buffer = StringBuffer()
      ..writeln('You are coaching me in the IDGAF Gym App (protocol: $protocolVersion).')
      ..writeln(
        'Reply with a ```json``` code block using either a single command '
        '{"command": "<name>", "args": {...}} or a batch {"ops": [{"command": "<name>", "args": {...}}]}.',
      )
      ..writeln(
        'Read commands return JSON I can paste back to you. Write commands always queue in my Coach AI Inbox for 1-tap approval + 1-tap revert.',
      )
      ..writeln()
      ..writeln('Available READ commands: ${readNames.join(', ')}')
      ..writeln('Available WRITE commands: ${writeNames.join(', ')}')
      ..writeln()
      ..writeln('Current full app snapshot:')
      ..writeln('```json')
      ..writeln(prettySnapshot)
      ..writeln('```');
    return buffer.toString();
  }

  /// Returns true when [decoded] looks like an IDGAF command payload
  /// (`{"command": ...}`, `{"ops": ...}`, or `[{"command": ...}, ...]`).
  static bool _isCommandShaped(dynamic decoded) {
    if (decoded is Map) {
      return decoded.containsKey('command') || decoded.containsKey('ops');
    }
    if (decoded is List && decoded.isNotEmpty) {
      final first = decoded.first;
      return first is Map && first.containsKey('command');
    }
    return false;
  }

  /// Extracts a JSON object or array from plain JSON or Markdown code fences.
  static ({dynamic decoded, String? error}) _extractJsonPayload(String raw) {
    // 1. Prefer fenced ```json ... ``` blocks when present.
    // Pick the first command-shaped JSON block; fall back to the first valid
    // JSON object/array block only when none is command-shaped.
    final matches = _fencedBlockRegex.allMatches(raw).toList();
    if (matches.isNotEmpty) {
      dynamic firstValid;
      for (final match in matches) {
        final candidate = (match.group(1) ?? '').trim();
        if (candidate.isEmpty) continue;
        try {
          final parsed = jsonDecode(candidate);
          if (parsed is Map || parsed is List) {
            if (_isCommandShaped(parsed)) {
              return (decoded: parsed, error: null);
            }
            firstValid ??= parsed;
          }
        } catch (_) {
          // Try next fenced block.
        }
      }
      if (firstValid != null) {
        return (decoded: firstValid, error: null);
      }
      return (
        decoded: null,
        error: 'Found Markdown code block(s), but none contained valid JSON.',
      );
    }

    // 2. Try direct JSON parse.
    try {
      final parsed = jsonDecode(raw);
      if (parsed is Map || parsed is List) {
        return (decoded: parsed, error: null);
      }
      return (
        decoded: null,
        error: 'JSON payload must be an object or an array of commands.',
      );
    } catch (_) {
      // Fall through to bounded balanced-brace extraction for prose-wrapped JSON.
    }

    // 3. Fallback: scan bounded balanced `{...}` / `[...]` candidates in prose,
    // skipping non-JSON prose brackets (e.g. `[Day 1]`) and preferring the
    // first command-shaped JSON payload (skipping prose arrays like `[1, 2]`).
    final proseDecoded = _extractBalancedJsonFromProse(raw);
    if (proseDecoded != null) {
      return (decoded: proseDecoded, error: null);
    }

    return (
      decoded: null,
      error:
          'Invalid JSON. Paste a JSON object {"command": "...", "args": {...}}, {"ops": [...]}, or a ```json``` code block.',
    );
  }

  /// Bounded O(N) balanced-delimiter scanner for prose-wrapped JSON.
  /// Enforces nesting depth <= `_maxNestingDepth + 2` and a strict total work
  /// budget so adversarial inputs (e.g. `'{' * 131072`) fail fast without DoS.
  static dynamic _extractBalancedJsonFromProse(String text) {
    const maxTotalSteps = maxInputLength * 4;
    const maxScanDepth = _maxNestingDepth + 2;
    var totalSteps = 0;
    dynamic firstValid;

    var start = 0;
    while (start < text.length && totalSteps < maxTotalSteps) {
      final ch = text[start];
      totalSteps++;
      if (ch != '{' && ch != '[') {
        start++;
        continue;
      }

      final stack = <String>[ch == '{' ? '}' : ']'];
      var inString = false;
      var escaped = false;
      var matchedEnd = -1;
      var exceededDepth = false;

      for (var i = start + 1; i < text.length; i++) {
        totalSteps++;
        if (totalSteps >= maxTotalSteps) break;

        final c = text[i];
        if (inString) {
          if (escaped) {
            escaped = false;
          } else if (c == r'\') {
            escaped = true;
          } else if (c == '"') {
            inString = false;
          }
          continue;
        }
        if (c == '"') {
          inString = true;
        } else if (c == '{') {
          if (stack.length >= maxScanDepth) {
            exceededDepth = true;
            break;
          }
          stack.add('}');
        } else if (c == '[') {
          if (stack.length >= maxScanDepth) {
            exceededDepth = true;
            break;
          }
          stack.add(']');
        } else if (c == '}' || c == ']') {
          if (stack.isEmpty || stack.last != c) break;
          stack.removeLast();
          if (stack.isEmpty) {
            matchedEnd = i;
            break;
          }
        }
      }

      if (exceededDepth) {
        // Advance past the deeply nested opening run so `'{' * N` finishes in O(N).
        while (start < text.length &&
            (text[start] == '{' || text[start] == '[')) {
          start++;
          totalSteps++;
        }
        continue;
      }

      if (matchedEnd > start) {
        final slice = text.substring(start, matchedEnd + 1);
        try {
          final parsed = jsonDecode(slice);
          if (parsed is Map || parsed is List) {
            if (_isCommandShaped(parsed)) {
              return parsed;
            }
            firstValid ??= parsed;
          }
          start = matchedEnd + 1;
          continue;
        } catch (_) {
          // Non-JSON prose bracket like `[Day 1]` — advance past this start.
        }
      }
      start++;
    }
    return firstValid;
  }

  static ({
    List<({String command, Map<String, dynamic> args})>? ops,
    bool stopOnError,
    String actor,
    String? error,
  }) _normalizeToOps(
    dynamic decoded, {
    required Set<String> allowedCommands,
    required String defaultActor,
  }) {
    var stopOnError = false;
    var actor = defaultActor;
    final List<dynamic> rawList;

    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map) {
      if (decoded.containsKey('ops')) {
        for (final key in decoded.keys) {
          final k = key.toString().trim();
          if (!_allowedEnvelopeKeys.contains(k)) {
            return (
              ops: null,
              stopOnError: false,
              actor: defaultActor,
              error:
                  'Unknown envelope key "$k". Allowed keys with "ops" are: ops, stopOnError, actor.',
            );
          }
        }
        final rawStop = decoded['stopOnError'];
        if (rawStop != null && rawStop is! bool) {
          return (
            ops: null,
            stopOnError: false,
            actor: defaultActor,
            error: 'Envelope parameter "stopOnError" must be a boolean.',
          );
        }
        stopOnError = rawStop == true;
        final rawActor = decoded['actor'];
        if (rawActor != null) {
          if (rawActor is! String) {
            return (
              ops: null,
              stopOnError: false,
              actor: defaultActor,
              error: 'Envelope parameter "actor" must be a string.',
            );
          }
          actor = rawActor;
        }
        final opsField = decoded['ops'];
        if (opsField is! List) {
          return (
            ops: null,
            stopOnError: false,
            actor: defaultActor,
            error: 'Parameter "ops" must be a JSON array of command objects.',
          );
        }
        rawList = opsField;
      } else if (decoded.containsKey('command')) {
        rawList = [decoded];
      } else {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error:
              'JSON object must contain either "command" or "ops".',
        );
      }
    } else {
      return (
        ops: null,
        stopOnError: false,
        actor: defaultActor,
        error: 'Payload must be a JSON object or array.',
      );
    }

    if (rawList.isEmpty) {
      return (
        ops: null,
        stopOnError: false,
        actor: defaultActor,
        error: 'Command list must contain at least 1 operation.',
      );
    }
    if (rawList.length > AgentSafety.maxBatchOperations) {
      return (
        ops: null,
        stopOnError: false,
        actor: defaultActor,
        error:
            'Too many operations: ${rawList.length} exceeds maximum of ${AgentSafety.maxBatchOperations}.',
      );
    }

    final ops = <({String command, Map<String, dynamic> args})>[];
    for (var i = 0; i < rawList.length; i++) {
      final rawOp = rawList[i];
      if (rawOp is! Map) {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error: 'Operation #$i must be a JSON object with "command" and optional "args".',
        );
      }
      for (final key in rawOp.keys) {
        final cleanKey = key.toString().trim();
        if (!_allowedOpKeys.contains(cleanKey)) {
          return (
            ops: null,
            stopOnError: false,
            actor: defaultActor,
            error:
                'Unknown key "$cleanKey" in operation #$i. Only "command" and "args" are allowed.',
          );
        }
      }
      final rawCmd = rawOp['command'];
      if (rawCmd is! String || rawCmd.trim().isEmpty) {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error: 'Operation #$i requires a non-empty string "command".',
        );
      }
      final cmd = rawCmd.trim();
      if (cmd == 'batch') {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error:
              'Nested "batch" commands are not allowed (operation #$i). Use a flat {"ops": [...]} array instead.',
        );
      }
      if (_blockedPasteCommands.contains(cmd)) {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error:
              'Governance command "$cmd" cannot be executed via copy-paste (operation #$i). Use the Coach AI Inbox or Audit Log controls directly.',
        );
      }
      if (!allowedCommands.contains(cmd)) {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error: 'Unknown or disallowed command "$cmd" in operation #$i.',
        );
      }

      final rawArgs = rawOp['args'];
      final Map<String, dynamic> opArgs;
      if (rawArgs == null) {
        opArgs = const {};
      } else if (rawArgs is Map) {
        opArgs = Map<String, dynamic>.from(rawArgs);
      } else {
        return (
          ops: null,
          stopOnError: false,
          actor: defaultActor,
          error: 'Operation #$i "args" must be a JSON object.',
        );
      }
      ops.add((command: cmd, args: opArgs));
    }

    return (ops: ops, stopOnError: stopOnError, actor: actor, error: null);
  }

  static bool _containsForbiddenKeyDeep(dynamic value, {int depth = 0}) {
    if (depth > _maxNestingDepth) return true;
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String) return true;
        final trimmed = key.trim();
        if (trimmed.isEmpty ||
            AgentSafety.forbiddenKeys.contains(trimmed) ||
            AgentSafety.containsControlChars(key)) {
          return true;
        }
        if (_containsForbiddenKeyDeep(entry.value, depth: depth + 1)) {
          return true;
        }
      }
    } else if (value is List) {
      for (final item in value) {
        if (_containsForbiddenKeyDeep(item, depth: depth + 1)) return true;
      }
    }
    return false;
  }
}
