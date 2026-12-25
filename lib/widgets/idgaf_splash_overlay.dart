import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/ironiq_theme.dart';

/// Randomized deadpan/sarcastic gym slogans displayed on the IDGAF splash screen.
const List<String> kIdgafSlogans = [
  'To be more jacked than other dads',
  'Maybe my wife will love me now',
  'Aim to develop body dysmorphia',
  'Lifting heavy circles to silence the voices',
  'Therapy is expensive, iron is already paid for',
  'Cardio? Never heard of her',
  'Built for carrying all the groceries in one trip',
  'Chasing a pump that lasts 14 minutes',
  'Training for a shirtless beach photo I will never take',
  'Skipping leg day is a moral failing',
  'Ego lifting, but with a spreadsheet',
  'Progressively overloading my lower back since 2018',
  'Creatine is my only personality trait',
  'Deloading only when my joints file a formal complaint',
  'Training hard enough to justify a second dinner',
  'One more set until I finally feel something',
  'Out-benching guys half my age out of pure spite',
  'My rest timer is strictly a suggestion',
  'Bulking indefinitely until further notice',
  'Getting strong enough to intimidate the HOA board',
  'Technically this counts as self-care',
];

/// Full-screen Braun Paper Ledger loading splash overlay with the centered
/// Gigachad moustache icon, `IDGAF` wordmark, and a randomized sarcastic slogan.
/// Auto-dismisses smoothly after ~1.6s (or ~3.5s when `?splash=1`), and can be
/// skipped instantly by tapping anywhere.
class IdgafSplashOverlay extends StatefulWidget {
  const IdgafSplashOverlay({
    super.key,
    required this.child,
    this.enabled = true,
  });

  final Widget child;
  final bool enabled;

  @override
  State<IdgafSplashOverlay> createState() => _IdgafSplashOverlayState();
}

class _IdgafSplashOverlayState extends State<IdgafSplashOverlay> {
  late final String _slogan;
  late bool _visible;
  bool _fadingOut = false;
  Timer? _dismissTimer;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    final idx = math.Random().nextInt(kIdgafSlogans.length);
    _slogan = kIdgafSlogans[idx];
    _visible = widget.enabled;

    if (_visible) {
      final holdForCapture = Uri.base.queryParameters['splash'] == '1';
      final duration = holdForCapture
          ? const Duration(milliseconds: 4000)
          : const Duration(milliseconds: 1650);
      _dismissTimer = Timer(duration, _dismiss);
    }
  }

  void _dismiss() {
    if (!mounted || !_visible || _fadingOut) return;
    _dismissTimer?.cancel();
    setState(() => _fadingOut = true);
    _hideTimer = Timer(const Duration(milliseconds: 280), () {
      if (mounted) {
        setState(() => _visible = false);
      }
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_visible)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('idgaf-splash-overlay'),
              behavior: HitTestBehavior.opaque,
              onTap: _dismiss,
              child: AnimatedOpacity(
                opacity: _fadingOut ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOut,
                child: Material(
                  type: MaterialType.canvas,
                  color: IronIQPalette.of(context).bgCanvas,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 36),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Spacer(flex: 3),
                          // Centered Gigachad Moustache Icon
                          Container(
                            width: 120,
                            height: 120,
                            decoration: BoxDecoration(
                              color: IronIQPalette.of(context).surfaceCard,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: IronIQPalette.of(context).borderHairline,
                                width: 1.0,
                              ),
                              boxShadow: IronIQTheme.floatingShadow,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.asset(
                              'assets/images/idgaf_icon.png',
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Icon(
                                Icons.fitness_center_rounded,
                                size: 48,
                                color: IronIQPalette.of(context).inkPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          // IDGAF Wordmark
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'IDGAF',
                                key: Key('idgaf-splash-title'),
                                style: TextStyle(
                                  fontFamily: IronIQTheme.fontFamily,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.4,
                                  color: IronIQPalette.of(context).inkPrimary,
                                  decoration: TextDecoration.none,
                                  height: 1.1,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: IronIQPalette.of(context).accentSignal,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Randomized Sarcastic Gym Slogan
                          Text(
                            '“$_slogan”',
                            key: const Key('idgaf-splash-slogan'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: IronIQTheme.fontFamily,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: IronIQPalette.of(context).inkSecondary,
                              decoration: TextDecoration.none,
                              height: 1.4,
                            ),
                          ),
                          const Spacer(flex: 3),
                          Text(
                            'Tap anywhere to lift',
                            style: TextStyle(
                              fontFamily: IronIQTheme.fontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: IronIQPalette.of(context).inkMuted,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
