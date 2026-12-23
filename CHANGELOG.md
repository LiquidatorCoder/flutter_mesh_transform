# Changelog

## 0.2.0

Every default keeps its value and valid existing code works unchanged. Requires Flutter 3.41.

New:

- `MeshTransform.driven`: control the warp yourself from any `ValueListenable<double>`, such as a drag or a
  route animation.
- `direction`: warp up, right, down or left.
- `focalPoint`: choose where the warp converges, for example on a dock icon.
- `bleed`: room for the warp outside the layout box. Unlike `padding`, it does not move or resize anything.
- `onEnd`: called when the spring settles.
- `hitTestWhenHidden`: set it to `false` to let taps through a child that is warped out of view.
- `MeshTransform.precache()`: load the shader before the first warp.

Rendering:

- Warped content is sampled smoothly. It used the nearest pixel before, which made text and edges jagged.
- Edges are antialiased, also with no padding, and strongly squeezed areas no longer shimmer.
- The shader uses `highp` precision; `mediump` could not hold pixel positions accurately on some Android GPUs.

Performance:

- A child that does not change is captured once per warp instead of once per frame.
- An animation frame no longer rebuilds widgets or repaints the child.
- Captured textures are limited to 4096 pixels on the longest side.

Fixed:

- The system's Reduce Motion and "remove animations" settings are respected: the warp jumps to its end state.
- A child mounted with `active: true` no longer flashes on screen while the shader loads.
- A zero, negative or non-finite `response` or `dampingRatio` could animate forever or render nothing. These values
  now fail an assertion in debug builds and are corrected in release builds, as are a negative `maxBlur` or `yFalloff`
  and other non-finite numbers.
- The widget works without a `MediaQuery` above it.

Other:

- The package has no dependencies besides Flutter (`flutter_shaders` is gone).
- New example app with a dock demo, tuning controls and "Copy code".

## 0.1.2

- Fix: the child's `State` is no longer recreated every time `active` changes (the blur and shader wrappers used to be
  inserted and removed, rebuilding the subtree).
- Fix: the spring now settles exactly on its target, so a resting widget is no longer left ~1px warped and blurred.
- Fix: changing `shaderAsset` together with `active` now loads the new shader; a slower stale load can no longer
  overwrite a newer one; a replacement that fails to load falls back to the plain child instead of keeping the old
  shader; shaders are disposed.
- Perf: no offscreen pass at rest or once the warp has moved every pixel out of bounds. A resting instance paints its
  child directly (pixel-identical to the plain child) instead of holding a full-resolution snapshot texture.
- Debug builds print why the shader failed to load instead of failing silently.

## 0.1.1

- Use absolute GitHub raw URLs for demo GIFs in README so they render on pub.dev.

## 0.1.0

- Initial release.
- `MeshTransform` widget: spring-driven mesh distortion for any child widget via a fragment shader.
- Tunables: `xSpread`, `yFalloff`, `yTravel`, `response`, `dampingRatio`, `maxBlur`, `padding`.
- Example app with interactive sliders for every parameter.
