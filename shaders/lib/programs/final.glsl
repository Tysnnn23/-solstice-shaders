// final: exposure (global, then local: LOCAL_EXPOSURE), white balance, tonemap, grading,
// vignette, dithering.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/post/tonemap.glsl"
#include "/lib/post/bloom.glsl"
#if NIGHT_STYLE == 1
#include "/lib/post/night_vision.glsl"
#endif

uniform sampler2D colortex3;
uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#if defined INDOOR_ADAPTATION && defined AUTO_EXPOSURE && defined WORLD_OVERWORLD
#define USE_INDOOR_ADAPTATION
#include "/lib/lighting/indoor.glsl"
#endif
#if defined DOF && defined TAA
// Depth of field: no sharpening where the picture is out of focus.
#define DOF_PIXEL_COC
uniform sampler2D depthtex1;
uniform sampler2D colortex6;
uniform sampler2D depthtex0;
#include "/lib/post/dof.glsl"
#endif

#ifdef VSH
out vec2 texcoord;
flat out float exposure;
flat out vec3 whiteBalance;
flat out float daylight;
flat out float photopic;
#if NIGHT_STYLE == 1
flat out float nightView;   // outdoors at night: share of the night vision model
#endif
#if defined DOF && defined TAA
flat out float focusD;
#endif
#ifdef BLOOM
flat out vec4 bloomTile;  // tile of the finest bloom level (constant over the frame)
#endif

void main() {
#ifdef BLOOM
    bloomTile = bloomTileRect(BLOOM_FIRST);
#endif
    // Clear daylight seen from outdoors: how much of the day grade to apply.
    vec3 sunDirW = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    daylight = smoothstep(0.03, 0.3, sunDirW.y) * (1.0 - 0.8 * rainStrength) * smoothstep(0.1, 0.6, eyeSkyLight());
#ifndef WORLD_OVERWORLD
    daylight = 0.0;
#endif
#if NIGHT_STYLE == 1
    // The eye under the open night sky (in a cave or a lamp-lit room at night it keeps the
    // classic Purkinje shift). 0 by day: the day is untouched.
    nightView = nightAmount(sunDirW.y) * smoothstep(0.1, 0.6, eyeSkyLight());
  #ifndef WORLD_OVERWORLD
    nightView = 0.0;
  #endif
#endif
#ifdef USE_INDOOR_ADAPTATION
    // In a room by day the eye is adapted to daylight (cone vision): no Purkinje shift on
    // the shaded walls, however dark they are in absolute terms.
    photopic = indoorDaylight();
#else
    photopic = 0.0;
#endif
    gl_Position = ftransform();
    texcoord = gl_MultiTexCoord0.xy;

    // Exposure computed by the TAA pass (automatic eye adaptation or manual estimate).
    exposure = texelFetch(colortex3, ivec2(0), 0).a * exp2(EXPOSURE_BIAS);
    if (!(exposure > 0.0 && exposure < 1e4)) exposure = 1.0;

    // Von Kries-like white balance in RGB: neutralize the chosen scene white.
    vec3 wb = blackbody(6500.0) / blackbody(float(WHITE_BALANCE));
    whiteBalance = wb / luminance(wb);
#if defined DOF && defined TAA
  #if DOF_FOCUS_MODE == 1
    // The TAA pass has just stored this frame's focus.
    focusD = dofStoredFocus();
    if (focusD < 0.0) focusD = dofMeasureFocus();
  #else
    focusD = dofFocus();
  #endif
#endif
}
#endif

#ifdef FSH
flat in float daylight;
flat in float photopic;
#if NIGHT_STYLE == 1
flat in float nightView;
#endif
uniform sampler2D colortex0;
#if !(defined DOF && defined TAA)
uniform sampler2D depthtex0;
#endif
#if defined DOF && defined TAA
flat in float focusD;
#endif

#ifdef BLOOM
uniform sampler2D colortex8;
uniform sampler2D colortex9;
flat in vec4 bloomTile;

// Sum of the blurred levels: a wide, smooth point-spread function. The finest level is
// read from its tile, the coarser ones from their average at 1/4 resolution (composite9).
vec3 bloomAt(vec2 uv) {
    uv = clamp(uv, 0.0, 1.0);
    vec3 sum = sampleBicubic(colortex8, bloomTile.xy + uv * bloomTile.zw, viewSize);
    vec2 csize = bloomCombinedSize();
    sum += sampleBicubic(colortex9, BLOOM_GUARD + uv * (csize - 2.0 * BLOOM_GUARD), viewSize) * bloomWeightSum(BLOOM_FIRST + 1);
    return sum / bloomWeightSum(BLOOM_FIRST);
}
#endif

