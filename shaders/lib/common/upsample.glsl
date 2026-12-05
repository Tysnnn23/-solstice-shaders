// Depth-aware (bilateral) upsample of a reduced-resolution buffer written by a pass
// with `scale.<pass> = scale`. Each low-res texel was computed at the full-res pixel
// ((texel + 0.5) / scale); taps whose depth differs from the current pixel lose weight.
// Requires: uniforms, space.glsl, `uniform sampler2D depthtex0`.
#ifndef SOLSTICE_UPSAMPLE
#define SOLSTICE_UPSAMPLE
#include "/lib/common/lod.glsl"

vec4 upsampleBilateral(sampler2D tex, vec2 fragCoord, float dist, float scale) {
    vec2 p = fragCoord * scale - 0.5;
    ivec2 base = ivec2(floor(p));
    vec2 f = fract(p);
    ivec2 maxPx = ivec2(viewSize * scale) - 1;
    ivec2 maxFull = ivec2(viewSize) - 1;
    vec4 sum = vec4(0.0);
    float wsum = 0.0;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec2 lp = clamp(base + o, ivec2(0), maxPx);
        ivec2 fp = min(ivec2((vec2(lp) + 0.5) / scale), maxFull);
        float d = texelFetch(depthtex0, fp, 0).r;
        float ld = d >= 1.0 ? 1e4 : linearDepth(d);
#ifdef USE_LOD
        if (d >= 1.0) {
            vec2 fuv = (vec2(fp) + 0.5) / viewSize;
            float lodDepth = lodDepth0(fuv);
            if (lodDepth < 1.0) ld = lodLinearDepth(fuv, lodDepth);
        }
#endif
        float wb = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        float wd = exp(-abs(ld - dist) / (0.05 * dist + 0.1));
        float w = wb * wd + 1e-4 * wb;
        sum += texelFetch(tex, lp, 0) * w;
        wsum += w;
    }
    return sum / max(wsum, 1e-6);
}

// upsampleBilateral() of two buffers written at the same scale: the depth taps and the
// weights are computed once (same results as two separate calls).
void upsampleBilateral2(sampler2D texA, sampler2D texB, vec2 fragCoord, float dist, float scale, out vec4 a, out vec4 b) {
    vec2 p = fragCoord * scale - 0.5;
    ivec2 base = ivec2(floor(p));
    vec2 f = fract(p);
    ivec2 maxPx = ivec2(viewSize * scale) - 1;
    ivec2 maxFull = ivec2(viewSize) - 1;
    vec4 sumA = vec4(0.0), sumB = vec4(0.0);
    float wsum = 0.0;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec2 lp = clamp(base + o, ivec2(0), maxPx);
        ivec2 fp = min(ivec2((vec2(lp) + 0.5) / scale), maxFull);
        float d = texelFetch(depthtex0, fp, 0).r;
        float ld = d >= 1.0 ? 1e4 : linearDepth(d);
#ifdef USE_LOD
        if (d >= 1.0) {
            vec2 fuv = (vec2(fp) + 0.5) / viewSize;
            float lodDepth = lodDepth0(fuv);
            if (lodDepth < 1.0) ld = lodLinearDepth(fuv, lodDepth);
        }
#endif
        float wb = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        float wd = exp(-abs(ld - dist) / (0.05 * dist + 0.1));
        float w = wb * wd + 1e-4 * wb;
        sumA += texelFetch(texA, lp, 0) * w;
        sumB += texelFetch(texB, lp, 0) * w;
        wsum += w;
    }
    a = sumA / max(wsum, 1e-6);
    b = sumB / max(wsum, 1e-6);
}

#endif
