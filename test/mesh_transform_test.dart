import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_mesh_transform/flutter_mesh_transform.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bundled shader's asset key when this package is the root package, as it is here.
const _shader = 'shaders/distortion.frag';

void main() {
  testWidgets('MeshTransform renders its child', (tester) async {
    await tester.pumpWidget(_app(const MeshTransform(active: false, child: Text('hello'))));

    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('MeshTransform accepts active toggling without throwing', (tester) async {
    await tester.pumpWidget(_app(const MeshTransform(active: false, child: Text('x'))));

    await tester.pumpWidget(_app(const MeshTransform(active: true, child: Text('x'))));

    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('x'), findsOneWidget);
  });

  // The default asset key does not resolve in this package's own tests, so these run the no-shader fallback.
  group('without a shader', _fallbackTests);

  group('with the bundled shader', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await MeshTransform.precache(shaderAsset: _shader);
    });
    setUp(() => MeshTransform.debugBundledShaderAsset = _shader);
    tearDown(() => MeshTransform.debugBundledShaderAsset = null);

    group('pixels', _pixelTests);
    group('capture', _captureTests);
    group('motion', _motionTests);
    group('hidden', _hiddenTests);
    group('robustness', _robustnessTests);
  });
}

void _fallbackTests() {
  testWidgets('child State survives a full on/off cycle', (tester) async {
    var inits = 0;
    final child = _CountingChild(onInit: () => inits++);
    await tester.pumpWidget(_host(active: false, child: child));
    await tester.pumpWidget(_host(active: true, child: child));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(active: false, child: child));
    await tester.pumpAndSettle();

    expect(inits, 1);
  });

  testWidgets('at rest after a full cycle there is no warp or filter layer', (tester) async {
    await tester.pumpWidget(_host(active: false, child: const Text('x')));
    await tester.pumpWidget(_host(active: true, child: const Text('x')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(active: false, child: const Text('x')));
    await tester.pumpAndSettle();

    expect(_meshLayers(tester), isEmpty);
    expect(tester.layers.whereType<ImageFilterLayer>(), isEmpty);
  });

  testWidgets('blur is applied mid-animation', (tester) async {
    await tester.pumpWidget(_host(active: false, child: const Text('x')));
    await tester.pumpWidget(_host(active: true, child: const Text('x')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(_blur(tester), greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('maxBlur 0 never blurs', (tester) async {
    await tester.pumpWidget(_host(active: false, maxBlur: 0, child: const Text('x')));
    await tester.pumpWidget(_host(active: true, maxBlur: 0, child: const Text('x')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(_blur(tester), 0);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('a fully warped child stays painted and receives taps', (tester) async {
    var taps = 0;
    final child = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => taps++,
      child: const SizedBox(
        key: Key('target'),
        width: 100,
        height: 100,
        child: ColoredBox(color: Color(0xFF00FF00)),
      ),
    );
    await tester.pumpWidget(_host(active: false, child: child));
    await tester.pumpWidget(_host(active: true, child: child));
    await tester.pumpAndSettle();

    expect(find.byType(MeshTransform), paints..rect(color: const Color(0xFF00FF00)));
    await tester.tap(find.byKey(const Key('target')), warnIfMissed: false);
    expect(taps, 1);
  });

  testWidgets('precache completes for a missing asset', (tester) async {
    await tester.runAsync(() => MeshTransform.precache(shaderAsset: 'shaders/missing.frag'));
    await tester.runAsync(() => MeshTransform.precache(shaderAsset: 'shaders/missing.frag'));
  });
}

const _size = 200.0;

/// Renders [mesh] at one pixel per logical pixel and returns the pixels of its [extent] square.
Future<ByteData> _render(WidgetTester tester, Widget mesh, {double extent = _size, double inset = 0}) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    _app(
      RepaintBoundary(
        key: boundary,
        child: Padding(padding: EdgeInsets.all(inset), child: mesh),
      ),
    ),
  );
  return _pixels(tester, boundary, extent);
}

Future<ByteData> _pixels(WidgetTester tester, GlobalKey boundary, double extent) async {
  final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await render.toImage();
    expect(image.width, extent.toInt());
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!;
  }))!;
}

const _coordinates = SizedBox.square(
  dimension: _size,
  child: CustomPaint(painter: _CoordinatePainter()),
);

/// The texture coordinate distortion.frag samples for the fragment at [p], both in units of the captured area.
Offset _source(Offset p, {required double t, required AxisDirection direction, required double focalPoint}) {
  final q = switch (direction) {
    AxisDirection.up => p,
    AxisDirection.right => Offset(p.dy, 1 - p.dx),
    AxisDirection.down => Offset(p.dx, 1 - p.dy),
    AxisDirection.left => Offset(p.dy, p.dx),
  };
  final falloff = math.pow(math.max(1 - q.dy, 0), _yFalloff);
  final s = Offset(q.dx + (q.dx - (focalPoint + 1) / 2) * 2 * _xSpread * t * falloff, q.dy + _yTravel * t);
  return switch (direction) {
    AxisDirection.up => s,
    AxisDirection.right => Offset(1 - s.dy, s.dx),
    AxisDirection.down => Offset(s.dx, 1 - s.dy),
    AxisDirection.left => Offset(s.dy, s.dx),
  };
}

const _xSpread = 0.7, _yFalloff = 2.0, _yTravel = 0.25;

/// Compares a grid of output pixels with the formula. [inset] is the bleed around the coordinate child.
void _expectWarp(
  ByteData bytes, {
  double t = 1,
  AxisDirection direction = AxisDirection.up,
  double focalPoint = 0,
  double inset = 0,
}) {
  final extent = _size + inset * 2;
  final width = extent.toInt();
  var checked = 0;
  var worst = 0.0;
  for (var py = 4; py < width; py += 8) {
    for (var px = 4; px < width; px += 8) {
      final s = _source(
        Offset((px + 0.5) / extent, (py + 0.5) / extent),
        t: t,
        direction: direction,
        focalPoint: focalPoint,
      );
      // Where in the child that texture coordinate lies.
      final u = (s.dx * extent - inset) / _size, v = (s.dy * extent - inset) / _size;
      final i = (py * width + px) * 4;
      final r = bytes.getUint8(i) / 255, g = bytes.getUint8(i + 1) / 255, a = bytes.getUint8(i + 3) / 255;
      if (u < -0.03 || u > 1.03 || v < -0.03 || v > 1.03) {
        expect(a, lessThan(0.05), reason: 'pixel ($px, $py) samples outside the child and must be transparent');
      } else if (u > 0.05 && u < 0.95 && v > 0.05 && v < 0.95) {
        expect(a, greaterThan(0.95), reason: 'pixel ($px, $py) samples inside the child');
        worst = math.max(worst, math.max((r - u).abs(), (g - v).abs()));
        checked++;
      }
    }
  }
  expect(checked, greaterThan(40));
  expect(worst, lessThan(0.02), reason: 'the warp does not match distortion.frag');
}

Widget _warped({
  AxisDirection direction = AxisDirection.up,
  double focalPoint = 0,
  EdgeInsets bleed = EdgeInsets.zero,
  double t = 1,
}) {
  return MeshTransform.driven(
    progress: AlwaysStoppedAnimation(t),
    shaderAsset: _shader,
    maxBlur: 0,
    padding: EdgeInsets.zero,
    xSpread: _xSpread,
    yFalloff: _yFalloff,
    yTravel: _yTravel,
    direction: direction,
    focalPoint: focalPoint,
    bleed: bleed,
    child: _coordinates,
  );
}

void _pixelTests() {
  for (final direction in AxisDirection.values) {
    testWidgets('warps ${direction.name} as the shader formula says', (tester) async {
      _expectWarp(await _render(tester, _warped(direction: direction)), direction: direction);
    });

    testWidgets('warps ${direction.name} towards an off-centre focal point', (tester) async {
      final bytes = await _render(tester, _warped(direction: direction, focalPoint: 0.6, t: 0.6));
      _expectWarp(bytes, direction: direction, focalPoint: 0.6, t: 0.6);
    });
  }

  testWidgets('bleed captures and paints outside the layout box without changing layout', (tester) async {
    final bytes = await _render(tester, _warped(bleed: const EdgeInsets.all(20)), extent: 240, inset: 20);

    expect(tester.getSize(find.byType(MeshTransform)), const Size.square(_size));
    _expectWarp(bytes, inset: 20);
  });

  testWidgets('a copy of the shader, given only uniforms 0 to 5, still draws the child', (tester) async {
    MeshTransform.debugBundledShaderAsset = null;

    final bytes = await _render(tester, _warped(t: 0.25));

    expect(bytes.getUint8((100 * _size.toInt() + 100) * 4 + 3), 255);
  });

  testWidgets('a vanishing warp leaves every pixel of an unpadded child as it was, edges included', (tester) async {
    final bytes = await _render(tester, _warped(t: 1e-9));

    for (final px in const [0, 1, 100, 198, 199]) {
      for (final py in const [0, 1, 100, 198, 199]) {
        final i = (py * _size.toInt() + px) * 4;
        expect(bytes.getUint8(i) / 255, closeTo((px + 0.5) / _size, 0.03), reason: '($px, $py)');
        expect(bytes.getUint8(i + 1) / 255, closeTo((py + 0.5) / _size, 0.03), reason: '($px, $py)');
        expect(bytes.getUint8(i + 3), 255, reason: '($px, $py)');
      }
    }
  });
}

void _captureTests() {
  testWidgets('a static child is captured once per warp', (tester) async {
    Widget app(bool active) => _app(_mesh(active: active, yTravel: 0.5, child: const Text('x')));
    await tester.pumpWidget(app(false));
    var before = MeshTransform.debugCaptureCount;

    await tester.pumpWidget(app(true));
    expect(await tester.pumpAndSettle(const Duration(milliseconds: 16)), greaterThan(10));
    expect(MeshTransform.debugCaptureCount - before, 1);

    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    expect(MeshTransform.debugCaptureCount - before, 1, reason: 'the way back reuses the same capture');

    before = MeshTransform.debugCaptureCount;
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(MeshTransform.debugCaptureCount - before, 1);
  });

  testWidgets('a child that repaints is captured again, also behind its own repaint boundary', (tester) async {
    final color = ValueNotifier(const Color(0xFFFF0000));
    addTearDown(color.dispose);
    for (final isolated in [false, true]) {
      color.value = const Color(0xFFFF0000);
      Widget child = SizedBox.square(
        dimension: _size,
        child: CustomPaint(painter: _ColorPainter(color)),
      );
      if (isolated) child = RepaintBoundary(child: child);
      final boundary = GlobalKey();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          RepaintBoundary(
            key: boundary,
            child: MeshTransform.driven(
              progress: const AlwaysStoppedAnimation(0.001),
              shaderAsset: _shader,
              maxBlur: 0,
              padding: EdgeInsets.zero,
              child: child,
            ),
          ),
        ),
      );
      final before = MeshTransform.debugCaptureCount;

      color.value = const Color(0xFF0000FF);
      await tester.pump();

      expect(MeshTransform.debugCaptureCount - before, 1, reason: 'isolated: $isolated');
      final bytes = await _pixels(tester, boundary, _size);
      final centre = (100 * 200 + 100) * 4;
      expect([bytes.getUint8(centre), bytes.getUint8(centre + 2)], [0, 255], reason: 'isolated: $isolated');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a change of bleed or pixel ratio captures again', (tester) async {
    addTearDown(tester.view.reset);
    Widget app(EdgeInsets bleed) => _app(
      MeshTransform.driven(
        progress: const AlwaysStoppedAnimation(0.5),
        shaderAsset: _shader,
        bleed: bleed,
        child: const Text('x'),
      ),
    );
    await tester.pumpWidget(app(EdgeInsets.zero));
    var before = MeshTransform.debugCaptureCount;
    await tester.pumpWidget(app(const EdgeInsets.all(8)));
    expect(MeshTransform.debugCaptureCount - before, 1);

    before = MeshTransform.debugCaptureCount;
    tester.view.devicePixelRatio = 2;
    await tester.pump();
    expect(MeshTransform.debugCaptureCount - before, 1);
  });

  testWidgets('a child larger than the texture limit is still warped', (tester) async {
    final before = MeshTransform.debugCaptureCount;
    await tester.pumpWidget(
      _app(
        const OverflowBox(
          maxWidth: 6000,
          maxHeight: 100,
          alignment: Alignment.topLeft,
          child: MeshTransform.driven(
            progress: AlwaysStoppedAnimation(0.5),
            shaderAsset: _shader,
            child: SizedBox(width: 5000, height: 10),
          ),
        ),
      ),
    );

    expect(MeshTransform.debugCaptureCount - before, 1);
    expect(tester.takeException(), isNull);
  });
}

void _motionTests() {
  testWidgets('onEnd reports the state the spring settled on, not interrupted ones', (tester) async {
    final ends = <bool>[];
    Widget app(bool active) => _app(_mesh(active: active, onEnd: ends.add, child: const Text('x')));

    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(ends, isEmpty, reason: 'mounting is not a change');

    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    expect(ends, [false]);

    ends.clear();
    await tester.pumpWidget(app(true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    expect(ends, [false]);
  });

  testWidgets('an interrupted spring keeps its velocity', (tester) async {
    Widget app(bool active) => _app(_mesh(active: active, yTravel: 0.5, child: const Text('x')));
    await tester.pumpWidget(app(false));
    await tester.pumpWidget(app(true));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final at = _blur(tester);

    await tester.pumpWidget(app(false));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));

    expect(_blur(tester), greaterThan(at), reason: 'still carried upwards just after turning back');
    await tester.pumpAndSettle();
  });

  for (final platform in [false, true]) {
    testWidgets('reduced motion jumps to the end state (${platform ? 'platform' : 'MediaQuery'})', (tester) async {
      if (platform) {
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      }
      final ends = <bool>[];
      var active = false;
      late StateSetter rebuild;
      var builds = 0;
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: MediaQueryData(disableAnimations: !platform),
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                builds++;
                return _mesh(
                  active: active,
                  // Would throw if called during build.
                  onEnd: (value) => setState(() => ends.add(value)),
                  child: const Text('x'),
                );
              },
            ),
          ),
        ),
      );

      rebuild(() => active = true);
      await tester.pump();

      expect(ends, [true]);
      expect(find.byType(MeshTransform), paintsNothing);
      await tester.pump();
      expect(builds, 3);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'nothing is animating');
    });
  }

  testWidgets('driven follows its listenable without rebuilding, treating NaN and infinity as 0', (tester) async {
    final progress = ValueNotifier(0.0);
    addTearDown(progress.dispose);
    var builds = 0;
    await tester.pumpWidget(
      _app(
        MeshTransform.driven(
          progress: progress,
          shaderAsset: _shader,
          child: Builder(
            builder: (context) {
              builds++;
              return const Text('x');
            },
          ),
        ),
      ),
    );
    expect(_meshLayers(tester), isEmpty);

    progress.value = 0.5;
    await tester.pump();
    expect(_blur(tester), 10);

    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      progress.value = bad;
      await tester.pump();
      expect(_meshLayers(tester), isEmpty, reason: '$bad');
      expect(find.byType(MeshTransform), paints..paragraph());
    }

    progress.value = 2;
    await tester.pump();
    expect(find.byType(MeshTransform), paintsNothing);
    expect(builds, 1);
  });

  testWidgets('driven picks up a replaced listenable and drops the old one', (tester) async {
    final first = _Probe(0.25), second = _Probe(0.5);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    Widget app(ValueListenable<double> progress) =>
        _app(MeshTransform.driven(progress: progress, shaderAsset: _shader, child: const Text('x')));
    await tester.pumpWidget(app(first));
    expect(_blur(tester), 5);

    await tester.pumpWidget(app(second));
    expect(_blur(tester), 10);
    expect(first.listened, isFalse);

    await tester.pumpWidget(const SizedBox());
    expect(second.listened, isFalse);
  });

  testWidgets('a mounted element can switch between the two constructors', (tester) async {
    var inits = 0;
    final child = _CountingChild(onInit: () => inits++);
    final progress = ValueNotifier(0.5);
    addTearDown(progress.dispose);
    final ends = <bool>[];

    await tester.pumpWidget(_app(_mesh(active: true, yTravel: 0.5, child: child)));
    await tester.pumpWidget(
      _app(MeshTransform.driven(progress: progress, shaderAsset: _shader, yTravel: 0.5, child: child)),
    );
    expect(_blur(tester), 10);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(_app(_mesh(active: false, yTravel: 0.5, onEnd: ends.add, child: child)));
    expect(_blur(tester), 10, reason: 'the spring starts where the caller left the warp');
    await tester.pumpAndSettle();
    expect(_meshLayers(tester), isEmpty);
    expect(ends, [false]);
    expect(inits, 1);
  });
}

