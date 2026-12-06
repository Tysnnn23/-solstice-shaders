// Temporal anti-aliasing + eye adaptation (`composite6`).
//  - TAA: reprojection with the previous camera, Catmull-Rom history, variance clipping
//    in YCoCg, all in a tonemapped domain so bright pixels do not ghost (Karis 2014).
//  - Auto exposure: log-average luminance from the colortex0 mip chain, adapted over time
//    (faster towards bright scenes than towards dark ones). Stored in colortex3 texel (0,0).a.
//  - DOF area autofocus: the focus of this frame is kept in colortex3 texel (1,0).a for the
//    next one (see lib/post/dof.glsl).
//  - Room estimate (lib/lighting/indoor.glsl): averages over the covered surfaces in view,
//    smoothed over time and kept in colortex3 texels (2,0)..(10,0).a for the lighting of
//    the next frame.
// Outputs: colortex0 = resolved HDR color, colortex3 = history (+ exposure, focus, room estimate).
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
#include "/lib/lighting/indoor.glsl"
#if defined INDOOR_ADAPTATION && defined AUTO_EXPOSURE && defined WORLD_OVERWORLD
#define USE_INDOOR_ADAPTATION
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
#if CAVE_STYLE == 1 && defined WORLD_OVERWORLD
    // Dark caves: the ceiling of the automatic adaptation in caves (see below).
    float night = nightAmount(normalize(mat3(gbufferModelViewInverse) * sunPosition).y);
    return clamp(0.9 * pow(illum, -0.8), 0.3, mix(30.0, caveMaxExposure(), caveAdaptation(night)));
#else
    return clamp(0.9 * pow(illum, -0.8), 0.3, 30.0);
#endif
}

#ifdef VSH
flat out float exposure;     // exposure for this frame (before EXPOSURE_BIAS)
flat out float prevExposure;
#if defined DOF && DOF_FOCUS_MODE == 1
flat out float focusStore;
#endif
#ifdef USE_ROOM_ESTIMATE
#include "/lib/common/encoding.glsl"
#include "/lib/common/materials.glsl"
uniform sampler2D colortex1;
uniform sampler2D depthtex1;
  #ifdef USE_ROOM_BOUNCE
uniform sampler2D colortex10;
uniform sampler2D colortex11;
  #elif defined SHADOWS && defined USE_ROOM_LIGHT
  // No sun bounce: the sunlight the room reflects first is read from the shadow map.
  #define USE_ROOM_SUN
  #include "/lib/common/noise.glsl"
  #include "/lib/lighting/shadow_space.glsl"
  #include "/lib/lighting/shadows.glsl"
  #endif
// The values written to colortex3 texels (2,0)..(10,0).a (see readRoomEstimate).
flat out vec4 roomStoreA;
flat out vec4 roomStoreB;
flat out float roomStoreC;

