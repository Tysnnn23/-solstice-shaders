// Temporal anti-aliasing + eye adaptation (`composite6`).
//  - TAA: reprojection with the previous camera, Catmull-Rom history, variance clipping
//    in YCoCg, all in a tonemapped domain so bright pixels do not ghost (Karis 2014).
//  - Auto exposure: log-average luminance from the colortex0 mip chain, adapted over time
//    (faster towards bright scenes than towards dark ones). Stored in colortex3 texel (0,0).a.
//  - DOF area autofocus: the focus of this frame is kept in colortex3 texel (1,0).a for the
//    next one (see lib/post/dof.glsl).
// Outputs: colortex0 = resolved HDR color, colortex3 = history (+ exposure, focus).
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/space.glsl"
#include "/lib/common/lod.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex3;
uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/post/dof.glsl"
#if defined INDOOR_ADAPTATION && defined AUTO_EXPOSURE && defined WORLD_OVERWORLD
#define USE_INDOOR_ADAPTATION
#include "/lib/lighting/indoor.glsl"
#endif

// Manual exposure: sky- and block-light based estimate (used when AUTO_EXPOSURE is off,
// and as a sanity anchor for the automatic one).
float manualExposure() {
    float eyeSky = eyeSkyLight();
    vec3 skyUp = skyConstant(SKYC_SH0) + skyConstant(SKYC_SH2);
    float outdoor = luminance(skyConstant(SKYC_LIGHT)) + luminance(skyUp);
    float eyeBlock = saturate(float(eyeBrightnessSmooth.x) / 240.0);
    float indoor = 0.02 + 0.5 * BLOCKLIGHT_INTENSITY * pow(eyeBlock, 3.0);
    float illum = max(mix(indoor, outdoor, eyeSky * eyeSky), indoor) + 1e-5;
    return clamp(0.9 * pow(illum, -0.8), 0.3, 30.0);
}

#ifdef VSH
flat out float exposure;     // exposure for this frame (before EXPOSURE_BIAS)
flat out float prevExposure;
#if defined DOF && DOF_FOCUS_MODE == 1
flat out float focusStore;
#endif

void main() {
    gl_Position = ftransform();
#if defined DOF && DOF_FOCUS_MODE == 1
    // Same computation as the DOF passes of this frame (they read last frame's value).
    focusStore = 2.0 + dofFocus();
#endif

    prevExposure = texelFetch(colortex3, ivec2(0), 0).a;
    bool valid = prevExposure > 1e-4 && prevExposure < 1e4;
#ifdef AUTO_EXPOSURE
    // Log-average luminance of a 7x5 grid read from a coarse mip (each tap already
    // averages a large block), weighted towards the center of the screen.
    float lod = max(log2(max(viewWidth, viewHeight)) - 4.0, 0.0);
    float sumLog = 0.0, sumW = 0.0;
    for (int y = 0; y < 5; ++y) {
        for (int x = 0; x < 7; ++x) {
            vec2 uv = (vec2(x, y) + 0.5) / vec2(7.0, 5.0);
            float lum = luminance(textureLod(colortex0, uv, lod).rgb);
            // One NaN/Inf pixel poisons a whole coarse mip texel: skip such samples.
            if (!(lum >= 0.0 && lum < 1e5)) continue;
            vec2 c = uv - 0.5;
            float w = exp(-dot(c, c) * 4.0);
            sumLog += log2(max(lum, 1e-6)) * w;
            sumW += w;
        }
    }
    float avgLum = exp2(sumLog / max(sumW, 1e-6));
    // Partial adaptation: night stays darker than day, caves darker than outdoors.
    // In the dark the eye adapts less than a camera would: lights stay lights.
    float slope = 0.75;
    float maxExposure = 32.0;
#ifdef USE_INDOOR_ADAPTATION
    // In a room by day the eye is in daylight vision and adapts fully to the room: the
    // room reads, the patch of sun and the windows stay far brighter (and bloom).
    float indoor = indoorDaylight();
    slope = mix(0.75, 1.0, indoor);
    maxExposure = mix(32.0, 64.0, indoor);
#endif
    // All curves meet at an average luminance of 0.25 (open daylight).
    float target = 0.18 / (pow(avgLum, slope) * pow(0.25, 1.0 - slope));
    target = clamp(target, 0.08, maxExposure);
    // No usable sample at all (or a driver that lets NaN through clamp): manual estimate.
    if (sumW < 1e-4 || !(target >= 0.08 && target <= maxExposure)) target = manualExposure();
    if (!valid) {
        exposure = target;
    } else {
        // Brightening (exposure going down) is fast, dark adaptation is slower.
        float speed = (target < prevExposure ? 2.5 : 0.6) * EXPOSURE_SPEED;
        float k = 1.0 - exp(-frameTime * speed);
        exposure = exp2(mix(log2(prevExposure), log2(target), k));
    }
#else
    exposure = manualExposure();
#endif
    if (!valid) prevExposure = exposure;
}
#endif

