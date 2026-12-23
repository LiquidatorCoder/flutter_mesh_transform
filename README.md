<h1 align="center">Flutter Mesh Transform 🌊</h1>

<p align="center">Mesh warp (genie style) transitions for any Flutter widget.</p>

<p align="center">
Flip a <code>bool</code> and the widget warps away on a spring, or drive the warp yourself from a drag.
</p>

<p align="center">
  <a href="https://pub.dev/packages/flutter_mesh_transform"><img src="https://img.shields.io/pub/v/flutter_mesh_transform.svg?label=pub&color=blue" alt="pub" /></a>
  <a href="https://github.com/LiquidatorCoder/flutter_mesh_transform/actions/workflows/ci.yml"><img src="https://github.com/LiquidatorCoder/flutter_mesh_transform/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <img src="https://img.shields.io/badge/license-BSD--3-orange" alt="license" />
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/LiquidatorCoder/flutter_mesh_transform/main/demo/4.gif" alt="A window pulled into its dock icon" width="24%" />
  <img src="https://raw.githubusercontent.com/LiquidatorCoder/flutter_mesh_transform/main/demo/1.gif" alt="A membership card warping up and away" width="24%" />
  <img src="https://raw.githubusercontent.com/LiquidatorCoder/flutter_mesh_transform/main/demo/2.gif" alt="A payment card leaving when sent" width="24%" />
  <img src="https://raw.githubusercontent.com/LiquidatorCoder/flutter_mesh_transform/main/demo/3.gif" alt="Six tiles warping one after another" width="24%" />
</p>

---

```yaml
dependencies:
  flutter_mesh_transform: ^0.2.0
```

```dart
import 'package:flutter_mesh_transform/flutter_mesh_transform.dart';

MeshTransform(
  active: isGone,
  child: YourWidget(),
);
```

- **Free at rest.** A resting `MeshTransform` paints its child directly: no offscreen pass, no texture.
- **Cheap in motion.** A child that does not change is captured once per warp. No widget is rebuilt while it animates.
- **The child keeps its state.** Text fields, scroll positions and running animations survive.
- **Interruptible.** Flip `active` at any time; the spring carries on with its current velocity.
- **Respects Reduce Motion.** The warp jumps to its end state when the system asks for less motion.
- **No dependencies** besides Flutter.

## Recipes

### Pull a widget into an icon

```dart
MeshTransform(
  active: minimised,
  direction: AxisDirection.down,
  focalPoint: -0.4, // -1 is the left edge, 1 the right edge
  padding: EdgeInsets.zero,
  bleed: const EdgeInsets.only(top: 40, bottom: 120), // reach the dock without affecting layout
  child: const NoteWindow(),
)
```

### Follow a finger

`MeshTransform.driven` takes any `ValueListenable<double>`: 0 is off, 1 is fully warped.

```dart
GestureDetector(
  onVerticalDragUpdate: (d) => controller.value -= d.primaryDelta! / 400,
  onVerticalDragEnd: (d) {
    final velocity = -d.primaryVelocity! / 400;
    // A slow release settles on the nearest side.
    controller.fling(velocity: velocity.abs() > 0.5 ? velocity : (controller.value > 0.5 ? 1 : -1));
  },
  child: MeshTransform.driven(
    progress: controller, // an AnimationController
    child: const PassCard(),
  ),
)
```

### Page transition

```dart
PageRouteBuilder<void>(
  pageBuilder: (context, _, _) => const DetailsPage(),
  transitionsBuilder: (context, animation, _, child) => MeshTransform.driven(
    progress: ReverseAnimation(animation),
    direction: AxisDirection.down,
    padding: EdgeInsets.zero,
    child: child,
  ),
)
```

### Avoid a late first warp

The shader loads the first time it is needed. To have it ready earlier:

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MeshTransform.precache();
  runApp(const MyApp());
}
```

## API

| Parameter           | Default              | Notes |
| ------------------- | -------------------- | ----- |
| `active`            | required             | When this flips, the warp springs between 0 and 1. |
| `progress`          | required in `driven` | The warp amount, when you control it. |
| `child`             | required             | The widget to warp. |
| `direction`         | `AxisDirection.up`   | Where the child travels. |
| `focalPoint`        | `0.0`                | Where the warp converges: -1 left or top, 0 centre, 1 right or bottom. |
| `xSpread`           | `2.1`                | Warp width across the direction of travel. |
| `yFalloff`          | `3.0`                | How quickly the warp falls off from the leading edge. |
| `yTravel`           | `1.1`                | Distance travelled, relative to the captured size. |
| `maxBlur`           | `20.0`               | Blur at full warp. Lower it (the example uses 6) to show the bend more clearly, `0` turns it off. |
| `padding`           | `EdgeInsets.symmetric(vertical: 40, horizontal: 24)` | Room for the warp that takes up layout space. |
| `bleed`             | `EdgeInsets.zero`    | Room for the warp outside the layout box. |
| `response`          | `0.85`               | Spring response in seconds. Lower is snappier. Not in `driven`. |
| `dampingRatio`      | `0.75`               | 1.0 is critical damping, below overshoots. Not in `driven`. |
| `onEnd`             | none                 | Called when the spring settles. Not in `driven`. |
| `hitTestWhenHidden` | `true`               | Whether a child warped out of view still takes taps. |
| `shaderAsset`       | bundled              | Your own fragment shader. It receives width, height, progress, `xSpread`, `yFalloff` and `yTravel` as floats 0 to 5 and the child as sampler 0. `direction` and `focalPoint` do not reach it. |

## Good to know

- The warp is clipped to the child plus `padding` and `bleed`. If it looks cut off, give it more room, also on the side
  it comes back from: the spring overshoots a little.
- Platform views (native maps, web views) cannot be captured, so they disappear while the warp is running.
- Video and camera previews keep playing while the warp moves, but freeze while it is held halfway.
- Hit testing uses the child's resting position, not its warped shape.

## Platforms

iOS, Android, macOS and web. For every change, CI compares rendered pixels with the warp formula on an iOS simulator
and an Android emulator. Windows and Linux should work but are untested.

## Example

The [example app](example/) has four demos, controls for every parameter and a button that copies the resulting code:

```bash
cd example
flutter run
```

## License

BSD 3-Clause. See [LICENSE](LICENSE).
