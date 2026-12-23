import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';

/// Lower than the package's 20, so that the shape of the mesh stays readable.
const defaultBlur = 6.0;

/// The tunable parameters, at the package's defaults except for the blur.
@immutable
class WarpSettings {
  const WarpSettings({
    this.xSpread = 2.1,
    this.yFalloff = 3.0,
    this.yTravel = 1.1,
    this.maxBlur = defaultBlur,
    this.response = 0.85,
    this.dampingRatio = 0.75,
    this.direction = AxisDirection.up,
    this.focalPoint = 0.0,
  });

  final double xSpread;
  final double yFalloff;
  final double yTravel;
  final double maxBlur;
  final double response;
  final double dampingRatio;
  final AxisDirection direction;
  final double focalPoint;

  WarpSettings copyWith({
    double? xSpread,
    double? yFalloff,
    double? yTravel,
    double? maxBlur,
    double? response,
    double? dampingRatio,
    AxisDirection? direction,
    double? focalPoint,
  }) => WarpSettings(
    xSpread: xSpread ?? this.xSpread,
    yFalloff: yFalloff ?? this.yFalloff,
    yTravel: yTravel ?? this.yTravel,
    maxBlur: maxBlur ?? this.maxBlur,
    response: response ?? this.response,
    dampingRatio: dampingRatio ?? this.dampingRatio,
    direction: direction ?? this.direction,
    focalPoint: focalPoint ?? this.focalPoint,
  );

  @override
  bool operator ==(Object other) =>
      other is WarpSettings &&
      other.xSpread == xSpread &&
      other.yFalloff == yFalloff &&
      other.yTravel == yTravel &&
      other.maxBlur == maxBlur &&
      other.response == response &&
      other.dampingRatio == dampingRatio &&
      other.direction == direction &&
      other.focalPoint == focalPoint;

  @override
  int get hashCode => Object.hash(xSpread, yFalloff, yTravel, maxBlur, response, dampingRatio, direction, focalPoint);
}

/// Spread used by the dock relative to the slider, so that the neck narrows to about an icon.
const dockSpread = 2.2;

/// Below this the window would not fully disappear into the dock.
const dockMinTravel = 1.05;

/// Where the dock window is currently aimed, which depends on its layout.
class DockAim {
  double focalPoint = 0;
  EdgeInsets bleed = EdgeInsets.zero;
}

