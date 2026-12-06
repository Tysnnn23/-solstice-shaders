// Local exposure (LOCAL_EXPOSURE): large daylit bright areas (a window seen from a room by
// day, a cave mouth, a clearing seen from a forest) get a lower exposure than the rest of
// the picture, like the eye that adapts locally, while the room keeps the global exposure.
//
// Two edge-aware estimates, both from 1/8-resolution statistics of the exposed log
// luminance ("EV", relative to mid grey):
//  - a fast guided filter (He, Sun & Tang 2010; He & Sun 2015), self-guided, gives each
//    pixel a base level that follows strong edges (window frames) exactly: it decides
//    which pixels belong to a bright area. This is the halo-free guided upsampling that
//    B. Wronski recommends for local tonemapping in games ("Local tonemapping for
//    games", 2022).
//  - the mean EV of the bright population around the pixel (normalized convolution of
//    the pixels clearly above the threshold): smooth inside a bright area, blind to the
//    darker frame and wall. A member pixel takes it as its base, so the whole window
//    gets one smooth exposure change: no rim along the frame, and the detail seen through
//    it (sky gradient, grass, trees) keeps its contrast.
// The base above the threshold is then pulled towards it (soft knee, soft clamp), only
// where the bright population covers enough of the neighbourhood (not a lamp, not the sun
// disc). Only sky-lit pixels count: block-lit walls around lamps are left alone.
//  composite10  1/8 resolution, per texel (8x8 pixels): mean EV, mean EV^2, bright share,
//               mean of bright share x EV.
//  composite11  horizontal Gaussian of the four.
//  composite12  vertical Gaussian, then the guided-filter coefficients (base = a EV + b),
//               the bright mean and the area weight.
//  final        reads them with a smooth B-spline filter and applies the gain.
// colortex13 (RGBA32F, 1/8 resolution, see lib/common/buffers.glsl and size.buffer in
// shaders.properties) carries the data between the passes.
// Requires: uniforms (viewSize), math, color.
#ifndef SOLSTICE_LOCAL_EXPOSURE
#define SOLSTICE_LOCAL_EXPOSURE

// Must match size.buffer.colortex13 in shaders.properties (Iris truncates the product).
const float LE_SCALE = 0.125;
// Exposed log luminance range taken into account (EV relative to mid grey 0.18): black
// pixels must not dominate the local variance.
const float LE_EV_MIN = -8.0;
const float LE_EV_MAX = 12.0;
// Base level (EV above mid grey) from which the exposure is lowered, and half-width of
// its soft knee. Open daylight stays around or under it (sky ~ +1 to +2 EV).
const float LE_THRESHOLD = 2.5;
const float LE_KNEE = 1.0;
// Bright population: pixels from LE_POP_LO to LE_POP_HI EV (soft), sky-lit only.
const float LE_POP_LO = 3.0;
const float LE_POP_HI = 4.5;
// A pixel belongs to the bright area when its guided-filter base is above the threshold.
const float LE_MEMBER_LO = 2.0;
const float LE_MEMBER_HI = 3.5;
// Largest local exposure change (EV), reached smoothly.
const float LE_MAX_EV = 4.0;
// Guided filter regularization (EV^2): steps of more than ~2 EV are edges of the base.
const float LE_EPS = 1.0;
// Gaussian radius of the neighbourhood, as a share of the screen height.
const float LE_SIGMA = 0.045;
const int LE_TAPS = 12;  // taps on each side, spread over 3 sigma
// Share of the neighbourhood held by the bright population for no / full effect: small
// highlights are left alone.
const float LE_AREA_MIN = 0.03;
const float LE_AREA_FULL = 0.15;

// Size of the 1/8-resolution buffer, as Iris computes it.
vec2 leSize() { return floor(viewSize * LE_SCALE); }

// log2(exposure / 0.18): EV = log2(luminance) + this.
float leLogExposure(float exposure) { return log2(max(exposure, 1e-6) / 0.18); }

// Exposed log luminance, clamped to the range used everywhere.
float leEv(vec3 color, float logExposure) {
    float l = luminance(color);
    if (!(l >= 0.0 && l < 1e6)) return 0.0;
    return clamp(log2(max(l, 1e-9)) + logExposure, LE_EV_MIN, LE_EV_MAX);
}

// Exposure change (EV, <= 0) for a base level: soft knee around the threshold, slope
// `strength` above it, soft clamp to LE_MAX_EV.
float leCurve(float base, float strength) {
    float x = base - LE_THRESHOLD;
    float excess = x <= -LE_KNEE ? 0.0 : (x >= LE_KNEE ? x : sqr(x + LE_KNEE) / (4.0 * LE_KNEE));
    float d = excess * strength;
    float r = d / LE_MAX_EV;
    return -d * inversesqrt(sqrt(1.0 + r * r * r * r));
}

// Cubic B-spline sampling of all four channels from 4 bilinear taps (Sigg & Hadwiger
// 2005): smooth, no visible texel grid. p in texels.
vec4 leSampleBSpline(sampler2D tex, vec2 p, vec2 texSize) {
    p -= 0.5;
    vec2 i = floor(p), f = p - i;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
    vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
    vec2 w3 = f3 / 6.0;
    vec2 g0 = w0 + w1, g1 = w2 + w3;
    vec2 h0 = (i - 0.5 + w1 / g0) / texSize;
    vec2 h1 = (i + 1.5 + w3 / g1) / texSize;
    return g0.y * (g0.x * textureLod(tex, h0, 0.0) + g1.x * textureLod(tex, vec2(h1.x, h0.y), 0.0))
         + g1.y * (g0.x * textureLod(tex, vec2(h0.x, h1.y), 0.0) + g1.x * textureLod(tex, h1, 0.0));
}

// Gain (linear factor) for a pixel of exposed log luminance `ev`, from the coefficients
// of composite12 at that place: x = a, y = b (base = a ev + b), z = bright mean, w = area.
float leGain(vec4 c, float ev, float strength) {
    float gfBase = c.x * ev + c.y;
    float member = smoothstep(LE_MEMBER_LO, LE_MEMBER_HI, gfBase);
    float base = mix(gfBase, c.z, member);
    return exp2(leCurve(base, strength) * saturate(c.w));
}

#endif
