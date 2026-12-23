# flutter_mesh_transform example

Four demos of [`MeshTransform`](../lib/flutter_mesh_transform.dart), drawn entirely in code.

| Tab | What it shows | Try |
|---|---|---|
| Card | A pass that warps away and back | Tap anywhere |
| Pay | A payment card that leaves when sent | Tap the card or Send, then Undo |
| Dock | `MeshTransform.driven`, `focalPoint` and `bleed`: a window that minimises into its icon | Drag the window down, or press the yellow button; tap the Notes icon to restore |
| Grid | Six instances staggered outwards from the one you tap | Tap a tile; tap again to bring them back |

The controls button opens three sets of sliders: Shape (spread, falloff, travel, blur), Feel (response,
damping) and, on Card and Grid, Path (direction and focal point). The demo moves out of the way, to above the sheet
or, in landscape, to the left of a side panel. Holding a Shape or focal point slider freezes the warp part of the way
so you can see the change; releasing a Feel slider replays it. Copy code puts the matching constructor call on the
clipboard.

The demos start with a blur of 6 rather than the package's 20, so the shape of the mesh stays readable. After launch
the pass sends itself off once, unless you touch the screen first.

With the system's Reduce Motion setting on, the demos fade instead of warping.

## Run

```bash
cd example
flutter pub get
flutter run
```

Developed for iOS and Android.

## Test

```bash
flutter test   # layout and behaviour, no device
flutter drive -d <device> --driver=test_driver/integration_test.dart \
  --target=integration_test/mesh_transform_e2e_test.dart
```