#ifdef FSH
#ifdef AUTO_EXPOSURE
// The mip chain only serves the eye adaptation (vertex stage above).
const bool colortex0MipmapEnabled = true;
#endif

uniform sampler2D depthtex0;

flat in float exposure;
flat in float prevExposure;
#if defined DOF && DOF_FOCUS_MODE == 1
flat in float focusStore;
#endif

/* RENDERTARGETS: 0,3 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outHistory;

vec3 rgbToYcocg(vec3 c) {
    return vec3(0.25 * c.r + 0.5 * c.g + 0.25 * c.b, 0.5 * c.r - 0.5 * c.b, -0.25 * c.r + 0.5 * c.g - 0.25 * c.b);
}
vec3 ycocgToRgb(vec3 c) {
    return vec3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z);
}

// Reversible tonemap used only for TAA weighting.
vec3 taaCompress(vec3 c, float k) { return c * k / (1.0 + luminance(c) * k); }
vec3 taaExpand(vec3 c, float k)   { return c / (k * max(1.0 - luminance(c), 1e-3)); }

// 5-tap Catmull-Rom (bicubic) history sample, sharper than bilinear.
vec3 sampleHistory(vec2 uv) {
    vec2 res = viewSize;
    vec2 pos = uv * res;
    vec2 center = floor(pos - 0.5) + 0.5;
    vec2 f = pos - center;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = -0.5 * f3 + f2 - 0.5 * f;
    vec2 w1 = 1.5 * f3 - 2.5 * f2 + 1.0;
    vec2 w2 = -1.5 * f3 + 2.0 * f2 + 0.5 * f;
    vec2 w3 = 0.5 * f3 - 0.5 * f2;
    vec2 w12 = w1 + w2;
    vec2 tc0 = (center - 1.0) / res;
    vec2 tc12 = (center + w2 / w12) / res;
    vec2 tc3 = (center + 2.0) / res;
    vec3 c = textureLod(colortex3, vec2(tc12.x, tc0.y), 0.0).rgb * (w12.x * w0.y)
           + textureLod(colortex3, vec2(tc0.x, tc12.y), 0.0).rgb * (w0.x * w12.y)
           + textureLod(colortex3, tc12, 0.0).rgb * (w12.x * w12.y)
           + textureLod(colortex3, vec2(tc3.x, tc12.y), 0.0).rgb * (w3.x * w12.y)
           + textureLod(colortex3, vec2(tc12.x, tc3.y), 0.0).rgb * (w12.x * w3.y);
    float w = (w12.x * w0.y) + (w0.x * w12.y) + (w12.x * w12.y) + (w3.x * w12.y) + (w12.x * w3.y);
    return max(c / w, 0.0);
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec2 uv = gl_FragCoord.xy / viewSize;
    vec3 current = texelFetch(colortex0, px, 0).rgb;

#ifdef TAA
    float k = prevExposure;
    // Closest depth in a cross: keeps edges of foreground objects stable.
    float depth = texelFetch(depthtex0, px, 0).r;
    ivec2 maxPx = ivec2(viewSize) - 1;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i < 2 ? (i == 0 ? -1 : 1) : 0, i >= 2 ? (i == 2 ? -1 : 1) : 0);
        depth = min(depth, texelFetch(depthtex0, clamp(px + o, ivec2(0), maxPx), 0).r);
    }

    vec2 prevUv = uv;
    if (!isHand(depth)) {
        vec3 viewPos = screenToView(uv, depth);
        vec3 playerPos = viewToPlayer(viewPos);
        bool infinite = depth >= 1.0;
#ifdef USE_LOD
        // Far terrain of a LOD mod: it has a position, unlike the sky.
        if (infinite) {
            float lodDepth = lodDepth0(uv);
            if (lodDepth < 1.0) {
                infinite = false;
                playerPos = lodScreenToPlayer(uv, lodDepth);
            }
        }
#endif
        vec3 prevView;
        if (infinite) {
            prevView = mat3(gbufferPreviousModelView) * playerPos;
        } else {
            prevView = transformPoint(gbufferPreviousModelView, playerPos + cameraPosition - previousCameraPosition);
        }
        vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
        prevUv = prevClip.xy / prevClip.w * 0.5 + 0.5;
    }

    // Neighborhood statistics (3x3) in compressed YCoCg.
    vec3 m1 = vec3(0.0), m2 = vec3(0.0);
    vec3 nMin = vec3(1e9), nMax = vec3(-1e9);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec3 c = rgbToYcocg(taaCompress(texelFetch(colortex0, clamp(px + ivec2(x, y), ivec2(0), maxPx), 0).rgb, k));
            m1 += c; m2 += c * c;
            nMin = min(nMin, c); nMax = max(nMax, c);
        }
    }
    m1 /= 9.0;
    vec3 sigma = sqrt(max(m2 / 9.0 - m1 * m1, 0.0));
    vec3 boxMin = max(nMin, m1 - 1.25 * sigma);
    vec3 boxMax = min(nMax, m1 + 1.25 * sigma);

    vec3 cur = rgbToYcocg(taaCompress(current, k));
    vec3 result = cur;
    bool offscreen = any(lessThan(prevUv, vec2(0.0))) || any(greaterThan(prevUv, vec2(1.0)));
    if (!offscreen) {
        vec3 hist = rgbToYcocg(taaCompress(sampleHistory(prevUv), k));
        // Clip the history towards the box center (less blocky than a clamp).
        vec3 center = 0.5 * (boxMax + boxMin);
        vec3 extent = max(0.5 * (boxMax - boxMin), vec3(1e-5));
        vec3 d = hist - center;
        vec3 unit = abs(d / extent);
        float maxUnit = maxOf(unit);
        vec3 clipped = maxUnit > 1.0 ? center + d / maxUnit : hist;

        float velocity = length((uv - prevUv) * viewSize);
        float blend = mix(0.08, 0.25, saturate(velocity / 12.0));
        // Pixels whose history had to be clipped a lot respond faster.
        blend = mix(blend, 0.35, saturate(maxUnit - 1.0) * 0.5);
        result = mix(clipped, cur, blend);
    }
    vec3 resolved = taaExpand(ycocgToRgb(result), k);
    resolved = max(resolved, 0.0);
    if (any(isnan(resolved))) resolved = current;
#else
    vec3 resolved = current;
#endif

    outColor = vec4(resolved, 1.0);
#if defined DOF && DOF_FOCUS_MODE == 1
    outHistory = vec4(resolved, px == ivec2(0) ? exposure : (px == ivec2(1, 0) ? focusStore : 1.0));
#else
    outHistory = vec4(resolved, px == ivec2(0) ? exposure : 1.0);
#endif
}
#endif
