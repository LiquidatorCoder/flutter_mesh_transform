import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'ui.dart';

const _design = Size(280, 320);
const _buttonHeight = 56.0;

/// The card dips for this long before it leaves.
const _launchDelay = Duration(milliseconds: 80);

/// Where the streaks start, so that they are already under way when the card moves.
const _streakHeadStart = 0.25;

class PayDemo extends Demo {
  const PayDemo({super.key, required super.settings, required super.replay});

  @override
  State<PayDemo> createState() => _PayDemoState();
}

class _PayDemoState extends State<PayDemo> with SingleTickerProviderStateMixin, Replayable {
  /// What the user asked for; [_away] follows it once the card has dipped.
  bool _sent = false;
  bool _away = false;
  late final AnimationController _streaks = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  final List<_Streak> _seeds = List.generate(18, _Streak.seed);
  bool _streaksFall = false;
  Timer? _launch;
  Timer? _replayTimer;

  @override
  void dispose() {
    _launch?.cancel();
    _replayTimer?.cancel();
    _streaks.dispose();
    super.dispose();
  }

  /// Sends, or undoes a send at whatever stage it has reached.
  void _set(bool sent) {
    toggleHaptic();
    _launch?.cancel();
    setState(() {
      _sent = sent;
      // Undo takes effect at once: a card not yet launched simply stays.
      if (!sent) _away = false;
    });
    if (reducedMotion(context)) {
      setState(() => _away = sent);
      return;
    }
    _streaksFall = !sent;
    _streaks.forward(from: _streakHeadStart);
    if (sent) {
      _launch = Timer(_launchDelay, () {
        if (mounted) setState(() => _away = true);
      });
    }
  }

  void _toggle() {
    _replayTimer?.cancel();
    _set(!_sent);
  }

  /// One out-and-back cycle from the current state.
  @override
  void play() {
    if (_replayTimer?.isActive ?? false) return;
    final original = _sent;
    _set(!original);
    _replayTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) _set(original);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(child: CustomPaint(painter: _StreakPainter(_streaks, _seeds, () => _streaksFall))),
          ),
        ),
        DemoStage(
          title: 'Send money',
          subtitle: 'Tap the card or press Send.',
          away: _away,
          builder: (context, screen, content) {
            const gap = Space.l;
            // Pay always leaves upwards, with the streaks.
            final settings = widget.settings.copyWith(direction: AxisDirection.up, focalPoint: 0);
            final scale = math.max(
              0.1,
              math.min(
                1.1,
                math.min(
                  (content.width - Space.l) / _design.width,
                  (content.height - _buttonHeight - gap - Space.s) / _design.height,
                ),
              ),
            );
            final size = _design * scale;
            final top = content.center.dy - (size.height + gap + _buttonHeight) / 2;
            final rect = Offset(content.center.dx - size.width / 2, top) & size;
            final buttonWidth = math.min(content.width, math.max(200.0, size.width));
            return [
              Positioned.fromRect(
                rect: rect,
                child: WarpHint(visible: _away && !StageScope.of(context).pinned, child: const _Confirmation()),
              ),
              Positioned.fromRect(
                rect: Rect.fromLTWH(content.center.dx - buttonWidth / 2, rect.bottom + gap, buttonWidth, _buttonHeight),
                child: _PayButton(sent: _sent, onTap: _toggle),
              ),
              Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  // Once sent the card takes no taps, so a double tap on it is one tap.
                  ignoring: _sent,
                  child: AnimatedScale(
                    scale: _sent && !_away && !reducedMotion(context) ? 0.97 : 1,
                    duration: _launchDelay,
                    curve: Curves.easeOut,
                    child: Warp(
                      active: _away,
                      settings: settings,
                      bleed: bleedFor(rect, screen, settings),
                      child: Semantics(
                        button: true,
                        label: 'Send 889 dollars to Kristen Anderson',
                        child: GestureDetector(
                          key: const Key('pay_card'),
                          onTap: _toggle,
                          child: const FittedBox(child: _PaymentCard()),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ];
          },
        ),
      ],
    );
  }
}

class _PayButton extends StatelessWidget {
  const _PayButton({required this.sent, required this.onTap});

  final bool sent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = sent ? 'Undo' : 'Send';
    return Pressable(
      key: const Key('pay_button'),
      label: label,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: Space.m),
        decoration: BoxDecoration(
          color: sent ? Palette.raised : Palette.text,
          borderRadius: BorderRadius.circular(_buttonHeight / 2),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: sent ? Palette.text : Colors.black),
          ),
        ),
      ),
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.accent.withValues(alpha: 0.14),
                  border: Border.all(color: Palette.accent.withValues(alpha: 0.4)),
                ),
                child: const Icon(Icons.check_rounded, size: 36, color: Palette.accent),
              ),
              const SizedBox(height: Space.m),
              const Text(
                '\$889 sent',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  color: Palette.text,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              const Text('to Kristen Anderson', style: TextStyle(fontSize: 15, color: Palette.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard();

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF0E1A02);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Container(
        width: _design.width,
        height: _design.height,
        padding: const EdgeInsets.all(Space.l),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFCBFA8A), Color(0xFFA6E653)],
          ),
          borderRadius: BorderRadius.circular(Radii.xl),
          border: Border.all(color: const Color(0x80FFFFFF), width: 1.5),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: ink, height: 1.2),
          child: Column(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x1A000000)),
                child: const Text('K', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 12),
              const Text('Kristen Anderson', maxLines: 1, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const Spacer(),
              const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '\$889',
                  style: TextStyle(
                    fontSize: 80,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -4,
                    height: 1,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const Spacer(),
              const Text(
                'Dinner and the tickets',
                maxLines: 1,
                style: TextStyle(fontSize: 13, color: Color(0xB30E1A02)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Background streak particles for the send.
class _Streak {
  _Streak.seed(int i)
    : xFraction = ((i * 37 + 11) % 100) / 100,
      speed = 0.6 + ((i * 53) % 100) / 100 * 0.8,
      length = 24.0 + ((i * 17) % 80),
      startDelay = ((i * 13) % 100) / 100 * 0.35,
      thickness = 1.2 + ((i * 7) % 10) / 10;

  final double xFraction;
  final double speed;
  final double length;
  final double startDelay;
  final double thickness;
}

class _StreakPainter extends CustomPainter {
  _StreakPainter(this.animation, this.seeds, this.falling) : super(repaint: animation);

  final Animation<double> animation;
  final List<_Streak> seeds;

  /// Streaks rise when the card leaves and fall when it comes back.
  final bool Function() falling;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    for (final s in seeds) {
      final local = (t - s.startDelay) / (1.0 - s.startDelay);
      if (local <= 0 || local >= 1) continue;

      final travel = size.height + s.length + 80;
      final x = s.xFraction * size.width;
      // The gradient trails behind the head.
      final down = falling();
      final headY = down ? -s.length + local * travel * s.speed : size.height + s.length - local * travel * s.speed;
      final tailY = down ? headY - s.length : headY + s.length;
      final fade = local < 0.1 ? local / 0.2 : (local > 0.7 ? (1 - local) / 0.3 : 1.0);
      final alpha = fade.clamp(0.0, 1.0) * 0.55;

      canvas.drawLine(
        Offset(x, headY),
        Offset(x, tailY),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = s.thickness
          ..shader = ui.Gradient.linear(Offset(x, headY), Offset(x, tailY), [
            Palette.accent.withValues(alpha: alpha),
            Palette.accent.withValues(alpha: 0),
          ]),
      );
    }
  }

  @override
  bool shouldRepaint(_StreakPainter old) => false;
}
