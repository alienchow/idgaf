import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/hypertrophy_science_engine.dart';
import '../engine/routine_evolution_engine.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/store_scope.dart';
import 'agent_bridge_screen.dart';
import 'nutrition_screen.dart';
import 'settings_screen.dart';

/// Dedicated Coach AI Personal Trainer tab:
/// - Coach AI Inbox (pending recommendations & bulk update proposals with
///   1-tap Approve / Reject / Ignore)
/// - Phase, Deload & Nutrition Science Card (Cut / Maintain / Lean Bulk,
///   Spiering deload readiness, FFM/BW protein, hormonal fat floor, ergogenics)
/// - Weekly Fractional Volume Card (Pelland et al. 2026 1.0× direct / 0.5× synergist)
/// - Routine Stability & Evolution (3.5-month plateau gate)
/// - Active Overrides
/// - Coaching Activity / Audit Log (with 1-tap Revert)
///
/// Preferences, FitNotes CSV / JSON imports live in `SettingsScreen`, and
/// the copy-paste JSON protocol lives in `AgentBridgeScreen`.
class AgentScreen extends StatefulWidget {
  const AgentScreen({
    super.key,
    this.onOpenCoachInbox,
  });

  final VoidCallback? onOpenCoachInbox;

  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  final Set<String> _dismissedSwapKeys = <String>{};
  final Set<String> _expandedBatchIds = <String>{};
  final Set<String> _expandedAuditBatchIds = <String>{};
  bool _showActualWeeklyVolume = false;

  Future<AgentCommandResult> _executeCommand(
    GymStore store,
    String command,
    Map<String, dynamic> args,
  ) async {
    return store.agentController.executeCommand(
      command,
      args,
      actor: 'coach-ai',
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
      'pasted-agent' => 'Agent Bridge',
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
      'create_routine' => 'Create Routine',
      'delete_routine' => 'Delete Routine',
      'rename_routine' => 'Rename Routine',
      'add_routine_day' => 'Add Day',
      'remove_routine_day' => 'Remove Day',
      'reorder_routine_days' => 'Reorder Days',
      'reorder_routine_exercises' => 'Reorder Exercises',
      'update_routine_exercise' => 'Routine Edit',
      'update_routine_cardio' => 'Routine Cardio',
      'add_routine_exercise' => 'Add Exercise',
      'remove_routine_exercise' => 'Remove Exercise',
      'apply_routine_swap' => 'Exercise Swap',
      'set_aggressiveness' => 'Progression Pace',
      'update_subgroup_bias' => 'Subgroup Bias',
      'update_profile' => 'Profile',
      'log_body_measurement' => 'Body Metric',
      'delete_body_measurement' => 'Delete Metric',
      'add_custom_exercise' => 'Custom Exercise',
      'delete_workout_session' => 'Delete Session',
      'import_qr_measurement' => 'Body Scan QR',
      _ => _titleCaseSlug(action, fallback: 'Agent Action'),
    };
  }

  static const Set<String> _upperAcronyms = {
    'ai',
    'qr',
    'pr',
    'rir',
    'ffm',
    'id',
    'rpg',
  };

