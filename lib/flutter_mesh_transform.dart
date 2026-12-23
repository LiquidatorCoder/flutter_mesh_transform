import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

const String _bundledShaderAsset = 'packages/flutter_mesh_transform/shaders/distortion.frag';

/// The longest side of a captured texture, in pixels.
const int _maxTextureSide = 4096;

/// A drop-in mesh distortion / warp effect for any Flutter widget.
///
/// Wrap any [child] with [MeshTransform] and flip [active] to animate the
/// warp between 0 and 1 using a critically-tunable spring simulation. The
/// distortion itself is rendered by a fragment shader bundled with this
/// package.
///
/// ```dart
/// MeshTransform(
///   active: isOpen,
///   child: YourWidget(),
/// )
/// ```
///
/// Use [MeshTransform.driven] to supply the progress yourself, for example
/// from a drag.
class MeshTransform extends StatefulWidget {
  /// Creates a warp that springs between off and fully warped as [active] flips.
  ///
  /// When the platform asks for reduced motion, the warp jumps to the end state.
  const MeshTransform({
    super.key,
    required this.active,
    required this.child,
    this.xSpread = 2.1,
    this.yFalloff = 3.0,
    this.yTravel = 1.1,
    this.response = 0.85,
    this.dampingRatio = 0.75,
    this.maxBlur = 20.0,
    this.padding = const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
    this.shaderAsset = _bundledShaderAsset,
    this.direction = AxisDirection.up,
    this.focalPoint = 0.0,
    this.bleed = EdgeInsets.zero,
    this.hitTestWhenHidden = true,
    this.onEnd,
  }) : progress = null,
       assert(response > 0 && response < double.infinity),
       assert(dampingRatio > 0 && dampingRatio < double.infinity),
       assert(maxBlur >= 0 && maxBlur < double.infinity),
       assert(xSpread > double.negativeInfinity && xSpread < double.infinity),
       assert(yFalloff >= 0 && yFalloff < double.infinity),
       assert(yTravel > double.negativeInfinity && yTravel < double.infinity),
       assert(focalPoint > double.negativeInfinity && focalPoint < double.infinity);

  /// Creates a warp whose amount the caller controls through [progress].
  ///
  /// 0 is off and 1 is fully warped; values outside that range overshoot, and
  /// NaN or infinite values count as 0. No spring or reduced motion handling is
  /// applied.
  const MeshTransform.driven({
    super.key,
    required ValueListenable<double> this.progress,
    required this.child,
    this.xSpread = 2.1,
    this.yFalloff = 3.0,
    this.yTravel = 1.1,
    this.maxBlur = 20.0,
    this.padding = const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
    this.bleed = EdgeInsets.zero,
    this.direction = AxisDirection.up,
    this.focalPoint = 0.0,
    this.hitTestWhenHidden = true,
    this.shaderAsset = _bundledShaderAsset,
  }) : active = false,
       response = 0.85,
       dampingRatio = 0.75,
       onEnd = null,
       assert(maxBlur >= 0 && maxBlur < double.infinity),
       assert(xSpread > double.negativeInfinity && xSpread < double.infinity),
       assert(yFalloff >= 0 && yFalloff < double.infinity),
       assert(yTravel > double.negativeInfinity && yTravel < double.infinity),
       assert(focalPoint > double.negativeInfinity && focalPoint < double.infinity);

  /// When this flips, the warp animates between 0 (off) and 1 (fully warped).
  /// Always false for [MeshTransform.driven].
  final bool active;

  /// The warp amount supplied to [MeshTransform.driven], otherwise null.
  final ValueListenable<double>? progress;

  /// The widget to warp.
  final Widget child;

  /// Warp width across the direction of travel. Higher values spread the distortion further.
  final double xSpread;

  /// How quickly the warp falls off away from the leading edge. Higher = tighter falloff.
  final double yFalloff;

  /// Displacement along [direction] at peak warp, as a fraction of the captured extent.
  final double yTravel;

  /// Spring response in seconds. Lower values are snappier. Takes effect on the next change of [active].
  final double response;

  /// Spring damping ratio. 1.0 is critical damping; below 1.0 overshoots. Takes effect on the next change
  /// of [active].
  final double dampingRatio;

