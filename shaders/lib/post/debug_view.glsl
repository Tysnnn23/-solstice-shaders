// Diagnostic mosaic (DEBUG_VIEW): 5x4 tiles, each showing the whole frame through one
// intermediate buffer, so a single screenshot tells which stage of the pipeline is wrong.
// Included by final.glsl (fragment stage) after its own samplers, varyings and helpers.
//
//   row 0 (top):  0 final (exposure + tonemap only)  1 HDR scene (colortex0)  2 albedo        3 lightmap (R block, G sky, B AO)  4 translucents rgb (colortex6)
//   row 1:        5 mapped normal                    6 material id            7 R smoothness, G F0, B emission   8 depth   9 shadow map
//   row 2:        10 VL in-scatter                   11 VL transmittance      12 sky LUT      13 clouds in-scatter               14 clouds transmittance
//   row 3:        15 flood slice at eye level        16 bloom                 17 translucents alpha             18 TAA history   19 light constants + exposure
//
// HDR tiles use Reinhard (c / (1 + c)). Magenta = NaN/Inf, red = negative value.
// Material id: red = units digit / 10, green = tens digit / 10 (display values).
#ifndef SOLSTICE_DEBUG_VIEW
#define SOLSTICE_DEBUG_VIEW
#include "/lib/common/encoding.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/lighting/flood.glsl"

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D colortex6;
uniform sampler2D colortex7;
#if defined SHADOWS && !defined WORLD_NETHER
#define DEBUG_SHADOW_MAP
uniform sampler2D shadowtex1;
#endif

vec3 debugHdr(vec3 c) {
    if (any(isnan(c)) || any(isinf(c))) return vec3(1.0, 0.0, 1.0);
    if (any(lessThan(c, vec3(-1e-4)))) return vec3(1.0, 0.0, 0.0);
    c = max(c, 0.0);
    return linearToSrgb(c / (1.0 + c));
}

// Horizontal bar on a log2 scale from 2^-4 to 2^6, with a tick at every stop
// (the brighter tick is 1.0).
vec3 debugLogBar(float x, float value) {
    float pos = (log2(max(value, 1e-6)) + 4.0) / 10.0;
    vec3 c = x < pos ? vec3(0.9) : vec3(0.08);
    float stopX = x * 10.0;
    if (abs(fract(stopX + 0.5) - 0.5) < 0.04) c = abs(stopX - 4.0) < 0.05 ? vec3(1.0, 0.8, 0.0) : vec3(0.0, 0.4, 1.0);
    return c;
}

vec3 debugTile(int tile, vec2 uv) {
    ivec2 px = clamp(ivec2(uv * viewSize), ivec2(0), ivec2(viewSize) - 1);
    if (tile == 0) return tonemap(max(textureLod(colortex0, uv, 0.0).rgb, 0.0) * exposure * whiteBalance);
    if (tile == 1) return debugHdr(textureLod(colortex0, uv, 0.0).rgb);
    if (tile == 4) return debugHdr(texelFetch(colortex6, px, 0).rgb);
    if (tile <= 7) {
        GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
        if (tile == 2) return linearToSrgb(g.albedo);
        if (tile == 3) return vec3(g.lightmap, g.ao);
        if (tile == 5) return g.id == 0 ? vec3(0.0) : g.normal * 0.5 + 0.5;
        if (tile == 6) return g.id == 0 ? vec3(0.0) : vec3(float(g.id % 10) / 10.0, float(g.id / 10) / 10.0, 0.3);
        return vec3(g.smoothness, g.f0, g.emission);
    }
    if (tile == 8) {
        float depth = texelFetch(depthtex0, px, 0).r;
        if (depth >= 1.0) return vec3(0.2, 0.4, 1.0);
        if (isHand(depth)) return vec3(1.0, 0.5, 0.0);
        return vec3(sqrt(saturate(linearDepth(depth) / far)));
    }
    if (tile == 9) {
#ifdef DEBUG_SHADOW_MAP
        return vec3(textureLod(shadowtex1, uv, 0.0).r);
#else
        return vec3(0.3, 0.0, 0.0);
#endif
    }
    if (tile == 10) return debugHdr(textureLod(colortex5, uv * 0.5, 0.0).rgb);
    if (tile == 11) return vec3(textureLod(colortex5, uv * 0.5, 0.0).a);
    if (tile == 12) return debugHdr(textureLod(colortex4, (uv * vec2(SKY_LUT_W - 1, SKY_LUT_H - 1) + 0.5) / viewSize, 0.0).rgb);
    if (tile == 13 || tile == 14) {
#if CLOUD_QUALITY == 1
        vec4 clouds = textureLod(colortex7, uv * 0.25, 0.0);
#else
        vec4 clouds = textureLod(colortex7, uv * 0.5, 0.0);
#endif
        return tile == 13 ? debugHdr(clouds.rgb) : vec3(clouds.a);
    }
    if (tile == 15) {
#ifdef USE_FLOOD
        // Horizontal slice of the light volume at eye level, player at the center.
        vec3 vp = vec3(uv.x, 0.5, uv.y) * vec3(VOXEL_SIZE);
        return debugHdr(sampleFlood(vp).rgb * 4.0);
#else
        return vec3(0.3, 0.0, 0.0);
#endif
    }
    if (tile == 16) {
#ifdef BLOOM
        return debugHdr(bloomAt(uv));
#else
        return vec3(0.3, 0.0, 0.0);
#endif
    }
    if (tile == 17) return vec3(texelFetch(colortex6, px, 0).a);
    if (tile == 18) return debugHdr(texelFetch(colortex3, px, 0).rgb);
    // 19: top half = the 9 light constants of the frame (sun, moon, light, SH0-3, fog,
    // zenith; SH1-3 are signed and shown as absolute values); then exposure, the raw
    // stored exposure (red = invalid), and a few uniforms.
    if (uv.y > 0.5) {
        int index = min(int(uv.x * float(SKYC_COUNT)), SKYC_COUNT - 1);
        vec3 value = skyConstant(index);
        return debugHdr(index >= SKYC_SH1 && index <= SKYC_SH3 ? abs(value) : value);
    }
    if (uv.y > 0.34) return debugLogBar(uv.x, exposure);
    if (uv.y > 0.18) {
        float raw = texelFetch(colortex3, ivec2(0), 0).a;
        if (!(raw > 1e-4 && raw < 1e4)) return vec3(1.0, 0.0, 0.0);
        return debugLogBar(uv.x, raw);
    }
    if (uv.x < 0.33) return vec3(vec2(eyeBrightnessSmooth) / 240.0, 0.0);
    if (uv.x < 0.66) return vec3(rainStrength, wetness, 0.0);
    return vec3(sunAngle, float(worldTime) / 24000.0, 0.0);
}

vec3 debugMosaic(vec2 screenUv) {
    vec2 grid = screenUv * vec2(5.0, 4.0);
    ivec2 cell = min(ivec2(grid), ivec2(4, 3));
    vec2 uv = fract(grid);
    // Thin separators between the tiles.
    vec2 edge = min(uv, 1.0 - uv) * viewSize / vec2(5.0, 4.0);
    if (min(edge.x, edge.y) < 1.0) return vec3(0.0);
    return debugTile(cell.x + (3 - cell.y) * 5, uv);
}

#endif
