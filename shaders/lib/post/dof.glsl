// Depth of field: circle of confusion and focus, shared by the DOF passes
// (lib/programs/composite_dof.glsl), the TAA pass (stores the autofocus) and final
// (no sharpening where the picture is out of focus).
//
// The including program declares `colortex3` before including this file. Defining
// DOF_PIXEL_COC first also enables dofPixelCoc(), which reads depthtex0, depthtex1 and
// colortex6 (to be declared by the program as well).
#ifndef SOLSTICE_DOF
#define SOLSTICE_DOF
#ifdef DOF
#include "/lib/common/lod.glsl"

// Texels of the first-person hand: no blur, and in front of everything.
#define DOF_HAND_COC -4096.0
// Nearest focus distance (blocks).
#define DOF_MIN_FOCUS 0.3

// Signed blur radius in full-resolution pixels of a point at `dist` blocks: positive
// behind the focus, negative in front of it. Thin lens: the blur disk on the sensor has
// a diameter of aperture * |1/focus - 1/dist| * focal length, and the focal length is
// gbufferProjection[1][1] / 2 screen heights, so the radius follows the field of view
// (spyglass, FOV slider). The cap is a fraction of the screen height: the same look at
// any resolution.
float dofCoc(float dist, float focusD) {
    float s = DOF_APERTURE * viewHeight * gbufferProjection[1][1] * 0.25 * (focusD - 1.0 / dist);
    float cap = DOF_MAX_BLUR * viewHeight;
    return clamp(s, -cap, cap);
}

// Distance along the view axis (blocks) of a depth buffer value; the sky is at infinity
// unless the far terrain of a LOD mod is there.
float dofDistance(float depth, vec2 uv) {
    if (depth < 1.0) return linearDepth(depth);
#ifdef USE_LOD
    float lodDepth = lodDepth1(uv);
    if (lodDepth < 1.0) return lodLinearDepth(uv, lodDepth);
#endif
    return 1e6;
}

// Optical power (1 / distance): the CoC and the focus smoothing are linear in it.
float dofDiopter(float depth, vec2 uv) {
    return 1.0 / max(dofDistance(depth, uv), DOF_MIN_FOCUS);
}

#if DOF_FOCUS_MODE == 0
uniform float centerDepthSmooth;
#elif DOF_FOCUS_MODE == 1
uniform sampler2D depthtex2;

// Area autofocus on the opaque depth without the hand (depthtex2, what Iris samples for
// centerDepthSmooth): 13 taps on a golden-angle spiral around the crosshair. The 5th
// nearest is kept (about the 30th percentile of the distance): a thin stem or a torch
// edge under the crosshair does not grab the focus, but a subject that fills a third
// of the area does.
float dofMeasureFocus() {
    float d[13];
    float radius = 0.03 * viewHeight;
    for (int i = 0; i < 13; ++i) {
        float r = radius * sqrt(float(i) / 12.0);
        float a = float(i) * 2.39996323;
        vec2 pos = viewSize * 0.5 + r * vec2(cos(a), sin(a));
        ivec2 px = clamp(ivec2(pos), ivec2(0), ivec2(viewSize) - 1);
        d[i] = dofDiopter(texelFetch(depthtex2, px, 0).r, pos / viewSize);
    }
    // Partial selection sort: the 5 largest powers (nearest points) first.
    for (int i = 0; i < 5; ++i) {
        for (int j = i + 1; j < 13; ++j) {
            if (d[j] > d[i]) { float t = d[i]; d[i] = d[j]; d[j] = t; }
        }
    }
    return d[4];
}

// Last frame's focus, kept by the TAA pass in colortex3 texel (1,0).a as 2 + power
// (every other texel holds 1.0 there): < 0 when missing.
float dofStoredFocus() {
    float v = texelFetch(colortex3, ivec2(1, 0), 0).a - 2.0;
    return (v >= 0.0 && v < 100.0) ? v : -1.0;
}
#endif

// Focus of this frame as optical power (1 / blocks). Deterministic: every pass that calls
// it in the same frame (vertex shaders) gets the same value.
float dofFocus() {
#if DOF_FOCUS_MODE == 0
    return dofDiopter(centerDepthSmooth, vec2(0.5));
#elif DOF_FOCUS_MODE == 2
    return 1.0 / float(DOF_FOCUS_DIST);
#else
    float target = dofMeasureFocus();
    float prev = dofStoredFocus();
    if (prev < 0.0) return target;
    // Exponential smoothing in diopters: the same speed for near and far subjects.
    return mix(prev, target, 1.0 - exp(-frameTime / DOF_FOCUS_SPEED));
#endif
}

#ifdef DOF_PIXEL_COC
// Signed CoC of a full-resolution pixel (DOF_HAND_COC for the hand). The opaque depth
// sets it, like the Iris focus: the landscape seen through a window or the bottom of a
// lake keeps its own sharpness (a pane does not blur what lies behind it). Only nearly
// opaque translucents (colortex6.a, e.g. a nether portal) pull it towards their own
// depth; glass stays under 0.45 there and water leaves nothing.
float dofPixelCoc(ivec2 px, float focusD) {
    float d0 = texelFetch(depthtex0, px, 0).r;
    float d1 = texelFetch(depthtex1, px, 0).r;
    if (isHand(d0) || isHand(d1)) return DOF_HAND_COC;
    float s = dofCoc(dofDistance(d1, (vec2(px) + 0.5) / viewSize), focusD);
    if (d0 < d1) {
        float coverage = texelFetch(colortex6, px, 0).a;
        if (coverage > 0.5) s = mix(s, dofCoc(linearDepth(d0), focusD), smoothstep(0.5, 0.95, coverage));
    }
    return s;
}
#endif

#endif
#endif
