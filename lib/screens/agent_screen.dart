import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/routine_evolution_engine.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../storage/text_file_picker.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/store_scope.dart';

const String kSampleFitNotesCsv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-12-20,Flat Barbell Bench Press,Chest,82.5,kgs,8,,,,Top working set
2026-12-20,Flat Barbell Bench Press,Chest,82.5,kgs,8,,,,
2026-12-20,T-Bar Row,Back,45,kgs,10,,,,Strict form
2026-12-20,Rope Push Down,Triceps,21.25,kgs,12,,,,Fractional cable plate
2026-12-20,Incline Treadmill Walk,Cardio,,,,1500,m,00:15:00,Zone 2 cooldown''';

/// Coach AI & Agent Console screen:
/// Storyboard C's Coach AI UI harmonized in Storyboard A's Braun Paper Ledger
/// palette (`#F4F3EF` canvas, `#FFFFFF` `1px` `#E5E3DC` hairline cards,
/// minimalist vector icon badges, clean tabular before→after stat-diff arrows).
class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key});

  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  final TextEditingController _argsCtrl = TextEditingController(
    text:
        '{"exerciseId": "ex_barbell_bench_press", "weightKg": 75, "reps": 8, "reason": "Deload 10% for shoulder recovery"}',
  );
  final TextEditingController _deepLinkCtrl = TextEditingController(
    text: 'idgaf://agent/switch_routine?routineId=routine_hotel_travel',
  );

  String _selectedCommand = 'propose_adjustment';
  String? _lastOutput;
  bool _lastOk = true;
  bool _showConsole = false;
  bool _showSchemas = false;
  final Set<String> _dismissedSwapKeys = <String>{};

  @override
  void dispose() {
    _argsCtrl.dispose();
    _deepLinkCtrl.dispose();
    super.dispose();
  }

  Future<AgentCommandResult> _executeCommand(
    GymStore store,
    String command,
    Map<String, dynamic> args,
  ) async {
    final result = await store.agentController.executeCommand(
      command,
      args,
      actor: 'coach-ai',
    );
    if (mounted) {
      setState(() {
        _lastOk = result.ok;
        _lastOutput = const JsonEncoder.withIndent('  ').convert(result.toJson());
      });
    }
    return result;
  }

  Future<void> _runCustomCommand(GymStore store) async {
    Map<String, dynamic> args = {};
    final raw = _argsCtrl.text.trim();
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) {
          setState(() {
            _lastOk = false;
            _lastOutput = 'Args JSON must be an object {...}.';
          });
          return;
        }
        args = decoded;
      } catch (e) {
        setState(() {
          _lastOk = false;
          _lastOutput = 'Invalid JSON args: $e';
        });
        return;
      }
    }
    await _executeCommand(store, _selectedCommand, args);
  }

  Future<void> _runDeepLink(GymStore store) async {
    final result = await store.agentController.handleDeepLink(
      _deepLinkCtrl.text.trim(),
      actorOverride: 'console-deeplink',
    );
    if (!mounted) return;
    setState(() {
      _lastOk = result.ok;
      _lastOutput = const JsonEncoder.withIndent('  ').convert(result.toJson());
    });
  }

  Future<void> _showFitNotesImportSheet(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _FitNotesImportSheet(
        store: store,
        pickCsvFile: TextFilePicker.pickCsv,
      ),
    );
  }

  Future<void> _showExportDialog(
    BuildContext context, {
    required String title,
    required String content,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          height: 260,
          child: SingleChildScrollView(
            child: SelectableText(
              content,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: IronIQPalette.of(context).inkPrimary,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              var copied = false;
              try {
                await Clipboard.setData(ClipboardData(text: content));
                copied = true;
              } catch (_) {
                copied = false;
              }
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      copied
                          ? '$title copied to clipboard.'
                          : 'Clipboard unavailable; select text manually.',
                    ),
                  ),
                );
              }
            },
            child: const Text('Copy All'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showJsonImportSheet(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _JsonImportSheet(
        store: store,
        pickJsonFile: TextFilePicker.pickJson,
      ),
    );
  }

  String _formatRelativeTime(DateTime timestamp) {
    final diff = DateTime.now().difference(timestamp);
    if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${timestamp.month}/${timestamp.day}';
  }

  String _formatActorLabel(String actor) {
    final clean = actor.trim().toLowerCase();
    return switch (clean) {
      'coach-ai' => 'Coach AI',
      'deep-link' || 'console-deeplink' => 'Deep Link',
      'android-intent' => 'Android Intent',
      'web-agent' || 'agent' || 'bulk-agent' || 'mobile-coach' =>
        'Connected Agent',
      _ => _titleCaseSlug(actor, fallback: 'Connected Agent'),
    };
  }

  String _formatActionLabel(String action) {
    return switch (action.trim().toLowerCase()) {
      'propose_adjustment' => 'Load Adjustment',
      'apply_adjustment' => 'Load Override',
      'batch' => 'Bulk Update',
      'update_settings' => 'Preferences',
      'switch_routine' => 'Routine Switch',
      'update_routine_exercise' => 'Routine Edit',
      'add_routine_exercise' => 'Add Exercise',
      'remove_routine_exercise' => 'Remove Exercise',
      'apply_routine_swap' => 'Exercise Swap',
      'set_aggressiveness' => 'Progression Pace',
      'update_profile' => 'Profile',
      'import_qr_measurement' => 'Body Scan QR',
      _ => _titleCaseSlug(action, fallback: 'Agent Action'),
    };
  }

  String _titleCaseSlug(String raw, {required String fallback}) {
    final words = raw
        .trim()
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return fallback;
    return words
        .map((w) => w.length == 1
            ? w.toUpperCase()
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  String _proposalTitle(AgentAuditEntry entry) {
    if (entry.action == 'batch') {
      final ops = entry.payload['ops'];
      final count = ops is List ? ops.length : 0;
      return count > 0
          ? 'Bulk Update Proposal ($count ${count == 1 ? 'action' : 'actions'})'
          : 'Bulk Update Proposal';
    }
    return switch (entry.action) {
      'propose_adjustment' => 'Load Adjustment Proposal',
      _ => 'Agent Proposal',
    };
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final schemas = store.agentController.getToolSchemas();
    final unit = store.weightUnit;
    final palette = IronIQPalette.of(context);

    final pendingProposals = store.agentAuditLog
        .where((e) => e.status == AgentAuditStatus.proposed)
        .toList();

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Coach AI', style: IronIQTheme.screenTitle),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: palette.semanticSuccess,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Online · Personal Assistant',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IronIQTheme.bodySecondary.copyWith(
                                color: palette.inkSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                palette.iconBadge(
                  Icons.auto_awesome_rounded,
                  size: 40,
                  iconSize: 20,
                ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              key: const Key('agent-list-view'),
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Coach Inbox (real pending proposals + Inbox Zero)
                  Column(
                    key: const Key('coach-inbox-section'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Text(
                                  'Inbox',
                                  style: IronIQTheme.cardTitle.copyWith(
                                    color: palette.inkPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: pendingProposals.isNotEmpty
                                          ? palette.accentSignalTint
                                          : palette.semanticSuccessTint,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      pendingProposals.isNotEmpty
                                          ? '${pendingProposals.length} unread'
                                          : 'All caught up',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: pendingProposals.isNotEmpty
                                            ? palette.accentSignal
                                            : palette.semanticSuccess,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (pendingProposals.length > 1) ...[
                            const SizedBox(width: 6),
                            TextButton(
                              key: const Key('inbox-mark-all-read-btn'),
                              onPressed: () async {
                                final count =
                                    await store.ignoreAllPendingProposals();
                                if (!context.mounted || count == 0) return;
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Marked $count proposals as read.',
                                      ),
                                    ),
                                  );
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: palette.inkSecondary,
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Mark all read',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (pendingProposals.isEmpty)
                        Container(
                          key: const Key('coach-inbox-empty'),
                          width: double.infinity,
                          decoration: palette.cardDecoration(),
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              palette.iconBadge(
                                Icons.check_circle_outline_rounded,
                                size: 40,
                                iconSize: 20,
                                backgroundColor: palette.semanticSuccessTint,
                                iconColor: palette.semanticSuccess,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'All caught up',
                                      style: IronIQTheme.cardTitle.copyWith(
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'No pending Coach AI proposals. New recommendations appear here when your workouts trigger a signal or an agent sends a proposal.',
                                      style: IronIQTheme.bodySecondary.copyWith(
                                        color: palette.inkSecondary,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ...pendingProposals.map(
                          (entry) {
                            final rawBatchList = entry.payload['opSummaries'];
                            final batchSummaries = entry.action == 'batch' &&
                                    rawBatchList is List
                                ? rawBatchList.whereType<String>().toList()
                                : const <String>[];
                            return Container(
                              key: Key('coach-inbox-item-${entry.id}'),
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: palette.cardDecoration(),
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 7),
                                        child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: palette.accentSignal,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _proposalTitle(entry),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: IronIQTheme.cardTitle.copyWith(
                                            color: palette.inkPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_formatActorLabel(entry.actor)} · ${_formatRelativeTime(entry.timestamp)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: IronIQTheme.bodySecondary.copyWith(
                                      color: palette.inkSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  if (batchSummaries.isNotEmpty) ...[
                                    Text(
                                      'Review these changes before updating your plan · 1-tap reversible',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: palette.inkSecondary,
                                        height: 1.35,
                                      ),
                                    ),
                                    Builder(
                                      builder: (context) {
                                        final visible =
                                            batchSummaries.take(5).toList();
                                        final extra = batchSummaries.length -
                                            visible.length;
                                        return Container(
                                          key: Key(
                                            'inbox-batch-preview-${entry.id}',
                                          ),
                                          width: double.infinity,
                                          margin:
                                              const EdgeInsets.only(top: 10),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.surfaceSubtle,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: palette.borderHairline,
                                              width: 1,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              for (var i = 0;
                                                  i < visible.length;
                                                  i++)
                                                Padding(
                                                  padding: EdgeInsets.only(
                                                    bottom:
                                                        i < visible.length - 1 ||
                                                                extra > 0
                                                            ? 4
                                                            : 0,
                                                  ),
                                                  child: Text(
                                                    '• ${visible[i]}',
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: palette.inkPrimary,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ),
                                              if (extra > 0)
                                                Text(
                                                  '+ $extra more ${extra == 1 ? 'action' : 'actions'}',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: palette.inkSecondary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ] else
                                    Text(
                                      entry.summary,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: palette.inkPrimary,
                                        height: 1.4,
                                      ),
                                    ),
                                if (entry.safetyNotes != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    entry.safetyNotes!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: palette.semanticWarning,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton(
                                        key: Key('inbox-approve-${entry.id}'),
                                        onPressed: () async {
                                          final res = await _executeCommand(
                                            store,
                                            'approve_proposal',
                                            {'auditId': entry.id},
                                          );
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  res.ok
                                                      ? (entry.action == 'batch'
                                                          ? 'Bulk update approved and applied.'
                                                          : 'Proposal approved and applied.')
                                                      : (res.error ??
                                                          'Could not approve proposal.'),
                                                ),
                                              ),
                                            );
                                        },
                                        style: FilledButton.styleFrom(
                                          backgroundColor: palette.accentSignal,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(0, 44),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                        ),
                                        child: Semantics(
                                          label: 'Approve proposal ${entry.id}',
                                          excludeSemantics: true,
                                          child: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              'Approve',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton(
                                        key: Key('inbox-reject-${entry.id}'),
                                        onPressed: () async {
                                          await _executeCommand(
                                            store,
                                            'reject_proposal',
                                            {'auditId': entry.id},
                                          );
                                        },
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor: palette.surfaceCard,
                                          foregroundColor: palette.inkPrimary,
                                          side: BorderSide(
                                            color: palette.borderStrong,
                                            width: 1.0,
                                          ),
                                          minimumSize: const Size(0, 44),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                        ),
                                        child: Semantics(
                                          label: 'Reject proposal ${entry.id}',
                                          excludeSemantics: true,
                                          child: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              'Reject',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextButton(
                                        key: Key('inbox-ignore-${entry.id}'),
                                        onPressed: () async {
                                          await _executeCommand(
                                            store,
                                            'ignore_proposal',
                                            {'auditId': entry.id},
                                          );
                                        },
                                        style: TextButton.styleFrom(
                                          backgroundColor:
                                              palette.surfaceSubtle,
                                          foregroundColor: palette.inkSecondary,
                                          minimumSize: const Size(0, 44),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          shape: const StadiumBorder(),
                                        ),
                                        child: Semantics(
                                          label:
                                              'Mark proposal ${entry.id} as read and ignore',
                                          excludeSemantics: true,
                                          child: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.mark_email_read_outlined,
                                                  size: 16,
                                                ),
                                                SizedBox(width: 4),
                                                Text(
                                                  'Ignore',
                                                  maxLines: 1,
                                                  softWrap: false,
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // 2. Clean Outline Import FitNotes CSV Pill CTA
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton.icon(
                      key: const Key('import-fitnotes-btn'),
                      onPressed: () => _showFitNotesImportSheet(context, store),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: palette.surfaceCard,
                        foregroundColor: palette.inkPrimary,
                        side: BorderSide(
                          color: palette.borderStrong,
                          width: 1.0,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.upload_file_rounded, size: 19),
                      label: Semantics(
                        label: 'Import FitNotes CSV workout history',
                        excludeSemantics: true,
                        child: const Text('Import FitNotes CSV'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 4b. Routine Stability & Evolution Card (3.5-month plateau gate)
                  _RoutineEvolutionCard(
                    report: store.evaluateActiveRoutineEvolution(),
                    dismissedSwapKeys: _dismissedSwapKeys,
                    onKeepCurrent: (rec) {
                      setState(() {
                        _dismissedSwapKeys.add(
                          '${rec.routineId}|${rec.dayId}|${rec.exerciseId}',
                        );
                      });
                    },
                    onApplySwap: (rec) async {
                      final replacementId = rec.recommendedReplacementId;
                      if (replacementId == null) return;
                      final result = await _executeCommand(
                        store,
                        'apply_routine_swap',
                        {
                          'routineId': rec.routineId,
                          'dayId': rec.dayId,
                          'fromExerciseId': rec.exerciseId,
                          'toExerciseId': replacementId,
                          'reason': rec.rationale,
                        },
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              result.ok
                                  ? 'Swapped ${rec.exerciseName} → ${rec.recommendedReplacementName ?? replacementId} (audited & revertible).'
                                  : (result.error ?? 'Could not apply swap.'),
                            ),
                          ),
                        );
                    },
                  ),

                  // 5. Active Agent Overrides
                  if (store.agentOverrides.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Active Overrides',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: IronIQPalette.of(context).inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...store.agentOverrides.values.map((ov) {
                      final ex = store.exerciseById(ov.exerciseId);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: IronIQPalette.of(context).cardDecoration(
                          borderColor:
                              IronIQPalette.of(context).semanticInfo.withValues(alpha: 0.35),
                        ),
                        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                        child: Row(
                          children: [
                            IronIQPalette.of(context).iconBadge(
                              Icons.bolt_rounded,
                              size: 36,
                              iconSize: 18,
                              backgroundColor: IronIQPalette.of(context).semanticInfoTint,
                              iconColor: IronIQPalette.of(context).semanticInfo,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${ex?.name ?? ov.exerciseId}: ${unit.formatWeight(ov.weightKg)} ${unit.label} × ${ov.reps}',
                                    style: IronIQTheme.tabularNumeric.copyWith(
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    ov.reason,
                                    style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: Key('clear-override-${ov.exerciseId}'),
                              onPressed: () async {
                                if (ov.auditId.isNotEmpty) {
                                  final res = await store.agentController
                                      .executeCommand(
                                    'revert_audit_entry',
                                    {'auditId': ov.auditId},
                                    actor: 'coach-ai',
                                  );
                                  if (!res.ok) {
                                    await store.clearAgentOverride(
                                      ov.exerciseId,
                                    );
                                  }
                                } else {
                                  await store.clearAgentOverride(ov.exerciseId);
                                }
                              },
                              child: const Text('Revert'),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],

                  // 6. Audit Log
                  if (store.agentAuditLog.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Audit Log (${store.agentAuditLog.length})',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: IronIQPalette.of(context).inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...store.agentAuditLog.take(10).map((entry) {
                      final (Color bg, Color fg) = switch (entry.status) {
                        AgentAuditStatus.proposed => (
                            IronIQPalette.of(context).accentSignalTint,
                            IronIQPalette.of(context).accentSignal,
                          ),
                        AgentAuditStatus.applied => (
                            IronIQPalette.of(context).semanticSuccessTint,
                            IronIQPalette.of(context).semanticSuccess,
                          ),
                        AgentAuditStatus.reverted => (
                            IronIQPalette.of(context).semanticInfoTint,
                            IronIQPalette.of(context).semanticInfo,
                          ),
                        AgentAuditStatus.rejected => (
                            IronIQPalette.of(context).semanticDangerTint,
                            IronIQPalette.of(context).semanticDanger,
                          ),
                        AgentAuditStatus.ignored => (
                            IronIQPalette.of(context).surfaceSubtle,
                            IronIQPalette.of(context).inkSecondary,
                          ),
                      };
                      return Container(
                        key: Key('audit-entry-${entry.id}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: IronIQPalette.of(context).cardDecoration(),
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    entry.status.label,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: fg,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${_formatActionLabel(entry.action)} · ${_formatActorLabel(entry.actor)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: IronIQTheme.bodySecondary.copyWith(
                                      color: IronIQPalette.of(context).inkSecondary,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              entry.summary,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: IronIQPalette.of(context).inkPrimary,
                              ),
                            ),
                            if (entry.safetyNotes != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                entry.safetyNotes!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: IronIQPalette.of(context).semanticWarning,
                                ),
                              ),
                            ],
                            if (entry.status == AgentAuditStatus.applied) ...[
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                key: Key('revert-audit-${entry.id}'),
                                onPressed: () => _executeCommand(
                                  store,
                                  'revert_audit_entry',
                                  {'auditId': entry.id},
                                ),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(48, 44),
                                ),
                                icon: const Icon(Icons.undo_rounded, size: 17),
                                label: Semantics(
                                  label: 'Revert agent action ${entry.id}',
                                  excludeSemantics: true,
                                  child: const Text('Revert Change'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ],

                  const SizedBox(height: 18),

                  // 7. Interactive Agent Command Bar & Deep Links (Expandable)
                  Container(
                    key: const Key('agent-simulator-card'),
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () =>
                              setState(() => _showConsole = !_showConsole),
                          child: Row(
                            children: [
                              IronIQPalette.of(context).iconBadge(
                                Icons.terminal_rounded,
                                size: 36,
                                iconSize: 18,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Agent Command Console',
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        color: IronIQPalette.of(context).inkPrimary,
                                      ),
                                    ),
                                    Text(
                                      'Run commands, deep links & schemas',
                                      style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                _showConsole
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                color: IronIQPalette.of(context).inkSecondary,
                              ),
                            ],
                          ),
                        ),
                        if (_showConsole) ...[
                          const SizedBox(height: 12),
                          const Divider(),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ActionChip(
                                key: const Key('agent-preset-deload'),
                                label: const Text('Propose Bench -10%'),
                                onPressed: () {
                                  final pred = store.predictBaselineForExercise(
                                    'ex_barbell_bench_press',
                                    desiredReps: 8,
                                  );
                                  final deloadKg = double.parse(
                                    (pred.recommendedWeightKg * 0.9)
                                        .toStringAsFixed(1),
                                  );
                                  _executeCommand(store, 'propose_adjustment', {
                                    'exerciseId': 'ex_barbell_bench_press',
                                    'weightKg': deloadKg,
                                    'reps': 8,
                                    'reason':
                                        'Deload bench press 10% for recovery',
                                  });
                                },
                              ),
                              ActionChip(
                                key: const Key('agent-preset-hotel'),
                                label: const Text('Switch to Hotel'),
                                onPressed: () => _executeCommand(
                                  store,
                                  'switch_routine',
                                  {'routineId': 'routine_hotel_travel'},
                                ),
                              ),
                              ActionChip(
                                key: const Key('agent-preset-targets'),
                                label: const Text('Get Targets'),
                                onPressed: () => _executeCommand(
                                  store,
                                  'get_physique_targets',
                                  const {},
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _selectedCommand,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Command',
                              isDense: true,
                            ),
                            items: schemas
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s.name,
                                    child: Text(
                                      '${s.name}${s.mutatesState ? ' (mutates)' : ''}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedCommand = v);
                              }
                            },
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('agent-args-input'),
                            controller: _argsCtrl,
                            maxLines: 3,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Arguments (JSON)',
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              key: const Key('agent-execute-btn'),
                              onPressed: () => _runCustomCommand(store),
                              child: Semantics(
                                label: 'Execute agent command',
                                excludeSemantics: true,
                                child: const Text('Execute Command'),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('agent-deeplink-input'),
                            controller: _deepLinkCtrl,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Deep Link (idgaf://agent/...)',
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              key: const Key('agent-run-deeplink-btn'),
                              onPressed: () => _runDeepLink(store),
                              child: const Text('Run Deep Link'),
                            ),
                          ),
                          if (_lastOutput != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              key: const Key('agent-command-output'),
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: IronIQPalette.of(context).darkPill,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: SelectableText(
                                _lastOutput!,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: _lastOk
                                      ? const Color(0xFF6EE7B7)
                                      : const Color(0xFFFCA5A5),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                setState(() => _showSchemas = !_showSchemas),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Text(
                                    'Tool Schemas (${schemas.length})',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: IronIQPalette.of(context).inkSecondary,
                                    ),
                                  ),
                                  const Spacer(),
                                  Icon(
                                    _showSchemas
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    size: 18,
                                    color: IronIQPalette.of(context).inkSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_showSchemas)
                            ...schemas.map(
                              (tool) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      tool.name,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: IronIQPalette.of(context).inkPrimary,
                                      ),
                                    ),
                                    Text(
                                      tool.description,
                                      style: IronIQTheme.bodySecondary
                                          .copyWith(fontSize: 12.5),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 8. Preferences & Data Export Card
                  Container(
                    key: const Key('settings-data-card'),
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IronIQPalette.of(context).iconBadge(
                              Icons.tune_rounded,
                              size: 36,
                              iconSize: 18,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Preferences & Data',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IronIQTheme.cardTitle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Appearance',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: IronIQPalette.of(context).inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<AppThemeMode>(
                            key: const Key('appearance-mode-selector'),
                            showSelectedIcon: false,
                            style: SegmentedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              textStyle: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            segments: const [
                              ButtonSegment(
                                value: AppThemeMode.light,
                                icon: Icon(Icons.light_mode_outlined, size: 15),
                                label: Text(
                                  'Light',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                              ButtonSegment(
                                value: AppThemeMode.dark,
                                icon: Icon(Icons.dark_mode_outlined, size: 15),
                                label: Text(
                                  'Dark',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                              ButtonSegment(
                                value: AppThemeMode.system,
                                icon: Icon(
                                  Icons.brightness_auto_outlined,
                                  size: 15,
                                ),
                                label: Text(
                                  'System',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ],
                            selected: {store.themeMode},
                            onSelectionChanged: (sel) =>
                                store.setThemeMode(sel.first),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Weight Unit',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: IronIQPalette.of(context).inkPrimary,
                                ),
                              ),
                            ),
                            SegmentedButton<WeightUnit>(
                              segments: const [
                                ButtonSegment(
                                  value: WeightUnit.kg,
                                  label: Text('kg'),
                                ),
                                ButtonSegment(
                                  value: WeightUnit.lb,
                                  label: Text('lb'),
                                ),
                              ],
                              selected: {store.weightUnit},
                              onSelectionChanged: (sel) =>
                                  store.setWeightUnit(sel.first),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Material(
                          color: IronIQPalette.of(context).surfaceCard,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: IronIQPalette.of(context).borderHairline,
                              width: 1,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: SwitchListTile(
                            key: const Key('global-ai-recommendations-switch'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 2,
                            ),
                            activeThumbColor: Colors.white,
                            activeTrackColor:
                                IronIQPalette.of(context).accentSignal,
                            title: Text(
                              'AI Recommendations',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: IronIQPalette.of(context).inkPrimary,
                              ),
                            ),
                            subtitle: Text(
                              'Turn off to revert to previous workout numbers',
                              style: TextStyle(
                                fontSize: 12,
                                color: IronIQPalette.of(context).inkSecondary,
                              ),
                            ),
                            value: store.aiRecommendationsEnabled,
                            onChanged: (v) =>
                                store.setAiRecommendationsEnabled(v),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'AI Progression Pace',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: IronIQPalette.of(context).inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: ProgressionAggressiveness.values.map((agg) {
                            return ChoiceChip(
                              label: Text(agg.label),
                              selected: store.aggressiveness == agg,
                              onSelected: (_) => store.setAggressiveness(agg),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        const Divider(),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('export-fitnotes-btn'),
                                  onPressed: () => _showExportDialog(
                                    context,
                                    title: 'FitNotes CSV Export',
                                    content: store.exportFitNotesCsv(),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.download_rounded,
                                    size: 17,
                                  ),
                                  label: const Text(
                                    'Export CSV',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('export-json-btn'),
                                  onPressed: () => _showExportDialog(
                                    context,
                                    title: 'IDGAF JSON Backup',
                                    content: store.exportStateJson(),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  icon:
                                      const Icon(Icons.code_rounded, size: 17),
                                  label: const Text(
                                    'Export JSON',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('import-json-btn'),
                                  onPressed: () =>
                                      _showJsonImportSheet(context, store),
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.restore_rounded,
                                    size: 17,
                                  ),
                                  label: const Text(
                                    'Import JSON',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('clear-workout-history-btn'),
                                  onPressed: () async {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text(
                                          'Clear Workout History?',
                                        ),
                                        content: const Text(
                                          'Deletes all logged workouts so you can start fresh or import cleanly from FitNotes. Routines and body metrics are kept.',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.of(ctx).pop(false),
                                            child: const Text('Cancel'),
                                          ),
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  IronIQPalette.of(ctx)
                                                      .semanticDanger,
                                            ),
                                            onPressed: () =>
                                                Navigator.of(ctx).pop(true),
                                            child: const Text('Clear History'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirmed == true) {
                                      await store.clearWorkoutHistory();
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Workout history cleared. Ready for FitNotes import.',
                                            ),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    foregroundColor: IronIQPalette.of(context)
                                        .semanticDanger,
                                  ),
                                  icon: const Icon(
                                    Icons.delete_sweep_outlined,
                                    size: 17,
                                  ),
                                  label: const Text(
                                    'Clear History',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FitNotesImportSheet extends StatefulWidget {
  const _FitNotesImportSheet({
    required this.store,
    this.pickCsvFile,
  });

  final GymStore store;
  final Future<PickedTextFile?> Function()? pickCsvFile;

  @override
  State<_FitNotesImportSheet> createState() => _FitNotesImportSheetState();
}

class _FitNotesImportSheetState extends State<_FitNotesImportSheet> {
  final TextEditingController _csvCtrl = TextEditingController();
  bool _replaceExisting = false;
  bool _isPicking = false;
  bool _isImporting = false;
  bool _hasCompletedImport = false;
  String? _pickedFileName;
  String? _pickedFileContent;
  int _pickedLineCount = 0;
  int _pickedByteLength = 0;
  String? _status;
  bool _isError = false;

  bool get _isBusy => _isPicking || _isImporting;

  @override
  void initState() {
    super.initState();
    _csvCtrl.addListener(_onCsvTextChanged);
  }

  void _onCsvTextChanged() {
    if (!mounted) return;
    if (_hasCompletedImport) {
      setState(() => _hasCompletedImport = false);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _csvCtrl.removeListener(_onCsvTextChanged);
    _csvCtrl.dispose();
    super.dispose();
  }

  String _formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> _pickFile() async {
    if (_isBusy) return;
    setState(() {
      _isPicking = true;
      _status = null;
      _isError = false;
    });

    try {
      final picker = widget.pickCsvFile ?? TextFilePicker.pickCsv;
      final picked = await picker();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _isPicking = false);
        return;
      }

      // Bypass TextField and clipboard completely so large FitNotes exports
      // never lag Android's IME or suffer platform clipboard truncation.
      final normalizedContent = TextFilePicker.stripUtf8Bom(picked.content);
      final lineCount = TextFilePicker.countLines(normalizedContent);
      final byteLength = TextFilePicker.utf8ByteLength(normalizedContent);

      _csvCtrl.clear();
      setState(() {
        _isPicking = false;
        _hasCompletedImport = false;
        _pickedFileName = picked.fileName;
        _pickedFileContent = normalizedContent;
        _pickedLineCount = lineCount;
        _pickedByteLength = byteLength;
        _status = null;
        _isError = false;
      });
    } on TextFilePickerException catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _isError = true;
        _status = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _isError = true;
        _status = 'Could not read the selected CSV file.';
      });
    }
  }

  void _clearPickedFile() {
    if (_isBusy) return;
    _csvCtrl.clear();
    setState(() {
      _hasCompletedImport = false;
      _pickedFileName = null;
      _pickedFileContent = null;
      _pickedLineCount = 0;
      _pickedByteLength = 0;
      _status = null;
      _isError = false;
    });
  }

  Future<void> _import() async {
    if (_isBusy) return;
    final raw =
        TextFilePicker.stripUtf8Bom(_pickedFileContent ?? _csvCtrl.text).trim();
    if (raw.isEmpty) {
      setState(() {
        _isError = true;
        _status =
            'Choose a FitNotes CSV file or paste it below before importing.';
      });
      return;
    }
    setState(() {
      _isImporting = true;
      _status = null;
      _isError = false;
    });
    try {
      final res = await widget.store.importFitNotesCsv(
        raw,
        replaceExisting: _replaceExisting,
      );
      if (!mounted) return;
      if (res.sessions.isEmpty && res.rowsImported == 0) {
        setState(() {
          _isError = true;
          _status = res.warnings.isNotEmpty
              ? res.warnings.take(2).join(' ')
              : 'No valid FitNotes rows found. Check CSV header and format.';
        });
        return;
      }
      final sessionLabel = res.sessions.length == 1
          ? '1 session'
          : '${res.sessions.length} sessions';
      final rowLabel = res.rowsImported == 1
          ? '1 set row'
          : '${res.rowsImported} set rows';
      final customLabel = res.newCustomExercises.isNotEmpty
          ? (res.newCustomExercises.length == 1
              ? ', 1 new custom exercise'
              : ', ${res.newCustomExercises.length} new custom exercises')
          : '';
      setState(() {
        _isError = false;
        _hasCompletedImport = true;
        _status = 'Imported $sessionLabel, $rowLabel$customLabel.';
      });
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final hasPickedFile = _pickedFileName != null;
    final hasInput = hasPickedFile || _csvCtrl.text.trim().isNotEmpty;
    final dataRows = _pickedLineCount > 1 ? _pickedLineCount - 1 : 0;
    final countLabel = dataRows > 0
        ? (dataRows == 1 ? '1 row' : '$dataRows rows')
        : (_pickedLineCount == 1 ? '1 line' : '$_pickedLineCount lines');

    final subtitleText = _hasCompletedImport
        ? 'Workout history updated on this device.'
        : hasPickedFile
            ? 'CSV file loaded locally. Review options and tap Import CSV.'
            : 'Choose a FitNotes CSV file from your phone, or paste rows below.';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Import FitNotes CSV',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitleText,
              style: IronIQTheme.bodySecondary
                  .copyWith(color: palette.inkSecondary),
            ),
            const SizedBox(height: 14),
            if (hasPickedFile) ...[
              Container(
                key: const Key('fitnotes-selected-file-banner'),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.borderHairline, width: 1),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.iconContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.description_outlined,
                        size: 20,
                        color: palette.accentSignal,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _pickedFileName!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$countLabel · ${_formatFileSize(_pickedByteLength)} · ${_hasCompletedImport ? 'Imported' : 'Ready to import'}',
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.3,
                              color: _hasCompletedImport
                                  ? palette.semanticSuccess
                                  : palette.inkSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('fitnotes-clear-file-btn'),
                      tooltip: 'Clear selected file',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        Icons.close,
                        size: 20,
                        color: palette.inkSecondary,
                      ),
                      onPressed: _isBusy ? null : _clearPickedFile,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('pick-fitnotes-csv-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.inkPrimary,
                    side: BorderSide(color: palette.borderStrong, width: 1),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Semantics(
                    label: 'Choose FitNotes CSV file',
                    excludeSemantics: true,
                    child: Text(
                      _isPicking ? 'Opening Files…' : 'Choose Different File',
                    ),
                  ),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const Key('pick-fitnotes-csv-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentSignal,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 20),
                  label: Semantics(
                    label: 'Choose FitNotes CSV file',
                    excludeSemantics: true,
                    child:
                        Text(_isPicking ? 'Opening Files…' : 'Choose CSV File'),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'OR PASTE CSV',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                        color: palette.inkMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('fitnotes-csv-input'),
                controller: _csvCtrl,
                minLines: 2,
                maxLines: 3,
                enabled: !_isBusy,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: palette.inkPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Paste FitNotes CSV rows here (optional)…',
                  hintStyle: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: palette.inkMuted,
                  ),
                  filled: true,
                  fillColor: palette.surfaceSubtle,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Material(
              color: palette.surfaceCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: palette.borderHairline, width: 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                key: const Key('fitnotes-replace-existing-checkbox'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: palette.accentSignal,
                title: Text(
                  'Replace existing workout history',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: palette.inkPrimary,
                  ),
                ),
                subtitle: Text(
                  'Clears current sessions before importing',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.inkSecondary,
                  ),
                ),
                value: _replaceExisting,
                onChanged: _isBusy
                    ? null
                    : (v) => setState(() {
                          _replaceExisting = v ?? false;
                          _hasCompletedImport = false;
                        }),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (!hasPickedFile) ...[
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        key: const Key('fitnotes-load-sample-btn'),
                        onPressed: _isBusy
                            ? null
                            : () {
                                _csvCtrl.text = kSampleFitNotesCsv;
                                setState(() {
                                  _hasCompletedImport = false;
                                  _status = null;
                                  _isError = false;
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        child: Semantics(
                          label: 'Load sample FitNotes CSV',
                          excludeSemantics: true,
                          child: const Text('Load Sample'),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: const Key('fitnotes-run-import-btn'),
                      onPressed: _isBusy
                          ? null
                          : _hasCompletedImport
                              ? () => Navigator.of(context).pop()
                              : _import,
                      style: FilledButton.styleFrom(
                        backgroundColor: _hasCompletedImport
                            ? palette.darkPill
                            : hasInput
                                ? palette.accentSignal
                                : palette.surfaceSubtle,
                        foregroundColor: _hasCompletedImport
                            ? palette.darkPillInk
                            : hasInput
                                ? Colors.white
                                : palette.inkMuted,
                        side: (!_hasCompletedImport && !hasInput)
                            ? BorderSide(
                                color: palette.borderHairline,
                                width: 1,
                              )
                            : BorderSide.none,
                        elevation: 0,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Semantics(
                        label: _hasCompletedImport
                            ? 'Done'
                            : 'Run FitNotes CSV import',
                        excludeSemantics: true,
                        child: Text(
                          _isImporting
                              ? 'Importing…'
                              : _hasCompletedImport
                                  ? 'Done'
                                  : 'Import CSV',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: _isError
                      ? palette.semanticDangerTint
                      : palette.semanticSuccessTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _isError
                        ? palette.semanticDanger.withValues(alpha: 0.35)
                        : palette.semanticSuccess.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: Text(
                  _status!,
                  key: const Key('fitnotes-import-status'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _isError
                        ? palette.semanticDanger
                        : palette.semanticSuccess,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JsonImportSheet extends StatefulWidget {
  const _JsonImportSheet({
    required this.store,
    this.pickJsonFile,
  });

  final GymStore store;
  final Future<PickedTextFile?> Function()? pickJsonFile;

  @override
  State<_JsonImportSheet> createState() => _JsonImportSheetState();
}

class _JsonImportSheetState extends State<_JsonImportSheet> {
  final TextEditingController _jsonCtrl = TextEditingController();
  bool _isPicking = false;
  bool _isImporting = false;
  String? _pickedFileName;
  String? _pickedFileContent;
  int _pickedByteLength = 0;
  String? _error;

  bool get _isBusy => _isPicking || _isImporting;

  @override
  void initState() {
    super.initState();
    _jsonCtrl.addListener(_onJsonTextChanged);
  }

  void _onJsonTextChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _jsonCtrl.removeListener(_onJsonTextChanged);
    _jsonCtrl.dispose();
    super.dispose();
  }

  String _formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> _pickFile() async {
    if (_isBusy) return;
    setState(() {
      _isPicking = true;
      _error = null;
    });

    try {
      final picker = widget.pickJsonFile ?? TextFilePicker.pickJson;
      final picked = await picker();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _isPicking = false);
        return;
      }

      final normalizedContent = TextFilePicker.stripUtf8Bom(picked.content);
      final byteLength = TextFilePicker.utf8ByteLength(normalizedContent);

      _jsonCtrl.clear();
      setState(() {
        _isPicking = false;
        _pickedFileName = picked.fileName;
        _pickedFileContent = normalizedContent;
        _pickedByteLength = byteLength;
        _error = null;
      });
    } on TextFilePickerException catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _error = 'Could not read the selected JSON file.';
      });
    }
  }

  void _clearPickedFile() {
    if (_isBusy) return;
    _jsonCtrl.clear();
    setState(() {
      _pickedFileName = null;
      _pickedFileContent = null;
      _pickedByteLength = 0;
      _error = null;
    });
  }

  Future<void> _import() async {
    if (_isBusy) return;
    final raw =
        TextFilePicker.stripUtf8Bom(_pickedFileContent ?? _jsonCtrl.text)
            .trim();
    if (raw.isEmpty) {
      setState(
        () => _error = 'Choose a JSON backup file or paste it below.',
      );
      return;
    }
    setState(() {
      _isImporting = true;
      _error = null;
    });
    try {
      final ok = await widget.store.importStateJson(raw);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('IDGAF backup restored successfully.')),
        );
      } else {
        setState(() => _error = 'Invalid or unsupported IDGAF JSON backup.');
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final hasPickedFile = _pickedFileName != null;
    final hasInput = hasPickedFile || _jsonCtrl.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Import IDGAF JSON Backup',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasPickedFile
                  ? 'JSON backup loaded locally. Tap Restore Backup to apply.'
                  : 'Choose an IDGAF JSON backup file from your phone, or paste JSON below.',
              style: IronIQTheme.bodySecondary
                  .copyWith(color: palette.inkSecondary),
            ),
            const SizedBox(height: 14),
            if (hasPickedFile) ...[
              Container(
                key: const Key('json-selected-file-banner'),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.borderHairline, width: 1),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.iconContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.data_object_outlined,
                        size: 20,
                        color: palette.accentSignal,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _pickedFileName!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_formatFileSize(_pickedByteLength)} · Ready to restore',
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.3,
                              color: palette.inkSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('json-clear-file-btn'),
                      tooltip: 'Clear selected file',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        Icons.close,
                        size: 20,
                        color: palette.inkSecondary,
                      ),
                      onPressed: _isBusy ? null : _clearPickedFile,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('pick-json-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.inkPrimary,
                    side: BorderSide(color: palette.borderStrong, width: 1),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Semantics(
                    label: 'Choose JSON backup file',
                    excludeSemantics: true,
                    child: Text(
                      _isPicking ? 'Opening Files…' : 'Choose Different File',
                    ),
                  ),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const Key('pick-json-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentSignal,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 20),
                  label: Semantics(
                    label: 'Choose JSON backup file',
                    excludeSemantics: true,
                    child: Text(
                      _isPicking ? 'Opening Files…' : 'Choose JSON File',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'OR PASTE JSON',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                        color: palette.inkMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('json-backup-input'),
                controller: _jsonCtrl,
                minLines: 2,
                maxLines: 3,
                enabled: !_isBusy,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: palette.inkPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Paste backup JSON here (optional)…',
                  hintStyle: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: palette.inkMuted,
                  ),
                  filled: true,
                  fillColor: palette.surfaceSubtle,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.semanticDangerTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: palette.semanticDanger.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: Text(
                  _error!,
                  key: const Key('json-import-error'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.semanticDanger,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const Key('json-restore-backup-btn'),
                onPressed: _isBusy ? null : _import,
                style: FilledButton.styleFrom(
                  backgroundColor:
                      hasInput ? palette.accentSignal : palette.surfaceSubtle,
                  foregroundColor: hasInput ? Colors.white : palette.inkMuted,
                  side: !hasInput
                      ? BorderSide(color: palette.borderHairline, width: 1)
                      : BorderSide.none,
                  elevation: 0,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(_isImporting ? 'Restoring…' : 'Restore Backup'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutineEvolutionCard extends StatelessWidget {
  const _RoutineEvolutionCard({
    required this.report,
    required this.dismissedSwapKeys,
    required this.onKeepCurrent,
    required this.onApplySwap,
  });

  final RoutineEvolutionReport report;
  final Set<String> dismissedSwapKeys;
  final ValueChanged<RoutineEvolutionRecommendation> onKeepCurrent;
  final ValueChanged<RoutineEvolutionRecommendation> onApplySwap;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final visibleSwaps = report.swapCandidates
        .where(
          (c) => !dismissedSwapKeys
              .contains('${c.routineId}|${c.dayId}|${c.exerciseId}'),
        )
        .toList(growable: false);
    final monthsWindow = (report.minTenureDays / 30).toStringAsFixed(1);
    final hasSwaps = visibleSwaps.isNotEmpty;

    return Container(
      key: const Key('routine-evolution-card'),
      width: double.infinity,
      decoration: palette.cardDecoration(
        borderColor: hasSwaps
            ? palette.accentSignal.withValues(alpha: 0.35)
            : palette.borderHairline,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              palette.iconBadge(
                hasSwaps
                    ? Icons.swap_horiz_rounded
                    : Icons.lock_clock_rounded,
                size: 36,
                iconSize: 18,
                backgroundColor: hasSwaps
                    ? palette.accentSignalTint
                    : palette.semanticSuccessTint,
                iconColor:
                    hasSwaps ? palette.accentSignal : palette.semanticSuccess,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Routine Stability & Evolution',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.cardTitle.copyWith(
                        fontSize: 15.5,
                        height: 1.25,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${report.routineName} · $monthsWindow-mo plateau gate',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.bodySecondary.copyWith(
                        fontSize: 12.5,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: hasSwaps
                      ? palette.accentSignalTint
                      : palette.semanticSuccessTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  hasSwaps
                      ? '${visibleSwaps.length} Swap${visibleSwaps.length == 1 ? '' : 's'}'
                      : 'Locked',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: hasSwaps
                        ? palette.accentSignal
                        : palette.semanticSuccess,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!hasSwaps) ...[
            Text(
              'Routine Locked for Observable Progress',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'All ${report.evaluations.length} lifts are progressing or within the $monthsWindow-month mesocycle window — no random swaps.',
              style: IronIQTheme.bodySecondary.copyWith(
                color: palette.inkSecondary,
                height: 1.4,
              ),
            ),
          ] else ...[
            Text(
              'Keeping ${report.evaluations.length - visibleSwaps.length}/${report.evaluations.length} lifts locked for observable progress. Optional rotation for ${report.minTenureDays}+ day plateaus:',
              style: IronIQTheme.bodySecondary.copyWith(
                color: palette.inkSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            ...visibleSwaps.map((rec) {
              final replacementName =
                  rec.recommendedReplacementName ??
                  rec.recommendedReplacementId ??
                  'Replacement';
              final rawTrend =
                  rec.e1RmTrendPercent.isFinite ? rec.e1RmTrendPercent : 0.0;
              final trend = rawTrend.abs() < 0.05 ? 0.0 : rawTrend;
              final trendSign = trend >= 0 ? '+' : '';
              final trendLabel = 'e1RM $trendSign${trend.toStringAsFixed(1)}%';
              final trendBad = trend <= 0.5;

              return Container(
                key: Key('routine-swap-card-${rec.dayId}-${rec.exerciseId}'),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.borderHairline, width: 1.0),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _EvolutionMetaChip(
                          label: rec.dayName,
                          bg: palette.surfaceCard,
                          fg: palette.inkSecondary,
                          borderColor: palette.borderHairline,
                        ),
                        _EvolutionMetaChip(
                          label: '${rec.tenureDays}d tenure',
                          bg: palette.surfaceCard,
                          fg: palette.inkSecondary,
                          borderColor: palette.borderHairline,
                          tabular: true,
                        ),
                        _EvolutionMetaChip(
                          label: trendLabel,
                          bg: trendBad
                              ? palette.semanticWarningTint
                              : palette.semanticSuccessTint,
                          fg: trendBad
                              ? palette.semanticWarning
                              : palette.semanticSuccess,
                          tabular: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          rec.exerciseName,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: palette.inkSecondary,
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 15,
                          color: palette.accentSignal,
                        ),
                        Text(
                          replacementName,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: palette.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      rec.rationale,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: palette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            key: Key(
                              'keep-routine-swap-${rec.dayId}-${rec.exerciseId}',
                            ),
                            onPressed: () => onKeepCurrent(rec),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: palette.surfaceCard,
                              foregroundColor: palette.inkPrimary,
                              side: BorderSide(
                                color: palette.borderStrong,
                                width: 1.0,
                              ),
                              minimumSize: const Size(0, 42),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text(
                              'Keep Current',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            key: Key(
                              'apply-routine-swap-${rec.dayId}-${rec.exerciseId}',
                            ),
                            onPressed: () => onApplySwap(rec),
                            style: FilledButton.styleFrom(
                              backgroundColor: palette.accentSignal,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 42),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text(
                              'Apply Swap',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _EvolutionMetaChip extends StatelessWidget {
  const _EvolutionMetaChip({
    required this.label,
    required this.bg,
    required this.fg,
    this.borderColor,
    this.tabular = false,
  });

  final String label;
  final Color bg;
  final Color fg;
  final Color? borderColor;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: borderColor != null
            ? Border.all(color: borderColor!, width: 1.0)
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
          color: fg,
        ),
      ),
    );
  }
}