// Room estimate of this frame: the covered surfaces (indoorSurface) within 24 blocks, on
// an 8 x 6 grid of the screen, jittered within its cells from frame to frame (the time
// smoothing then averages thousands of points). Translucents overwrite the g-buffer (and
// the outside seen through a window is not covered): only opaque surfaces count.
void roomEstimateNow(out vec3 first, out vec3 albedo, out float weight, out float roomness) {
    vec3 sumAlbedo = vec3(0.0), sumBounce = vec3(0.0), sumSun = vec3(0.0);
    float sumSky = 0.0, sumFoliage = 0.0, count = 0.0;
    vec2 jitter = fract(0.5 + float(frameCounter % 4096) * vec2(0.7548777, 0.5698403));
  #ifdef USE_ROOM_SUN
    vec3 lightDirW = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
  #endif
    for (int k = 0; k < 48; ++k) {
        vec2 uv = (vec2(k % 8, k / 8) + jitter) / vec2(8.0, 6.0);
        ivec2 px = ivec2(uv * viewSize);
        float depth = texelFetch(depthtex1, px, 0).r;
        if (depth >= 1.0 || isHand(depth) || linearDepth(depth) > 24.0) continue;
        vec4 a = texelFetch(colortex1, px, 0);
        vec2 a1 = unpack2x8(a.y);
        int id = int(round(a1.y * 255.0));
        if (id >= MAT_WATER && id <= MAT_TINTED_GLASS) continue;
        float sky = unpack2x8(a.z).y;
        float w = indoorSurface(sky);
        if (w <= 0.0) continue;
        vec3 alb = srgbToLinear(vec3(unpack2x8(a.x), a1.x));
        sumAlbedo += alb * w;
        sumSky += indoorSkyShare(sky) * w;
        // Foliage: leaves and plants, and green ground (grass blocks).
        bool foliage = (id >= MAT_GRASS && id <= MAT_PLANT_SOLID) || alb.g > 1.3 * max(alb.r, alb.b);
        sumFoliage += foliage ? w : 0.0;
  #ifdef USE_ROOM_BOUNCE
        ivec2 hp = px / 2;
        sumBounce += texelFetch(colortex10, hp, 0).rgb * texelFetch(colortex11, hp, 0).a * w;
  #endif
  #ifdef USE_ROOM_SUN
        // Sunlight reflected by the surface (exitance / pi): albedo x direct irradiance.
        vec3 n = decodeNormalByte(unpack2x8(a.w).y);
        float nl = dot(n, lightDirW);
        if (nl > 0.0) {
            vec3 playerPos = viewToPlayer(screenToView(uv, depth));
            sumSun += alb * (nl * shadowSimple(playerPos + n * 0.1)) * w;
        }
  #endif
        count += w;
    }
    float inv = 1.0 / max(count, 1e-4);
    albedo = count > 0.0 ? sumAlbedo * inv : vec3(0.4);
    // The sky comes in near the horizon: its average over horizontal directions (SH0).
    first = (skyConstant(SKYC_SH0) * sumSky + max(sumBounce, 0.0)) * inv;
  #ifdef USE_ROOM_SUN
    // The sunlight the sampled surfaces reflect is the first bounce, spread over the room
    // (all of it lands on its surfaces): as a first arrival, that over the average albedo.
    first += skyConstant(SKYC_LIGHT) * sumSun * inv / max(albedo, 0.05);
  #endif
    weight = smoothstep(0.02, 0.12, count / 48.0);
    roomness = count > 0.0 ? 1.0 - smoothstep(0.15, 0.4, sumFoliage * inv) : 0.0;
}
#endif

void main() {
    gl_Position = ftransform();
#ifdef USE_ROOM_ESTIMATE
    {
        vec3 first, albedo, prevFirst, prevAlbedo;
        float weight, roomness, prevWeight, prevRoomness;
        roomEstimateNow(first, albedo, weight, roomness);
        if (readRoomEstimate(colortex3, prevFirst, prevAlbedo, prevWeight, prevRoomness)) {
            float k = 1.0 - exp(-frameTime * ROOM_SPEED);
            first = mix(prevFirst, first, k);
            albedo = mix(prevAlbedo, albedo, k);
            weight = mix(prevWeight, weight, k);
            roomness = mix(prevRoomness, roomness, k);
        }
        if (any(isnan(first)) || any(isinf(first)) || any(isnan(albedo)) || isnan(weight) || isnan(roomness)) {
            first = vec3(0.0); albedo = vec3(0.4); weight = 0.0; roomness = 0.0;
        }
        roomStoreA = vec4(-1.0, first);
        roomStoreB = vec4(albedo, weight);
        roomStoreC = roomness;
    }
#endif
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
#if CAVE_STYLE == 1 && NIGHT_STYLE == 1 && defined WORLD_OVERWORLD
    float litW = 0.0;  // weight of the samples lit well above moonlight (lamp light)
#endif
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
#if CAVE_STYLE == 1 && NIGHT_STYLE == 1 && defined WORLD_OVERWORLD
            litW += w * smoothstep(0.006, 0.02, lum);
#endif
        }
    }
    float avgLum = exp2(sumLog / max(sumW, 1e-6));
    // Partial adaptation: night stays darker than day, caves darker than outdoors.
    // In the dark the eye adapts less than a camera would: lights stay lights.
    float slope = 0.75;
    float maxExposure = 32.0;