#if defined LENS_FLARE && defined WORLD_OVERWORLD
// Sun lens flare, in display space: ghosts on the line from the sun through the screen
// center (reflections between lens elements) and a faint halo. Fades when the sun is
// hidden (depth taps around it), low, or behind clouds and rain.
vec3 lensFlare(vec2 uv) {
    if (sunPosition.z > 0.0) return vec3(0.0);
    vec4 clip = gbufferProjection * vec4(sunPosition, 1.0);
    vec2 sunUv = clip.xy / clip.w * 0.5 + 0.5;
    if (any(lessThan(sunUv, vec2(-0.1))) || any(greaterThan(sunUv, vec2(1.1)))) return vec3(0.0);
    float vis = 0.0;
    for (int i = 0; i < 5; ++i) {
        vec2 o = i == 0 ? vec2(0.0) : vec2(cos(float(i) * 1.5708), sin(float(i) * 1.5708)) * 0.008;
        vec2 s = sunUv + o * vec2(1.0, aspectRatio);
        if (all(greaterThan(s, vec2(0.0))) && all(lessThan(s, vec2(1.0))))
            vis += step(1.0, texelFetch(depthtex0, ivec2(s * viewSize), 0).r);
    }
    vec3 sunDirWorld = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    // Follows the sunlight that actually reaches the camera (dimmer and redder at sunset).
    vec3 sunLight = skyConstant(SKYC_SUN) / sunIlluminance;
    vis *= 0.2 * smoothstep(-0.02, 0.04, sunDirWorld.y) * (1.0 - rainStrength) * saturate(luminance(sunLight) * 3.0);
    if (vis <= 0.0) return vec3(0.0);

    vec2 axis = vec2(0.5) - sunUv;
    vec2 aspect = vec2(aspectRatio, 1.0);
    vec3 flare = vec3(0.0);
    const float ghostPos[5] = float[5](0.45, 0.75, 1.1, 1.45, 2.05);
    const float ghostRadius[5] = float[5](0.035, 0.018, 0.06, 0.025, 0.11);
    const vec3 ghostTint[5] = vec3[5](vec3(1.0, 0.75, 0.4), vec3(0.5, 1.0, 0.6), vec3(0.45, 0.6, 1.0),
                                      vec3(1.0, 0.55, 0.8), vec3(0.6, 0.8, 1.0));
    for (int i = 0; i < 5; ++i) {
        vec2 center = sunUv + axis * ghostPos[i];
        float d = length((uv - center) * aspect);
        float r = ghostRadius[i];
        // Soft disc with a slightly brighter rim, like an aperture ghost.
        float disc = smoothstep(r, r * 0.75, d) * (0.6 + 0.4 * smoothstep(r * 0.5, r * 0.95, d));
        flare += ghostTint[i] * disc * (0.3 / (1.0 + r * 12.0));
    }
    // Halo ring around the screen center, on the sun side.
    float ring = length((uv - 0.5) * aspect);
    flare += vec3(0.7, 0.8, 1.0) * exp(-sqr((ring - 0.42) * 28.0)) * 0.06 * saturate(dot(normalize((uv - 0.5) * aspect + 1e-5), normalize(-axis * aspect + 1e-5)));
    return flare * vis * LENS_FLARE_STRENGTH * mix(vec3(1.0), sunLight / max(maxOf(sunLight), 1e-4), 0.6);
}
#endif

#if defined HEAT_HAZE && defined WORLD_NETHER
#define USE_HEAT_HAZE
// Shimmer of hot air (Nether): screen-space offset in pixels from rising noise. It grows
// with the amount of air crossed, most of it near the lava ocean. Applied after TAA so the
// history never smears it.
vec2 heatHazeOffset(vec2 fragCoord) {
    float depth = texelFetch(depthtex0, ivec2(fragCoord), 0).r;
    if (isHand(depth)) return vec2(0.0);
    vec2 uv = fragCoord / viewSize;
    vec3 playerPos = viewToPlayer(screenToView(uv, depth));
    float dist = depth >= 1.0 ? far : length(playerPos);
    float lowY = min(cameraPosition.y, cameraPosition.y + playerPos.y * min(1.0, far / max(dist, 1e-3)));
    float heat = saturate(dist / 40.0) * (0.3 + 0.7 * exp(-max(lowY - 31.0, 0.0) / 12.0));
    if (isEyeInWater == 2) heat = 2.0;
    vec2 p = vec2(uv.x * aspectRatio, uv.y) * 11.0 + vec2(0.0, -frameTimeCounter * 0.8);
    vec2 n = vec2(valueNoise2(p), valueNoise2(p + 17.3)) - 0.5
           + 0.5 * (vec2(valueNoise2(p * 2.3 + 5.0), valueNoise2(p * 2.3 + 9.1)) - 0.5);
    return n * heat * HEAT_HAZE_STRENGTH * 0.0022 * viewHeight;
}
#endif

