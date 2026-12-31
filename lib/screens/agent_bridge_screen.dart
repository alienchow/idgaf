import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../agent/agent_paste_protocol.dart';
import '../state/gym_store.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/store_scope.dart';

/// Dedicated full-screen workspace for the universal Copy-Paste Agent Bridge.
///
/// Users copy a live app state snapshot into any external AI chat (Gemini,
/// Claude, ChatGPT), paste back JSON queries or action batches, copy query
/// outputs in 1 tap, and review any queued mutations inside the Coach Inbox.
class AgentBridgeScreen extends StatefulWidget {
  const AgentBridgeScreen({
    super.key,
    this.onOpenCoachInbox,
    this.initialHint,
  });

  final VoidCallback? onOpenCoachInbox;
  final String? initialHint;

  @override
  State<AgentBridgeScreen> createState() => _AgentBridgeScreenState();
}

class _AgentBridgeScreenState extends State<AgentBridgeScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _isCopyingState = false;
  bool _isRunning = false;
  String? _error;
  AgentPasteExecutionResult? _lastResult;

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _inputCtrl.removeListener(_onInputChanged);
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyAppState(GymStore store) async {
    if (_isCopyingState) return;
    setState(() => _isCopyingState = true);
    try {
      final prompt = await AgentPasteProtocol.buildSnapshotPrompt(
        store.agentController,
      );
      var copied = false;
      try {
        await Clipboard.setData(ClipboardData(text: prompt));
        copied = true;
      } catch (_) {
        copied = false;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              copied
                  ? 'App state snapshot copied — paste into Gemini, Claude, or ChatGPT.'
                  : 'Clipboard unavailable on this device.',
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isCopyingState = false);
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    if (_isRunning) return;
    String? text;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      text = data?.text;
    } catch (_) {
      text = null;
    }
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Clipboard is empty.')),
        );
      return;
    }
    _inputCtrl.text = text;
    setState(() {
      _error = null;
    });
  }

  void _clearInput() {
    if (_isRunning) return;
    _inputCtrl.clear();
    setState(() {
      _error = null;
      _lastResult = null;
    });
  }

  Future<void> _runProtocol(GymStore store) async {
    if (_isRunning) return;
    setState(() {
      _isRunning = true;
      _error = null;
    });
    try {
      final result = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        _inputCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _lastResult = result;
        _error = result.ok ? null : (result.error ?? 'Failed to execute input.');
      });
    } finally {
      if (mounted) {
        setState(() => _isRunning = false);
      }
    }
  }

  Future<void> _copyOutput(String output) async {
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: output));
      copied = true;
    } catch (_) {
      copied = false;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            copied
                ? 'Agent output copied to clipboard.'
                : 'Clipboard unavailable; select text manually.',
          ),
        ),
      );
  }

  void _openCoachInbox() {
    if (widget.onOpenCoachInbox != null) {
      widget.onOpenCoachInbox!();
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final p = IronIQPalette.of(context);
    final hasInput = _inputCtrl.text.trim().isNotEmpty;
    final result = _lastResult;

    return Scaffold(
      backgroundColor: p.bgCanvas,
      appBar: AppBar(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          key: const Key('agent-bridge-back-btn'),
          tooltip: 'Back',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(Icons.arrow_back_rounded, color: p.inkPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Agent Bridge',
          style: TextStyle(
            fontFamily: IronIQTheme.fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: p.inkPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: p.borderHairline),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          key: const Key('agent-bridge-scroll'),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.initialHint != null &&
                  widget.initialHint!.trim().isNotEmpty) ...[
                Container(
                  key: const Key('agent-bridge-hint-banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.accentSignalTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: p.accentSignal.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 18,
                        color: p.accentSignal,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.initialHint!,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: p.inkPrimary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              // Step 1: Context Snapshot
              Container(
                key: const Key('agent-snapshot-card'),
                width: double.infinity,
                decoration: p.cardDecoration(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        p.iconBadge(
                          Icons.copy_all_rounded,
                          size: 36,
                          iconSize: 18,
                          backgroundColor: p.accentSignalTint,
                          iconColor: p.accentSignal,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'CONTEXT SNAPSHOT',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: p.inkMuted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Seed Any External AI',
                                style: IronIQTheme.cardTitle.copyWith(
                                  color: p.inkPrimary,
                                  fontSize: 15.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Copy your live routines, workout history, and body metrics with the JSON protocol to start a coaching chat in Gemini, Claude, or ChatGPT.',
                      style: IronIQTheme.bodySecondary.copyWith(
                        color: p.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: const Key('agent-copy-state-btn'),
                        onPressed:
                            _isCopyingState ? null : () => _copyAppState(store),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: p.surfaceCard,
                          foregroundColor: p.inkPrimary,
                          side: BorderSide(color: p.borderStrong, width: 1.0),
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(Icons.content_copy_rounded, size: 18),
                        label: Semantics(
                          label: 'Copy full app state snapshot to clipboard',
                          excludeSemantics: true,
                          child: Text(
                            _isCopyingState
                                ? 'Copying State…'
                                : 'Copy App State',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Step 2: Execute Protocol
              Container(
                key: const Key('agent-execute-card'),
                width: double.infinity,
                decoration: p.cardDecoration(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        p.iconBadge(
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
                                'EXECUTE PROTOCOL',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: p.inkMuted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Paste Agent Reply',
                                style: IronIQTheme.cardTitle.copyWith(
                                  color: p.inkPrimary,
                                  fontSize: 15.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('agent-clear-input-btn'),
                          tooltip: 'Clear input',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: hasInput || _error != null || result != null
                                ? p.inkPrimary
                                : p.inkMuted,
                          ),
                          onPressed: _isRunning ? null : _clearInput,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Paste JSON queries or actions from Gemini, Claude, or ChatGPT. Queries return copyable output; changes queue in Coach Inbox for your approval.',
                      style: IronIQTheme.bodySecondary.copyWith(
                        color: p.inkSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('agent-paste-input'),
                      controller: _inputCtrl,
                      minLines: 5,
                      maxLines: 10,
                      enabled: !_isRunning,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        height: 1.4,
                        color: p.inkPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText:
                            '{"command": "get_full_snapshot", "args": {}}',
                        hintStyle: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          color: p.inkMuted,
                        ),
                        filled: true,
                        fillColor: p.surfaceSubtle,
                        contentPadding: const EdgeInsets.all(12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: p.borderHairline,
                            width: 1.0,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: p.borderHairline,
                            width: 1.0,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: p.accentSignal,
                            width: 1.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              key: const Key('agent-paste-btn'),
                              onPressed:
                                  _isRunning ? null : _pasteFromClipboard,
                              style: OutlinedButton.styleFrom(
                                backgroundColor: p.surfaceCard,
                                foregroundColor: p.inkPrimary,
                                side: BorderSide(
                                  color: p.borderStrong,
                                  width: 1.0,
                                ),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              icon: const Icon(
                                Icons.content_paste_rounded,
                                size: 18,
                              ),
                              label: const Text(
                                'Paste',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              key: const Key('agent-run-btn'),
                              onPressed:
                                  _isRunning ? null : () => _runProtocol(store),
                              style: FilledButton.styleFrom(
                                backgroundColor: p.accentSignal,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                              ),
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 20,
                              ),
                              label: Text(
                                _isRunning ? 'Running…' : 'Run',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Error Banner
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('agent-paste-error'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.semanticDangerTint,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.semanticDanger, width: 1.0),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 20,
                        color: p.semanticDanger,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                            color: p.inkPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Queued Mutations Banner
              if (result != null && result.hasQueuedMutations) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('agent-queued-banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: p.accentSignalTint,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.accentSignal, width: 1.0),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.inbox_rounded,
                            size: 20,
                            color: p.accentSignal,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Queued ${result.queuedMutationCount} ${result.queuedMutationCount == 1 ? 'action' : 'actions'} in Coach Inbox — nothing changed yet',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                                color: p.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (result.queuedSummaries.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        for (final summary
                            in result.queuedSummaries.take(5))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• $summary',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.35,
                                color: p.inkPrimary,
                              ),
                            ),
                          ),
                        if (result.queuedSummaries.length > 5)
                          Text(
                            '+ ${result.queuedSummaries.length - 5} more actions',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.inkSecondary,
                            ),
                          ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: FilledButton.icon(
                          key: const Key('agent-review-inbox-btn'),
                          onPressed: _openCoachInbox,
                          style: FilledButton.styleFrom(
                            backgroundColor: p.accentSignal,
                            foregroundColor: Colors.white,
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                          ),
                          label: const Text(
                            'Review in Coach Inbox',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Agent Output Box (Read Query Results)
              if (result != null && result.hasReadOutput) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('agent-output-box'),
                  width: double.infinity,
                  decoration: p.cardDecoration(),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Agent Output',
                              style: IronIQTheme.cardTitle.copyWith(
                                color: p.inkPrimary,
                                fontSize: 15.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            key: const Key('agent-copy-output-btn'),
                            onPressed: () =>
                                _copyOutput(result.readOutputJson!),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: p.surfaceCard,
                              foregroundColor: p.inkPrimary,
                              side: BorderSide(
                                color: p.borderStrong,
                                width: 1.0,
                              ),
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text(
                              'Copy Output',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxHeight: 280),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: p.borderHairline,
                            width: 1.0,
                          ),
                        ),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            result.readOutputJson!,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              height: 1.4,
                              color: p.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
