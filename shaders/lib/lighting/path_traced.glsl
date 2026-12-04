// Reads the path-traced indirect light (lib/programs/deferred_pt.glsl) at full
// resolution: depth- and normal-aware 3x3 filter of the half-resolution result, wider
// where the history is still short (just disoccluded, noisy).
// Requires: uniforms, math, encoding. Defines USE_PATH_TRACING when available.
#ifndef SOLSTICE_PATH_TRACED
#define SOLSTICE_PATH_TRACED

#if defined PATH_TRACING && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define USE_PATH_TRACING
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

#if defined RT_BLOCKLIGHT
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
#endif
#endif

#endif
