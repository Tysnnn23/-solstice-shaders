// Local exposure, low-resolution passes (LOCAL_EXPOSURE, see lib/post/local_exposure.glsl).
// They render into colortex13, whose size is 1/8 of the screen (size.buffer): the
// viewport is that size, gl_FragCoord counts its texels.
//  PROG_LE_DOWN   (composite10): per texel (8x8 pixels of colortex0 after TAA / motion
//                 blur): r = mean EV, g = mean EV^2, b = bright share (sky-lit pixels
//                 above LE_POP_LO, soft), a = mean of bright share x EV.
//  PROG_LE_BLUR_H (composite11): horizontal Gaussian of the four.
//  PROG_LE_BLUR_V (composite12): vertical Gaussian, then r = a, g = b of the guided filter
//                 (base = a EV + b), b = mean EV of the bright population, a = area weight.
//                 Read by final.
// Output: colortex13.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/post/local_exposure.glsl"

#ifdef VSH
#ifdef PROG_LE_DOWN
uniform sampler2D colortex3;
flat out float logExposure;
#endif

void main() {
    gl_Position = ftransform();
#ifdef PROG_LE_DOWN
    // Same exposure as the final pass (stored by the TAA pass of this frame).
    float exposure = texelFetch(colortex3, ivec2(0), 0).a * exp2(EXPOSURE_BIAS);
    if (!(exposure > 0.0 && exposure < 1e4)) exposure = 1.0;
    logExposure = leLogExposure(exposure);
#endif
}
#endif

#ifdef FSH
/* RENDERTARGETS: 13 */
layout(location = 0) out vec4 outData;

#ifdef PROG_LE_DOWN
#include "/lib/common/encoding.glsl"
uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D depthtex0;
flat in float logExposure;
#if LIGHTNING_STYLE == 1 && defined WORLD_OVERWORLD
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/lightning.glsl"
#endif

void main() {
    // The 8x8 pixels of this texel, read as 4x4 bilinear taps on pixel corners (each tap
    // averages 2x2 pixels).
    vec2 cell = viewSize / leSize();
    vec2 origin = floor(gl_FragCoord.xy) * cell;
    ivec2 maxPx = ivec2(viewSize) - 1;
    vec4 sum = vec4(0.0);
#if LIGHTNING_STYLE == 1 && defined WORLD_OVERWORLD
    float boltCover = lightningScreenCover((origin + 0.5 * cell) / viewSize);
#endif
    for (int y = 0; y < 4; ++y) {
        for (int x = 0; x < 4; ++x) {
            vec2 p = origin + (vec2(x, y) * 2.0 + 1.0) * (cell / 8.0);
            float ev = leEv(textureLod(colortex0, p / viewSize, 0.0).rgb, logExposure);
#if LIGHTNING_STYLE == 1 && defined WORLD_OVERWORLD
            // Lightning hook (lib/atmosphere/lightning.glsl): the bolt and its glow are no
            // bright area to adapt to (it would darken a band of sky and rain along the
            // channel during the flash). Its channel, far brighter than anything else, is
            // skipped wherever it is.
            if (lightningBoltPosition.w > 0.5 && ev > 8.0) ev = 0.0;
            ev = mix(ev, min(ev, LE_POP_LO), boltCover);
#endif
            float w = smoothstep(LE_POP_LO, LE_POP_HI, ev);
            if (w > 0.0) {
                // Sky light of one of the 2x2 pixels: the open sky, the outside seen through
                // a window and daylit rooms count, block-lit caves and the Nether do not.
                // Only read for bright taps (most of the screen skips both fetches).
                ivec2 q = clamp(ivec2(p), ivec2(0), maxPx);
                float sky = texelFetch(depthtex0, q, 0).r >= 1.0 ? 1.0 : unpack2x8(texelFetch(colortex1, q, 0).z).y;
                w *= smoothstep(0.4, 0.75, sky);
            }
            sum += vec4(ev, ev * ev, w, w * ev);
        }
    }
    outData = sum / 16.0;
}
#endif

#if defined PROG_LE_BLUR_H || defined PROG_LE_BLUR_V
uniform sampler2D colortex13;

void main() {
    vec2 size = leSize();
    vec2 uv = gl_FragCoord.xy / size;
#ifdef PROG_LE_BLUR_H
    vec2 dir = vec2(1.0 / size.x, 0.0);
#else
    vec2 dir = vec2(0.0, 1.0 / size.y);
#endif
    // Gaussian over +-3 sigma in 2 * LE_TAPS + 1 bilinear taps (sigma is a share of the
    // screen height: the same look at any resolution), renormalized at the screen border.
    float sigma = LE_SIGMA * size.y;
    float stride = 3.0 * sigma / float(LE_TAPS);
    vec4 sum = vec4(0.0);
    float wsum = 0.0;
    for (int i = -LE_TAPS; i <= LE_TAPS; ++i) {
        vec2 t = uv + dir * (float(i) * stride);
        if (any(lessThan(t, vec2(0.0))) || any(greaterThan(t, vec2(1.0)))) continue;
        float w = exp(-0.5 * sqr(float(i) * stride / sigma));
        sum += textureLod(colortex13, t, 0.0) * w;
        wsum += w;
    }
    vec4 m = sum / max(wsum, 1e-6);
#ifdef PROG_LE_BLUR_H
    outData = m;
#else
    // Guided filter with the EV as its own guide: where the neighbourhood holds an edge
    // (large variance), a -> 1 and the base follows the picture; in flat or textured
    // areas, a -> 0 and the base is the local mean.
    float variance = max(m.y - m.x * m.x, 0.0);
    float a = variance / (variance + LE_EPS);
    float b = m.x * (1.0 - a);
    // Mean EV of the bright population (normalized convolution).
    float brightMean = m.z > 1e-4 ? m.w / m.z : m.x;
    float area = smoothstep(LE_AREA_MIN, LE_AREA_FULL, m.z);
    vec4 res = vec4(a, b, brightMean, area);
    if (any(isnan(res)) || any(isinf(res))) res = vec4(1.0, 0.0, 0.0, 0.0);
    outData = res;
#endif
}
#endif
#endif
