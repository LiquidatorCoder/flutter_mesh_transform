import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_mesh_transform/flutter_mesh_transform.dart';
import 'package:flutter_mesh_transform_example/controls.dart';
import 'package:flutter_mesh_transform_example/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _tabs = ['card', 'pay', 'dock', 'grid'];
const _sizes = [Size(320, 568), Size(402, 874), Size(844, 390), Size(1024, 1366)];

void _screen(WidgetTester tester, Size size, double textScale) {
  final landscape = size.width > size.height;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..padding = landscape
        ? const FakeViewPadding(left: 47, right: 47, bottom: 21)
        : const FakeViewPadding(top: 47, bottom: 34);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void _expectOnScreen(WidgetTester tester, Finder finder, Size size, {double min = 44}) {
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(0), reason: '$finder');
  expect(rect.top, greaterThanOrEqualTo(0), reason: '$finder');
  expect(rect.right, lessThanOrEqualTo(size.width), reason: '$finder');
  expect(rect.bottom, lessThanOrEqualTo(size.height), reason: '$finder');
  expect(rect.width, greaterThanOrEqualTo(min - 0.01), reason: '$finder');
  expect(rect.height, greaterThanOrEqualTo(min - 0.01), reason: '$finder');
}

Future<void> _open(WidgetTester tester, String tab) async {
  await tester.tap(find.byKey(Key('tab_$tab')));
  await tester.pumpAndSettle();
}

