import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_mesh_transform/flutter_mesh_transform.dart';
import 'package:material_ui/material_ui.dart';

import 'card_demo.dart';
import 'controls.dart';
import 'dock_demo.dart';
import 'grid_demo.dart';
import 'pay_demo.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // So the first warp does not wait for the shader.
  MeshTransform.precache();
  runApp(const MeshTransformApp());
}

class MeshTransformApp extends StatelessWidget {
  const MeshTransformApp({super.key, this.autoPlay = true});

  /// Whether the card sends itself off once after launch, to show what the app is about. Tests turn it off.
  final bool autoPlay;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Mesh transform',
      theme: buildTheme(),
      home: _Home(autoPlay: autoPlay),
    );
  }
}

enum _Tab {
  card('Card'),
  pay('Pay'),
  dock('Dock'),
  grid('Grid');

  const _Tab(this.label);
  final String label;

  /// Pay and dock decide where their content goes, so the path controls would do nothing there.
  bool get hasPath => this == card || this == grid;
}

const double _barHeight = 56;
const double _panelWidth = 320;

/// Room for the buttons, the section picker and four rows, without covering more of a tall screen than that.
double _sheetHeight(Size screen) => math.min(350, screen.height * 0.55);

class _Home extends StatefulWidget {
  const _Home({required this.autoPlay});

  final bool autoPlay;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final ValueNotifier<WarpSettings> _settings = ValueNotifier(const WarpSettings());
  final ValueNotifier<int> _replay = ValueNotifier(0);

  /// True while a slider that changes the shape of the warp is held.
  final ValueNotifier<bool> _pin = ValueNotifier(false);

  /// True until the first touch, while the card may still play its introduction.
  late final ValueNotifier<bool> _intro = ValueNotifier(widget.autoPlay);
  final DockAim _aim = DockAim();
  _Tab _tab = _Tab.card;
  bool _controlsOpen = false;

  @override
  void dispose() {
    _settings.dispose();
    _replay.dispose();
    _pin.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _select(_Tab tab) {
    if (tab == _tab) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = tab);
  }

  Future<void> _openControls() async {
    final tab = _tab;
    final duration = reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 260);
    setState(() => _controlsOpen = true);
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close controls',
      // The demo moves out of the panel's way, so there is nothing to dim.
      barrierColor: Colors.transparent,
      transitionDuration: duration,
      pageBuilder: (context, _, _) {
        final media = MediaQuery.of(context);
        final landscape = media.orientation == Orientation.landscape;
        return Align(
          alignment: landscape ? Alignment.centerRight : Alignment.bottomCenter,
          child: SizedBox(
            width: landscape ? _panelWidth + media.padding.right : math.min(480, media.size.width),
            height: landscape ? media.size.height : _sheetHeight(media.size),
            child: ControlsSheet(
              settings: _settings,
              side: landscape,
              showPath: tab.hasPath,
              onReplay: () => _replay.value++,
              onPin: (held) => _pin.value = held,
              code: (s) => constructorCall(s, path: tab.hasPath, aim: tab == _Tab.dock ? _aim : null),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
        return SlideTransition(
          position: Tween(
            begin: landscape ? const Offset(1, 0) : const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
          child: child,
        );
      },
    );
    if (!mounted) return;
    _pin.value = false;
    setState(() => _controlsOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final barBottom = media.padding.bottom > 12 ? media.padding.bottom : 12.0;
    final landscape = media.orientation == Orientation.landscape;
    final closed = media.padding.copyWith(bottom: barBottom + _barHeight + Space.s);
    final open = landscape
        ? closed.copyWith(right: _panelWidth + media.padding.right)
        : closed.copyWith(bottom: _sheetHeight(media.size));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _intro.value = false,
        child: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                // Demos fill the screen, so a warp can leave through any edge, and treat whatever covers it as part
                // of the safe area.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: _controlsOpen ? 1 : 0),
                  duration: reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  builder: (context, compact, _) => ValueListenableBuilder<bool>(
                    valueListenable: _pin,
                    builder: (context, pinned, _) => MediaQuery(
                      data: media.copyWith(padding: EdgeInsets.lerp(closed, open, compact)),
                      child: StageScope(compact: compact, pinned: pinned && !reducedMotion(context), child: _demos()),
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                left: media.padding.left + Space.m,
                // Beside the landscape panel, not half under it.
                right: (_controlsOpen && landscape ? open.right : media.padding.right) + Space.m,
                bottom: barBottom,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: _BottomBar(tab: _tab, onSelect: _select, onControls: _openControls),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _demos() {
    return ValueListenableBuilder<WarpSettings>(
      valueListenable: _settings,
      builder: (context, settings, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: KeyedSubtree(
          key: ValueKey(_tab),
          child: switch (_tab) {
            _Tab.card => CardDemo(settings: settings, replay: _replay, intro: _intro),
            _Tab.pay => PayDemo(settings: settings, replay: _replay),
            _Tab.dock => DockDemo(settings: settings, replay: _replay, aim: _aim),
            _Tab.grid => GridDemo(settings: settings, replay: _replay),
          },
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.tab, required this.onSelect, required this.onControls});

  final _Tab tab;
  final ValueChanged<_Tab> onSelect;
  final VoidCallback onControls;

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(Radii.l),
      border: Border.all(color: Palette.hairline),
      boxShadow: softShadow,
    );
    // Like a native tab bar, the labels stop growing before they stop fitting.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        key: const Key('bottom_bar'),
        children: [
          Expanded(
            child: Container(
              height: _barHeight,
              padding: const EdgeInsets.all(5),
              decoration: decoration,
              child: Stack(
                children: [
                  AnimatedAlign(
                    duration: reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment(-1 + 2 * tab.index / (_Tab.values.length - 1), 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / _Tab.values.length,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Palette.raised, borderRadius: BorderRadius.circular(Radii.m)),
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final t in _Tab.values)
                        Expanded(
                          child: Pressable(
                            key: Key('tab_${t.name}'),
                            label: '${t.label} demo',
                            tooltip: '${t.label} demo',
                            selected: t == tab,
                            onTap: () => onSelect(t),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  t.label,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: t == tab ? Palette.text : Palette.muted,
                                  ),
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
          ),
          const SizedBox(width: Space.s),
          Pressable(
            key: const Key('controls'),
            label: 'Controls',
            tooltip: 'Controls',
            onTap: onControls,
            child: Container(
              width: _barHeight,
              height: _barHeight,
              decoration: decoration,
              child: const Icon(Icons.tune, size: 22, color: Palette.text),
            ),
          ),
        ],
      ),
    );
  }
}
