# Verification — flutter_mesh_transform

What `tool/harness/verify` actually runs in this repo, what each tier proves, and —
just as important — what none of it proves.

Everything here was established by running the commands against this repo during the
harness bootstrap, not assumed from what a Flutter package usually has.

## Usage

```
tool/harness/verify <fast|normal|full> [--base <ref>] [--files a b ...]
                                       [--json-out <path>] [--quiet]
```

Exit `0` only when `result == "passed"`. Exit `1` for `failed` or `incomplete`, `2` for
a usage/runtime error.

The artifact it writes (`--json-out`) carries `result`,
`completion_tier_satisfied`, `unsatisfied_required`, `required_tier`, the workspace and
policy fingerprints, the verification scope, and a per-check record. `tool/harness/gate`
reads it; nothing else should write it.

## The rule that matters

A check is reported `passed` **only if its command actually ran and actually exited
zero**. A check that could not run — tool missing, spawn failure, timeout — is `skipped`
and is listed in `unsatisfied_required`, which makes the whole run `incomplete`. There is
no code path from "could not check" to "passed", and none may be added.

## Tiers

| Tier | Checks | Roughly |
|---|---|---|
| `fast` | format, analyze, shader_contract | seconds |
| `normal` | + test, shader_compile | + the widget suite and a real shader compile |
| `full` | + publish_dry_run | + the pub.dev release gate |

Which tier a change *requires* is decided by `risk.rules` in `.claude/harness/config.json`,
not by whoever runs the command. `verify` reports that answer in `required_tier`, and the
gate refuses a completion verified below it.

## Check selection: only the checks a change can affect

The tier fixes which checks are *eligible*; `verification.selection: "inputs"` then runs
only those whose declared inputs a changed path matches (`verification.checks.<name>.inputs`,
and `verification.inputs.shader_contract` for the in-process check the adapter adds).
Each list is what that command actually reads:

| Check | Inputs |
|---|---|
| `format` | every `.dart` file, `analysis_options.yaml`, `pubspec.yaml` (language version), root and `example/` |
| `analyze` | the same plus both `pubspec.lock` files and `shaders/**` |
| `shader_contract` | `shaders/**`, `lib/**` |
| `test` | `lib/**`, `test/**`, `shaders/**`, root `pubspec.yaml`/`.lock`, `analysis_options.yaml` |
| `shader_compile` | `example/**` plus the package it depends on by path: `lib/**`, `shaders/**`, root `pubspec.*`, `analysis_options.yaml` |
| `publish_dry_run` | everything in the pub archive: `pubspec.*`, `README.md`, `CHANGELOG.md`, `LICENSE`, `.pubignore`, `.gitignore`, `analysis_options.yaml`, `lib/`, `shaders/`, `test/`, `example/`, `demo/` |

What that means in practice (`tool/harness/verify --dry-run --json --files <path>`):

- `test/…` → format, analyze, test (no shader build, no shader contract).
- `example/lib/…` → format, analyze, shader_compile.
- `README.md`, `demo/…`, `.pubignore` → nothing at the normal tier; `publish_dry_run` at full.
- `CHANGELOG.md`, `LICENSE` → `publish_dry_run` (they are full-tier paths, and pub validates them).
- `shaders/…`, `lib/flutter_mesh_transform.dart`, `pubspec.yaml` → everything that reads them.
- `AGENTS.md`, `CLAUDE.md`, `.claude/docs/**`, `.github/**` → nothing (no check reads them).

Fail-safe rules: a live path that no check declares runs every check of the tier; a change to
`.claude/harness/**` or `tool/harness/**` runs every check. **Adding a file a check reads
outside these globs means adding it to that check's inputs**, or a change to it will not run
the check. `.claude/docs/routing.yaml` is documentation only and not a policy file.

## CI evidence

`verification.ci.covers` maps `format`, `analyze`, `test`, `shader_compile` and
`publish_dry_run` to the `checks` job of `.github/workflows/ci.yml` (matched by its
display name, `format · analyze · test · shader compile · publish dry-run`), which runs the
same five commands with the same scope. A green run of that job on the exact head stands
in for those checks; `shader_contract` is not run in CI and always runs locally. There is
deliberately no `satisfies` tier: it would let CI stand in for `shader_contract` too. The
`ios-e2e` and `android-e2e` jobs are not covers — they are the device-level shader check AGENTS.md requires on
its own.

## The checks

### `format` — `dart format --output=none --set-exit-if-changed .`

