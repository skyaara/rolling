// The welcome's stage: the dark ground under the diagrams, a slow cloud of
// noise drifting across it, drawn as a halftone of small dots that swell
// where the cloud is thick and under the light that leans with the mouse.
// make-app.sh compiles it into Stage.metallib; without it the stage is flat.
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float hash21(float2 p) {
  p = fract(p * float2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

static float noise(float2 p) {
  float2 i = floor(p), f = fract(p);
  float2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash21(i), hash21(i + float2(1, 0)), u.x), mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), u.x), u.y);
}

static float fbm(float2 p) {
  float v = 0.0, a = 0.5;
  for (int k = 0; k < 4; k++) {
    v += a * noise(p);
    p = p * 2.03 + 17.1;
    a *= 0.5;
  }
  return v;
}

/// `size` the stage in points, `t` seconds, `lean` the mouse (-1…1),
/// `ground` the stage colour, `ink` the dots'.
[[stitchable]] half4 rollingStage(float2 pos, float2 size, float t, float2 lean, half4 ground, half4 ink) {
  float span = max(size.x, size.y);
  float2 uv = pos / span;
  // A cloud, warped by a second, slower one, so it rolls rather than slides.
  float2 q = float2(fbm(uv * 2.6 + float2(0.0, t * 0.035)), fbm(uv * 2.6 + float2(5.2, -t * 0.03)));
  float cloud = fbm(uv * 2.2 + q * 1.7 + float2(t * 0.018, -t * 0.01));
  // The light, a little above the middle, leaning against the mouse.
  float2 c = float2(0.5 - lean.x * 0.05, 0.42 - lean.y * 0.04) * size / span;
  float light = exp(-pow(length(uv - c) * 2.1, 2.0));
  // Dots on a square grid, each sized by the cloud and the light there.
  float cell = 7.0;
  float2 g = fmod(pos, cell) - cell * 0.5;
  float level = smoothstep(0.38, 0.75, cloud) * (0.3 + 0.7 * light);
  float radius = level * cell * 0.36;
  float dotMask = radius > 0.05 ? 1.0 - smoothstep(radius - 0.5, radius + 0.5, length(g)) : 0.0;
  half3 col = ground.rgb;
  col = mix(col, ink.rgb, half(0.035 * light));
  col = mix(col, ink.rgb, half(dotMask * (0.06 + 0.1 * light)));
  return half4(col, 1.0h);
}
