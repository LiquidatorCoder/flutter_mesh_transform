import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ui.dart';

/// The size the pass is drawn at before it is scaled to the screen.
const _design = Size(300, 432);

class CardDemo extends Demo {
  const CardDemo({super.key, required super.settings, required super.replay, required this.intro});

  /// True until the user first touches the app. While it is, the pass shows itself off once.
  final ValueNotifier<bool> intro;

  @override
  State<CardDemo> createState() => _CardDemoState();
}

class _CardDemoState extends State<CardDemo> with Replayable {
  bool _away = false;
  Timer? _replayTimer;
  Timer? _introTimer;

  @override
  void initState() {
    super.initState();
    if (widget.intro.value) {
      _introTimer = Timer(const Duration(milliseconds: 700), () {
        widget.intro.removeListener(_cancelIntro);
        widget.intro.value = false;
        if (mounted && !reducedMotion(context)) _cycle(const Duration(milliseconds: 500));
      });
      widget.intro.addListener(_cancelIntro);
    }
  }

  void _cancelIntro() => _introTimer?.cancel();

  @override
  void dispose() {
    widget.intro.removeListener(_cancelIntro);
    _introTimer?.cancel();
    _replayTimer?.cancel();
    super.dispose();
  }

  void _set(bool away) {
    toggleHaptic();
    setState(() => _away = away);
  }

  @override
  void play() => _cycle(const Duration(milliseconds: 900));

  /// Out and back from the current state.
  void _cycle(Duration hold) {
    if (_replayTimer?.isActive ?? false) return;
    final original = _away;
    _set(!original);
    _replayTimer = Timer(hold, () {
      if (mounted) _set(original);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      label: _away ? 'Bring the pass back' : 'Send the pass away',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _replayTimer?.cancel();
          _set(!_away);
        },
        child: DemoStage(
          title: 'Membership pass',
          subtitle: 'Tap to send it off, tap again to call it back.',
          away: _away,
          direction: settings.direction,
          builder: (context, screen, content) {
            final scale = math.min(
              1.25,
              math.min((content.width - Space.l) / _design.width, (content.height - Space.l) / _design.height),
            );
            final rect = Rect.fromCenter(
              center: content.center,
              width: _design.width * math.max(0.1, scale),
              height: _design.height * math.max(0.1, scale),
            );
            return [
              Positioned.fromRect(
                rect: rect,
                child: WarpHint(
                  visible: _away && !StageScope.of(context).pinned,
                  child: const HintText('Tap to bring it back'),
                ),
              ),
              Positioned.fromRect(
                rect: rect,
                child: Warp(
                  active: _away,
                  settings: settings,
                  bleed: bleedFor(rect, screen, settings),
                  child: const FittedBox(child: _Pass()),
                ),
              ),
            ];
          },
        ),
      ),
    );
  }
}

class _Pass extends StatelessWidget {
  const _Pass();

  static const _ink = Color(0xFF16161A);
  static const _soft = Color(0xFF66666E);

  @override
  Widget build(BuildContext context) {
    // Artwork with a fixed layout: larger text would push it off the card.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Container(
        width: _design.width,
        height: _design.height,
        padding: const EdgeInsets.all(Space.m),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFBFAF7), Color(0xFFE4E2DC)],
          ),
          borderRadius: BorderRadius.circular(Radii.xl),
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: softShadow,
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: _ink, height: 1.2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.m),
                  child: const CustomPaint(painter: _MeshArt()),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(Space.s, Space.m, Space.s, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Abhay Maurya',
                      maxLines: 1,
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -1),
                    ),
                    SizedBox(height: 4),
                    Text('Studio member since 2024', maxLines: 1, style: TextStyle(fontSize: 13, color: _soft)),
                  ],
                ),
              ),
              const SizedBox(height: Space.m),
              const CustomPaint(size: Size(double.infinity, 1), painter: _Perforation()),
              const SizedBox(height: Space.m),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: Space.s),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    CustomPaint(size: Size(120, 32), painter: _Barcode()),
                    Spacer(),
                    Text(
                      'No. 0042',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.s),
            ],
          ),
        ),
      ),
    );
  }
}

/// A straight, even grid, so that the warp visibly bends it.
class _MeshArt extends CustomPainter {
  const _MeshArt();

  static const _columns = 10;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF11130E));
    final line = Paint()
      ..strokeWidth = 2
      ..color = Palette.accent.withValues(alpha: 0.85);
    // Lines sit inside the edges, a cell apart both ways.
    final cell = (size.width - 2) / _columns;
    for (var i = 0; i <= _columns; i++) {
      canvas.drawLine(Offset(1 + i * cell, 0), Offset(1 + i * cell, size.height), line);
    }
    final rows = (size.height / cell).floor();
    final top = (size.height - rows * cell) / 2;
    for (var j = 0; j <= rows; j++) {
      canvas.drawLine(Offset(0, top + j * cell), Offset(size.width, top + j * cell), line);
    }
  }

  @override
  bool shouldRepaint(_MeshArt oldDelegate) => false;
}

class _Perforation extends CustomPainter {
  const _Perforation();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x33000000)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, 0), Offset(math.min(x + 4, size.width), 0), paint);
    }
  }

  @override
  bool shouldRepaint(_Perforation oldDelegate) => false;
}

class _Barcode extends CustomPainter {
  const _Barcode();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF16161A);
    var x = 0.0;
    for (var i = 0; x < size.width - 4; i++) {
      final bar = 1.0 + (i * 7 % 3);
      canvas.drawRect(Rect.fromLTWH(x, 0, bar, size.height), paint);
      x += bar + 2 + (i * 5 % 2);
    }
  }

  @override
  bool shouldRepaint(_Barcode oldDelegate) => false;
}