/// Sends the current demo's content away.
Future<void> _warpAway(WidgetTester tester, String tab) async {
  switch (tab) {
    case 'card':
      await tester.tap(find.text('Abhay Maurya'));
    case 'pay':
      await tester.tap(find.byKey(const Key('pay_button')));
    case 'dock':
      await tester.tap(find.byKey(const Key('minimise')));
    case 'grid':
      await tester.tap(find.byKey(const Key('tile_0')));
  }
  // Long enough for the warp, short of the grid's return.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

double _hintOpacity(WidgetTester tester) {
  final hint = find.byKey(const Key('hint'));
  if (tester.widget(hint) case final Opacity opacity) return opacity.opacity;
  return tester
      .widget<FadeTransition>(find.descendant(of: hint, matching: find.byType(FadeTransition)).first)
      .opacity
      .value;
}

void main() {
  for (final size in _sizes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()} at text scale $scale: nothing overflows', (
        tester,
      ) async {
        _screen(tester, size, scale);
        await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
        await tester.pumpAndSettle();
        for (final tab in _tabs) {
          await _open(tester, tab);
          expect(tester.takeException(), isNull, reason: tab);
          for (final t in _tabs) {
            _expectOnScreen(tester, find.byKey(Key('tab_$t')), size);
          }
          _expectOnScreen(tester, find.byKey(const Key('controls')), size);
          final barTop = tester.getRect(find.byKey(const Key('bottom_bar'))).top;
          final controls = switch (tab) {
            'pay' => [find.byKey(const Key('pay_button'))],
            'dock' => [find.byKey(const Key('minimise')), find.byKey(const Key('dock_notes'))],
            'grid' => [for (var i = 0; i < 6; i++) find.byKey(Key('tile_$i'))],
            _ => <Finder>[],
          };
          for (final control in controls) {
            _expectOnScreen(tester, control, size);
            expect(tester.getRect(control).bottom, lessThanOrEqualTo(barTop), reason: '$tab $control');
          }

          await _warpAway(tester, tab);
          expect(tester.takeException(), isNull, reason: '$tab away');
          await tester.pumpAndSettle(const Duration(milliseconds: 100));

          await tester.tap(find.byKey(const Key('controls')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$tab sheet');
          _expectOnScreen(tester, find.byKey(const Key('replay')), size);
          _expectOnScreen(tester, find.byKey(const Key('reset')), size);
          _expectOnScreen(tester, find.byKey(const Key('copy')), size);

          // The demo stays clear of the controls: above the sheet, or left of the panel.
          final panel = tester.getRect(find.byType(ControlsSheet));
          if (size.width > size.height) {
            expect(panel.width, 320 + 47);
          } else {
            expect(panel.height, lessThanOrEqualTo(350));
          }
          for (final content in [
            for (final mesh in find.byType(MeshTransform).evaluate()) find.byWidget(mesh.widget),
            if (tab == 'dock') find.byKey(const Key('dock_notes')),
          ]) {
            final rect = tester.getRect(content);
            size.width > size.height
                ? expect(rect.right, lessThanOrEqualTo(panel.left), reason: '$tab $content')
                : expect(rect.bottom, lessThanOrEqualTo(panel.top), reason: '$tab $content');
          }

          final path = tab == 'card' || tab == 'grid';
          expect(find.byKey(const Key('section_path')), path ? findsOneWidget : findsNothing, reason: tab);
          for (final (section, count) in [('shape', 4), ('feel', 2), if (path) ('path', 1)]) {
            await tester.tap(find.byKey(Key('section_$section')));
            await tester.pumpAndSettle();
            final sliders = find.byType(Slider);
            expect(sliders, findsNWidgets(count), reason: '$tab $section');
            for (var i = 0; i < count; i++) {
              await tester.ensureVisible(sliders.at(i));
              await tester.pumpAndSettle();
              _expectOnScreen(tester, sliders.at(i), size);
            }
            expect(tester.takeException(), isNull, reason: '$tab $section');
          }
          Navigator.of(tester.element(find.byKey(const Key('replay')))).pop();
          await tester.pumpAndSettle();
        }
      });
    }
  }

  for (final tab in _tabs) {
    testWidgets('$tab: a hint stands in for content that is warped away', (tester) async {
      _screen(tester, const Size(402, 874), 1);
      await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
      await tester.pumpAndSettle();
      await _open(tester, tab);
      expect(_hintOpacity(tester), 0);
      await _warpAway(tester, tab);
      expect(_hintOpacity(tester), closeTo(1, 0.001));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('reduced motion: content fades instead of warping', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    for (final tab in _tabs) {
      await _open(tester, tab);
      await _warpAway(tester, tab);
      for (final mesh in tester.widgetList<MeshTransform>(find.byType(MeshTransform))) {
        expect(mesh.active, isFalse, reason: tab);
        expect(mesh.progress?.value ?? 0, 0, reason: tab);
      }
      expect(_hintOpacity(tester), closeTo(1, 0.001), reason: tab);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('pay: a double tap on the card is one tap, and undo works at any moment', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    await _open(tester, 'pay');
    MeshTransform mesh() => tester.widget(find.byType(MeshTransform));
    Future<void> press(String label) async {
      await tester.tap(find.text(label));
      await tester.pump();
    }

    await tester.tap(find.byKey(const Key('pay_card')));
    expect(mesh().active, isFalse, reason: 'the card dips before it leaves');
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byKey(const Key('pay_card')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(mesh().active, isTrue);
    expect(find.text('\$889 sent'), findsOneWidget);

    await press('Undo');
    expect(mesh().active, isFalse);
    await tester.pumpAndSettle();

    // Undone before the launch: the card never leaves.
    await press('Send');
    expect(find.text('Undo'), findsOneWidget, reason: 'the button flips on the tap');
    await tester.pump(const Duration(milliseconds: 30));
    await press('Undo');
    await tester.pump(const Duration(milliseconds: 200));
    expect(mesh().active, isFalse);
    expect(find.text('Send'), findsOneWidget);
    await tester.pumpAndSettle();

    // Undone mid-flight: it turns back.
    await press('Send');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(mesh().active, isTrue);
    await press('Undo');
    expect(mesh().active, isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('grid: tiles stay away until the next tap, and a replay brings them back itself', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    await _open(tester, 'grid');
    Iterable<bool> active() => tester.widgetList<MeshTransform>(find.byType(MeshTransform)).map((m) => m.active);

    await _warpAway(tester, 'grid');
    await tester.pump(const Duration(seconds: 5));
    expect(active(), everyElement(isTrue));
    // Anywhere in the content area, not only on a tile.
    final area = tester.getRect(find.byKey(const Key('grid_return')));
    await tester.tapAt(area.bottomCenter - const Offset(0, 4));
    await tester.pumpAndSettle();
    expect(active(), everyElement(isFalse));

    await tester.tap(find.byKey(const Key('controls')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('replay')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(active(), everyElement(isTrue));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(active(), everyElement(isFalse));
  });

  testWidgets('card: the heading steps out of the way of the warp', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    double heading() => tester
        .widget<FadeTransition>(
          find.descendant(of: find.byKey(const Key('heading')), matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;

    await tester.tap(find.text('Abhay Maurya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(heading(), 0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abhay Maurya'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(heading(), 0, reason: 'it waits for the card to pass');
    await tester.pumpAndSettle();
    expect(heading(), 1);
  });

  for (final (name, reduced, touch) in [
    ('plays once', false, false),
    ('gives way to a touch', false, true),
    ('is skipped under reduced motion', true, false),
  ]) {
    testWidgets('introduction $name', (tester) async {
      _screen(tester, const Size(402, 874), 1);
      if (reduced) {
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(reduceMotion: true);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      }
      await tester.pumpWidget(const MeshTransformApp());
      bool active() => tester.widget<MeshTransform>(find.byType(MeshTransform)).active;
      if (touch) await tester.tapAt(const Offset(200, 120));
      if (touch) await tester.tapAt(const Offset(200, 120));
      await tester.pump(const Duration(milliseconds: 750));
      expect(active(), !reduced && !touch);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(active(), isFalse);
      await tester.pump(const Duration(seconds: 5));
      expect(active(), isFalse);
    });
  }

  testWidgets('controls: a held shape slider pins the warp, and a released feel slider replays', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    for (final tab in _tabs) {
      await _open(tester, tab);
      await tester.tap(find.byKey(const Key('controls')));
      await tester.pumpAndSettle();
      MeshTransform mesh() => tester.widgetList<MeshTransform>(find.byType(MeshTransform)).first;

      final gesture = await tester.startGesture(tester.getCenter(find.byType(Slider).first));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(mesh().progress!.value, closeTo(0.45, 0.001), reason: tab);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(mesh().progress?.value ?? 0, 0, reason: '$tab springs back');

      await tester.tap(find.byKey(const Key('section_feel')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).first, const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));
      expect(tab == 'dock' ? mesh().progress!.value > 0 : mesh().active, isTrue, reason: '$tab replays');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      Navigator.of(tester.element(find.byKey(const Key('replay')))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('controls: copy code lists only what differs from the package defaults', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('controls')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('copy')));
    await tester.pump();
    expect(copied, 'MeshTransform(\n  active: active,\n  maxBlur: 6,\n  child: child,\n)');
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Copy code'), findsOneWidget);
  });

  // At the default damping the spring swings 2.8% past rest on the way back, sliding the content away from the edge it
  // left through. Whatever is behind it must be captured, unless the screen ends first.
  for (final size in _sizes) {
    testWidgets('${size.width.toInt()}x${size.height.toInt()}: the swing back past rest is not clipped', (
      tester,
    ) async {
      _screen(tester, size, 1);
      await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
      await tester.pumpAndSettle();

      void check(String reason) {
        final meshes = find.byType(MeshTransform);
        for (var i = 0; i < meshes.evaluate().length; i++) {
          final mesh = tester.widget<MeshTransform>(meshes.at(i));
          final area = mesh.bleed.inflateRect(tester.getRect(meshes.at(i)));
          final (behind, length, available) = switch (mesh.direction) {
            AxisDirection.up => (mesh.bleed.bottom, area.height, size.height - tester.getRect(meshes.at(i)).bottom),
            AxisDirection.down => (mesh.bleed.top, area.height, tester.getRect(meshes.at(i)).top),
            AxisDirection.left => (mesh.bleed.right, area.width, size.width - tester.getRect(meshes.at(i)).right),
            AxisDirection.right => (mesh.bleed.left, area.width, tester.getRect(meshes.at(i)).left),
          };
          final swing = mesh.yTravel * 0.028 * length;
          expect(behind, greaterThanOrEqualTo(math.min(swing, available) - 0.01), reason: '$reason $i');
        }
      }

      for (final tab in _tabs) {
        await _open(tester, tab);
        check(tab);
        if (tab != 'card' && tab != 'grid') continue;
        for (final direction in AxisDirection.values) {
          await tester.tap(find.byKey(const Key('controls')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('section_path')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byKey(Key('direction_${direction.name}')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(Key('direction_${direction.name}')));
          await tester.pumpAndSettle();
          check('$tab ${direction.name}, controls open');
          Navigator.of(tester.element(find.byKey(const Key('replay')))).pop();
          await tester.pumpAndSettle();
          check('$tab ${direction.name}');
        }
      }
    });
  }

  testWidgets('dock: the copied code carries the real aim and layout values', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    await _open(tester, 'dock');
    await tester.tap(find.byKey(const Key('controls')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('copy')));
    await tester.pump(const Duration(seconds: 2));
    final mesh = tester.widget<MeshTransform>(find.byType(MeshTransform));
    expect(copied, contains('focalPoint: ${mesh.focalPoint.toStringAsFixed(2)},'));
    expect(copied, contains('padding: EdgeInsets.zero,'));
    expect(copied, matches(RegExp(r'bleed: EdgeInsets\.fromLTRB\([\d.]+, [\d.]+, [\d.]+, [\d.]+\),')));
  });

  testWidgets('dock: the icon bounces on impact, not when the spring settles, and not on restore', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    await _open(tester, 'dock');
    final icon = find.byKey(const Key('dock_notes'));
    final rest = tester.getTopLeft(icon).dy;
    double progress() => tester.widget<MeshTransform>(find.byType(MeshTransform)).progress!.value;

    Future<({bool bounced, double at})> run(Key trigger) async {
      await tester.tap(find.byKey(trigger));
      var at = 0.0;
      var bounced = false;
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (!bounced && tester.getTopLeft(icon).dy < rest - 1) {
          bounced = true;
          at = i * 0.016;
        }
      }
      return (bounced: bounced, at: at);
    }

    final minimise = await run(const Key('minimise'));
    expect(minimise.bounced, isTrue);
    expect(minimise.at, lessThan(0.8));
    expect(progress(), 1);
    expect((await run(const Key('dock_notes'))).bounced, isFalse);

    // Replay minimises first, so it bounces too.
    await tester.tap(find.byKey(const Key('controls')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('replay')));
    var bounced = false;
    final shifted = tester.getTopLeft(icon).dy;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      bounced = bounced || tester.getTopLeft(icon).dy < shifted - 1;
    }
    expect(bounced, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('dock: a drag tracks the finger, and release goes where the drag was heading', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    await _open(tester, 'dock');
    final window = find.byKey(const Key('dock_window'));
    double progress() => tester.widget<MeshTransform>(find.byType(MeshTransform)).progress!.value;

    final gesture = await tester.startGesture(tester.getCenter(window));
    await gesture.moveBy(const Offset(0, 40), timeStamp: const Duration(milliseconds: 100));
    await tester.pump();
    final first = progress();
    expect(first, greaterThan(0));
    await gesture.moveBy(const Offset(0, 40), timeStamp: const Duration(milliseconds: 200));
    await tester.pump();
    expect(progress(), closeTo(first * 2, 0.001), reason: 'progress is proportional to the distance dragged');
    await gesture.up(timeStamp: const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(progress(), 0, reason: 'a short slow drag settles back open');

    await tester.fling(window, const Offset(0, 120), 2000);
    await tester.pumpAndSettle();
    expect(progress(), 1);

    await tester.tap(find.byKey(const Key('dock_notes')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final midway = progress();
    expect(midway, inExclusiveRange(0, 1));
    // Catching the window mid-flight must not move it.
    final caught = await tester.startGesture(tester.getCenter(window));
    await tester.pump();
    expect(progress(), midway);
    await caught.up();
    await tester.pumpAndSettle();
    expect(progress(), 0);
  });

  testWidgets('controls: settings persist across tabs, and reset is disabled at defaults', (tester) async {
    _screen(tester, const Size(402, 874), 1);
    await tester.pumpWidget(const MeshTransformApp(autoPlay: false));
    await tester.pumpAndSettle();
    MeshTransform mesh() => tester.widgetList<MeshTransform>(find.byType(MeshTransform)).first;
    final semantics = tester.ensureSemantics();

    await tester.tap(find.byKey(const Key('controls')));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.byKey(const Key('reset'))), isSemantics(isButton: true, isEnabled: false));
    await tester.drag(find.byType(Slider).first, const Offset(-60, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('section_path')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('direction_left')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('direction_left')));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.byKey(const Key('reset'))), isSemantics(isButton: true, isEnabled: true));
    final spread = mesh().xSpread;
    expect(spread, isNot(2.1));
    expect(mesh().direction, AxisDirection.left);
    Navigator.of(tester.element(find.byKey(const Key('replay')))).pop();
    await tester.pumpAndSettle();

    await _open(tester, 'grid');
    expect(mesh().xSpread, spread);
    expect(mesh().direction, AxisDirection.left);
    semantics.dispose();
  });
}
