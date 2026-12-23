import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_mesh_transform/flutter_mesh_transform.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'ui.dart';

const _iconSize = 44.0;
const _iconGap = 10.0;
const _dockPadding = 10.0;
const _dockHeight = _iconSize + _dockPadding * 2 + 6;
const _iconCount = 5;

/// Which dock icon the window belongs to. Off centre, so the warp visibly aims at it.
const _target = 1;

/// How far ahead of the finger a release is judged, in seconds.
const _projection = 0.2;

/// A window that minimises into its dock icon, by button or by drag.
class DockDemo extends Demo {
  const DockDemo({super.key, required super.settings, required super.replay, required this.aim});

  /// Filled in at layout, for Copy code.
  final DockAim aim;

  @override
  State<DockDemo> createState() => _DockDemoState();
}

class _DockDemoState extends State<DockDemo> with TickerProviderStateMixin, Replayable {
  /// 0 is open, 1 is inside the dock.
  late final AnimationController _warp = AnimationController.unbounded(vsync: this);
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  bool _pinned = false;
  double _last = 0;
  static const _still = AlwaysStoppedAnimation<double>(0);

  bool _minimised = false;
  bool _dragging = false;
  bool _caught = false;
  double _caughtVelocity = 0;
  double _dragStart = 0;
  double _dragged = 0;

  /// Pixels the window moves as the warp goes from 0 to 1, so that a drag tracks the finger.
  double _travel = 1;
  Timer? _replayTimer;

  double get _yTravel => math.max(dockMinTravel, widget.settings.yTravel);

  @override
  void initState() {
    super.initState();
    _warp.addListener(_watchForImpact);
  }