/// The constructor call for what is on screen, listing only what differs from the package's defaults. With [aim] it is
/// the dock's, including the layout values that shape its warp.
String constructorCall(WarpSettings s, {required bool path, DockAim? aim}) {
  final dock = aim != null;
  String number(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  final lines = <String>[if (dock) 'progress: progress,' else 'active: active,'];
  void add(String name, double value, double standard) {
    if (number(value) != number(standard)) lines.add('$name: ${number(value)},');
  }

  add('xSpread', dock ? s.xSpread * dockSpread : s.xSpread, 2.1);
  add('yFalloff', s.yFalloff, 3.0);
  add('yTravel', dock ? math.max(dockMinTravel, s.yTravel) : s.yTravel, 1.1);
  add('maxBlur', s.maxBlur, 20);
  if (aim != null) {
    // The spring belongs to whoever drives the progress.
    final b = aim.bleed;
    lines.add('direction: AxisDirection.down,');
    add('focalPoint', aim.focalPoint, 0);
    lines
      ..add('padding: EdgeInsets.zero,')
      ..add('bleed: EdgeInsets.fromLTRB(${[b.left, b.top, b.right, b.bottom].map(number).join(', ')}),')
      ..add('hitTestWhenHidden: false,');
  } else {
    add('response', s.response, 0.85);
    add('dampingRatio', s.dampingRatio, 0.75);
    if (path && s.direction != AxisDirection.up) lines.add('direction: AxisDirection.${s.direction.name},');
    if (path) add('focalPoint', s.focalPoint, 0);
  }
  return [
    dock ? 'MeshTransform.driven(' : 'MeshTransform(',
    for (final line in [...lines, 'child: child,']) '  $line',
    ')',
  ].join('\n');
}

enum _Group {
  shape('Shape'),
  feel('Feel'),
  path('Path');

  const _Group(this.label);
  final String label;
}

class ControlsSheet extends StatefulWidget {
  const ControlsSheet({
    super.key,
    required this.settings,
    required this.side,
    required this.showPath,
    required this.onReplay,
    required this.onPin,
    required this.code,
  });

  final ValueNotifier<WarpSettings> settings;

  /// A panel on the right edge, not a sheet at the bottom.
  final bool side;
  final bool showPath;
  final VoidCallback onReplay;

  /// Called with true while a slider that changes the shape of the warp is held.
  final ValueChanged<bool> onPin;
  final String Function(WarpSettings) code;

  @override
  State<ControlsSheet> createState() => _ControlsSheetState();
}

class _ControlsSheetState extends State<ControlsSheet> {
  _Group _group = _Group.shape;
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    toggleHaptic();
    await Clipboard.setData(ClipboardData(text: widget.code(widget.settings.value)));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1500), () => setState(() => _copied = false));
  }

  @override
  Widget build(BuildContext context) {
    final radius = const Radius.circular(Radii.xl);
    return Material(
      color: Palette.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: widget.side ? BorderRadius.horizontal(left: radius) : BorderRadius.vertical(top: radius),
        side: const BorderSide(color: Palette.hairline),
      ),
      child: SafeArea(
        left: false,
        top: widget.side,
        child: ValueListenableBuilder<WarpSettings>(
          valueListenable: widget.settings,
          builder: (context, s, _) => Column(
            children: [
              if (!widget.side)
                // Swiping the handle down closes the sheet.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) > 200) Navigator.of(context).pop();
                  },
                  child: SizedBox(
                    height: 20,
                    width: double.infinity,
                    child: Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(color: Palette.raised, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(Space.m, widget.side ? Space.s : 0, Space.m, Space.s),
                child: _buttons(s),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.m),
                child: _Segments(
                  options: [
                    for (final group in _Group.values)
                      if (widget.showPath || group != _Group.path)
                        (
                          key: Key('section_${group.name}'),
                          label: group.label,
                          selected: group == _group,
                          child: Text(group.label),
                          onTap: () => setState(() => _group = group),
                        ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  key: ValueKey(_group),
                  padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _rows(s)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buttons(WarpSettings s) {
    return Row(
      children: [
        Expanded(
          flex: 4,
          child: _SheetButton(
            key: const Key('replay'),
            icon: Icons.replay,
            label: 'Replay',
            onTap: () {
              toggleHaptic();
              widget.onReplay();
            },
          ),
        ),
        const SizedBox(width: Space.s),
        Expanded(
          // The longest label gets a little more room.
          flex: 5,
          child: _SheetButton(
            key: const Key('copy'),
            icon: _copied ? Icons.check : Icons.copy,
            label: _copied ? 'Copied' : 'Copy code',
            onTap: _copy,
          ),
        ),
        const SizedBox(width: Space.s),
        Expanded(
          flex: 4,
          child: _SheetButton(
            key: const Key('reset'),
            icon: Icons.restart_alt,
            label: 'Reset',
            onTap: s == const WarpSettings()
                ? null
                : () {
                    toggleHaptic();
                    widget.settings.value = const WarpSettings();
                  },
          ),
        ),
      ],
    );
  }

  List<Widget> _rows(WarpSettings s) {
    void apply(WarpSettings next) => widget.settings.value = next;
    Widget shape(
      String label,
      double value,
      double min,
      double max,
      ValueChanged<double> onChanged, {
      int digits = 2,
    }) => _SliderRow(
      label,
      value,
      min,
      max,
      onChanged,
      digits: digits,
      onStart: () => widget.onPin(true),
      onEnd: () => widget.onPin(false),
    );
    // A change of feel only shows in motion.
    Widget feel(String label, double value, double min, double max, ValueChanged<double> onChanged) =>
        _SliderRow(label, value, min, max, onChanged, onEnd: widget.onReplay);

    return switch (_group) {
      _Group.shape => [
        shape('Spread', s.xSpread, 0, 3, (v) => apply(s.copyWith(xSpread: v))),
        shape('Falloff', s.yFalloff, 0.1, 4, (v) => apply(s.copyWith(yFalloff: v))),
        shape('Travel', s.yTravel, 0, 3, (v) => apply(s.copyWith(yTravel: v))),
        shape('Blur', s.maxBlur, 0, 40, (v) => apply(s.copyWith(maxBlur: v)), digits: 0),
      ],
      _Group.feel => [
        feel('Response', s.response, 0.1, 2, (v) => apply(s.copyWith(response: v))),
        feel('Damping', s.dampingRatio, 0.1, 1.5, (v) => apply(s.copyWith(dampingRatio: v))),
      ],
      _Group.path => [
        _directions(s.direction, (d) => apply(s.copyWith(direction: d))),
        shape('Focal point', s.focalPoint, -1, 1, (v) => apply(s.copyWith(focalPoint: v))),
      ],
    };
  }

  Widget _directions(AxisDirection value, ValueChanged<AxisDirection> onChanged) {
    const options = [
      (AxisDirection.up, Icons.arrow_upward, 'Up'),
      (AxisDirection.right, Icons.arrow_forward, 'Right'),
      (AxisDirection.down, Icons.arrow_downward, 'Down'),
      (AxisDirection.left, Icons.arrow_back, 'Left'),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _Segments(
        options: [
          for (final (direction, icon, name) in options)
            (
              key: Key('direction_${direction.name}'),
              label: 'Direction ${name.toLowerCase()}',
              selected: direction == value,
              child: Icon(icon, size: 20, color: direction == value ? Palette.accent : Palette.muted),
              onTap: () {
                toggleHaptic();
                onChanged(direction);
              },
            ),
        ],
      ),
    );
  }
}

typedef _Segment = ({Key key, String label, bool selected, Widget child, VoidCallback onTap});

class _Segments extends StatelessWidget {
  const _Segments({required this.options});

  final List<_Segment> options;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        height: 48,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: Palette.background, borderRadius: BorderRadius.circular(Radii.m)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final option in options)
              Expanded(
                child: Pressable(
                  key: option.key,
                  label: option.label,
                  selected: option.selected,
                  onTap: option.onTap,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: option.selected ? Palette.raised : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: option.selected ? Palette.text : Palette.muted,
                        ),
                        child: option.child,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? Palette.muted.withValues(alpha: 0.5) : Palette.text;
    return Pressable(
      label: label,
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: onTap == null ? Colors.transparent : Palette.raised,
          borderRadius: BorderRadius.circular(Radii.m),
          border: Border.all(color: Palette.hairline),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: Space.s),
              Text(
                label,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow(
    this.label,
    this.value,
    this.min,
    this.max,
    this.onChanged, {
    this.digits = 2,
    this.onStart,
    required this.onEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int digits;
  final VoidCallback? onStart;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    const labelStyle = TextStyle(fontSize: 13, color: Palette.muted);
    final text = value.toStringAsFixed(digits);
    final name = Text(label, style: labelStyle);
    final number = Text(
      text,
      textAlign: TextAlign.end,
      style: const TextStyle(fontSize: 13, color: Palette.text, fontFeatures: [FontFeature.tabularFigures()]),
    );
    final slider = SliderTheme(
      data: const SliderThemeData(
        trackHeight: 4,
        inactiveTrackColor: Palette.raised,
        thumbColor: Palette.text,
        overlayShape: RoundSliderOverlayShape(overlayRadius: 22),
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9),
      ),
      child: SizedBox(
        height: 44,
        child: Semantics(
          label: label,
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
            onChangeStart: (_) => onStart?.call(),
            onChangeEnd: (_) => onEnd(),
            semanticFormatterCallback: (v) => v.toStringAsFixed(digits),
          ),
        ),
      ),
    );
    // The slider already announces its name and value.
    Widget silent(Widget child) => ExcludeSemantics(child: child);
    final stacked = MediaQuery.textScalerOf(context).scale(13) > 17 || MediaQuery.sizeOf(context).width < 360;
    if (stacked) {
      return Column(
        children: [
          silent(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: name),
                number,
              ],
            ),
          ),
          slider,
        ],
      );
    }
    return Row(
      children: [
        silent(SizedBox(width: 80, child: name)),
        Expanded(child: slider),
        silent(SizedBox(width: 40, child: number)),
      ],
    );
  }
}
