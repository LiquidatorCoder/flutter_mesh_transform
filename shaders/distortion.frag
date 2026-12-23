#version 460 core
#include <flutter/runtime_effect.glsl>

// Fragment coordinates are in logical pixels and can be large; mediump is 16-bit on many Android GPUs.
precision highp float;

// Uniforms are addressed by index from Dart: 0..5 and sampler 0 are a public contract for custom shaders.
// Only the bundled shader receives 6..8, so a copy of this file must hardcode uDirection, uFocus (0.5 = centre) and
// uPixelRatio.
uniform vec2 uSize;          // captured area in logical pixels (matches FlutterFragCoord units)
uniform float uProgress;     // 0..1 animation progress, may overshoot
uniform float uXSpread;      // cross-axis spread strength
uniform float uYFalloff;     // exponent on the distance from the leading edge, 1.0 = linear, >1 sharper
uniform float uYTravel;      // travel multiplier
uniform float uDirection;    // AxisDirection.index: 0 up, 1 right, 2 down, 3 left
uniform float uFocus;        // cross-axis convergence point, 0 = left/top, 1 = right/bottom
uniform float uPixelRatio;   // device pixels per logical pixel
uniform sampler2D uTexture;  // child snapshot

out vec4 fragColor;

void main() {
    vec2 p = FlutterFragCoord().xy / uSize;
    // 0 when never written, as in an unedited copy of this file.
    vec2 pixels = uSize * (uPixelRatio > 0.0 ? uPixelRatio : 1.0);

    // Canonical frame: q.y = 0 is the leading edge, q.x runs across the direction of travel.
    vec2 q = p;
    vec2 count = pixels;
    if (uDirection > 2.5) {
        q = p.yx;
        count = pixels.yx;
    } else if (uDirection > 1.5) {
        q = vec2(p.x, 1.0 - p.y);
    } else if (uDirection > 0.5) {
        q = vec2(p.y, 1.0 - p.x);
        count = pixels.yx;
    }

    float base = max(1.0 - q.y, 0.000001);
    float spread = 2.0 * uXSpread * uProgress;
    float offset = q.x - uFocus;
    float falloff = pow(base, uYFalloff);
    vec2 s = vec2(q.x + offset * spread * falloff, q.y + uYTravel * uProgress);

    // How far the source moves for one output pixel. Derivatives are analytic: runtime effects have no dFdx.
    float stepCross = (1.0 + spread * falloff) / count.x;
    float stepShear = -offset * spread * uYFalloff * pow(base, uYFalloff - 1.0) / count.y;
    float stepAlong = 1.0 / count.y;

    // Antialias the edges of the child, which matters when there is no padding around it.
    float coverCross = min(s.x, 1.0 - s.x) / max(length(vec2(stepCross, stepShear)), 0.000001);
    float coverAlong = min(s.y, 1.0 - s.y) / stepAlong;
    float coverage = clamp(coverCross + 0.5, 0.0, 1.0) * clamp(coverAlong + 0.5, 0.0, 1.0);

    // Four taps across the source footprint where it is minified; they collapse onto the centre at 1:1.
    float amount = clamp(length(vec2(stepCross, stepShear)) * count.x - 1.0, 0.0, 1.0);
    vec2 dx = vec2(stepCross, 0.0) * amount;
    vec2 dy = vec2(stepShear, stepAlong) * amount;
    vec2 a = s - 0.375 * dx - 0.125 * dy;
    vec2 b = s - 0.125 * dx + 0.375 * dy;
    vec2 c = s + 0.125 * dx - 0.375 * dy;
    vec2 d = s + 0.375 * dx + 0.125 * dy;

    // Back from the canonical frame to texture coordinates.
    if (uDirection > 2.5) {
        a = a.yx;
        b = b.yx;
        c = c.yx;
        d = d.yx;
    } else if (uDirection > 1.5) {
        a.y = 1.0 - a.y;
        b.y = 1.0 - b.y;
        c.y = 1.0 - c.y;
        d.y = 1.0 - d.y;
    } else if (uDirection > 0.5) {
        a = vec2(1.0 - a.y, a.x);
        b = vec2(1.0 - b.y, b.x);
        c = vec2(1.0 - c.y, c.x);
        d = vec2(1.0 - d.y, d.x);
    }

    // A single exit: several returns around a sampler can fail to compile on Windows.
    vec4 color = texture(uTexture, a) + texture(uTexture, b) + texture(uTexture, c) + texture(uTexture, d);
    fragColor = color * (0.25 * coverage);
}
