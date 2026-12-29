#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// A random number from 0 to 1 that's always the same for a point.
static float hash(float2 point) {
    float3 p = fract(float3(point.xyx) * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

/// Random numbers that change smoothly between points.
static float noise(float2 point) {
    float2 cell = floor(point);
    float2 t = smoothstep(0.0, 1.0, fract(point));
    float top = mix(hash(cell), hash(cell + float2(1, 0)), t.x);
    float bottom = mix(hash(cell + float2(0, 1)), hash(cell + float2(1, 1)), t.x);
    return mix(top, bottom, t.y);
}

/// The tint of a foil card's case. See-through, so that the case still shows.
///
/// - `size` is the case's.
/// - `phase` is how far the light has moved.
/// - `etching` is 1 for etched foil, which is more like brushed metal, and 0 for the usual one.
[[ stitchable ]] half4 foilGlass(float2 position, half4 color, float2 size, float phase, float etching) {
    if (color.a <= 0 || size.x <= 0) { return color; }
    // The case is always 1 wide, so it looks the same at any size.
    float2 point = position / size.x;

    // Diagonal stripes that are a little wavy.
    float stripes = 0.7 * point.x + 0.5 * point.y + 0.15 * noise(point * 2.5) + phase;
    float3 rainbow = 0.62 + 0.38 * cos(2 * M_PI_F * (stripes + float3(0, 0.33, 0.67)));
    float3 metal = float3(0.72, 0.66, 0.6) + 0.14 * cos(2 * M_PI_F * (stripes + float3(0, 0.08, 0.2)));
    metal += 0.08 * (hash(floor(position * float2(0.6, 3))) - 0.5);
    float3 light = mix(rainbow, metal, etching);

    // A wide, soft glare.
    float glare = 0.5 + 0.5 * cos(2 * M_PI_F * (0.5 * point.x + 0.3 * point.y - 0.9 * phase));
    light = mix(light, float3(1), 0.35 * pow(glare, 6));

    // Stronger for the rainbow than for the metal of etched foil.
    float opacity = mix(0.1875, 0.15, etching) * color.a;
    return half4(half3(light) * opacity, opacity);
}
