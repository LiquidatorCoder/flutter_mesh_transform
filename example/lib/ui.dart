/// Shared look, motion and layout for the demos.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_mesh_transform/flutter_mesh_transform.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';

abstract final class Palette {
  static const background = Color(0xFF0A0A0C);
  static const surface = Color(0xFF151518);
  static const raised = Color(0xFF26262B);
  static const hairline = Color(0x1AFFFFFF);
  static const text = Color(0xFFF4F4F5);
  static const muted = Color(0xFF9D9DA6);
  static const accent = Color(0xFFB5F265);
}

/// Corner radii.
abstract final class Radii {
  static const m = 16.0;
  static const l = 24.0;
  static const xl = 32.0;
}

abstract final class Space {
  static const s = 8.0;
  static const m = 16.0;
  static const l = 24.0;
  static const xl = 32.0;
}

/// A wide ambient shadow under a tight contact one.
const softShadow = [
  BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 16), spreadRadius: -8),
  BoxShadow(color: Color(0x4D000000), blurRadius: 6, offset: Offset(0, 2)),
];

ThemeData buildTheme() => ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  scaffoldBackgroundColor: Palette.background,
  colorScheme: const ColorScheme.dark(
    primary: Palette.accent,
    onPrimary: Colors.black,
    secondary: Palette.accent,
    onSecondary: Colors.black,
    surface: Palette.surface,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.muted,
    outline: Palette.hairline,
  ),
  splashFactory: NoSplash.splashFactory,
  // Material tracks small text out; this design does not.
  textTheme: const TextTheme(
    bodyLarge: TextStyle(letterSpacing: 0),
    bodyMedium: TextStyle(letterSpacing: 0),
    bodySmall: TextStyle(letterSpacing: 0),
    titleMedium: TextStyle(letterSpacing: 0),
    titleSmall: TextStyle(letterSpacing: 0),
    labelLarge: TextStyle(letterSpacing: 0),
    labelMedium: TextStyle(letterSpacing: 0),
    labelSmall: TextStyle(letterSpacing: 0),
  ),
);

/// The same test [MeshTransform] uses to skip its spring.
bool reducedMotion(BuildContext context) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
    WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.reduceMotion;

void toggleHaptic() => HapticFeedback.lightImpact();

/// A button that shrinks slightly while pressed.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.tooltip,
    this.selected,
  });

  final String label;
  final String? tooltip;
  final bool? selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;
  bool _focused = false;

  void _set(bool pressed) => setState(() => _pressed = pressed);

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget result = FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.m),
              border: _focused ? Border.all(color: Palette.accent, width: 2) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
    result = Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: result,
    );
    final tooltip = widget.tooltip;
    return tooltip == null ? result : Tooltip(message: tooltip, excludeFromSemantics: true, child: result);
  }
}

/// What every demo is given, and what replay does to it.
abstract class Demo extends StatefulWidget {
  const Demo({super.key, required this.settings, required this.replay});

  final WarpSettings settings;
  final ValueNotifier<int> replay;
}

mixin Replayable<T extends Demo> on State<T> {
  void play();

  @override
  void initState() {
    super.initState();
    widget.replay.addListener(play);
  }

  @override
  void dispose() {
    widget.replay.removeListener(play);
    super.dispose();
  }
}

/// What the controls panel is doing to the stage.
class StageScope extends InheritedWidget {
  const StageScope({super.key, required this.compact, required this.pinned, required super.child});

  /// 0 with the controls closed, 1 with them open.
  final double compact;

  /// Whether to hold the warp part of the way, so that a change to its shape can be seen.
  final bool pinned;

  static StageScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<StageScope>()!;

  @override
  bool updateShouldNotify(StageScope old) => compact != old.compact || pinned != old.pinned;
}

/// How far a pinned warp is held.
const pinnedProgress = 0.45;