#if CAVE_STYLE == 1 && defined WORLD_OVERWORLD
    // Dark caves: in the dark the eye stops adapting well before a camera would (pupil
    // at its widest, slow and partial rod adaptation): an unlit cave stays near black,
    // a torch-lit cave a dark space with warm pools of light, a lamp-lit room or village
    // square at night is not lifted to daylight.
  #if NIGHT_STYLE == 1
    // Everywhere: the night vision regime below raises the ceiling again for views lit
    // by the night sky only (moonlit landscapes), not for lamp-lit ones.
    maxExposure = caveMaxExposure();
  #else
    // Outdoors at night the classic night keeps its adaptation.
    maxExposure = mix(32.0, caveMaxExposure(), caveAdaptation(nightAmount(normalize(mat3(gbufferModelViewInverse) * sunPosition).y)));
  #endif
#endif
#ifdef USE_INDOOR_ADAPTATION
    // In a room by day the eye is in daylight vision and adapts fully to the room: the
    // room reads, the patch of sun and the windows stay far brighter (and bloom).
    float indoor = indoorDaylight();
    slope = mix(0.75, 1.0, indoor);
    maxExposure = mix(maxExposure, 64.0, indoor);
#endif
#if UNDERWATER_STYLE == 1
    // Under water the eye adapts only in part: the depths stay dark blue, the surface
    // and the shafts bright.
    if (isEyeInWater == 1) slope = 0.55;
#endif
    // All curves meet at an average luminance of 0.25 (open daylight).
    float target = 0.18 / (pow(avgLum, slope) * pow(0.25, 1.0 - slope));
#if NIGHT_STYLE == 1 && defined WORLD_OVERWORLD
    // Outdoors at night the eye goes further into dark adaptation (rod vision) than the
    // cap of the caves allows: a moonlit landscape sits in the middle of the display
    // curve, where it keeps its contrast, instead of its toe, where it turned to mud. The
    // display transform then pushes what is darker than it further down and turns it
    // blue (lib/post/night_vision.glsl). A moonless night reaches the cap: it stays
    // darker than a moonlit one. Only while the view itself is dim enough for the rods
    // (a moonlit landscape averages ~0.0007): a lamp-lit room or village square at night
    // is seen with the cones and keeps the classic adaptation.
    float nightOut = nightAmount(normalize(mat3(gbufferModelViewInverse) * sunPosition).y) * smoothstep(0.1, 0.6, eyeSkyLight())
                   * (1.0 - smoothstep(0.0012, 0.004, avgLum));
  #if CAVE_STYLE == 1
    // Dark caves: a view with a fair share of lamp-lit surfaces (well above any moonlit
    // ground) is also seen with the cones. The log-average alone takes a lamp-lit room or
    // square for a moonlit view (its dark corners and the night sky weigh as much as the
    // lit floor), and would lift it to daylight.
    nightOut *= 1.0 - smoothstep(0.1, 0.3, litW / max(sumW, 1e-6));
  #endif
    if (nightOut > 0.0) {
        target *= mix(1.0, 1.3 * NIGHT_BRIGHTNESS, nightOut);
        // The eye never fully adapts: a moonless night stays dark (the full moon does not
        // reach this ceiling). Overcast and rainy nights are the darkest.
        maxExposure = mix(maxExposure, 140.0 * NIGHT_BRIGHTNESS * (1.0 - 0.3 * rainStrength), nightOut);
    }
#endif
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
#ifdef USE_ROOM_ESTIMATE
flat in vec4 roomStoreA;
flat in vec4 roomStoreB;
flat in float roomStoreC;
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
    // History alpha: data texels on the bottom row, 1 elsewhere.
    float store = px == ivec2(0) ? exposure : 1.0;
#if defined DOF && DOF_FOCUS_MODE == 1
    if (px == ivec2(1, 0)) store = focusStore;
#endif
#ifdef USE_ROOM_ESTIMATE
    int roomIndex = px.x - ROOM_TEXEL;
    if (px.y == 0 && roomIndex >= 0 && roomIndex < ROOM_VALUES) {
        store = roomIndex < 4 ? roomStoreA[roomIndex] : (roomIndex < 8 ? roomStoreB[roomIndex - 4] : roomStoreC);
    }
#endif
    outHistory = vec4(resolved, store);
}
#endif