  /// The icon reacts as the window reaches it, well before the spring has settled.
  void _watchForImpact() {
    if (_minimised && _last <= 0.9 && _warp.value > 0.9) _bounce.forward(from: 0);
    _last = _warp.value;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pinned = StageScope.of(context).pinned;
    if (pinned == _pinned) return;
    _pinned = pinned;
    if (pinned) {
      _replayTimer?.cancel();
      _warp.animateTo(pinnedProgress, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    } else {
      _moveTo(_minimised);
    }
  }

  @override
  void dispose() {
    _replayTimer?.cancel();
    _warp.dispose();
    _bounce.dispose();
    super.dispose();
  }

  void _moveTo(bool minimised, {double? velocity}) {
    final speed = velocity ?? _warp.velocity;
    final target = minimised ? 1.0 : 0.0;
    final changed = minimised != _minimised;
    if (changed) toggleHaptic();
    setState(() => _minimised = minimised);
    // A drag can let go beyond the point of impact.
    if (changed && minimised && _warp.value > 0.9 && !reducedMotion(context)) _bounce.forward(from: 0);
    if (reducedMotion(context)) {
      _warp.value = target;
      return;
    }
    final response = widget.settings.response;
    final spring = SpringDescription(
      mass: 1,
      stiffness: math.pow(2 * math.pi / response, 2).toDouble(),
      damping: 4 * math.pi * widget.settings.dampingRatio / response,
    );
    // `then` only fires if nothing interrupts the spring, which is when the window has landed.
    _warp.animateWith(SpringSimulation(spring, _warp.value, target, speed)).then((_) {
      if (mounted) _warp.value = target;
    });
  }

  @override
  void play() {
    if (_replayTimer?.isActive ?? false) return;
    final original = _minimised;
    _moveTo(!original);
    _replayTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) _moveTo(original);
    });
  }

  void _down(DragDownDetails details) {
    // Nothing to catch once the window is in the dock.
    _caught = !(_minimised && !_warp.isAnimating);
    if (!_caught) return;
    _replayTimer?.cancel();
    _caughtVelocity = _warp.velocity;
    _warp.stop();
    _dragStart = _warp.value;
    _dragged = 0;
    _dragging = false;
  }

  void _update(DragUpdateDetails details) {
    if (!_caught) return;
    _dragging = true;
    _dragged += details.delta.dy;
    final value = _dragStart + _dragged / _travel;
    _warp.value = value.clamp(math.min(0.0, _dragStart), math.max(1.0, _dragStart));
  }

  void _end(DragEndDetails details) {
    if (!_caught) return;
    // A press that never moved: a lone drag recognizer wins it anyway.
    if (!_dragging) return _cancel();
    _dragging = false;
    final velocity = details.velocity.pixelsPerSecond.dy / _travel;
    _moveTo(_warp.value + velocity * _projection > 0.5, velocity: velocity);
  }

  /// The touch turned out not to be a drag: carry on where the window was heading.
  void _cancel() {
    if (!_caught || _dragging) return;
    if (_warp.value != (_minimised ? 1 : 0)) _moveTo(_minimised, velocity: _caughtVelocity);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final reduced = reducedMotion(context);
    return DemoStage(
      title: 'Into the dock',
      subtitle: 'Drag it down, or press the yellow button.',
      builder: (context, screen, content) {
        const dockWidth = _iconCount * _iconSize + (_iconCount - 1) * _iconGap + _dockPadding * 2;
        final dock = Rect.fromLTWH(
          content.center.dx - dockWidth / 2,
          content.bottom - _dockHeight,
          dockWidth,
          _dockHeight,
        );
        final gap = content.height > 420 ? Space.xl : Space.m;
        final height = math.max(96.0, math.min(400.0, dock.top - gap - content.top));
        final width = math.min(360.0, content.width - Space.m);
        final window = Rect.fromLTWH(
          content.center.dx - width / 2,
          content.top + math.max(0, (dock.top - gap - content.top - height) / 2),
          width,
          height,
        );
        final iconCentre = Offset(
          dock.left + _dockPadding + _target * (_iconSize + _iconGap) + _iconSize / 2,
          dock.top + _dockPadding + _iconSize / 2,
        );

        // The warped area spans the screen and ends on the icon, so the window drains into it.
        final side = math.max(0.0, math.min(window.left, screen.width - window.right));
        final below = math.max(0.0, iconCentre.dy - window.bottom);
        // Room above for the spring's swing on restore, as far as the screen goes.
        final above = math.min(
          math.max(0.0, window.top),
          overshootRoom(window.height + below, travel: _yTravel, dampingRatio: settings.dampingRatio),
        );
        final bleed = EdgeInsets.fromLTRB(side, above, side, below);
        final area = bleed.inflateRect(window);
        final focalPoint = 2 * (iconCentre.dx - area.left) / area.width - 1;
        _travel = _yTravel * area.height;
        widget.aim
          ..focalPoint = focalPoint
          ..bleed = bleed;

        return [
          // Under the window, so the neck runs over the plate and in behind the icon.
          Positioned.fromRect(rect: dock, child: const _DockPlate()),
          Positioned.fromRect(
            rect: window,
            child: ValueListenableBuilder<double>(
              valueListenable: _warp,
              builder: (context, t, child) => IgnorePointer(
                child: ExcludeSemantics(
                  excluding: !_minimised,
                  child: Opacity(
                    key: const Key('hint'),
                    opacity: _minimised && !_pinned ? ((t - 0.8) / 0.2).clamp(0.0, 1.0) : 0,
                    child: child,
                  ),
                ),
              ),
              child: const HintText('Tap Notes in the dock to restore it'),
            ),
          ),
          Positioned.fromRect(
            rect: window,
            child: IgnorePointer(
              ignoring: _minimised && reduced,
              child: GestureDetector(
                key: const Key('dock_window'),
                // Also catches a window that is mid-flight and momentarily out of sight.
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                // Its scroll actions would swallow the buttons inside; minimising is offered by the yellow one.
                excludeFromSemantics: true,
                onVerticalDragDown: _down,
                onVerticalDragUpdate: _update,
                onVerticalDragEnd: _end,
                onVerticalDragCancel: _cancel,
                child: AnimatedOpacity(
                  opacity: reduced && _minimised ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: MeshTransform.driven(
                    progress: reduced ? _still : _warp,
                    direction: AxisDirection.down,
                    focalPoint: focalPoint,
                    bleed: bleed,
                    padding: EdgeInsets.zero,
                    hitTestWhenHidden: false,
                    xSpread: settings.xSpread * dockSpread,
                    yFalloff: settings.yFalloff,
                    yTravel: _yTravel,
                    maxBlur: settings.maxBlur,
                    child: _Window(onMinimise: () => _moveTo(true)),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: dock,
            child: _DockIcons(bounce: reduced ? _still : _bounce, onRestore: () => _moveTo(false)),
          ),
        ];
      },
    );
  }
}

class _Window extends StatelessWidget {
  const _Window({required this.onMinimise});

  final VoidCallback onMinimise;

  @override
  Widget build(BuildContext context) {
    Widget light(Color color) => Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C20),
          borderRadius: BorderRadius.circular(Radii.m),
          boxShadow: softShadow,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.m),
            border: Border.all(color: Palette.hairline),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 44,
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: ColoredBox(
                          color: Color(0xFF2A2A30),
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 72),
                            child: Center(
                              child: Text(
                                'Trip ideas',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Palette.text),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(left: 16, top: 16, child: light(const Color(0xFFFF5F57))),
                      Positioned(left: 56, top: 16, child: light(const Color(0xFF28C840))),
                      Positioned(
                        left: 20,
                        top: 0,
                        width: 44,
                        height: 44,
                        child: Pressable(
                          key: const Key('minimise'),
                          label: 'Minimise',
                          tooltip: 'Minimise',
                          onTap: onMinimise,
                          child: Center(child: light(const Color(0xFFFEBC2E))),
                        ),
                      ),
                    ],
                  ),
                ),
                const Expanded(child: _Note()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final text = constraints.maxHeight >= 200;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(child: CustomPaint(painter: _Landscape())),
            if (text)
              const Padding(
                padding: EdgeInsets.all(Space.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lisbon in May',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: Palette.text,
                      ),
                    ),
                    SizedBox(height: Space.s),
                    Text(
                      'Ride tram 28 early, then walk the river to Belém. Book the rooftop table for Friday.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, height: 1.45, color: Palette.muted),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The photo in the note: a sun over two ridges and the water.
class _Landscape extends CustomPainter {
  const _Landscape();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF24506B), Color(0xFFE58F65), Color(0xFFF7C77E)],
          stops: [0, 0.65, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.drawCircle(Offset(w * 0.68, h * 0.46), math.min(w, h) * 0.12, Paint()..color = const Color(0xFFFFE7B8));
    Path ridge(List<double> ys) {
      final path = Path()..moveTo(0, h);
      for (var i = 0; i < ys.length; i++) {
        path.lineTo(w * i / (ys.length - 1), h * ys[i]);
      }
      return path
        ..lineTo(w, h)
        ..close();
    }

    canvas.drawPath(ridge([0.68, 0.54, 0.66, 0.58, 0.72, 0.62, 0.7]), Paint()..color = const Color(0xFF7A4B5A));
    canvas.drawPath(ridge([0.74, 0.80, 0.70, 0.82, 0.76, 0.84, 0.78]), Paint()..color = const Color(0xFF2E2A3A));
    canvas.drawRect(Rect.fromLTRB(0, h * 0.86, w, h), Paint()..color = const Color(0xFF1D3A4C));
    final glint = Paint()
      ..color = const Color(0x66FFE7B8)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final half = w * (0.09 - i * 0.022);
      final y = h * (0.89 + i * 0.035);
      canvas.drawLine(Offset(w * 0.68 - half, y), Offset(w * 0.68 + half, y), glint);
    }
  }

  @override
  bool shouldRepaint(_Landscape oldDelegate) => false;
}