  /// Peak blur sigma applied at full warp. Set to `0` to disable blur.
  final double maxBlur;

  /// Empty space around the child captured by the shader so the warp can
  /// extend past the child's bounds without clipping. It takes up layout space.
  final EdgeInsets padding;

  /// Asset path of the fragment shader to use. Defaults to the bundled
  /// distortion shader. The idle and fully-warped-hide optimizations apply only to the bundled shader.
  ///
  /// A custom shader receives float uniforms 0 to 5 (width, height, progress,
  /// [xSpread], [yFalloff], [yTravel]) and the child as sampler 0. [direction]
  /// and [focalPoint] apply only to the bundled shader: a copy of it must
  /// hardcode `uDirection`, `uFocus` (0.5 is the centre) and `uPixelRatio`.
  final String shaderAsset;

  /// The direction the child travels as it warps away.
  final AxisDirection direction;

  /// Where the warp converges across the direction of travel: -1 is the left or
  /// top edge, 0 the centre and 1 the right or bottom edge. May exceed that range.
  final double focalPoint;

  /// Extra captured and painted area outside the layout box. Unlike [padding] it
  /// does not affect layout.
  final EdgeInsets bleed;

  /// Whether a child that is warped completely out of view still receives taps.
  final bool hitTestWhenHidden;

  /// Called with the value of [active] when the spring settles on it. Not called
  /// if another change of [active] interrupts it. With reduced motion it is
  /// called after the frame that jumps to the end state.
  final ValueChanged<bool>? onEnd;

  /// Loads a shader ahead of time, so the first warp does not wait for it.
  ///
  /// Never throws: a missing or broken shader is reported in debug builds only.
  static Future<void> precache({String shaderAsset = _bundledShaderAsset}) => _Programs.load(shaderAsset);

  /// The number of child textures captured so far. Only counted in debug builds.
  @visibleForTesting
  static int debugCaptureCount = 0;

  /// Stands in for the bundled shader's asset key, which differs when this package's own tests load it.
  @visibleForTesting
  static String? debugBundledShaderAsset;

  @override
  State<MeshTransform> createState() => _MeshTransformState();
}

/// Loaded fragment programs, shared by every [MeshTransform] for the life of the process.
abstract final class _Programs {
  static final Map<String, ui.FragmentProgram> loaded = {};
  static final Map<String, Future<ui.FragmentProgram?>> _pending = {};

  static Future<ui.FragmentProgram?> load(String asset) => _pending[asset] ??= _fetch(asset);

  static Future<ui.FragmentProgram?> _fetch(String asset) async {
    try {
      // Fail asynchronously even if fromAsset throws at once, so the entry below exists before it is removed.
      await null;
      return loaded[asset] = await ui.FragmentProgram.fromAsset(asset);
    } catch (error) {
      // Shader asset missing or failed to compile: render the child without distortion rather than crash the app.
      _pending.remove(asset);
      assert(() {
        debugPrint('MeshTransform: failed to load shader "$asset": $error');
        return true;
      }());
      return null;
    }
  }
}

double _finite(double value, double fallback) => value.isFinite ? value : fallback;

