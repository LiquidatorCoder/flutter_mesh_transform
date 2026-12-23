import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ui.dart';

const _titles = ['Orbit', 'Tide', 'Ember', 'Bloom', 'Ridge', 'Pulse'];
const _gradients = [
  [Color(0xFF4E8DF5), Color(0xFF2448B8)],
  [Color(0xFF2FC4B2), Color(0xFF0F6E78)],
  [Color(0xFFFF8A5B), Color(0xFFC93D2E)],
  [Color(0xFFF26D95), Color(0xFFB02458)],
  [Color(0xFF7FB069), Color(0xFF356343)],
  [Color(0xFFF5B942), Color(0xFFC96F12)],
];

/// Delay per tile width between the tapped tile and another.
const _step = Duration(milliseconds: 110);
const _hold = Duration(milliseconds: 1200);

class GridDemo extends Demo {
  const GridDemo({super.key, required super.settings, required super.replay});

  @override
  State<GridDemo> createState() => _GridDemoState();
}

class _GridDemoState extends State<GridDemo> with Replayable {
  final Set<int> _away = {};
  final List<Timer> _timers = [];
  int _columns = 2;

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _cancel() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  @override
  void play() => _stagger(0, comeBack: true);

  /// Sends the tiles away in order of distance from [origin], and for a replay brings them back the same way.
  void _stagger(int origin, {bool comeBack = false}) {
    _cancel();
    toggleHaptic();
    final reduced = reducedMotion(context);
    setState(_away.clear);
    Offset cell(int i) => Offset((i % _columns).toDouble(), (i ~/ _columns).toDouble());
    for (var i = 0; i < _titles.length; i++) {
      final delay = reduced ? Duration.zero : _step * (cell(i) - cell(origin)).distance;
      _timers.add(Timer(delay, () => setState(() => _away.add(i))));
      if (comeBack) _timers.add(Timer(delay + _hold, () => setState(() => _away.remove(i))));
    }
  }

  void _bringBack() {
    _cancel();
    toggleHaptic();
    setState(_away.clear);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return DemoStage(
      title: 'Six at once',
      subtitle: 'Tap a tile and the others follow it out.',
      away: _away.isNotEmpty,
      direction: settings.direction,
      builder: (context, screen, content) {
        _columns = content.width > content.height ? 3 : 2;
        final rows = _titles.length ~/ _columns;
        const gap = Space.m;
        final side = math.max(
          44.0,
          math.min(
            200.0,
            math.min(
              (content.width - Space.m - gap * (_columns - 1)) / _columns,
              (content.height - gap * (rows - 1)) / rows,
            ),
          ),
        );
        final origin = Offset(
          content.center.dx - (side * _columns + gap * (_columns - 1)) / 2,
          content.center.dy - (side * rows + gap * (rows - 1)) / 2,
        );
        final rects = [
          for (var i = 0; i < _titles.length; i++)
            (origin + Offset((i % _columns) * (side + gap), (i ~/ _columns) * (side + gap))) & Size.square(side),
        ];
        return [
          Positioned.fromRect(
            rect: content,
            child: WarpHint(
              visible: _away.length == _titles.length && !StageScope.of(context).pinned,
              child: const HintText('Tap to bring them back'),
            ),
          ),
          // Later tiles first, so they slide under the ones nearer the top.
          for (var i = _titles.length - 1; i >= 0; i--)
            Positioned.fromRect(
              key: ValueKey(i),
              rect: rects[i],
              child: Semantics(
                button: true,
                label: '${_titles[i]} tile',
                child: GestureDetector(
                  key: Key('tile_$i'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _stagger(i),
                  child: Warp(
                    active: _away.contains(i),
                    settings: settings,
                    // Narrow across, so six tiles do not each capture the whole screen.
                    bleed: bleedFor(rects[i], screen, settings, cross: Space.xl),
                    child: FittedBox(child: _Tile(i)),
                  ),
                ),
              ),
            ),
          // While any tile is out, the whole area calls them back.
          if (_away.isNotEmpty)
            Positioned.fromRect(
              rect: content,
              child: Semantics(
                button: true,
                label: 'Bring the tiles back',
                child: GestureDetector(
                  key: const Key('grid_return'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _bringBack,
                ),
              ),
            ),
        ];
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.index);

  final int index;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: ExcludeSemantics(
        child: Container(
          width: 160,
          height: 160,
          padding: const EdgeInsets.all(Space.m),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _gradients[index]),
            borderRadius: BorderRadius.circular(Radii.l),
            border: Border.all(color: const Color(0x40FFFFFF)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              CustomPaint(size: const Size.square(56), painter: _Glyph(index)),
              Text(
                _titles[index],
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.7,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Glyph extends CustomPainter {
  const _Glyph(this.index);

  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 56);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    final fill = Paint()..color = Colors.white;
    const centre = Offset(28, 28);
    switch (index) {
      case 0: // Orbit
        canvas.drawCircle(centre, 21, line);
        canvas.drawCircle(centre, 7, fill);
        canvas.drawCircle(const Offset(43, 13), 6, fill);
      case 1: // Tide
        for (final y in const [16.0, 29.0, 42.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(5, y)
              ..quadraticBezierTo(16, y - 10, 28, y)
              ..quadraticBezierTo(40, y + 10, 51, y),
            line,
          );
        }
      case 2: // Ember
        canvas.drawPath(
          Path()
            ..moveTo(29, 5)
            ..cubicTo(31, 17, 46, 22, 46, 35)
            ..cubicTo(46, 46, 38, 52, 28, 52)
            ..cubicTo(18, 52, 10, 46, 10, 36)
            ..cubicTo(10, 27, 16, 23, 19, 18)
            ..cubicTo(20, 24, 23, 27, 26, 27)
            ..cubicTo(30, 22, 31, 14, 29, 5)
            ..close(),
          fill,
        );
      case 3: // Bloom
        for (var i = 0; i < 6; i++) {
          final angle = i * math.pi / 3;
          canvas.drawCircle(centre + Offset(math.cos(angle), math.sin(angle)) * 15, 8, fill);
        }
        canvas.drawCircle(centre, 4, fill);
      case 4: // Ridge
        canvas.drawPath(
          Path()
            ..moveTo(5, 46)
            ..lineTo(22, 16)
            ..lineTo(32, 33)
            ..lineTo(39, 24)
            ..lineTo(51, 46)
            ..close(),
          line,
        );
      default: // Pulse
        canvas.drawPath(
          Path()
            ..moveTo(4, 30)
            ..lineTo(16, 30)
            ..lineTo(23, 11)
            ..lineTo(33, 46)
            ..lineTo(39, 30)
            ..lineTo(52, 30),
          line,
        );
    }
  }

  @override
  bool shouldRepaint(_Glyph oldDelegate) => oldDelegate.index != index;
}