class _DockPlate extends StatelessWidget {
  const _DockPlate();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF1F1F24),
        borderRadius: BorderRadius.circular(Radii.l),
        border: Border.all(color: Palette.hairline),
        boxShadow: softShadow,
      ),
    );
  }
}

class _DockIcons extends StatelessWidget {
  const _DockIcons({required this.bounce, required this.onRestore});

  final Animation<double> bounce;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < _iconCount; i++)
          Positioned(
            left: _dockPadding + i * (_iconSize + _iconGap),
            top: _dockPadding,
            width: _iconSize,
            height: _iconSize,
            child: i == _target
                ? AnimatedBuilder(
                    animation: bounce,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, -10 * math.sin(math.pi * Curves.easeOut.transform(bounce.value))),
                      child: child,
                    ),
                    child: Pressable(
                      key: const Key('dock_notes'),
                      label: 'Restore Notes',
                      tooltip: 'Notes',
                      onTap: onRestore,
                      child: const CustomPaint(painter: _IconPainter(_target)),
                    ),
                  )
                : CustomPaint(painter: _IconPainter(i)),
          ),
        const Positioned(
          left: _dockPadding + _target * (_iconSize + _iconGap) + _iconSize / 2 - 2,
          bottom: 5,
          child: SizedBox.square(
            dimension: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(color: Palette.muted, shape: BoxShape.circle),
            ),
          ),
        ),
      ],
    );
  }
}