class _MeshTransformState extends State<MeshTransform> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  ui.FragmentShader? _shader;
  String? _loadedAsset;
  bool _loading = false;

  /// Identifies the current change of `active`, so a superseded one never reports completion.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(vsync: this, value: widget.active ? 1 : 0);
    _loadShader();
  }

  @override
  void didUpdateWidget(MeshTransform oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.progress;
    if (widget.progress != null) {
      if (previous == null) {
        _generation++;
        _controller.stop();
      }
    } else if (previous != null) {
      // Carry on from wherever the caller had left the warp.
      _controller.value = _finite(previous.value, 0);
      _animateTo(widget.active);
    } else if (widget.active != oldWidget.active) {
      _animateTo(widget.active);
    }
    if (widget.shaderAsset != oldWidget.shaderAsset) {
      _loadShader();
    }
  }

  void _loadShader() {
    final asset = widget.shaderAsset;
    final cached = _Programs.loaded[asset];
    if (cached != null) {
      _loading = false;
      _useShader(asset, cached.fragmentShader());
      return;
    }
    _loading = true;
    _Programs.load(asset).then((program) {
      // A newer shaderAsset superseded this request while it was loading.
      if (!mounted || widget.shaderAsset != asset) return;
      setState(() {
        _loading = false;
        // On failure this drops the previous asset's shader rather than keep rendering with it.
        _useShader(asset, program?.fragmentShader());
      });
    });
  }

  void _useShader(String asset, ui.FragmentShader? shader) {
    _shader?.dispose();
    _shader = shader;
    _loadedAsset = asset;
  }

  bool get _reducedMotion =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.reduceMotion;

  void _animateTo(bool active) {
    final generation = ++_generation;
    final target = active ? 1.0 : 0.0;
    void end() {
      if (mounted && generation == _generation) widget.onEnd?.call(active);
    }

    if (_reducedMotion) {
      _controller.value = target;
      // This runs during build, where the callback could not call setState.
      WidgetsBinding.instance.addPostFrameCallback((_) => end());
      return;
    }
    // Asserted in the constructor; clamped so release builds cannot build a spring that never settles.
    final response = _finite(widget.response, 0.85).clamp(0.01, 60.0);
    final dampingRatio = _finite(widget.dampingRatio, 0.75).clamp(0.05, 10.0);
    final spring = SpringDescription(
      mass: 1,
      stiffness: math.pow(2 * math.pi / response, 2).toDouble(),
      damping: 4 * math.pi * dampingRatio / response,
    );
    // `then` fires only on natural completion, not when a newer animateWith supersedes this one. The spring ends
    // within its tolerance of the target, so snap exactly.
    _controller.animateWith(SpringSimulation(spring, _controller.value, target, _controller.velocity)).then((_) {
      if (!mounted || generation != _generation) return;
      _controller.value = target;
      end();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    assert(widget.bleed.isNonNegative, 'MeshTransform.bleed must be non-negative');
    final bundledAsset = MeshTransform.debugBundledShaderAsset ?? _bundledShaderAsset;
    return _Mesh(
      progress: widget.progress ?? _controller,
      config: (
        xSpread: _finite(widget.xSpread, 2.1),
        yFalloff: math.max(0, _finite(widget.yFalloff, 3.0)),
        yTravel: _finite(widget.yTravel, 1.1),
        maxBlur: math.max(0, _finite(widget.maxBlur, 0)),
        bleed: widget.bleed,
        direction: widget.direction,
        focus: (_finite(widget.focalPoint, 0) + 1) / 2,
        hitTestWhenHidden: widget.hitTestWhenHidden,
        shader: _shader,
        loading: _loading,
        bundled: widget.shaderAsset == bundledAsset,
        // While a replacement loads, the previous shader is still in use and decides which uniforms exist.
        extended: _loadedAsset == bundledAsset,
        pixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? View.maybeOf(context)?.devicePixelRatio ?? 1,
      ),
      child: Padding(padding: widget.padding, child: widget.child),
    );
  }
}

typedef _Config = ({
  double xSpread,
  double yFalloff,
  double yTravel,
  double maxBlur,
  EdgeInsets bleed,
  AxisDirection direction,
  double focus,
  bool hitTestWhenHidden,
  ui.FragmentShader? shader,
  bool loading,
  bool bundled,
  bool extended,
  double pixelRatio,
});

class _Mesh extends SingleChildRenderObjectWidget {
  const _Mesh({required this.progress, required this.config, super.child});

  final ValueListenable<double> progress;
  final _Config config;

  @override
  _RenderMesh createRenderObject(BuildContext context) => _RenderMesh(progress, config);

  @override
  void updateRenderObject(BuildContext context, _RenderMesh renderObject) {
    renderObject
      ..config = config
      ..progress = progress;
  }
}

/// How the child reaches the screen.
enum _Mode {
  /// Painted directly, at no extra cost.
  rest,

  /// Painted into its own layer, which warps and blurs it.
  warp,

  /// Warped completely out of view, so not painted.
  hidden,
}

/// Follows the progress directly, so an animation tick costs no build, layout or child paint.
class _RenderMesh extends RenderProxyBox {
  _RenderMesh(this._progress, this._config) {
    _mode = _computeMode();
  }

  final LayerHandle<_CaptureLayer> _capture = LayerHandle<_CaptureLayer>();
  late _Mode _mode;

  ValueListenable<double> _progress;
  set progress(ValueListenable<double> value) {
    if (identical(value, _progress)) return;
    if (attached) {
      _progress.removeListener(_update);
      value.addListener(_update);
    }
    _progress = value;
    _update();
  }

  _Config _config;
  set config(_Config value) {
    if (value == _config) return;
    _config = value;
    _update();
  }

  double get _t => _finite(_progress.value, 0);

  _Mode _computeMode() {
    // Both shortcuts assume the bundled shader (identity at t == 0, and its travel formula).
    if (_config.bundled) {
      if (_t == 0) return _Mode.rest;
      // Without a shader the fallback is the blurred, undistorted child, which is never fully hidden.
      final warping = _config.shader != null || _config.loading;
      if (warping && _isFullyWarpedAway(_t, _config.yTravel)) return _Mode.hidden;
    }
    return _Mode.warp;
  }

  void _update() {
    final previous = _mode;
    _mode = _computeMode();
    if (_mode == previous) {
      if (_mode == _Mode.warp) markNeedsCompositedLayerUpdate();
      return;
    }
    if (previous == _Mode.warp || _mode == _Mode.warp) {
      markNeedsCompositingBitsUpdate();
      // Until the next paint the framework still counts this as a repaint boundary if it was one, and then keeps the
      // change from the ancestors, which would go on painting as if there were no layer below them.
      parent?.markNeedsCompositingBitsUpdate();
    }
    if (previous == _Mode.warp) _release();
    markNeedsPaint();
    if (previous == _Mode.hidden || _mode == _Mode.hidden) markNeedsSemanticsUpdate();
  }

  void _release() {
    final meshLayer = layer;
    if (meshLayer is _MeshLayer) meshLayer.releaseImage();
    _capture.layer = null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_update);
    _update(); // in case it changed while we weren't listening
  }

  @override
  void detach() {
    _progress.removeListener(_update);
    super.detach();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => child != null && _mode == _Mode.warp;

  @override
  bool get alwaysNeedsCompositing => isRepaintBoundary;

  @override
  OffsetLayer updateCompositedLayer({required covariant _MeshLayer? oldLayer}) {
    return (oldLayer ?? _MeshLayer())..update(_config, _t, size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    switch (_mode) {
      case _Mode.rest:
        super.paint(context, offset);
      case _Mode.warp:
        context.pushLayer(_capture.layer ??= _CaptureLayer(), super.paint, offset);
      case _Mode.hidden:
        break;
    }
  }

  @override
  bool paintsChild(RenderObject child) => _mode != _Mode.hidden;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_mode == _Mode.hidden && !_config.hitTestWhenHidden) return false;
    return super.hitTest(result, position: position);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_mode != _Mode.hidden) super.visitChildrenForSemantics(visitor);
  }
}