/// A full-screen stage: a heading, and the rectangle the demo lays its content out in. The heading sits above the
/// content, or beside it in landscape, and makes way for the controls.
///
/// All coordinates are screen coordinates, which is what [bleedFor] needs.
class DemoStage extends StatelessWidget {
  const DemoStage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.builder,
    this.away = false,
    this.direction = AxisDirection.up,
  });

  final String title;
  final String subtitle;

  /// Whether content is warping away, and which way: the heading clears out of its path.
  final bool away;
  final AxisDirection direction;
  final List<Widget> Function(BuildContext context, Size screen, Rect content) builder;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final open = StageScope.of(context).compact;
    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = constraints.biggest;
        final safe = padding.deflateRect(Offset.zero & screen);
        var content = Rect.fromLTRB(
          safe.left + Space.m,
          math.max(safe.top + Space.s, Space.m),
          safe.right - Space.m,
          safe.bottom - Space.s,
        );
        // Judged on the screen as a whole, so that opening the controls does not flip the layout.
        final beside = screen.width > screen.height;
        Rect? heading;
        var headingCrossed = false;
        if (beside) {
          const column = 220.0;
          heading = Rect.fromLTWH(content.left, content.top, column, content.height);
          content = Rect.fromLTRB(
            content.left + (column + Space.s) * (1 - open),
            content.top,
            content.right,
            content.bottom,
          );
          headingCrossed = direction == AxisDirection.left;
        } else if (screen.height >= 700) {
          const height = 104.0;
          heading = Rect.fromLTWH(content.left + Space.s, content.top + Space.s, content.width - Space.m, height);
          content = Rect.fromLTRB(
            content.left,
            content.top + (height + Space.m) * (1 - open),
            content.right,
            content.bottom,
          );
          headingCrossed = direction == AxisDirection.up;
        }
        final hidden = away && headingCrossed && !reducedMotion(context);
        return Stack(
          children: [
            if (heading != null && open < 1)
              Positioned.fromRect(
                rect: heading,
                child: Opacity(
                  opacity: 1 - open,
                  child: AnimatedOpacity(
                    key: const Key('heading'),
                    opacity: hidden ? 0 : 1,
                    // Gone quickly; back once the content has mostly passed.
                    duration: Duration(milliseconds: hidden ? 120 : 450),
                    curve: hidden ? Curves.easeOut : const Interval(250 / 450, 1, curve: Curves.easeOut),
                    child: _Heading(title: title, subtitle: subtitle, centred: beside),
                  ),
                ),
              ),
            ...builder(context, screen, content),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.subtitle, required this.centred});

  final String title;
  final String subtitle;
  final bool centred;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: centred ? Alignment.centerLeft : Alignment.topLeft,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('flutter_mesh_transform', style: TextStyle(fontSize: 13, color: Palette.accent)),
                const SizedBox(height: 4),
                Semantics(
                  header: true,
                  // Beside the content the column is narrow: shrink a long title rather than break it.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      title,
                      softWrap: false,
                      style: const TextStyle(
                        fontSize: 30,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.9,
                        color: Palette.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(fontSize: 15, color: Palette.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How far past rest a spring with this damping ratio swings on the way back, as a fraction of the whole move.
double springOvershoot(double dampingRatio) =>
    dampingRatio < 1 ? math.exp(-dampingRatio * math.pi / math.sqrt(1 - dampingRatio * dampingRatio)) : 0;

/// Room needed behind content, opposite to its travel, so that the swing past rest is not cut off.
///
/// The content slides back by `travel * overshoot` of the captured length, which includes this room. [length] is the
/// rest of that length: from the edge the warp leaves through to the far side of the content. A quarter more covers a
/// spring that starts with some speed, and 16 the shadow. Infinite when no amount of room would be enough.
double overshootRoom(double length, {required double travel, required double dampingRatio}) {
  final swing = travel.abs() * springOvershoot(dampingRatio) * 1.25;
  return swing < 1 ? length * swing / (1 - swing) + 16 : double.infinity;
}

/// Room around [rect] for a warp with these [settings]: all the way to the screen edge it leaves through, enough on
/// the opposite side for the spring's swing back, and equally on both sides across it, so that a focal point of 0 stays
/// on the centre of the content.
EdgeInsets bleedFor(Rect rect, Size screen, WarpSettings settings, {double cross = double.infinity}) {
  double positive(double v) => math.max(0, v);
  final direction = settings.direction;
  final vertical = axisDirectionToAxis(direction) == Axis.vertical;
  // [length] runs from the exit edge to the far side of the content; [behind] is what is left of the screen.
  final (lead, length, behind) = switch (direction) {
    AxisDirection.up => (rect.top, rect.bottom, screen.height - rect.bottom),
    AxisDirection.down => (screen.height - rect.bottom, screen.height - rect.top, rect.top),
    AxisDirection.left => (rect.left, rect.right, screen.width - rect.right),
    AxisDirection.right => (screen.width - rect.right, screen.width - rect.left, rect.left),
  };
  final room = overshootRoom(length, travel: settings.yTravel, dampingRatio: settings.dampingRatio);
  final back = math.max(40.0, math.min(behind, room));

  // Swinging past rest also widens the content, most at its end nearest the exit.
  final available = positive(
    vertical ? math.min(rect.left, screen.width - rect.right) : math.min(rect.top, screen.height - rect.bottom),
  );
  final half = (vertical ? rect.width : rect.height) / 2 * (1 + settings.focalPoint.abs());
  final falloff = math.pow(1 - positive(lead) / (positive(lead) + length - lead + back), settings.yFalloff);
  final widen = 2 * settings.xSpread * springOvershoot(settings.dampingRatio) * falloff;
  final needed = widen < 1 ? half * widen / (1 - widen) + 8 : double.infinity;
  final side = math.min(available, math.max(cross, needed));

  final exit = positive(lead);
  return switch (direction) {
    AxisDirection.up => EdgeInsets.fromLTRB(side, exit, side, back),
    AxisDirection.down => EdgeInsets.fromLTRB(side, back, side, exit),
    AxisDirection.left => EdgeInsets.fromLTRB(exit, side, back, side),
    AxisDirection.right => EdgeInsets.fromLTRB(back, side, exit, side),
  };
}

/// A [MeshTransform] with the current settings, which becomes a plain fade under reduced motion.
///
/// While the stage is pinned it hands the warp to its own controller with [MeshTransform.driven]; on release the
/// spring version carries on from wherever that left it.
class Warp extends StatefulWidget {
  const Warp({super.key, required this.active, required this.settings, required this.bleed, required this.child});

  final bool active;
  final WarpSettings settings;
  final EdgeInsets bleed;
  final Widget child;

  @override
  State<Warp> createState() => _WarpState();
}

class _WarpState extends State<Warp> with SingleTickerProviderStateMixin {
  late final AnimationController _held = AnimationController(vsync: this);
  bool _pinned = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pinned = StageScope.of(context).pinned;
    if (pinned && !_pinned) {
      _held
        ..value = widget.active ? 1 : 0
        ..animateTo(pinnedProgress, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    } else if (!pinned) {
      _held.stop();
    }
    _pinned = pinned;
  }

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final reduced = reducedMotion(context);
    return AnimatedOpacity(
      opacity: reduced && widget.active ? 0 : 1,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: _pinned
          ? MeshTransform.driven(
              progress: _held,
              xSpread: settings.xSpread,
              yFalloff: settings.yFalloff,
              yTravel: settings.yTravel,
              maxBlur: settings.maxBlur,
              direction: settings.direction,
              focalPoint: settings.focalPoint,
              padding: EdgeInsets.zero,
              bleed: widget.bleed,
              child: widget.child,
            )
          : MeshTransform(
              active: widget.active && !reduced,
              xSpread: settings.xSpread,
              yFalloff: settings.yFalloff,
              yTravel: settings.yTravel,
              response: settings.response,
              dampingRatio: settings.dampingRatio,
              maxBlur: settings.maxBlur,
              direction: settings.direction,
              focalPoint: settings.focalPoint,
              padding: EdgeInsets.zero,
              bleed: widget.bleed,
              child: widget.child,
            ),
    );
  }
}

/// Stands where warped-away content was, so the screen is never blank. It waits for the warp to clear before fading
/// in, and leaves quickly, ahead of the content's return.
class WarpHint extends StatelessWidget {
  const WarpHint({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = reducedMotion(context);
    final delayed = visible && !reduced;
    return IgnorePointer(
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          key: const Key('hint'),
          opacity: visible ? 1 : 0,
          duration: Duration(milliseconds: delayed ? 700 : (visible ? 200 : 120)),
          curve: delayed ? const Interval(0.6, 1, curve: Curves.easeOut) : Curves.easeOut,
          child: child,
        ),
      ),
    );
  }
}

class HintText extends StatelessWidget {
  const HintText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.all(Space.m),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: Palette.muted),
          ),
        ),
      ),
    );
  }
}
