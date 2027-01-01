import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/ironiq_theme.dart';

/// Braun Paper Ledger Warm-Up & Post-Workout Cardio Card.
/// Flat `#FFFFFF` surface, `1dp` `#E5E3DC` hairline, clean minimalist vector
/// icon badge (`#EFECE6`), tabular elapsed timer, and calm 48dp controls.
class CardioTimerCard extends StatefulWidget {
  const CardioTimerCard({
    super.key,
    required this.phase,
    required this.block,
    required this.onUpdate,
    this.clock,
  });

  final CardioPhase phase;
  final CardioBlock? block;
  final Future<void> Function({
    CardioType? type,
    int? targetMinutes,
    int? actualMinutes,
    int? durationSeconds,
    double? distanceMeters,
    bool? completed,
    String? notes,
  }) onUpdate;
  final DateTime Function()? clock;

  @override
  State<CardioTimerCard> createState() => _CardioTimerCardState();
}

class _CardioTimerCardState extends State<CardioTimerCard>
    with WidgetsBindingObserver {
  Timer? _ticker;
  int _elapsedSeconds = 0;
  int _baseElapsedSeconds = 0;
  DateTime? _startedAt;
  bool _running = false;
  bool _skipped = false;
  bool _showDetails = false;
  late TextEditingController _distanceController;
  late TextEditingController _notesController;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  int _blockSeconds(CardioBlock? b) {
    if (b == null) return 0;
    if (b.durationSeconds != null) return b.durationSeconds!;
    if (b.actualMinutes != null) return b.actualMinutes! * 60;
    return 0;
  }

  bool _syncElapsedFromClock() {
    if (!_running || _startedAt == null) return false;
    final now = _now();
    final rawDelta = now.difference(_startedAt!).inSeconds;
    final alreadyElapsed = _elapsedSeconds - _baseElapsedSeconds;
    if (rawDelta < alreadyElapsed) {
      _baseElapsedSeconds = _elapsedSeconds;
      _startedAt = now;
      return false;
    }
    final next = _baseElapsedSeconds + rawDelta;
    if (next != _elapsedSeconds) {
      _elapsedSeconds = next;
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _elapsedSeconds = _blockSeconds(widget.block);
    _baseElapsedSeconds = _elapsedSeconds;
    _distanceController = TextEditingController(
      text: widget.block?.distanceMeters?.toStringAsFixed(0) ?? '',
    );
    _notesController = TextEditingController(text: widget.block?.notes ?? '');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      if (_syncElapsedFromClock()) {
        setState(() {});
      }
    }
  }

  @override
  void didUpdateWidget(covariant CardioTimerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block?.id != widget.block?.id) {
      if (oldWidget.block != null) {
        _stopTimer(notify: false);
        _elapsedSeconds = _blockSeconds(widget.block);
        _baseElapsedSeconds = _elapsedSeconds;
        _skipped = false;
      } else if (!_running && _elapsedSeconds == 0) {
        _elapsedSeconds = _blockSeconds(widget.block);
        _baseElapsedSeconds = _elapsedSeconds;
      }
      _distanceController.text =
          widget.block?.distanceMeters?.toStringAsFixed(0) ?? '';
      final incomingNotes = widget.block?.notes ?? '';
      _notesController.text = incomingNotes == 'Skipped' ? '' : incomingNotes;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _distanceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _startTimer() {
    if (_running) return;
    setState(() {
      _baseElapsedSeconds = _elapsedSeconds;
      _startedAt = _now();
      _running = true;
      _skipped = false;
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_syncElapsedFromClock()) {
        setState(() {});
      }
    });
  }

  void _pauseTimer() {
    _stopTimer();
    if (_elapsedSeconds > 0) {
      final mins = (_elapsedSeconds / 60).ceil().clamp(1, 240);
      widget.onUpdate(
        actualMinutes: mins,
        durationSeconds: _elapsedSeconds,
      );
    }
  }

  void _resetTimer() {
    _stopTimer();
    setState(() {
      _elapsedSeconds = 0;
      _baseElapsedSeconds = 0;
      _startedAt = null;
      _skipped = false;
    });
    widget.onUpdate(
      completed: false,
      actualMinutes: 0,
      durationSeconds: 0,
    );
  }

  void _stopTimer({bool notify = true}) {
    _syncElapsedFromClock();
    _baseElapsedSeconds = _elapsedSeconds;
    _startedAt = null;
    _ticker?.cancel();
    _ticker = null;
    if (notify && _running && mounted) {
      setState(() => _running = false);
    } else {
      _running = false;
    }
  }

  Future<void> _logComplete() async {
    _stopTimer();
    final isWarmup = widget.phase == CardioPhase.warmup;
    final targetMins = widget.block?.targetMinutes ?? (isWarmup ? 8 : 12);
    final loggedSecs =
        _elapsedSeconds > 0 ? _elapsedSeconds : targetMins * 60;
    final loggedMins = (loggedSecs / 60).ceil().clamp(1, 240);
    final rawDist = double.tryParse(_distanceController.text.trim());
    final validDist =
        rawDist != null && rawDist.isFinite && rawDist >= 0 ? rawDist : null;
    final trimmedNotes = _notesController.text.trim();
    final cleanNotes = trimmedNotes == 'Skipped' ? '' : trimmedNotes;
    if (trimmedNotes == 'Skipped') {
      _notesController.clear();
    }
    setState(() {
      _elapsedSeconds = loggedSecs;
      _baseElapsedSeconds = loggedSecs;
      _skipped = false;
    });
    await widget.onUpdate(
      targetMinutes: targetMins,
      completed: true,
      actualMinutes: loggedMins,
      durationSeconds: loggedSecs,
      distanceMeters: validDist,
      notes: cleanNotes,
    );
  }

  Future<void> _skipCardio() async {
    _stopTimer();
    final isWarmup = widget.phase == CardioPhase.warmup;
    final targetMins = widget.block?.targetMinutes ?? (isWarmup ? 8 : 12);
    setState(() {
      _skipped = true;
    });
    await widget.onUpdate(
      targetMinutes: targetMins,
      completed: false,
      notes: 'Skipped',
    );
  }

  String _formatClock(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final isWarmup = widget.phase == CardioPhase.warmup;
    final isDone = block?.completed ?? false;
    final cardioType = block?.type ?? CardioType.inclineWalk;
    final targetMins = block?.targetMinutes ?? (isWarmup ? 8 : 12);
    final phaseTitle = isWarmup ? 'Warm-up' : 'Cool-down';

    final Color badgeBg;
    final Color badgeFg;
    final String badgeText;
    if (isDone) {
      badgeBg = IronIQPalette.of(context).semanticSuccessTint;
      badgeFg = IronIQPalette.of(context).semanticSuccess;
      badgeText = 'Logged';
    } else if (_running) {
      badgeBg = IronIQPalette.of(context).accentSignalTint;
      badgeFg = IronIQPalette.of(context).accentSignal;
      badgeText = 'Live';
    } else if (_skipped) {
      badgeBg = IronIQPalette.of(context).surfaceSubtle;
      badgeFg = IronIQPalette.of(context).inkMuted;
      badgeText = 'Skipped';
    } else {
      badgeBg = IronIQPalette.of(context).surfaceSubtle;
      badgeFg = IronIQPalette.of(context).inkSecondary;
      badgeText = '$targetMins min';
    }

    return Container(
      key: Key('cardio-card-${widget.phase.name}'),
      decoration: IronIQPalette.of(context).cardDecoration(
        borderColor: isDone
            ? IronIQPalette.of(context).semanticSuccess.withValues(alpha: 0.35)
            : IronIQPalette.of(context).borderHairline,
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IronIQPalette.of(context).iconBadge(
                IronIQTheme.cardioIcon(cardioType),
                size: 38,
                iconSize: 19,
                backgroundColor: isDone
                    ? IronIQPalette.of(context).semanticSuccessTint
                    : IronIQPalette.of(context).iconContainer,
                iconColor: isDone
                    ? IronIQPalette.of(context).semanticSuccess
                    : IronIQPalette.of(context).inkPrimary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      block == null
                          ? 'Optional $phaseTitle · ${cardioType.label}'
                          : '$phaseTitle: $targetMins min ${cardioType.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: IronIQPalette.of(context).inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _formatClock(_elapsedSeconds),
                          key: Key('cardio-clock-${widget.phase.name}'),
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 13.5,
                            color: _running
                                ? IronIQPalette.of(context).accentSignal
                                : (isDone
                                    ? IronIQPalette.of(context).semanticSuccess
                                    : IronIQPalette.of(context).inkSecondary),
                          ),
                        ),
                        Text(
                          'elapsed',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: IronIQPalette.of(context).inkMuted,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: badgeFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _showDetails ? 'Hide cardio options' : 'Edit cardio',
                onPressed: () => setState(() => _showDetails = !_showDetails),
                style: IconButton.styleFrom(
                  foregroundColor: IronIQPalette.of(context).inkSecondary,
                  minimumSize: const Size(48, 48),
                ),
                icon: Icon(
                  _showDetails
                      ? Icons.expand_less_rounded
                      : Icons.tune_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: _CardioActionPill(
                  key: Key('cardio-start-${widget.phase.name}'),
                  semanticLabel: _running
                      ? 'Pause ${widget.phase.label} timer'
                      : 'Start ${widget.phase.label} timer',
                  label: _running ? 'Pause' : 'Start',
                  icon: _running
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  bgColor: _running
                      ? IronIQPalette.of(context).accentSignalTint
                      : IronIQPalette.of(context).surfaceSubtle,
                  fgColor: _running
                      ? IronIQPalette.of(context).accentSignal
                      : IronIQPalette.of(context).inkPrimary,
                  onTap: _running ? _pauseTimer : _startTimer,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: _CardioActionPill(
                  key: Key('cardio-log-${widget.phase.name}'),
                  semanticLabel: 'Log ${widget.phase.label} cardio complete',
                  label: isDone ? 'Logged' : 'Log',
                  icon: Icons.check_rounded,
                  bgColor: isDone
                      ? IronIQPalette.of(context).semanticSuccess
                      : IronIQPalette.of(context).semanticSuccessTint,
                  fgColor: isDone
                      ? Colors.white
                      : IronIQPalette.of(context).semanticSuccess,
                  onTap: _logComplete,
                ),
              ),
              const SizedBox(width: 8),
              _CardioActionPill(
                key: Key('cardio-skip-${widget.phase.name}'),
                semanticLabel: 'Skip ${widget.phase.label} cardio',
                label: 'Skip',
                bgColor: IronIQPalette.of(context).surfaceCard,
                fgColor: IronIQPalette.of(context).inkSecondary,
                borderColor: IronIQPalette.of(context).borderHairline,
                onTap: _skipCardio,
              ),
            ],
          ),
          if (_showDetails) ...[
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 12),
            DropdownButtonFormField<CardioType>(
              initialValue: cardioType,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Cardio Modality',
                isDense: true,
              ),
              items: CardioType.values
                  .map(
                    (t) => DropdownMenuItem(
                      value: t,
                      child: Text(
                        t.label,
                        style: const TextStyle(fontSize: 14.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (next) {
                if (next != null) {
                  widget.onUpdate(type: next);
                }
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _distanceController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: IronIQTheme.tabularNumeric.copyWith(fontSize: 15),
                    decoration: const InputDecoration(
                      labelText: 'Distance (m)',
                      hintText: 'e.g. 1500',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _logComplete(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _notesController,
                    style: const TextStyle(fontSize: 14.5),
                    decoration: const InputDecoration(
                      labelText: 'Notes',
                      hintText: 'Incline 8%',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _logComplete(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: Key('cardio-reset-${widget.phase.name}'),
                onPressed: _resetTimer,
                icon: const Icon(Icons.replay_rounded, size: 16),
                label: const Text('Reset Timer'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CardioActionPill extends StatelessWidget {
  const _CardioActionPill({
    super.key,
    required this.semanticLabel,
    required this.label,
    this.icon,
    required this.bgColor,
    required this.fgColor,
    this.borderColor,
    required this.onTap,
  });

  final String semanticLabel;
  final String label;
  final IconData? icon;
  final Color bgColor;
  final Color fgColor;
  final Color? borderColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: borderColor != null
                ? Border.all(color: borderColor!, width: 1.0)
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fgColor),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