/// Holds the child's layers and notes when any of them changed.
class _CaptureLayer extends OffsetLayer {
  bool dirty = true;

  // Retained rendering only calls this when something in the subtree changed since it was last added to a scene.
  @override
  void addToScene(ui.SceneBuilder builder) {
    dirty = true;
    super.addToScene(builder);
  }
}

/// Draws its children through the shader, capturing them to a texture only when they change.
class _MeshLayer extends OffsetLayer {
  late _Config _config;
  double _t = 0;
  Size _size = Size.zero;

  ui.Image? _image;
  (int, int, Size, EdgeInsets)? _imageKey;
  ui.Picture? _picture;
  ui.ImageFilterEngineLayer? _blurLayer;
  final Paint _paint = Paint();

  void update(_Config config, double t, Size size) {
    _config = config;
    _t = t;
    _size = size;
    markNeedsAddToScene();
  }

  double get _sigma => math.max(0, _t * _config.maxBlur);

  void releaseImage() {
    _image?.dispose();
    _image = null;
  }

  @override
  void dispose() {
    releaseImage();
    _picture?.dispose();
    _blurLayer?.dispose();
    super.dispose();
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    engineLayer = builder.pushOffset(offset.dx, offset.dy, oldLayer: engineLayer as ui.OffsetEngineLayer?);
    final sigma = _sigma;
    ui.ImageFilterEngineLayer? blur;
    if (sigma > 0) {
      blur = builder.pushImageFilter(
        ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        oldLayer: _blurLayer,
      );
    }
    final picture = _warp();
    if (picture == null) {
      addChildrenToScene(builder);
    } else {
      builder.addPicture(Offset(-_config.bleed.left, -_config.bleed.top), picture);
    }
    if (blur != null) builder.pop();
    _blurLayer?.dispose();
    _blurLayer = blur;
    builder.pop();
  }