/// Files, notes, photos, music and terminal.
class _IconPainter extends CustomPainter {
  const _IconPainter(this.index);

  final int index;

  static const _backgrounds = [
    [Color(0xFF5AB8F5), Color(0xFF1D72C9)],
    [Color(0xFFFFDD6B), Color(0xFFF2B01E)],
    [Color(0xFFF7F7F5), Color(0xFFD9D9D4)],
    [Color(0xFFFF7A70), Color(0xFFE0364C)],
    [Color(0xFF3A3A42), Color(0xFF141418)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 44, size.height / 44);
    const bounds = Rect.fromLTWH(0, 0, 44, 44);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(11)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _backgrounds[index],
        ).createShader(bounds),
    );
    final fill = Paint()..color = Colors.white;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    switch (index) {
      case 0:
        canvas.drawRRect(RRect.fromLTRBR(9, 12, 22, 20, const Radius.circular(3)), fill);
        canvas.drawRRect(RRect.fromLTRBR(9, 15, 35, 32, const Radius.circular(4)), fill);
      case 1:
        line.color = const Color(0xFF7A5200);
        canvas.drawLine(const Offset(11, 15), const Offset(33, 15), line);
        canvas.drawLine(const Offset(11, 22), const Offset(33, 22), line);
        canvas.drawLine(const Offset(11, 29), const Offset(25, 29), line);
      case 2:
        canvas.drawCircle(const Offset(29, 14), 4, fill..color = const Color(0xFFF2A53A));
        canvas.drawPath(
          Path()
            ..moveTo(7, 34)
            ..lineTo(18, 19)
            ..lineTo(26, 29)
            ..lineTo(30, 25)
            ..lineTo(37, 34)
            ..close(),
          fill..color = const Color(0xFF2F8F6B),
        );
      case 3:
        canvas.drawOval(const Rect.fromLTWH(11, 27, 9, 7), fill);
        canvas.drawOval(const Rect.fromLTWH(24, 24, 9, 7), fill);
        canvas.drawPath(
          Path()
            ..moveTo(19, 30)
            ..lineTo(19, 14)
            ..lineTo(32, 11)
            ..lineTo(32, 27),
          line,
        );
      default:
        line.color = Palette.accent;
        canvas.drawPath(
          Path()
            ..moveTo(11, 15)
            ..lineTo(18, 21)
            ..lineTo(11, 27),
          line,
        );
        canvas.drawLine(const Offset(22, 29), const Offset(32, 29), line);
    }
  }

  @override
  bool shouldRepaint(_IconPainter oldDelegate) => oldDelegate.index != index;
}
