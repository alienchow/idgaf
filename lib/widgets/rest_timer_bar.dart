import 'package:material_ui/material_ui.dart';

import '../theme/ironiq_theme.dart';

/// Flighty-style dark floating rest timer pill docked above bottom nav.
/// Uses a crisp 1dp border in Dark Mode so the pill stands out cleanly against
/// the `#121210` matte charcoal canvas.
class RestTimerBar extends StatelessWidget {
  const RestTimerBar({
    super.key,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.isRunning,
    required this.onTogglePause,
    required this.onAddSeconds,
    required this.onSelectPreset,
    required this.onDismiss,
  });

  final int remainingSeconds;
  final int totalSeconds;
  final bool isRunning;
  final VoidCallback onTogglePause;
  final ValueChanged<int> onAddSeconds;
  final ValueChanged<int> onSelectPreset;
  final VoidCallback onDismiss;

  String _fmt(int s) {
    final safe = s < 0 ? 0 : s;
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final rem = (safe % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final progress = totalSeconds > 0
        ? (remainingSeconds / totalSeconds).clamp(0.0, 1.0)
        : 0.0;
    final done = remainingSeconds <= 0;

    return Container(
      key: const Key('rest-timer-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: p.darkPill,
        borderRadius: BorderRadius.circular(999),
        border: p.isDark
            ? Border.all(color: p.borderStrong, width: 1.0)
            : null,
        boxShadow: IronIQTheme.floatingShadow,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              key: const Key('rest-timer-toggle'),
              borderRadius: BorderRadius.circular(999),
              onTap: onTogglePause,
              child: Semantics(
                button: true,
                label: isRunning ? 'Pause rest timer' : 'Resume rest timer',
                excludeSemantics: true,
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(
                          value: done ? 1.0 : progress,
                          strokeWidth: 2.5,
                          backgroundColor: const Color(0xFF3A3733),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            done ? p.semanticSuccess : p.accentSignal,
                          ),
                        ),
                      ),
                      Icon(
                        done
                            ? Icons.check_rounded
                            : (isRunning
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded),
                        size: 14,
                        color: p.darkPillInk,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              _fmt(remainingSeconds),
              key: const Key('rest-timer-display'),
              style: IronIQTheme.lcdDigits.copyWith(
                fontSize: 18,
                color: done ? const Color(0xFF6EE7B7) : p.darkPillInk,
              ),
            ),
            const SizedBox(width: 12),
            _PillStepAction(
              key: const Key('rest-timer-sub-15'),
              label: '-15s',
              semanticLabel: 'Subtract 15 seconds from rest timer',
              onTap: () => onAddSeconds(-15),
            ),
            const SizedBox(width: 6),
            _PillStepAction(
              key: const Key('rest-timer-add-15'),
              label: '+15s',
              semanticLabel: 'Add 15 seconds to rest timer',
              onTap: () => onAddSeconds(15),
            ),
            const SizedBox(width: 6),
            _PillStepAction(
              key: const Key('rest-timer-dismiss'),
              label: 'Skip',
              semanticLabel: 'Dismiss rest timer',
              isHighlight: true,
              onTap: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _PillStepAction extends StatelessWidget {
  const _PillStepAction({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.isHighlight = false,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback onTap;
  final bool isHighlight;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isHighlight
                ? p.accentSignal
                : (p.isDark ? p.surfaceCard : const Color(0xFF2B2926)),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: isHighlight ? Colors.white : p.darkPillInk,
            ),
          ),
        ),
      ),
    );
  }
}