  /// The warped child, or null if it has to be painted as it is.
  ui.Picture? _warp() {
    final shader = _config.shader;
    final area = _config.bleed.inflateSize(_size);
    if (shader == null || area.isEmpty || !area.isFinite) {
      releaseImage();
      return null;
    }
    try {
      final image = _captureChildren(area);
      shader
        ..setFloat(0, area.width)
        ..setFloat(1, area.height)
        ..setFloat(2, _t)
        ..setFloat(3, _config.xSpread)
        ..setFloat(4, _config.yFalloff)
        ..setFloat(5, _config.yTravel);
      // A custom shader may declare only the six floats above; writing past them throws.
      if (_config.extended) {
        shader
          ..setFloat(6, _config.direction.index.toDouble())
          ..setFloat(7, _config.focus)
          ..setFloat(8, _config.pixelRatio);
      }
      shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(Offset.zero & area, _paint..shader = shader);
      _picture?.dispose();
      return _picture = recorder.endRecording();
    } catch (error) {
      assert(() {
        debugPrint('MeshTransform: could not warp the child: $error');
        return true;
      }());
      return null;
    }
  }

  ui.Image _captureChildren(Size area) {
    final ratio = math.min(_config.pixelRatio, _maxTextureSide / area.longestSide);
    final width = (area.width * ratio).ceil().clamp(1, _maxTextureSide);
    final height = (area.height * ratio).ceil().clamp(1, _maxTextureSide);
    // Scale each axis to the rounded size, so texture coordinates 0..1 cover exactly the captured area.
    final scaleX = width / area.width;
    final scaleY = height / area.height;
    final builder = ui.SceneBuilder()
      ..pushTransform(
        Float64List(16)
          ..[0] = scaleX
          ..[5] = scaleY
          ..[10] = 1
          ..[12] = _config.bleed.left * scaleX
          ..[13] = _config.bleed.top * scaleY
          ..[15] = 1,
      );
    // Adding the children is what tells _CaptureLayer whether they changed.
    addChildrenToScene(builder);
    builder.pop();
    final scene = builder.build();
    try {
      final capture = firstChild;
      final key = (width, height, area, _config.bleed);
      // A platform texture changes without marking any layer, so it can never be cached.
      final stale = capture is! _CaptureLayer || capture.dirty || key != _imageKey || _hasTexture(this);
      final cached = _image;
      if (cached != null && !stale) return cached;
      final image = scene.toImageSync(width, height);
      assert(() {
        MeshTransform.debugCaptureCount++;
        return true;
      }());
      releaseImage();
      if (capture is _CaptureLayer) capture.dirty = false;
      _imageKey = key;
      return _image = image;
    } finally {
      scene.dispose();
    }
  }

  static bool _hasTexture(Layer layer) {
    if (layer is TextureLayer) return true;
    if (layer is! ContainerLayer) return false;
    for (var child = layer.firstChild; child != null; child = child.nextSibling) {
      if (_hasTexture(child)) return true;
    }
    return false;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('blur', _sigma));
  }
}

/// True when every fragment of shaders/distortion.frag samples outside the child and outputs transparent.
///
/// The shader samples at `q.y + yTravel * t` along the direction of travel with `q.y` in [0, 1], so once
/// `|yTravel * t| > 1` no sample can land inside the texture. Keep in sync with distortion.frag.
bool _isFullyWarpedAway(double t, double yTravel) => (yTravel * t).abs() > 1.0;