  String _titleCaseSlug(String raw, {required String fallback}) {
    final words = raw
        .trim()
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return fallback;
    return words.map((w) {
      final lower = w.toLowerCase();
      if (_upperAcronyms.contains(lower)) return lower.toUpperCase();
      return w.length == 1
          ? w.toUpperCase()
          : '${w[0].toUpperCase()}${lower.substring(1)}';
    }).join(' ');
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
    final unit = store.weightUnit;
    final palette = IronIQPalette.of(context);

    final pendingProposals = store.agentAuditLog
        .where((e) => e.status == AgentAuditStatus.proposed)
        .toList();
    final scienceReport = store.computeScienceInsights();
    final safetyProposals = store.activeSafetySwapProposals();
    final subgroupProposals = store.activeSubgroupSuggestions(scienceReport);
    final totalInboxCount = pendingProposals.length +
        safetyProposals.length +
        subgroupProposals.length;

    return SafeArea(
      top: false,
      bottom: false,
      child: Column(
        children: [
          // Sub-header: Coach AI + Agent Bridge shortcut pill
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Coach AI',
                        style: TextStyle(
                          fontFamily: IronIQTheme.fontFamily,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.4,
                          color: palette.inkPrimary,
                          height: 1.15,
                        ),
                      ),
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
                              'Personal Trainer',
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
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 170),
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton.icon(
                        key: const Key('open-agent-bridge-btn'),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AgentBridgeScreen(
                                onOpenCoachInbox: widget.onOpenCoachInbox ??
                                    () => Navigator.of(context).pop(),
                              ),
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          backgroundColor: palette.surfaceCard,
                          foregroundColor: palette.inkPrimary,
                          side: BorderSide(
                            color: palette.borderStrong,
                            width: 1.0,
                          ),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.terminal_rounded, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Agent Bridge',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              key: const Key('agent-list-view'),
              padding: EdgeInsets.fromLTRB(
                18,
                4,
                18,
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 0. Active Injury Guard Summary Pill (when temporary injuries are active)
                  if (store.userProfile.activeInjuries.isNotEmpty) ...[
                    _CoachActiveInjuryPill(
                      injuries: store.userProfile.activeInjuries,
                      onManage: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SettingsScreen(
                              onOpenCoachInbox: widget.onOpenCoachInbox,
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 1. Coach Inbox (pending proposals + live subgroup proposals + Inbox Zero)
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
                                      color: totalInboxCount > 0
                                          ? palette.accentSignalTint
                                          : palette.semanticSuccessTint,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      totalInboxCount > 0
                                          ? '$totalInboxCount unread'
                                          : 'All caught up',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: totalInboxCount > 0
                                            ? palette.accentSignal
                                            : palette.semanticSuccess,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (totalInboxCount > 1) ...[
                            const SizedBox(width: 6),
                            Flexible(
                              flex: 0,
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 130),
                                child: TextButton(
                                  key: const Key('inbox-mark-all-read-btn'),
                                  onPressed: () async {
                                    final count = await store
                                        .ignoreAllPendingProposals();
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
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Mark all read',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (totalInboxCount == 0)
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
                                      'No pending Coach AI proposals. New recommendations appear here when your workouts trigger a signal or an external agent sends a plan.',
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
                      else ...[
                        ...safetyProposals.map((sp) {
                          final isSwap = sp.actionType == 'swap' &&
                              sp.recommendedExerciseId != null;
                          final isTrim = sp.actionType == 'trim_budget' &&
                              sp.recommendedTargetSets != null;
                          final dotColor = sp.isContraindicated ||
                                  sp.injuryAdjustment?.triggeringInjury
                                          ?.severityZone ==
                                      SeverityZone.severe
                              ? palette.semanticDanger
                              : palette.semanticWarning;
                          final categoryLabel = isTrim
                              ? 'Coach AI · Session Budget Cap · ${sp.dayName}'
                              : 'Coach AI · Injury & Guardrail Guard · ${sp.dayName}';
                          return Container(
                            key: Key(
                              'inbox-safety-${sp.dayId}-${sp.exerciseId}-${sp.actionType}',
                            ),
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: palette.cardDecoration(),
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 7),
                                      child: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: dotColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            sp.headline,
                                            style: IronIQTheme.cardTitle
                                                .copyWith(
                                              color: palette.inkPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            categoryLabel,
                                            style: IronIQTheme.bodySecondary
                                                .copyWith(
                                              color: dotColor,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  sp.rationale,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: palette.inkSecondary,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton(
                                        key: Key(
                                          'inbox-safety-approve-${sp.dayId}-${sp.exerciseId}-${sp.actionType}',
                                        ),
                                        onPressed: () async {
                                          final res = isSwap
                                              ? await _executeCommand(
                                                  store,
                                                  'apply_routine_swap',
                                                  {
                                                    'routineId': sp.routineId,
                                                    'dayId': sp.dayId,
                                                    'fromExerciseId':
                                                        sp.exerciseId,
                                                    'toExerciseId':
                                                        sp.recommendedExerciseId!,
                                                    'reason': sp.rationale,
                                                  },
                                                )
                                              : isTrim
                                                  ? await _executeCommand(
                                                      store,
                                                      'update_routine_exercise',
                                                      {
                                                        'routineId':
                                                            sp.routineId,
                                                        'dayId': sp.dayId,
                                                        'exerciseId':
                                                            sp.exerciseId,
                                                        'targetSets': sp
                                                            .recommendedTargetSets!,
                                                      },
                                                    )
                                                  : await _executeCommand(
                                                      store,
                                                      'remove_routine_exercise',
                                                      {
                                                        'routineId':
                                                            sp.routineId,
                                                        'dayId': sp.dayId,
                                                        'exerciseId':
                                                            sp.exerciseId,
                                                      },
                                                    );
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  res.ok
                                                      ? (isSwap
                                                          ? 'Swapped ${sp.exerciseName} → ${sp.recommendedExerciseName} (1-tap revertible in Audit Log).'
                                                          : isTrim
                                                              ? 'Trimmed ${sp.exerciseName} to ${sp.recommendedTargetSets} sets (1-tap revertible in Audit Log).'
                                                              : 'Temporarily removed ${sp.exerciseName} from ${sp.dayName} (1-tap revertible in Audit Log).')
                                                      : (res.error ??
                                                          'Could not apply adjustment.'),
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
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton(
                                        key: Key(
                                          'inbox-safety-reject-${sp.dayId}-${sp.exerciseId}-${sp.actionType}',
                                        ),
                                        onPressed: () async {
                                          await store
                                              .rejectSafetySwapProposal(sp);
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
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextButton(
                                        key: Key(
                                          'inbox-safety-ignore-${sp.dayId}-${sp.exerciseId}-${sp.actionType}',
                                        ),
                                        onPressed: () async {
                                          await store
                                              .ignoreSafetySwapProposal(sp);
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
                                  ],
                                ),
                              ],
                            ),
                          );
                        }),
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
                                        final canExpand =
                                            batchSummaries.length > 5;
                                        final isExpanded = _expandedBatchIds
                                            .contains(entry.id);
                                        final visible = isExpanded || !canExpand
                                            ? batchSummaries
                                            : batchSummaries.take(5).toList();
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
                                          child: AnimatedSize(
                                            duration: const Duration(
                                              milliseconds: 180,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            alignment: Alignment.topLeft,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                for (var i = 0;
                                                    i < visible.length;
                                                    i++)
                                                  Padding(
                                                    padding: EdgeInsets.only(
                                                      bottom: i <
                                                                  visible.length -
                                                                      1 ||
                                                              canExpand
                                                          ? 6
                                                          : 0,
                                                    ),
                                                    child: Text(
                                                      '• ${visible[i]}',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color:
                                                            palette.inkPrimary,
                                                        height: 1.35,
                                                      ),
                                                    ),
                                                  ),
                                                if (canExpand)
                                                  InkWell(
                                                    key: Key(
                                                      'inbox-batch-toggle-${entry.id}',
                                                    ),
                                                    onTap: () {
                                                      setState(() {
                                                        if (isExpanded) {
                                                          _expandedBatchIds
                                                              .remove(entry.id);
                                                        } else {
                                                          _expandedBatchIds
                                                              .add(entry.id);
                                                        }
                                                      });
                                                    },
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      8,
                                                    ),
                                                    child: Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        vertical: 6,
                                                        horizontal: 2,
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Flexible(
                                                            child: Text(
                                                              isExpanded
                                                                  ? 'Show fewer actions'
                                                                  : 'Show all ${batchSummaries.length} actions (+$extra more)',
                                                              style: TextStyle(
                                                                fontSize: 12.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                                color: palette
                                                                    .accentSignal,
                                                              ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Icon(
                                                            isExpanded
                                                                ? Icons
                                                                    .keyboard_arrow_up_rounded
                                                                : Icons
                                                                    .keyboard_arrow_down_rounded,
                                                            size: 18,
                                                            color: palette
                                                                .accentSignal,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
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
                                                        ? (entry.action ==
                                                                'batch'
                                                            ? 'Bulk update approved and applied.'
                                                            : 'Proposal approved and applied.')
                                                        : (res.error ??
                                                            'Could not approve proposal.'),
                                                  ),
                                                ),
                                              );
                                          },
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                palette.accentSignal,
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 44),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                          child: Semantics(
                                            label:
                                                'Approve proposal ${entry.id}',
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
                                            backgroundColor:
                                                palette.surfaceCard,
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
                                            label:
                                                'Reject proposal ${entry.id}',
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
                                            foregroundColor:
                                                palette.inkSecondary,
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
                                                    Icons
                                                        .mark_email_read_outlined,
                                                    size: 16,
                                                  ),
                                                  SizedBox(width: 4),
                                                  Text(
                                                    'Ignore',
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w600,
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
                        ...subgroupProposals.map(
                          (s) {
                            final isSwap = s.actionType == 'swap';
                            final title = isSwap
                                ? '${s.subgroup.label} — Swap to ${s.recommendedExerciseName}'
                                : '${s.subgroup.label} — Add ${s.recommendedExerciseName}';
                            final subtitle = isSwap
                                ? '${_CoachFractionalVolumeCard._fmtSets(s.currentPlannedSets)}/${_CoachFractionalVolumeCard._fmtSets(s.targetMinSets)} sets/wk · Swap ${s.replaceExerciseName ?? 'exercise'} on ${s.targetDayName}'
                                : '${_CoachFractionalVolumeCard._fmtSets(s.currentPlannedSets)}/${_CoachFractionalVolumeCard._fmtSets(s.targetMinSets)} sets/wk · +${s.recommendedSets}×${s.recommendedReps} on ${s.targetDayName}';
                            return Container(
                              key: Key('inbox-subgroup-${s.subgroup.name}'),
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
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              title,
                                              style: IronIQTheme.cardTitle
                                                  .copyWith(
                                                color: palette.inkPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'Coach AI · Subgroup Focus',
                                              style: IronIQTheme.bodySecondary
                                                  .copyWith(
                                                color: palette.inkSecondary,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    subtitle,
                                    style: IronIQTheme.tabularNumeric.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkPrimary,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    s.rationale,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      color: palette.inkSecondary,
                                      height: 1.35,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton(
                                          key: Key(
                                            'inbox-subgroup-approve-${s.subgroup.name}',
                                          ),
                                          onPressed: () async {
                                            final res = await _executeCommand(
                                              store,
                                              isSwap
                                                  ? 'apply_routine_swap'
                                                  : 'add_routine_exercise',
                                              isSwap
                                                  ? {
                                                      'routineId':
                                                          s.targetRoutineId,
                                                      'dayId': s.targetDayId,
                                                      'fromExerciseId':
                                                          s.replaceExerciseId,
                                                      'toExerciseId': s
                                                          .recommendedExerciseId,
                                                      'reason': s.rationale,
                                                    }
                                                  : {
                                                      'routineId':
                                                          s.targetRoutineId,
                                                      'dayId': s.targetDayId,
                                                      'exerciseId': s
                                                          .recommendedExerciseId,
                                                      'targetSets':
                                                          s.recommendedSets,
                                                      'targetReps':
                                                          s.recommendedReps,
                                                      'restSeconds': s
                                                          .recommendedRestSeconds,
                                                      if (s
                                                              .recommendedInsertIndex !=
                                                          null)
                                                        'insertIndex': s
                                                            .recommendedInsertIndex,
                                                    },
                                            );
                                            if (!context.mounted) return;
                                            ScaffoldMessenger.of(context)
                                              ..hideCurrentSnackBar()
                                              ..showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    res.ok
                                                        ? (isSwap
                                                            ? 'Swapped to ${s.recommendedExerciseName} on ${s.targetDayName} (1-tap reversible).'
                                                            : 'Added ${s.recommendedExerciseName} to ${s.targetDayName} (1-tap reversible).')
                                                        : (res.error ??
                                                            'Could not apply subgroup proposal.'),
                                                  ),
                                                ),
                                              );
                                          },
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                palette.accentSignal,
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 44),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                          child: Semantics(
                                            label:
                                                'Approve subgroup proposal ${s.subgroup.label}',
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
                                          key: Key(
                                            'inbox-subgroup-reject-${s.subgroup.name}',
                                          ),
                                          onPressed: () async {
                                            await store
                                                .rejectSubgroupSuggestion(s);
                                          },
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor:
                                                palette.surfaceCard,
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
                                            label:
                                                'Reject subgroup proposal ${s.subgroup.label}',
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
                                          key: Key(
                                            'inbox-subgroup-ignore-${s.subgroup.name}',
                                          ),
                                          onPressed: () async {
                                            await store
                                                .ignoreSubgroupSuggestion(s);
                                          },
                                          style: TextButton.styleFrom(
                                            backgroundColor:
                                                palette.surfaceSubtle,
                                            foregroundColor:
                                                palette.inkSecondary,
                                            minimumSize: const Size(0, 44),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                          child: Semantics(
                                            label:
                                                'Ignore subgroup proposal ${s.subgroup.label}',
                                            excludeSemantics: true,
                                            child: const FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons
                                                        .mark_email_read_outlined,
                                                    size: 16,
                                                  ),
                                                  SizedBox(width: 4),
                                                  Text(
                                                    'Ignore',
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w600,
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
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 2. Phase, Deload & Nutrition Science Card
                  _CoachPhaseScienceCard(
                    report: scienceReport,
                    unit: unit,
                    onSelectPhase: (phaseLabel) =>
                        store.setTrainingPhase(phaseLabel),
                    onOpenNutrition: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NutritionScreen(
                            onOpenCoachInbox: widget.onOpenCoachInbox,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // 2b. Session Budget Caps & Cut Phase Volume Scaling
                  _CoachSessionBudgetCard(
                    isCutPhase: scienceReport.phase == TrainingPhaseType.cut,
                    maxSetsPerDay: store.maxSetsPerDay,
                    maxSessionMinutes: store.maxSessionMinutes,
                    onSetMaxSets: store.setMaxSetsPerDay,
                    onSetMaxMinutes: store.setMaxSessionMinutes,
                  ),
                  const SizedBox(height: 16),

                  // 3. Weekly Fractional Volume Card (1.0× direct / 0.5× synergist)
                  _CoachFractionalVolumeCard(
                    report: scienceReport,
                    showActual: _showActualWeeklyVolume,
                    onToggleMode: (actual) =>
                        setState(() => _showActualWeeklyVolume = actual),
                    onOpenBiasSheet: () async {
                      final updated =
                          await showModalBottomSheet<_SubgroupBiasResult>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => _SubgroupBiasSheet(
                          initialBiases: store.subgroupBiases,
                          initialIgnored: store.ignoredSubgroups,
                          phaseScale:
                              scienceReport.phase == TrainingPhaseType.cut
                                  ? 0.75
                                  : 1.0,
                        ),
                      );
                      if (updated != null && mounted) {
                        await store.setSubgroupBiases(updated.biases);
                        await store.setIgnoredSubgroups(
                          updated.ignoredSubgroups,
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 16),

                  // 4. Routine Stability & Evolution Card (3.5-month plateau gate)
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

                  // 3. Active Agent Overrides
                  if (store.agentOverrides.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Active Overrides',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...store.agentOverrides.values.map((ov) {
                      final ex = store.exerciseById(ov.exerciseId);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: palette.cardDecoration(
                          borderColor:
                              palette.semanticInfo.withValues(alpha: 0.35),
                        ),
                        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                        child: Row(
                          children: [
                            palette.iconBadge(
                              Icons.bolt_rounded,
                              size: 36,
                              iconSize: 18,
                              backgroundColor: palette.semanticInfoTint,
                              iconColor: palette.semanticInfo,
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
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    ov.reason,
                                    style: IronIQTheme.bodySecondary.copyWith(
                                      color: palette.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              key: Key('clear-override-${ov.exerciseId}'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                              ),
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

                  // 4. Coaching Activity / Audit Log
                  if (store.agentAuditLog.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Audit Log (${store.agentAuditLog.length})',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...store.agentAuditLog.take(10).map((entry) {
                      final (Color bg, Color fg) = switch (entry.status) {
                        AgentAuditStatus.proposed => (
                            palette.accentSignalTint,
                            palette.accentSignal,
                          ),
                        AgentAuditStatus.applied => (
                            palette.semanticSuccessTint,
                            palette.semanticSuccess,
                          ),
                        AgentAuditStatus.reverted => (
                            palette.semanticInfoTint,
                            palette.semanticInfo,
                          ),
                        AgentAuditStatus.rejected => (
                            palette.semanticDangerTint,
                            palette.semanticDanger,
                          ),
                        AgentAuditStatus.ignored => (
                            palette.surfaceSubtle,
                            palette.inkSecondary,
                          ),
                      };
                      return Container(
                        key: Key('audit-entry-${entry.id}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: palette.cardDecoration(),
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
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: IronIQTheme.bodySecondary.copyWith(
                                      color: palette.inkSecondary,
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
                                color: palette.inkPrimary,
                              ),
                            ),
                            if (entry.action == 'batch' &&
                                entry.payload['opSummaries'] is List) ...[
                              Builder(
                                builder: (context) {
                                  final ops =
                                      (entry.payload['opSummaries'] as List)
                                          .whereType<String>()
                                          .toList();
                                  if (ops.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  final isExpanded = _expandedAuditBatchIds
                                      .contains(entry.id);
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const SizedBox(height: 6),
                                      InkWell(
                                        key: Key(
                                          'audit-batch-toggle-${entry.id}',
                                        ),
                                        onTap: () {
                                          setState(() {
                                            if (isExpanded) {
                                              _expandedAuditBatchIds
                                                  .remove(entry.id);
                                            } else {
                                              _expandedAuditBatchIds
                                                  .add(entry.id);
                                            }
                                          });
                                        },
                                        borderRadius: BorderRadius.circular(8),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 4,
                                            horizontal: 2,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                isExpanded
                                                    ? 'Hide ${ops.length} actions'
                                                    : 'Show all ${ops.length} actions',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: palette.accentSignal,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(
                                                isExpanded
                                                    ? Icons
                                                        .keyboard_arrow_up_rounded
                                                    : Icons
                                                        .keyboard_arrow_down_rounded,
                                                size: 18,
                                                color: palette.accentSignal,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (isExpanded)
                                        Container(
                                          key: Key(
                                            'audit-batch-list-${entry.id}',
                                          ),
                                          width: double.infinity,
                                          margin: const EdgeInsets.only(top: 6),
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
                                                  i < ops.length;
                                                  i++)
                                                Padding(
                                                  padding: EdgeInsets.only(
                                                    bottom:
                                                        i < ops.length - 1
                                                            ? 6
                                                            : 0,
                                                  ),
                                                  child: Text(
                                                    '• ${ops[i]}',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: palette.inkPrimary,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ],
                            if (entry.safetyNotes != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                entry.safetyNotes!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: palette.semanticWarning,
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
                ],
              ),
            ),
          ),
        ],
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
                              minimumSize: const Size(0, 44),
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
                              minimumSize: const Size(0, 44),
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

/// Coach AI Personal Trainer — Phase, Deload & Nutrition Science Card.
/// Displays active phase switcher (`Cut` / `Maintain` / `Lean Bulk`),
/// Spiering (2021) deload readiness, daily Protein (`g/day` + `g/kg`),
/// hormonal Fat Floor, Energy Delta, and Creatine/Caffeine guidance.
class _CoachPhaseScienceCard extends StatelessWidget {
  const _CoachPhaseScienceCard({
    required this.report,
    required this.unit,
    required this.onSelectPhase,
    this.onOpenNutrition,
  });

  final HypertrophyScienceReport report;
  final WeightUnit unit;
  final Future<void> Function(String phaseLabel) onSelectPhase;
  final VoidCallback? onOpenNutrition;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final nutrition = report.nutrition;
    final deload = report.deload;
    final directive = report.phaseDirective;
    final erg = nutrition.ergogenics;

    final safeBw = nutrition.referenceWeightKg.isFinite &&
            nutrition.referenceWeightKg > 0
        ? nutrition.referenceWeightKg
        : 75.0;
    final useFfmBasis = nutrition.usedFfmForProtein &&
        nutrition.fatFreeMassKg != null &&
        nutrition.fatFreeMassKg!.isFinite &&
        nutrition.fatFreeMassKg! > 0;
    final proteinDenominator =
        useFfmBasis ? nutrition.fatFreeMassKg! : safeBw;
    final proteinPerKg = nutrition.proteinTargetGrams / proteinDenominator;
    final proteinPerKgLabel =
        '${proteinPerKg.toStringAsFixed(1)} g/kg ${useFfmBasis ? 'FFM' : 'BW'}';

    final deltaKcal = nutrition.calorieDeltaKcal;
    final (String deltaText, Color deltaBg, Color deltaFg) = deltaKcal < 0
        ? (
            '$deltaKcal kcal/d',
            palette.accentSignalTint,
            palette.accentSignal,
          )
        : (deltaKcal > 0
            ? (
                '+$deltaKcal kcal/d',
                palette.semanticSuccessTint,
                palette.semanticSuccess,
              )
            : (
                '0 kcal/d',
                palette.surfaceSubtle,
                palette.inkSecondary,
              ));

    return Container(
      key: const Key('coach-phase-science-card'),
      width: double.infinity,
      decoration: palette.cardDecoration(
        borderColor: deload.isDeloadRecommended
            ? palette.semanticWarning.withValues(alpha: 0.45)
            : palette.borderHairline,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              palette.iconBadge(
                Icons.science_outlined,
                size: 36,
                iconSize: 18,
                backgroundColor: palette.accentSignalTint,
                iconColor: palette.accentSignal,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Phase, Deload & Nutrition',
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
                      '${unit.formatWeight(safeBw)} ${unit.label} · ${nutrition.weeklyScaleRateLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.bodySecondary.copyWith(
                        fontSize: 12.5,
                        color: palette.inkSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Phase Segmented Control: Cut / Maintain / Lean Bulk
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: palette.surfaceSubtle,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: palette.borderHairline, width: 1.0),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _PhaseSegmentButton(
                    key: const Key('coach-phase-cut'),
                    label: 'Cut',
                    selected: report.phase == TrainingPhaseType.cut,
                    onTap: () => onSelectPhase('Cut Phase'),
                  ),
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: _PhaseSegmentButton(
                    key: const Key('coach-phase-maintain'),
                    label: 'Maintain',
                    selected: report.phase == TrainingPhaseType.maintain,
                    onTap: () => onSelectPhase('Maintenance'),
                  ),
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: _PhaseSegmentButton(
                    key: const Key('coach-phase-bulk'),
                    label: 'Lean Bulk',
                    selected: report.phase == TrainingPhaseType.bulk,
                    onTap: () => onSelectPhase('Lean Bulk'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Phase Training Directive
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: palette.bgCanvas,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: palette.borderHairline, width: 1.0),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        directive.headline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                    if (directive.recommendedSetTrim > 0) ...[
                      const SizedBox(width: 6),
                      _EvolutionMetaChip(
                        label: 'Trim −${directive.recommendedSetTrim} set',
                        bg: palette.semanticWarningTint,
                        fg: palette.semanticWarning,
                        tabular: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  directive.rationale,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: palette.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Spiering (2021) Deload Readiness Strip
          Container(
            key: const Key('coach-deload-status'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: deload.isDeloadRecommended
                  ? palette.semanticWarningTint
                      .withValues(alpha: palette.isDark ? 0.45 : 0.75)
                  : palette.bgCanvas,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: deload.isDeloadRecommended
                    ? palette.semanticWarning.withValues(alpha: 0.4)
                    : palette.borderHairline,
                width: 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      deload.isDeloadRecommended
                          ? Icons.battery_alert_rounded
                          : Icons.verified_outlined,
                      size: 16,
                      color: deload.isDeloadRecommended
                          ? palette.semanticWarning
                          : palette.semanticSuccess,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        deload.isDeloadRecommended
                            ? deload.headline
                            : 'Spiering Deload Readiness',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _EvolutionMetaChip(
                            label: deload.isDeloadRecommended
                                ? deload.targetRirLabel
                                : '${deload.consecutiveTrainingWeeks} wk · Ready',
                            bg: deload.isDeloadRecommended
                                ? palette.surfaceCard
                                : palette.semanticSuccessTint,
                            fg: deload.isDeloadRecommended
                                ? palette.semanticWarning
                                : palette.semanticSuccess,
                            tabular: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  deload.protocolSummary,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: palette.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Daily Nutrition Targets
          Column(
            key: const Key('coach-nutrition-targets'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${nutrition.targetCaloriesKcal} kcal',
                            key: const Key('coach-calories-target'),
                            style: IronIQTheme.tabularNumeric.copyWith(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: palette.inkPrimary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '/ day',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    key: const Key('coach-energy-delta'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: deltaBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      deltaText,
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: deltaFg,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: palette.bgCanvas,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: palette.borderHairline, width: 1.0),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ScienceMetricCell(
                        key: const Key('coach-protein-target'),
                        label: 'Protein',
                        value: '${nutrition.proteinTargetGrams} g',
                        sublabel: proteinPerKgLabel,
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: palette.borderHairline,
                    ),
                    Expanded(
                      child: _ScienceMetricCell(
                        key: const Key('coach-fat-floor'),
                        label: 'Fat Floor',
                        value: '${nutrition.fatTargetGrams} g',
                        sublabel: 'Min ${nutrition.fatFloorGrams}g',
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 30,
                      color: palette.borderHairline,
                    ),
                    Expanded(
                      child: _ScienceMetricCell(
                        label: 'Carbs',
                        value: '${nutrition.carbsTargetGrams} g',
                        sublabel: 'Training fuel',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Protein basis: ${nutrition.proteinBasisLabel}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: palette.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Creatine & Caffeine Ergogenic Guidance
          Wrap(
            key: const Key('coach-ergogenics-row'),
            spacing: 6,
            runSpacing: 6,
            children: [
              _EvolutionMetaChip(
                label:
                    'Creatine ${erg.creatineGramsPerDayMin.toStringAsFixed(0)}–${erg.creatineGramsPerDayMax.toStringAsFixed(0)} g/d',
                bg: palette.surfaceSubtle,
                fg: palette.inkSecondary,
                borderColor: palette.borderHairline,
                tabular: true,
              ),
              _EvolutionMetaChip(
                label:
                    'Caffeine ${erg.caffeineMgMin}–${erg.caffeineMgMax} mg pre · ${erg.caffeineSleepCutoffHours} cutoff',
                bg: palette.surfaceSubtle,
                fg: palette.inkSecondary,
                borderColor: palette.borderHairline,
                tabular: true,
              ),
            ],
          ),
          if (onOpenNutrition != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('coach-open-nutrition-btn'),
                onPressed: onOpenNutrition,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                  foregroundColor: palette.accentSignal,
                  side: BorderSide(
                    color: palette.accentSignal.withValues(alpha: 0.45),
                  ),
                ),
                icon: const Icon(Icons.restaurant_menu_rounded, size: 16),
                label: const Text(
                  'Open Calorie & Supplement Log →',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PhaseSegmentButton extends StatelessWidget {
  const _PhaseSegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel ?? 'Select $label training phase',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? palette.selectedPillBg : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? palette.selectedPillFg : palette.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScienceMetricCell extends StatelessWidget {
  const _ScienceMetricCell({
    super.key,
    required this.label,
    required this.value,
    required this.sublabel,
  });

  final String label;
  final String value;
  final String sublabel;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: palette.inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: IronIQTheme.tabularNumeric.copyWith(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: palette.inkPrimary,
              ),
            ),
          ),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              sublabel,
              style: IronIQTheme.tabularNumeric.copyWith(
                fontSize: 10.5,
                color: palette.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Coach AI Personal Trainer — Weekly Fractional Volume Card.
/// Visualizes Pelland et al. (2026) `1.0× direct / 0.5× synergist` weekly set
/// bars per muscle group with tap-to-expand anatomical subgroups and RPG
/// priority bias entry pill.
class _CoachFractionalVolumeCard extends StatefulWidget {
  const _CoachFractionalVolumeCard({
    required this.report,
    required this.showActual,
    required this.onToggleMode,
    this.onOpenBiasSheet,
  });

  final HypertrophyScienceReport report;
  final bool showActual;
  final ValueChanged<bool> onToggleMode;
  final VoidCallback? onOpenBiasSheet;

  static String _fmtSets(double v) {
    if (!v.isFinite || v <= 0) return '0';
    if ((v - v.roundToDouble()).abs() < 0.05) {
      return v.round().toString();
    }
    return v.toStringAsFixed(1);
  }

  static String _fmtBias(double v) {
    if ((v * 10 - (v * 10).roundToDouble()).abs() < 0.05) {
      return '${v.toStringAsFixed(1)}×';
    }
    return '${v.toStringAsFixed(2)}×';
  }

  @override
  State<_CoachFractionalVolumeCard> createState() =>
      _CoachFractionalVolumeCardState();
}

class _CoachFractionalVolumeCardState
    extends State<_CoachFractionalVolumeCard> {
  final Set<MuscleGroup> _expandedMuscles = {};

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final report = widget.report;
    final showActual = widget.showActual;
    final activeBiasCount = {
      ...report.subgroupBiases.keys,
      ...report.ignoredSubgroups,
    }.length;

    return Container(
      key: const Key('coach-fractional-volume-card'),
      width: double.infinity,
      decoration: palette.cardDecoration(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              palette.iconBadge(
                Icons.bar_chart_rounded,
                size: 36,
                iconSize: 18,
                backgroundColor: palette.semanticInfoTint,
                iconColor: palette.semanticInfo,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Weekly Fractional Volume',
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
                      'Tap any muscle for subgroups · 1.0× direct · 0.5× syn',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.bodySecondary.copyWith(
                        fontSize: 11.5,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onOpenBiasSheet != null) ...[
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: activeBiasCount > 0
                      ? 'Subgroup priority bias, $activeBiasCount active'
                      : 'Subgroup priority bias',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('coach-subgroup-bias-btn'),
                      onTap: widget.onOpenBiasSheet,
                      borderRadius: BorderRadius.circular(999),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: activeBiasCount > 0
                                  ? palette.accentSignalTint
                                  : palette.surfaceSubtle,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: activeBiasCount > 0
                                    ? palette.accentSignal
                                        .withValues(alpha: 0.45)
                                    : palette.borderHairline,
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 15,
                                  color: activeBiasCount > 0
                                      ? palette.accentSignal
                                      : palette.inkPrimary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  activeBiasCount > 0
                                      ? 'Bias · $activeBiasCount'
                                      : 'Bias',
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: activeBiasCount > 0
                                        ? palette.accentSignal
                                        : palette.inkPrimary,
                                  ),
                                ),
                                if (activeBiasCount > 0) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: palette.accentSignal,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // Planned Routine vs Last 7d toggle
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: palette.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.borderHairline, width: 1.0),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _PhaseSegmentButton(
                    key: const Key('volume-mode-planned'),
                    label:
                        'Planned (${_CoachFractionalVolumeCard._fmtSets(report.totalPlannedWeeklySets)})',
                    semanticLabel:
                        'Show Planned (${_CoachFractionalVolumeCard._fmtSets(report.totalPlannedWeeklySets)}) fractional volume',
                    selected: !showActual,
                    onTap: () => widget.onToggleMode(false),
                  ),
                ),
                const SizedBox(width: 3),
                Expanded(
                  child: _PhaseSegmentButton(
                    key: const Key('volume-mode-actual'),
                    label:
                        'Last 7d (${_CoachFractionalVolumeCard._fmtSets(report.totalActualLast7dSets)})',
                    semanticLabel:
                        'Show Last 7d (${_CoachFractionalVolumeCard._fmtSets(report.totalActualLast7dSets)}) fractional volume',
                    selected: showActual,
                    onTap: () => widget.onToggleMode(true),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Muscle Group Bars (Tap-to-Expand Anatomical Subgroups)
          ...report.muscleVolumes.asMap().entries.map((entry) {
            final idx = entry.key;
            final m = entry.value;
            final isLast = idx == report.muscleVolumes.length - 1;
            final isExpanded = _expandedMuscles.contains(m.muscle);
            final sets =
                showActual ? m.actualFractionalSets : m.plannedFractionalSets;
            final direct =
                showActual ? m.actualDirectSets : m.plannedDirectSets;
            final syn =
                showActual ? m.actualSynergistSets : m.plannedSynergistSets;
            final zone = showActual ? m.actualZone : m.plannedZone;

            final (String statusLabel, Color badgeBg, Color badgeFg) =
                switch (zone) {
              VolumeZone.optimal => (
                  'Optimal',
                  palette.semanticSuccessTint,
                  palette.semanticSuccess,
                ),
              VolumeZone.building => (
                  'Building',
                  palette.surfaceSubtle,
                  palette.inkSecondary,
                ),
              VolumeZone.belowMed => (
                  'Under-dosed',
                  palette.semanticWarningTint,
                  palette.semanticWarning,
                ),
              VolumeZone.highVolume || VolumeZone.diminishingReturns => (
                  'High Volume',
                  palette.accentSignalTint,
                  palette.accentSignal,
                ),
            };

            final rowMaxScale = math.max(22.0, m.optimalMaxSets + 8.0);
            final fillFrac = (sets / rowMaxScale).clamp(0.0, 1.0);
            final optStartFrac =
                (m.optimalMinSets / rowMaxScale).clamp(0.0, 1.0);
            final optWidthFrac =
                ((m.optimalMaxSets - m.optimalMinSets) / rowMaxScale)
                    .clamp(0.0, 1.0 - optStartFrac);

            return Padding(
              key: Key('fractional-vol-row-${m.muscle.name}'),
              padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: Key('fractional-macro-row-${m.muscle.name}'),
                      onTap: m.subgroups.isEmpty
                          ? null
                          : () {
                              setState(() {
                                if (isExpanded) {
                                  _expandedMuscles.remove(m.muscle);
                                } else {
                                  _expandedMuscles.add(m.muscle);
                                }
                              });
                            },
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text.rich(
                                          TextSpan(
                                            children: [
                                              TextSpan(
                                                text: m.muscle.label,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: palette.inkPrimary,
                                                ),
                                              ),
                                              if (sets > 0)
                                                TextSpan(
                                                  text:
                                                      ' ${_CoachFractionalVolumeCard._fmtSets(direct)}d + ${_CoachFractionalVolumeCard._fmtSets(syn)}×½',
                                                  style: IronIQTheme
                                                      .tabularNumeric
                                                      .copyWith(
                                                    fontSize: 11,
                                                    color: palette.inkMuted,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          maxLines: 1,
                                          softWrap: false,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    flex: 0,
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 155),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${_CoachFractionalVolumeCard._fmtSets(sets)} sets',
                                              style: IronIQTheme.tabularNumeric
                                                  .copyWith(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: palette.inkPrimary,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            Container(
                                              constraints:
                                                  const BoxConstraints(
                                                minWidth: 68,
                                              ),
                                              alignment: Alignment.center,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: badgeBg,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                statusLabel,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: badgeFg,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (m.subgroups.isNotEmpty) ...[
                                    const SizedBox(width: 2),
                                    AnimatedRotation(
                                      turns: isExpanded ? 0.5 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 180),
                                      child: Icon(
                                        Icons.expand_more_rounded,
                                        size: 16,
                                        color: palette.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 5),
                              SizedBox(
                                height: 7,
                                width: double.infinity,
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final trackW = constraints.maxWidth;
                                    return ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: Stack(
                                        children: [
                                          Container(
                                            width: trackW,
                                            height: 7,
                                            color: palette.surfaceSubtle,
                                          ),
                                          Positioned(
                                            left: trackW * optStartFrac,
                                            width: trackW * optWidthFrac,
                                            top: 0,
                                            bottom: 0,
                                            child: Container(
                                              color: palette.semanticSuccess
                                                  .withValues(
                                                alpha: palette.isDark
                                                    ? 0.22
                                                    : 0.16,
                                              ),
                                            ),
                                          ),
                                          if (fillFrac > 0 && trackW > 0)
                                            Container(
                                              width: math.min(
                                                trackW,
                                                math.max(
                                                    4.0, trackW * fillFrac),
                                              ),
                                              height: 7,
                                              decoration: BoxDecoration(
                                                color: badgeFg,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isExpanded && m.subgroups.isNotEmpty)
                    Container(
                      key: Key('fractional-subgroups-${m.muscle.name}'),
                      margin: const EdgeInsets.only(top: 6, bottom: 4),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: palette.surfaceSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: palette.borderHairline,
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: m.subgroups.asMap().entries.map((subEntry) {
                          final subIdx = subEntry.key;
                          final sg = subEntry.value;
                          final isSubLast = subIdx == m.subgroups.length - 1;
                          final sSets = showActual
                              ? sg.actualFractionalSets
                              : sg.plannedFractionalSets;
                          final sDir = showActual
                              ? sg.actualDirectSets
                              : sg.plannedDirectSets;
                          final sSyn = showActual
                              ? sg.actualSynergistSets
                              : sg.plannedSynergistSets;
                          final sZone =
                              showActual ? sg.actualZone : sg.plannedZone;

                          final (String sLabel, Color sBg, Color sFg) =
                              sg.isIgnored
                                  ? (
                                      'Ignored',
                                      palette.surfaceCard,
                                      palette.inkMuted,
                                    )
                                  : switch (sZone) {
                                      VolumeZone.optimal => (
                                          'Optimal',
                                          palette.semanticSuccessTint,
                                          palette.semanticSuccess,
                                        ),
                                      VolumeZone.building => (
                                          'Building',
                                          palette.surfaceCard,
                                          palette.inkSecondary,
                                        ),
                                      VolumeZone.belowMed => (
                                          'Under-dosed',
                                          palette.semanticWarningTint,
                                          palette.semanticWarning,
                                        ),
                                      VolumeZone.highVolume ||
                                      VolumeZone.diminishingReturns =>
                                        (
                                          'High Volume',
                                          palette.accentSignalTint,
                                          palette.accentSignal,
                                        ),
                                    };

                          const double subMaxScale = 20.0;
                          final sFill = (sSets / subMaxScale).clamp(0.0, 1.0);
                          final sOptStart =
                              (sg.optimalMinSets / subMaxScale).clamp(0.0, 1.0);
                          final sOptWidth =
                              ((sg.optimalMaxSets - sg.optimalMinSets) /
                                      subMaxScale)
                                  .clamp(0.0, 1.0 - sOptStart);
                          final hasBias = !sg.isIgnored &&
                              (sg.biasMultiplier - 1.0).abs() >= 0.005;
                          final isBoosted = sg.biasMultiplier > 1.005;

                          return Padding(
                            padding:
                                EdgeInsets.only(bottom: isSubLast ? 0 : 9),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Line 1: Subgroup name + optional bias chip + sets + status pill
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              sg.subgroup.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: sg.isIgnored
                                                    ? palette.inkMuted
                                                    : palette.inkPrimary,
                                              ),
                                            ),
                                          ),
                                          if (hasBias) ...[
                                            const SizedBox(width: 5),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isBoosted
                                                    ? palette.accentSignalTint
                                                    : palette.surfaceCard,
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: isBoosted
                                                      ? palette.accentSignal
                                                          .withValues(
                                                              alpha: 0.4)
                                                      : palette.borderHairline,
                                                ),
                                              ),
                                              child: Text(
                                                _CoachFractionalVolumeCard
                                                    ._fmtBias(
                                                        sg.biasMultiplier),
                                                style: IronIQTheme
                                                    .tabularNumeric
                                                    .copyWith(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: isBoosted
                                                      ? palette.accentSignal
                                                      : palette.inkSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${_CoachFractionalVolumeCard._fmtSets(sSets)} sets',
                                      style:
                                          IronIQTheme.tabularNumeric.copyWith(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: sg.isIgnored
                                            ? palette.inkMuted
                                            : palette.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      key: sg.isIgnored
                                          ? Key(
                                              'subgroup-ignored-badge-${sg.subgroup.name}',
                                            )
                                          : null,
                                      constraints:
                                          const BoxConstraints(minWidth: 74),
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: sBg,
                                        borderRadius: BorderRadius.circular(6),
                                        border: sg.isIgnored
                                            ? Border.all(
                                                color: palette.borderHairline,
                                              )
                                            : null,
                                      ),
                                      child: Text(
                                        sLabel,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: sFg,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                // Line 2: Formula & live target micro-caption
                                Text(
                                  '${_CoachFractionalVolumeCard._fmtSets(sDir)}d + ${_CoachFractionalVolumeCard._fmtSets(sSyn)}×½ · target ${_CoachFractionalVolumeCard._fmtSets(sg.optimalMinSets)}–${_CoachFractionalVolumeCard._fmtSets(sg.optimalMaxSets)} sets',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 11,
                                    color: palette.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  height: 5,
                                  width: double.infinity,
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final tw = constraints.maxWidth;
                                      return ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        child: Stack(
                                          children: [
                                            Container(
                                              width: tw,
                                              height: 5,
                                              color: palette.surfaceCard,
                                            ),
                                            Positioned(
                                              left: tw * sOptStart,
                                              width: tw * sOptWidth,
                                              top: 0,
                                              bottom: 0,
                                              child: Container(
                                                color: palette.semanticSuccess
                                                    .withValues(
                                                  alpha: palette.isDark
                                                      ? 0.26
                                                      : 0.20,
                                                ),
                                              ),
                                            ),
                                            if (sFill > 0 && tw > 0)
                                              Container(
                                                width: math.min(
                                                  tw,
                                                  math.max(3.5, tw * sFill),
                                                ),
                                                height: 5,
                                                decoration: BoxDecoration(
                                                  color: sFg,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                              ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 10,
                height: 6,
                decoration: BoxDecoration(
                  color: palette.semanticSuccess.withValues(
                    alpha: palette.isDark ? 0.35 : 0.25,
                  ),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: palette.semanticSuccess.withValues(alpha: 0.5),
                    width: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Shaded band = target window · Pelland et al. (2026)',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: palette.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SubgroupBiasResult {
  const _SubgroupBiasResult({
    required this.biases,
    required this.ignoredSubgroups,
  });

  final Map<String, double> biases;
  final Set<String> ignoredSubgroups;
}

/// Braun / Teenage Engineering Tactile Subgroup Priority Allocation Console.
/// Supports `Auto Balance` (conserves macro pool across sibling subgroups)
/// and `Manual` (independent `0.50×–1.50×` tuning), plus per-subgroup
/// `Priority · Maintenance · Ignore` quick toggles.
class _SubgroupBiasSheet extends StatefulWidget {
  const _SubgroupBiasSheet({
    required this.initialBiases,
    this.initialIgnored = const {},
    this.phaseScale = 1.0,
  });

  final Map<String, double> initialBiases;
  final Set<String> initialIgnored;
  final double phaseScale;

  @override
  State<_SubgroupBiasSheet> createState() => _SubgroupBiasSheetState();
}

class _SubgroupBiasSheetState extends State<_SubgroupBiasSheet> {
  late Map<String, double> _draftBiases;
  late Set<String> _draftIgnored;
  bool _autoBalanceMode = true;

  @override
  void initState() {
    super.initState();
    _draftBiases = Map<String, double>.of(widget.initialBiases);
    _draftIgnored = Set<String>.of(widget.initialIgnored);
  }

  double _biasOf(MuscleSubgroup sg) =>
      (_draftBiases[sg.name] ?? 1.0).clamp(0.50, 1.50);

  bool _isIgnored(MuscleSubgroup sg) => _draftIgnored.contains(sg.name);

  void _updateSubgroup(MuscleSubgroup sg, double nextValue) {
    final clamped =
        double.parse(nextValue.clamp(0.50, 1.50).toStringAsFixed(2));
    setState(() {
      _draftIgnored.remove(sg.name);
      if (_autoBalanceMode) {
        _draftBiases = HypertrophyScienceEngine.rebalanceSubgroupBiases(
          currentBiases: _draftBiases,
          changedSubgroup: sg,
          newValue: clamped,
        );
      } else {
        if ((clamped - 1.0).abs() < 0.005) {
          _draftBiases.remove(sg.name);
        } else {
          _draftBiases[sg.name] = clamped;
        }
      }
    });
  }

  void _toggleIgnore(MuscleSubgroup sg) {
    setState(() {
      if (_draftIgnored.contains(sg.name)) {
        _draftIgnored.remove(sg.name);
      } else {
        _draftIgnored.add(sg.name);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final screenH = MediaQuery.sizeOf(context).height;

    return Container(
      key: const Key('subgroup-bias-sheet'),
      constraints: BoxConstraints(maxHeight: screenH * 0.88),
      decoration: BoxDecoration(
        color: palette.bgCanvas,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Pinned Top Console
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.borderStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Subgroup Priority Bias',
                  style: IronIQTheme.cardTitle.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: palette.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Scale optimal set windows (0.5×–1.5×) & Coach AI focus',
                  style: IronIQTheme.bodySecondary.copyWith(
                    fontSize: 12.5,
                    color: palette.inkSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  key: const Key('bias-mode-toggle'),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: palette.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: palette.borderHairline, width: 1.0),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _PhaseSegmentButton(
                          key: const Key('bias-mode-rpg'),
                          label: 'Auto Balance',
                          semanticLabel:
                              'Auto Balance mode, automatically redistributes volume across sibling subgroups',
                          selected: _autoBalanceMode,
                          onTap: () => setState(() => _autoBalanceMode = true),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: _PhaseSegmentButton(
                          key: const Key('bias-mode-free'),
                          label: 'Manual',
                          semanticLabel:
                              'Manual mode, override each subgroup independently',
                          selected: !_autoBalanceMode,
                          onTap: () => setState(() => _autoBalanceMode = false),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Scrollable Macro Group Allocation Cards
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              itemCount:
                  HypertrophyScienceEngine.trackedHypertrophyMuscles.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final muscle =
                    HypertrophyScienceEngine.trackedHypertrophyMuscles[index];
                final subgroups = MuscleSubgroup.forParent(muscle);
                final poolSum = subgroups.fold<double>(
                  0.0,
                  (sum, sg) => sum + _biasOf(sg),
                );

                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.surfaceCard,
                    borderRadius: BorderRadius.circular(14),
                    border:
                        Border.all(color: palette.borderHairline, width: 1.0),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Macro Card Header + Live Pool Readout
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              muscle.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: palette.inkPrimary,
                              ),
                            ),
                          ),
                          Text(
                            _autoBalanceMode
                                ? '${poolSum.toStringAsFixed(2)}× pool'
                                : 'Manual',
                            style: IronIQTheme.tabularNumeric.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: palette.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // 6px Segmented Proportional Split Bar
                      SizedBox(
                        height: 6,
                        child: Row(
                          children: subgroups.asMap().entries.map((entry) {
                            final i = entry.key;
                            final sg = entry.value;
                            final b = _biasOf(sg);
                            final segColor = b > 1.02
                                ? palette.accentSignal
                                : b < 0.98
                                    ? palette.borderStrong
                                        .withValues(alpha: 0.55)
                                    : palette.inkPrimary
                                        .withValues(alpha: 0.30);
                            return Expanded(
                              flex: math.max(1, (b * 100).round()),
                              child: Container(
                                margin: EdgeInsets.only(
                                  right: i == subgroups.length - 1 ? 0 : 2,
                                ),
                                decoration: BoxDecoration(
                                  color: segColor,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Hybrid Tactile Stepper-Fader per Subgroup
                      ...subgroups.asMap().entries.map((entry) {
                        final i = entry.key;
                        final sg = entry.value;
                        final isIgnored = _isIgnored(sg);
                        final b = _biasOf(sg);
                        final isBoosted = !isIgnored && b > 1.02;
                        final isDialedDown = !isIgnored && b < 0.98;
                        final optMin =
                            (sg.optimalMinSets * widget.phaseScale * b)
                                .clamp(1.5, 20.0);
                        final optMax = math
                            .max(
                              optMin + 1.5,
                              sg.optimalMaxSets * widget.phaseScale * b,
                            )
                            .clamp(1.5, 20.0);

                        final activeTrackColor = isIgnored
                            ? palette.inkMuted
                            : isBoosted
                                ? palette.accentSignal
                                : isDialedDown
                                    ? palette.inkMuted
                                    : palette.inkPrimary;
                        final isPriorityMode = !isIgnored && b >= 1.10;
                        final isMaintMode = !isIgnored && b <= 0.90;

                        return Padding(
                          key: Key('bias-row-${sg.name}'),
                          padding: EdgeInsets.only(
                            bottom: i == subgroups.length - 1 ? 0 : 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      sg.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: isIgnored
                                            ? palette.inkMuted
                                            : palette.inkPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    isIgnored
                                        ? 'Muted in Coach AI'
                                        : '${_CoachFractionalVolumeCard._fmtSets(optMin)}–${_CoachFractionalVolumeCard._fmtSets(optMax)} sets/wk',
                                    style: IronIQTheme.tabularNumeric.copyWith(
                                      fontSize: 11.5,
                                      color: palette.inkSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    key: Key('bias-value-${sg.name}'),
                                    constraints:
                                        const BoxConstraints(minWidth: 48),
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isIgnored
                                          ? palette.surfaceSubtle
                                          : isBoosted
                                              ? palette.accentSignalTint
                                              : palette.surfaceSubtle,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isIgnored
                                          ? 'Ignored'
                                          : '${b.toStringAsFixed(2)}×',
                                      style:
                                          IronIQTheme.tabularNumeric.copyWith(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: isIgnored
                                            ? palette.inkMuted
                                            : isBoosted
                                                ? palette.accentSignal
                                                : isDialedDown
                                                    ? palette.inkSecondary
                                                    : palette.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  _SubgroupModeChip(
                                    key: Key('bias-priority-${sg.name}'),
                                    label: 'Priority',
                                    selected: isPriorityMode,
                                    accent: palette.accentSignal,
                                    accentTint: palette.accentSignalTint,
                                    onTap: () => _updateSubgroup(
                                      sg,
                                      isPriorityMode ? 1.0 : 1.25,
                                    ),
                                  ),
                                  _SubgroupModeChip(
                                    key: Key('bias-maint-${sg.name}'),
                                    label: 'Maintenance',
                                    selected: isMaintMode,
                                    accent: palette.inkPrimary,
                                    accentTint: palette.surfaceSubtle,
                                    onTap: () => _updateSubgroup(
                                      sg,
                                      isMaintMode ? 1.0 : 0.70,
                                    ),
                                  ),
                                  _SubgroupModeChip(
                                    key: Key('bias-ignore-${sg.name}'),
                                    label: 'Ignore',
                                    selected: isIgnored,
                                    accent: palette.inkSecondary,
                                    accentTint: palette.surfaceSubtle,
                                    onTap: () => _toggleIgnore(sg),
                                  ),
                                ],
                              ),
                              SizedBox(
                                height: 44,
                                child: Row(
                                  children: [
                                    // Left -0.10x detent button (44x44 hit target)
                                    Semantics(
                                      button: true,
                                      label: 'Decrease ${sg.label} bias',
                                      child: InkWell(
                                        key: Key('bias-dec-${sg.name}'),
                                        onTap: b <= 0.501
                                            ? null
                                            : () =>
                                                _updateSubgroup(sg, b - 0.10),
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: 44,
                                          height: 44,
                                          child: Center(
                                            child: Container(
                                              width: 34,
                                              height: 34,
                                              decoration: BoxDecoration(
                                                color: palette.surfaceSubtle,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: palette.borderHairline,
                                                ),
                                              ),
                                              child: Icon(
                                                Icons.remove_rounded,
                                                size: 16,
                                                color: b <= 0.501
                                                    ? palette.inkMuted
                                                    : palette.inkPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    // Center Recessed Detent Fader with 1.0x tick
                                    Expanded(
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Container(
                                            width: 1.5,
                                            height: 12,
                                            color: palette.borderStrong,
                                          ),
                                          SliderTheme(
                                            data: SliderTheme.of(context)
                                                .copyWith(
                                              trackHeight: 6,
                                              activeTrackColor:
                                                  activeTrackColor,
                                              inactiveTrackColor:
                                                  palette.surfaceSubtle,
                                              thumbColor: activeTrackColor,
                                              overlayColor: activeTrackColor
                                                  .withValues(alpha: 0.12),
                                              thumbShape:
                                                  const RoundSliderThumbShape(
                                                enabledThumbRadius: 8,
                                              ),
                                              overlayShape:
                                                  const RoundSliderOverlayShape(
                                                overlayRadius: 16,
                                              ),
                                            ),
                                            child: Slider(
                                              key: Key(
                                                  'bias-slider-${sg.name}'),
                                              value: b,
                                              min: 0.5,
                                              max: 1.5,
                                              divisions: 20,
                                              onChanged: (v) =>
                                                  _updateSubgroup(sg, v),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // Right +0.10x detent button (44x44 hit target)
                                    Semantics(
                                      button: true,
                                      label: 'Increase ${sg.label} bias',
                                      child: InkWell(
                                        key: Key('bias-inc-${sg.name}'),
                                        onTap: b >= 1.499
                                            ? null
                                            : () =>
                                                _updateSubgroup(sg, b + 0.10),
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: 44,
                                          height: 44,
                                          child: Center(
                                            child: Container(
                                              width: 34,
                                              height: 34,
                                              decoration: BoxDecoration(
                                                color: palette.surfaceSubtle,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: palette.borderHairline,
                                                ),
                                              ),
                                              child: Icon(
                                                Icons.add_rounded,
                                                size: 16,
                                                color: b >= 1.499
                                                    ? palette.inkMuted
                                                    : palette.inkPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                );
              },
            ),
          ),

          // Pinned Bottom Bar (Reset + Save)
          Container(
            decoration: BoxDecoration(
              color: palette.surfaceCard,
              border: Border(
                top: BorderSide(color: palette.borderHairline, width: 1.0),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    OutlinedButton(
                      key: const Key('bias-reset-btn'),
                      onPressed: () {
                        setState(() {
                          _draftBiases = {};
                          _draftIgnored = {};
                        });
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(88, 46),
                        shape: const StadiumBorder(),
                        side: BorderSide(color: palette.borderStrong),
                        foregroundColor: palette.inkPrimary,
                      ),
                      child: const Text(
                        'Reset',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const Key('bias-save-btn'),
                        onPressed: () {
                          Navigator.of(context).pop(
                            _SubgroupBiasResult(
                              biases: _draftBiases,
                              ignoredSubgroups: _draftIgnored,
                            ),
                          );
                        },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          shape: const StadiumBorder(),
                          backgroundColor: palette.accentSignal,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text(
                          'Save',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SubgroupModeChip extends StatelessWidget {
  const _SubgroupModeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.accent,
    required this.accentTint,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final Color accentTint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    return Material(
      color: selected ? accentTint : palette.surfaceSubtle,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? accent.withValues(alpha: 0.55) : palette.borderHairline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? accent : palette.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoachActiveInjuryPill extends StatelessWidget {
  const _CoachActiveInjuryPill({
    required this.injuries,
    required this.onManage,
  });

  final List<ActiveInjury> injuries;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final hasSevere = injuries.any((i) => i.severityZone == SeverityZone.severe);
    final hasModerate =
        injuries.any((i) => i.severityZone == SeverityZone.moderate);
    final (Color accentBg, Color accentFg) = hasSevere
        ? (p.semanticDangerTint, p.semanticDanger)
        : hasModerate
            ? (p.semanticWarningTint, p.semanticWarning)
            : (p.semanticInfoTint, p.semanticInfo);
    final summary = injuries.map((i) => i.displayLabel).join(' · ');

    return Material(
      key: const Key('coach-active-injury-pill'),
      color: accentBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accentFg.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onManage,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.healing_rounded, size: 18, color: accentFg),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active Injury Guard (${injuries.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: accentFg,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: p.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'Manage',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accentFg,
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: accentFg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoachSessionBudgetCard extends StatelessWidget {
  const _CoachSessionBudgetCard({
    required this.isCutPhase,
    required this.maxSetsPerDay,
    required this.maxSessionMinutes,
    required this.onSetMaxSets,
    required this.onSetMaxMinutes,
  });

  final bool isCutPhase;
  final int? maxSetsPerDay;
  final int? maxSessionMinutes;
  final Future<void> Function(int?) onSetMaxSets;
  final Future<void> Function(int?) onSetMaxMinutes;

  static const List<int?> _setPresets = [null, 12, 16, 20, 24, 30];
  static const List<int?> _minPresets = [null, 45, 60, 75, 90];

  List<int?> _withCustom(List<int?> base, int? current) {
    if (current == null || base.contains(current)) return base;
    final nums = [
      ...base.whereType<int>(),
      current,
    ]..sort();
    return [null, ...nums];
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final setOptions = _withCustom(_setPresets, maxSetsPerDay);
    final minOptions = _withCustom(_minPresets, maxSessionMinutes);
    return Container(
      key: const Key('coach-session-budget-card'),
      width: double.infinity,
      decoration: p.cardDecoration(),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              p.iconBadge(
                Icons.timelapse_rounded,
                size: 32,
                iconSize: 16,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Session Budget Caps',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IronIQTheme.cardTitle.copyWith(
                    fontSize: 14.5,
                    color: p.inkPrimary,
                  ),
                ),
              ),
              if (isCutPhase) ...[
                const SizedBox(width: 6),
                Flexible(
                  flex: 0,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 130),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        key: const Key('coach-cut-volume-badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: p.accentSignalTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Cut · 0.75× vol',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: p.accentSignal,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Max Sets / Day',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.inkSecondary,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: setOptions.map((val) {
              final selected = maxSetsPerDay == val;
              return _SubgroupModeChip(
                key: Key(
                  val == null
                      ? 'coach-budget-sets-off'
                      : 'coach-budget-sets-$val',
                ),
                label: val == null ? 'Off' : '$val sets',
                selected: selected,
                accent: p.accentSignal,
                accentTint: p.accentSignalTint,
                onTap: () => onSetMaxSets(val),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Text(
            'Max Lifting Minutes',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.inkSecondary,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: minOptions.map((val) {
              final selected = maxSessionMinutes == val;
              return _SubgroupModeChip(
                key: Key(
                  val == null
                      ? 'coach-budget-mins-off'
                      : 'coach-budget-mins-$val',
                ),
                label: val == null ? 'Off' : '${val}m',
                selected: selected,
                accent: p.accentSignal,
                accentTint: p.accentSignalTint,
                onTap: () => onSetMaxMinutes(val),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}