void _hiddenTests() {
  for (final takesTaps in [true, false]) {
    testWidgets('a hidden child is not painted or announced; hitTestWhenHidden: $takesTaps', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      final child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => taps++,
        child: Semantics(
          label: 'target',
          child: const SizedBox(width: 100, height: 100, child: ColoredBox(color: Color(0xFF00FF00))),
        ),
      );
      Widget app(bool active) => _app(_mesh(active: active, hitTestWhenHidden: takesTaps, child: child));
      await tester.pumpWidget(app(false));
      expect(find.semantics.byLabel('target'), findsOne);

      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(find.byType(MeshTransform), paintsNothing);
      expect(_meshLayers(tester), isEmpty);
      expect(find.semantics.byLabel('target'), findsNothing);
      await tester.tapAt(const Offset(74, 90));
      expect(taps, takesTaps ? 1 : 0);

      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('target'), findsOne);
      await tester.tapAt(const Offset(74, 90));
      expect(taps, takesTaps ? 2 : 1);
      semantics.dispose();
    });
  }

  testWidgets('child State survives rest, warp, hidden and a shaderAsset change', (tester) async {
    var inits = 0;
    final child = _CountingChild(onInit: () => inits++);
    Widget app(bool active, [String asset = _shader]) =>
        _app(MeshTransform(active: active, shaderAsset: asset, child: child));
    await tester.pumpWidget(app(false));
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(true, 'shaders/missing.frag'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(false, 'shaders/missing.frag'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();

    expect(inits, 1);
  });

  testWidgets('a shaderAsset that fails to load drops the previous shader and shows the plain child', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    Widget app(String asset) => _app(
      RepaintBoundary(
        key: boundary,
        child: MeshTransform(active: true, maxBlur: 0, shaderAsset: asset, child: _coordinates),
      ),
    );
    Future<int> centreAlpha() async {
      final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final image = await render.toImage();
        final bytes = (await image.toByteData())!;
        final alpha = bytes.getUint8(((image.height ~/ 2) * image.width + image.width ~/ 2) * 4 + 3);
        image.dispose();
        return alpha;
      }))!;
    }

    await tester.pumpWidget(app(_shader));
    expect(await centreAlpha(), 0);

    await tester.pumpWidget(app('shaders/missing.frag'));
    await tester.pumpAndSettle();
    expect(await centreAlpha(), 255);
  });

  testWidgets('a fully warped child paints nothing while its shader is still loading', (tester) async {
    MeshTransform.debugBundledShaderAsset = 'shaders/slow.frag';
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(
      _app(
        const MeshTransform(
          active: true,
          shaderAsset: 'shaders/slow.frag',
          child: SizedBox(width: 100, height: 100, child: ColoredBox(color: Color(0xFF00FF00))),
        ),
      ),
    );
    expect(find.byType(MeshTransform), paintsNothing);

    await tester.pumpAndSettle();
    expect(find.byType(MeshTransform), paints..rect(), reason: 'once it has failed the child is shown');
  });
}