Passes. The code base is written at 120 columns, so `analysis_options.yaml` sets
`formatter: page_width: 120`; before that was configured this check failed on all three
Dart files.

### `analyze` — `flutter analyze`

Passes cleanly today. It covers `lib/`, `test/` **and** `example/`: this was confirmed by
planting a type error in `example/lib` and watching the root analyze run report it. A
separate example-scoped analyze check would be redundant, so this repo deliberately does
not have one.

### `shader_contract` — in-process, `tool/harness/lib/shadercontract.mjs`

The repo-specific one, and the reason it exists:

`shaders/distortion.frag` declares its uniforms positionally, and Flutter's
`ui.FragmentShader` exposes no uniform *names* — only integer slots. So
`lib/flutter_mesh_transform.dart` writes them by index (`setFloat(0..8)`,
`setImageSampler(0)`). The two files are coupled by **order and count only**, enforced by
nothing in the toolchain:

- `flutter analyze` sees nothing — it is a `.frag` file, and the Dart is still well-typed.
- `flutter test` sees it only through the pixel tests in `test/mesh_transform_test.dart`.
- `flutter build bundle` sees nothing — a reordered uniform block is still *valid GLSL*.
- At runtime nothing is raised: a failed load is only printed in debug builds and the child is
  rendered undistorted, by design.

It is the cheap structural half; the pixel tests are the other. It compares the shader's
declared float-slot width (`float`=1, `vec2`=2, … `mat4`=16) and sampler count against
the indices the Dart actually writes, and fails if any declared slot is unwritten or any
written slot is undeclared.

It proves **counts and coverage only**. It does *not* prove that the right value reaches
the right slot — swapping `xSpread` and `yFalloff` between two `setFloat` calls passes
this check and renders wrong. Do not read a green `shader_contract` as "the warp is
correct".

It fails closed: an unreadable file, an unparseable uniform declaration, or a GLSL type
whose width it does not know is reported as a problem, never as agreement.

### `test` — `flutter test`

The package suite. It loads the real shader (as `shaders/distortion.frag`; the asset key differs inside
the package's own tests, hence `MeshTransform.debugBundledShaderAsset`) and compares rendered pixels with
the formula for every direction, so a swapped uniform fails here. It also covers the spring's end, reduced
motion, capture counts, hit testing and invalid parameters.

It renders with the test backend, not with Impeller on a GPU: a change to the warp still needs the e2e
suite on a device and a look at `example/`. `example/test/` (layout at several screen sizes) runs in CI
only.

There are also `RunnerTests.swift` files under `example/ios/` and `example/macos/`; both
are untouched `flutter create` boilerplate, wired into no verifier tier, and prove
nothing.

### `shader_compile` — `flutter build bundle`, run in `example/`

The only command in this repo that runs `distortion.frag` through the shader compiler.
Confirmed during bootstrap: appending invalid GLSL to the `.frag` made this exit `1`
while `analyze` and `test` stayed green. Takes a few seconds once dependencies are
resolved.

It writes into `example/build/`, which is shared — hence the `example-build` lock
resource in `.claude/docs/routing.yaml`.

### `publish_dry_run` — `flutter pub publish --dry-run`

The pub.dev release gate. Passes today with 0 warnings.

## A property worth knowing: verifying dirties the tree

`pubspec.lock` and `example/pubspec.lock` are both **tracked**, and every Flutter command
above implicitly runs `pub get`, which rewrites them whenever a transitive dependency has
a newer allowed version. Running the verifier therefore modifies tracked files by itself.

Both lockfiles are excluded from workspace fingerprints for exactly this reason —
otherwise every `verify.json` would go stale the moment it was produced. This is *not* a
licence to ignore a deliberate dependency bump: `pubspec.yaml` is a full-tier path and is
fingerprinted normally.

## Independent review

Optional here, and required only on the shader-contract and release paths (`shaders/**`,
`lib/flutter_mesh_transform.dart`, `pubspec.yaml`, `LICENSE`) — see `review:` in
`.claude/docs/routing.yaml`. Independent review is performed by the reviewer configured in the active global harness policy
(`~/.claude/harness/current/policies/global.md`); this repo only sets risk floors.

`tool/harness/review run` never writes a passing review it did not obtain: if the reviewer
is unavailable or fails mid-run, it writes an
`incomplete` review.json carrying the reason, which blocks completion.

## What the harness will not do

It will not fix the formatting failure for you, reformat files as a side effect, or lower
a tier to get to green. Baseline failures stay visible until someone decides to address
them.
