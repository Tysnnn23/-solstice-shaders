// Reads the path-traced indirect light (lib/programs/deferred_pt.glsl) at full
// resolution: depth- and normal-aware 3x3 filter of the half-resolution result, wider
// where the history is still short (just disoccluded, noisy).
// Without path tracing, the same pass and filter carry the sun bounce (SUN_BOUNCE,
// lib/lighting/sun_bounce.glsl): samplePathTraced() then returns that light alone.
// Requires: uniforms, math, encoding. Defines USE_PATH_TRACING or USE_SUN_BOUNCE when available.
#ifndef SOLSTICE_PATH_TRACED
#define SOLSTICE_PATH_TRACED

#if defined PATH_TRACING && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define USE_PATH_TRACING
#elif defined SUN_BOUNCE && defined SHADOWS && defined WORLD_OVERWORLD
#define USE_SUN_BOUNCE
#endif

#ifdef USE_SUN_BOUNCE
// The sun bounce holds a single bounce. Light bounced more than once (the room sends part
// of it around again): that times this, about 1 / (1 - average albedo of a room) for the
// second and third bounces. In a room the room light (INDOOR_BOUNCE) sends them instead.
const float SUN_BOUNCE_MULTI = 1.35;
#endif

#if defined USE_PATH_TRACING || defined USE_SUN_BOUNCE
uniform sampler2D colortex10;
uniform sampler2D colortex11;

// rgb = indirect irradiance (divided by pi), a = how much to trust it (0 = not traced here).
vec4 samplePathTraced(vec2 fragCoord, float dist, vec3 flatNormal) {
    ivec2 base = ivec2(fragCoord * 0.5);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    float centerCount = texelFetch(colortex10, clamp(base, ivec2(0), maxPx), 0).a;
    int stride = centerCount < 6.0 ? 2 : 1;
#ifdef PT_MOTION_FILTER
    // Hardly any history (just uncovered): a 5x5 footprint instead of 3x3. Only those
    // pixels pay for it.
    int radius = centerCount < 3.0 ? 2 : 1;
#else
    const int radius = 1;
#endif
    vec3 sum = vec3(0.0);
    float weight = 0.0, wsum = 0.0;
    for (int y = -radius; y <= radius; ++y) {
        for (int x = -radius; x <= radius; ++x) {
            ivec2 q = clamp(base + ivec2(x, y) * stride, ivec2(0), maxPx);
            vec4 gi = texelFetch(colortex10, q, 0);
            vec4 d = texelFetch(colortex11, q, 0);
            if (gi.a < 1.0) continue;
            float wd = exp(-abs(d.r - dist) / (0.03 * dist + 0.05) * 2.0);
            float wn = pow(saturate(dot(decodeNormal(d.gb), flatNormal)), 8.0);
            float wk = (x == 0 && y == 0) ? 1.0 : (radius > 1 ? exp(-0.2 * float(x * x + y * y)) : 0.65);
            // Converged texels count more than fresh ones.
            float w = wd * wn * wk * (0.25 + min(gi.a, 12.0) / 12.0);
            sum += gi.rgb * w;
            weight += d.a * w;
            wsum += w;
        }
    }
    if (wsum < 1e-4) return vec4(0.0);
    return vec4(sum / wsum, weight / wsum);
}

#if defined RT_BLOCKLIGHT && defined USE_PATH_TRACING
#define USE_RT_BLOCKLIGHT_SHADOW
uniform sampler2D colortex12;

// Share of the block light that reaches this pixel (ray-traced, deferred_pt.glsl):
// 1 = fully lit, filtered like the indirect light.
float sampleBlockLightShadow(vec2 fragCoord, float dist, vec3 flatNormal) {
    ivec2 base = ivec2(fragCoord * 0.5);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    vec2 sum = vec2(0.0);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            ivec2 q = clamp(base + ivec2(x, y), ivec2(0), maxPx);
            vec4 d = texelFetch(colortex11, q, 0);
            float wd = exp(-abs(d.r - dist) / (0.03 * dist + 0.05) * 2.0);
            float wn = pow(saturate(dot(decodeNormal(d.gb), flatNormal)), 8.0);
            float wk = (x == 0 && y == 0) ? 1.0 : 0.6;
            sum += texelFetch(colortex12, q, 0).rg * (wd * wn * wk * d.a);
        }
    }
    // No light listed around (or outside the volume): leave the block light as it is.
    if (sum.y < 0.02) return 1.0;
    // A little light still gets around (bounces are in the path-traced indirect light).
    return mix(1.0, sum.x / sum.y, saturate(sum.y * 4.0) * 0.92);
}

// samplePathTraced() and, when wantBlock, sampleBlockLightShadow() (written to
// blockShadow, else 1). Where the indirect light uses the plain 3x3 footprint (converged
// texels: most of them), both filters read the same texels with the same depth and
// normal weights: one pass computes them once. Same results as the two calls.
vec4 samplePathTracedBlock(vec2 fragCoord, float dist, vec3 flatNormal, bool wantBlock, out float blockShadow) {
    blockShadow = 1.0;
    ivec2 base = ivec2(fragCoord * 0.5);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    float centerCount = texelFetch(colortex10, clamp(base, ivec2(0), maxPx), 0).a;
    // samplePathTraced() widens its footprint below 6 frames of history.
    if (!wantBlock || centerCount < 6.0) {
        if (wantBlock) blockShadow = sampleBlockLightShadow(fragCoord, dist, flatNormal);
        return samplePathTraced(fragCoord, dist, flatNormal);
    }
    vec3 sum = vec3(0.0);
    float weight = 0.0, wsum = 0.0;
    vec2 blockSum = vec2(0.0);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            ivec2 q = clamp(base + ivec2(x, y), ivec2(0), maxPx);
            vec4 d = texelFetch(colortex11, q, 0);
            float wd = exp(-abs(d.r - dist) / (0.03 * dist + 0.05) * 2.0);
            float wn = pow(saturate(dot(decodeNormal(d.gb), flatNormal)), 8.0);
            bool center = x == 0 && y == 0;
            blockSum += texelFetch(colortex12, q, 0).rg * (wd * wn * (center ? 1.0 : 0.6) * d.a);
            vec4 gi = texelFetch(colortex10, q, 0);
            if (gi.a < 1.0) continue;
            float w = wd * wn * (center ? 1.0 : 0.65) * (0.25 + min(gi.a, 12.0) / 12.0);
            sum += gi.rgb * w;
            weight += d.a * w;
            wsum += w;
        }
    }
    if (blockSum.y >= 0.02) blockShadow = mix(1.0, blockSum.x / blockSum.y, saturate(blockSum.y * 4.0) * 0.92);
    if (wsum < 1e-4) return vec4(0.0);
    return vec4(sum / wsum, weight / wsum);
}
#endif
#endif

// Light variant of the block light shadows (BLOCKLIGHT_SHADOWS): read from the same pass.
#if defined BLOCK_SHADOWS_LITE && defined USE_FLOOD
#define BLOCK_SHADOWS_FILTER
#include "/lib/lighting/block_shadows.glsl"
#endif

#endif