void _robustnessTests() {
  // Turning from warp to rest and back without a paint in between must not leave ancestors painting as if there were
  // no layer below them.
  testWidgets('a warp restarted while unpainted stays scaled and clipped by its ancestors', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final progress = ValueNotifier(0.2);
    addTearDown(progress.dispose);
    final mesh = MeshTransform.driven(
      progress: progress,
      shaderAsset: _shader,
      maxBlur: 0,
      padding: EdgeInsets.zero,
      xSpread: 0,
      child: const SizedBox.square(
        dimension: _size,
        child: ColoredBox(color: Color(0xFF00FF00)),
      ),
    );
    final ancestors = <String, Widget>{
      'Transform.scale': Transform.scale(scale: 0.5, alignment: Alignment.topLeft, child: mesh),
      'ClipRect': SizedBox.square(
        dimension: 100,
        child: ClipRect(
          child: OverflowBox(alignment: Alignment.topLeft, maxWidth: _size, maxHeight: _size, child: mesh),
        ),
      ),
    };
    for (final MapEntry(key: name, value: ancestor) in ancestors.entries) {
      progress.value = 0.2;
      final boundary = GlobalKey();
      Widget app(bool offstage) => _app(
        RepaintBoundary(
          key: boundary,
          child: SizedBox.square(
            dimension: _size,
            child: Align(
              alignment: Alignment.topLeft,
              child: Offstage(offstage: offstage, child: ancestor),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(false));
      await tester.pumpWidget(app(true));
      for (final t in const [0.0, 0.2]) {
        progress.value = t;
        await tester.pump();
      }
      await tester.pumpWidget(app(false));

      final bytes = await _pixels(tester, boundary, _size);
      int alpha(int x, int y) => bytes.getUint8((y * _size.toInt() + x) * 4 + 3);
      expect(alpha(50, 50), 255, reason: name);
      expect(alpha(150, 50), 0, reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('every parameter can change while warping', (tester) async {
    Widget app(int i) => _app(
      MeshTransform(
        active: true,
        shaderAsset: _shader,
        xSpread: i * 0.3,
        yFalloff: i * 0.5,
        yTravel: 0.1 * i,
        response: 0.3 + i,
        dampingRatio: 0.2 + i,
        maxBlur: i * 3,
        padding: EdgeInsets.all(i * 2),
        bleed: EdgeInsets.all(i * 3),
        direction: AxisDirection.values[i % 4],
        focalPoint: i - 3,
        hitTestWhenHidden: i.isEven,
        child: SizedBox.square(dimension: 20.0 + i, child: const Text('x')),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pumpWidget(app(i));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('rapid flips and unmounting mid-flight do not throw or report', (tester) async {
    final ends = <bool>[];
    for (var i = 0; i < 12; i++) {
      await tester.pumpWidget(_app(_mesh(active: i.isOdd, onEnd: ends.add, child: const Text('x'))));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(ends, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a zero-size child can be warped', (tester) async {
    for (final active in [false, true, false]) {
      await tester.pumpWidget(
        _app(_mesh(active: active, yTravel: 0.5, padding: EdgeInsets.zero, child: const SizedBox.shrink())),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('invalid parameters are rejected', () {
    const child = SizedBox();
    final invalid = <MeshTransform Function()>[
      () => MeshTransform(active: true, response: 0, child: child),
      () => MeshTransform(active: true, response: double.nan, child: child),
      () => MeshTransform(active: true, response: double.infinity, child: child),
      () => MeshTransform(active: true, dampingRatio: 0, child: child),
      () => MeshTransform(active: true, dampingRatio: double.nan, child: child),
      () => MeshTransform(active: true, maxBlur: -1, child: child),
      () => MeshTransform(active: true, xSpread: double.nan, child: child),
      () => MeshTransform(active: true, yFalloff: -1, child: child),
      () => MeshTransform(active: true, yTravel: double.infinity, child: child),
      () => MeshTransform(active: true, focalPoint: double.nan, child: child),
      () => MeshTransform.driven(progress: const AlwaysStoppedAnimation(0), maxBlur: -1, child: child),
    ];
    for (final (i, create) in invalid.indexed) {
      expect(create, throwsAssertionError, reason: 'case $i');
    }
  });

  testWidgets('a negative bleed is rejected', (tester) async {
    await tester.pumpWidget(_app(const MeshTransform(active: false, bleed: EdgeInsets.all(-1), child: SizedBox())));
    expect(tester.takeException(), isAssertionError);
  });
}

MeshTransform _mesh({
  required bool active,
  required Widget child,
  double yTravel = 1.1,
  bool hitTestWhenHidden = true,
  EdgeInsets padding = const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
  ValueChanged<bool>? onEnd,
}) {
  return MeshTransform(
    active: active,
    shaderAsset: _shader,
    yTravel: yTravel,
    hitTestWhenHidden: hitTestWhenHidden,
    padding: padding,
    onEnd: onEnd,
    child: child,
  );
}

class _Probe extends ValueNotifier<double> {
  _Probe(super.value);

  bool get listened => hasListeners;
}

class _CountingChild extends StatefulWidget {
  const _CountingChild({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_CountingChild> createState() => _CountingChildState();
}

class _CountingChildState extends State<_CountingChild> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 100, height: 100, child: ColoredBox(color: Color(0xFF00FF00)));
}

/// Paints red = x / width and green = y / height, so a pixel's colour says where in the child it came from.
class _CoordinatePainter extends CustomPainter {
  const _CoordinatePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(Offset.zero, rect.topRight, const [Color(0xFF000000), Color(0xFFFF0000)]),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(Offset.zero, rect.bottomLeft, const [Color(0xFF000000), Color(0xFF00FF00)]),
    );
  }

  @override
  bool shouldRepaint(_CoordinatePainter oldDelegate) => false;
}

class _ColorPainter extends CustomPainter {
  _ColorPainter(this.color) : super(repaint: color);

  final ValueListenable<Color> color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(Offset.zero & size, Paint()..color = color.value);

  @override
  bool shouldRepaint(_ColorPainter oldDelegate) => false;
}

Widget _app(Widget body) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(alignment: Alignment.topLeft, child: body),
);

Widget _host({required bool active, required Widget child, double maxBlur = 20.0}) {
  return _app(MeshTransform(active: active, maxBlur: maxBlur, child: child));
}

/// The layers MeshTransform composites a warp through.
List<Layer> _meshLayers(WidgetTester tester) =>
    tester.layers.where((layer) => layer.runtimeType.toString() == '_MeshLayer').toList();

/// The blur sigma on screen, which is `progress * maxBlur`; 0 when there is no warp layer.
double _blur(WidgetTester tester) {
  final layers = _meshLayers(tester);
  if (layers.isEmpty) return 0;
  final properties = layers.single.toDiagnosticsNode().getProperties();
  return (properties.firstWhere((p) => p.name == 'blur') as DoubleProperty).value!;
}