#ifdef LENS_WATER
#define USE_LENS_WATER
#include "/lib/post/lens_water.glsl"
#endif

#ifdef LOCAL_EXPOSURE
#include "/lib/post/local_exposure.glsl"
// Coefficients of the local exposure (composite12, 1/8 resolution).
uniform sampler2D colortex13;
#endif

in vec2 texcoord;
flat in float exposure;
flat in vec3 whiteBalance;

layout(location = 0) out vec4 outColor;

#ifdef DEBUG_VIEW
#include "/lib/post/debug_view.glsl"
#endif

void main() {
#ifdef DEBUG_VIEW
    outColor = vec4(debugMosaic(gl_FragCoord.xy / viewSize), 1.0);
    return;
#endif
    ivec2 px = ivec2(gl_FragCoord.xy);
#ifdef USE_HEAT_HAZE
    vec2 haze = heatHazeOffset(gl_FragCoord.xy);
    px = clamp(px + ivec2(round(haze)), ivec2(0), ivec2(viewSize) - 1);
    vec3 color = textureLod(colortex0, (gl_FragCoord.xy + haze) / viewSize, 0.0).rgb;
#else
    vec3 color = texelFetch(colortex0, px, 0).rgb;
#endif
    bool sharpen = true;
#ifdef USE_LENS_WATER
    LensWater lens = lensWaterAt(texcoord);
    if (lens.coverage > 0.0) {
        // Seen through the water on the lens: refracted, out of focus.
        vec2 suv = clamp(texcoord + lens.offset * vec2(1.0 / aspectRatio, 1.0), vec2(0.001), vec2(0.999));
        vec3 sum = textureLod(colortex0, suv, 0.0).rgb;
        float n = 1.0;
        if (lens.blur > 0.0) {
            float phi = ign(gl_FragCoord.xy) * TAU;
            for (int i = 0; i < 6; ++i) {
                float a = phi + float(i) * (TAU / 6.0);
                vec2 o = vec2(cos(a) / aspectRatio, sin(a)) * lens.blur * (0.5 + 0.5 * float(i & 1));
                sum += textureLod(colortex0, clamp(suv + o, vec2(0.001), vec2(0.999)), 0.0).rgb;
                n += 1.0;
            }
        }
        vec3 seen = sum / n;
        seen *= 1.0 - lens.rim;
        seen += lens.glint * (luminance(seen) * 0.6 + 0.04 * luminance(texelFetch(colortex0, ivec2(viewSize * 0.5), 0).rgb) + 1e-4 / max(exposure, 1e-4));
        color = mix(color, seen, saturate(lens.coverage));
        sharpen = false;
    }
#endif
#ifdef TAA
    // Contrast-adaptive sharpening to recover the detail TAA blurs away.
    if (TAA_SHARPNESS > 0.0 && sharpen) {
        ivec2 maxPx = ivec2(viewSize) - 1;
        vec3 n = texelFetch(colortex0, clamp(px + ivec2(0, 1), ivec2(0), maxPx), 0).rgb;
        vec3 s = texelFetch(colortex0, clamp(px - ivec2(0, 1), ivec2(0), maxPx), 0).rgb;
        vec3 e = texelFetch(colortex0, clamp(px + ivec2(1, 0), ivec2(0), maxPx), 0).rgb;
        vec3 w = texelFetch(colortex0, clamp(px - ivec2(1, 0), ivec2(0), maxPx), 0).rgb;
        vec3 mn = min(color, min(min(n, s), min(e, w)));
        vec3 mx = max(color, max(max(n, s), max(e, w)));
        // Unsharp mask, weaker where local contrast is already high (avoids halos),
        // clamped to the neighborhood range.
        float contrast = (luminance(mx) - luminance(mn)) / (luminance(mx) + 1e-5);
        vec3 detail = color - 0.25 * (n + s + e + w);
#if defined DOF && defined TAA
        // Out of focus: sharpening would only bring back the sampling grain of the blur.
        float coc = dofPixelCoc(px, focusD);
        float inFocus = coc <= DOF_HAND_COC * 0.5 ? 1.0 : 1.0 - saturate(abs(coc) - 0.5);
        color = clamp(color + detail * TAA_SHARPNESS * 0.9 * (1.0 - contrast) * inFocus, mn, mx);
#else
        color = clamp(color + detail * TAA_SHARPNESS * 0.9 * (1.0 - contrast), mn, mx);
#endif
    }
#endif

#if NIGHT_STYLE == 1
    // Night vision of the eye (lib/post/night_vision.glsl), outdoors at night; blended
    // with the classic shift below at dusk, at dawn and on the way indoors.
    float rods = 0.0;
    if (nightView > 0.0) {
        vec4 nv = nightVisionColor(color);
        rods = nv.a;
        color = mix(purkinjeClassic(color, photopic), nv.rgb, nightView);
    } else
#endif
    // Purkinje shift: in very dim light the eye relies on rods, which see no color
    // and peak in the blue-green. Applied on absolute scene luminance.
    if (PURKINJE > 0.0) {
        float lum = luminance(color);
        float scotopic = dot(color, vec3(0.04, 0.55, 0.41));
        float rods = PURKINJE / (1.0 + pow(lum / 0.006, 1.5)) * (1.0 - photopic);
        const vec3 rodTint = vec3(0.62, 0.78, 1.0) / 0.762;
        color = mix(color, scotopic * rodTint, rods);
    }

#ifdef LOCAL_EXPOSURE
    // Local exposure gain (lib/post/local_exposure.glsl), from this pixel's EV (the guide)
    // and the smooth coefficients of its neighbourhood.
    vec2 leRes = leSize();
    vec4 leCoef = leSampleBSpline(colortex13, gl_FragCoord.xy / viewSize * leRes, leRes);
    float localGain = leGain(leCoef, leEv(color, leLogExposure(exposure)), LOCAL_EXPOSURE_STRENGTH);
#endif

#ifdef BLOOM
    // Energy-conserving: a small fraction of the light is spread by the lens. More of
    // it in rain and fog (droplets scatter), and underwater.
    float bloomAmount = BLOOM_STRENGTH * 0.06 * (1.0 + rainStrength + float(isEyeInWater == 1));
    color = mix(color, bloomAt(texcoord), bloomAmount);
#endif

#ifdef LOCAL_EXPOSURE
    color *= localGain;
#endif
    color *= exposure * whiteBalance;
    color = tonemap(color);
#if NIGHT_STYLE == 1
    // Low-key night picture: the dim parts darken, the lamps stay lamps.
    if (nightView > 0.0) color = nightDisplayTone(color, rods, nightView);
#endif
#if defined LENS_FLARE && defined WORLD_OVERWORLD
    color += lensFlare(texcoord);
#endif

    // Grading in display space.
#ifdef DAY_GRADE
    if (daylight > 0.0) {
        // Sunny look: vibrance (dull colors gain saturation, vivid ones are left alone),
        // warm highlights and slightly cool shadows, a gentle S-curve.
        float l = luminance(color);
        float chroma = maxOf(color) - minOf(color);
        color = mix(color, max(l + (color - l) * (1.0 + 0.4 * (1.0 - chroma)), 0.0), daylight);
        vec3 tone = mix(vec3(0.965, 0.99, 1.04), vec3(1.035, 1.0, 0.95), smoothstep(0.15, 0.75, l));
        color *= mix(vec3(1.0), tone, 0.6 * daylight);
        color = mix(color, color * color * (3.0 - 2.0 * color), 0.16 * daylight);
        color = saturate(color);
    }
#endif
    color = saturateColor(color, SATURATION);
    color = saturate((color - 0.5) * CONTRAST + 0.5);

    // Vignette.
    vec2 c = texcoord - 0.5;
    color *= 1.0 - VIGNETTE * smoothstep(0.25, 0.9, dot(c, c) * 2.0);

    // Triangular dither against 8-bit banding.
    float n = ign(gl_FragCoord.xy) + ign(gl_FragCoord.xy + 71.0) - 1.0;
    color += n / 255.0;

    outColor = vec4(color, 1.0);
}
#endif
