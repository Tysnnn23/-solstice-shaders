// Deferred lighting of opaque geometry + sky background. Output: colortex0 (HDR).
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/space.glsl"
#include "/lib/common/lod.glsl"
#include "/lib/common/gbuffer.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/atmosphere/celestial.glsl"
#include "/lib/atmosphere/sky_extras.glsl"
#include "/lib/atmosphere/dimension_fog.glsl"
#include "/lib/atmosphere/end_sky.glsl"

// Indoor daylight: defines USE_INDOOR_SKY, USE_INDOOR_ROOF, USE_ROOM_LIGHT, USE_ROOM_ESTIMATE.
#include "/lib/lighting/indoor.glsl"

#ifdef VSH
flat out vec3 sunDir;
flat out vec3 moonDir;
flat out vec3 lightDir;
flat out vec3 lightColor;
flat out vec3 sunTransmittance;
flat out vec3 zenithTransmittance;
flat out float emissionScale;
#if BLOCKLIGHT_STYLE >= 1
flat out float lampEmissionScale;
#endif
#if NIGHT_STYLE == 1
flat out float moonDiscScale;   // local adaptation of the eye to the moon disk (1 by day)
#endif
uniform sampler2D colortex3;
#ifdef USE_ROOM_ESTIMATE
// The room estimate of composite_taa (lib/lighting/indoor.glsl), from the last frame.
flat out vec3 roomFirst;     // average first light of the covered surfaces in view (E/pi)
flat out vec3 roomAlbedo;    // their average albedo
flat out float roomWeight;   // weight of the room light (covered share of the view)
flat out float roomness;     // 1 - foliage: a room rather than a dense forest
#endif

void main() {
    gl_Position = ftransform();
#ifdef USE_ROOM_ESTIMATE
    readRoomEstimate(colortex3, roomFirst, roomAlbedo, roomWeight, roomness);
#endif
    // Glowing surfaces follow the eye adaptation only halfway: a lamp must not burn to
    // white because the cave around it is dark, nor look dead in full daylight.
    float exposureNow = texelFetch(colortex3, ivec2(0), 0).a;
    // (Up to 200 outdoors at night with NIGHT_STYLE 1: same validity range as `final`.)
    if (!(exposureNow > 0.01 && exposureNow < 1e4)) exposureNow = 4.0;
    emissionScale = EMISSION_STRENGTH * clamp(sqrt(4.0 / exposureNow), 0.6, 2.0);
#if BLOCKLIGHT_STYLE == 2
    // Light sources (soft style): the same steady on-screen brightness, but a soft one:
    // a white texel lands on the shoulder of the display curve (about 2 by day and 2.2
    // in a cave, scale * exposure), so a flame glows warm and keeps its colours, and the
    // bloom only gives it a small halo instead of a blown-out white blob.
    lampEmissionScale = EMISSION_STRENGTH * 0.5 * pow(exposureNow, -0.95);
#elif BLOCKLIGHT_STYLE == 1
    // Light sources (realistic style): their glowing texels follow the eye adaptation
    // almost fully, so on screen a white texel is about 4.5 by day, 6 in a cave and 8 at
    // night (scale * exposure): a lamp stays a bright, readable object whatever the
    // adaptation, and the tonemap and bloom keep the texture of its darker texels.
    // This is the only scaling of the lamp blocks: the NIGHT_STYLE cap below applies to
    // the other glowing surfaces (emissionScale).
    lampEmissionScale = EMISSION_STRENGTH * 4.5 * pow(exposureNow, -0.85);
#endif
#if NIGHT_STYLE == 1
    // Past the cave cap (outdoors at night) glowing surfaces keep following the eye
    // adaptation halfway: a portal must not flood the rainy night with glare.
    if (exposureNow > 32.0) emissionScale *= sqrt(32.0 / exposureNow);
#endif
    sunDir   = normalize(mat3(gbufferModelViewInverse) * sunPosition);
#if NIGHT_STYLE == 1
    // Looking at the moon, the eye adapts to it locally: its seas show, the disk is not a
    // white blob thousands of times over the white point of the dark-adapted eye. Its
    // brightest part lands just under the top of the display curve.
    moonDiscScale = mix(1.0, min(1.0, 2.2 / (exposureNow * exp2(EXPOSURE_BIAS) * moonDiskPeak())), nightAmount(sunDir.y));
#endif
    moonDir  = normalize(mat3(gbufferModelViewInverse) * moonPosition);
    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightColor = skyConstant(SKYC_LIGHT);
    vec3 ro = atmosphereViewer();
    float mieMul = atmosphereMieMul();
    sunTransmittance = transmittanceToSpace(ro, sunDir, mieMul, 16);
    zenithTransmittance = transmittanceToSpace(ro, vec3(0.0, 1.0, 0.0), mieMul, 16);
}
#endif

#ifdef FSH
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/specular.glsl"
#include "/lib/lighting/blocklight.glsl"
#include "/lib/water/waves.glsl"
#define WETNESS_SHORE_VOXELS
#include "/lib/lighting/wetness.glsl"
#include "/lib/lighting/ssr.glsl"
#include "/lib/clouds/clouds.glsl"
#include "/lib/lighting/path_traced.glsl"
// Screen-space GI (SSGI): defines USE_SSGI.
#include "/lib/lighting/ssgi.glsl"
#if defined USE_INDOOR_SKY && defined USE_INDOOR_ROOF
// 1 under a roof: a block that stops light (leaves excepted) less than 10 blocks straight
// above the point, 0 under the open sky or foliage only. Blended over the four nearest
// columns, so the edge of a roof leaves no line. 0 outside the voxel volume.
float roofCover(vec3 playerPos, vec3 flatNormal) {
    vec3 vp = playerToVoxel(playerPos + flatNormal * 0.5);
    vec2 f = vp.xz - 0.5;
    ivec2 base = ivec2(floor(f));
    vec2 w = f - vec2(base);
    int y0 = int(floor(vp.y));
    if (y0 < 0 || y0 >= VOXEL_SIZE.y || any(lessThan(base, ivec2(0))) || any(greaterThanEqual(base + 1, VOXEL_SIZE.xz))) return 0.0;
    float cover = 0.0;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec3 c = ivec3(base.x + o.x, y0, base.y + o.y);
        float roof = 0.0;
        for (int k = 0; k < 10; ++k) {
            c.y += 1;
            if (c.y >= VOXEL_SIZE.y) break;
            uint v = texelFetch(voxelSampler, c, 0).r;
            if (voxelBlocksRays(v) && int(v & 255u) != MAT_LEAVES) { roof = 1.0; break; }
        }
        cover += roof * (o.x == 1 ? w.x : 1.0 - w.x) * (o.y == 1 ? w.y : 1.0 - w.y);
    }
    return cover;
}
#endif
#ifdef USE_ROOM_ESTIMATE
flat in vec3 roomFirst;
flat in vec3 roomAlbedo;
flat in float roomWeight;
flat in float roomness;
#endif
#if defined SHADOWS && !defined WORLD_NETHER
#define USE_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif
// Sunlight mirrored by the water nearby (WATER_REFLECTED_CAUSTICS): defines USE_REFLECTED_CAUSTICS.
#include "/lib/water/reflected_caustics.glsl"
#if UNDERWATER_STYLE == 1 && defined USE_SHADOWS
// Daylight of submerged surfaces fading with the depth of the water (lib/water/underwater.glsl).
#define USE_UNDERWATER_LIGHT
#include "/lib/water/underwater.glsl"
#endif

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D depthtex0;

flat in vec3 sunDir;
flat in vec3 moonDir;
flat in vec3 lightDir;
flat in vec3 lightColor;
flat in vec3 sunTransmittance;
flat in vec3 zenithTransmittance;
flat in float emissionScale;
#if BLOCKLIGHT_STYLE >= 1
flat in float lampEmissionScale;
#endif
#if NIGHT_STYLE == 1
flat in float moonDiscScale;
#endif

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

vec3 renderSky(vec3 dir, float dither) {
#if defined WORLD_NETHER
    return sampleSkyLut(dir);
#elif defined WORLD_END
    return endSky(dir);
#endif
    vec3 sky = sampleSkyView(dir);
    float horizonFade = smoothstep(-0.02, 0.02, dir.y);
    // Approximate view transmittance from the zenith one (plane-parallel air mass).
    vec3 viewT = pow(zenithTransmittance, vec3(1.0 / max(dir.y, 0.035))) * horizonFade;
    sky *= twilightTint(dir, sunDir);
    sky += sunDisk(dir, sunDir, sunTransmittance * horizonFade);
    sky += sunGlare(dir, sunDir, sunTransmittance * horizonFade) * (1.0 - 0.8 * rainStrength);
#if NIGHT_STYLE == 1
    sky += moonDisk(dir, moonDir, viewT) * moonDiscScale;
#else
    sky += moonDisk(dir, moonDir, viewT);
#endif
    vec3 night = viewT * (1.0 - rainStrength) * smoothstep(0.06, -0.14, sunDir.y);
#if NIGHT_STYLE == 1
    // Glow and aureole of the moon (phase-dependent), finer stars whose blur follows the
    // pixel size. A night without a moon shows the Milky Way; a bright moon washes it out.
    float phaseLight = moonPhaseLight();
    sky += moonGlowNight(dir, moonDir, viewT, phaseLight, wetness, moonDiscScale) * (1.0 - 0.8 * rainStrength);
    float pixelAngle = 2.0 / (viewHeight * gbufferProjection[1][1]);
    sky += starFieldNight(dir, sunDir, pixelAngle) * viewT * (1.0 - rainStrength) * smoothstep(0.1, -0.1, sunDir.y);
    float moonWash = phaseLight * smoothstep(-0.05, 0.3, moonDir.y);
#else
    // Soft halo of the moon in the haze.
    sky += viewT * moonIlluminance * 0.02 * exp((dot(dir, moonDir) - 1.0) * 180.0);
    // Stars come out in the twilight and are gone in daylight.
    sky += starField(dir, sunDir) * viewT * (1.0 - rainStrength) * smoothstep(0.1, -0.1, sunDir.y);
#endif
    if (maxOf(night) > 1e-4) {
#ifdef NIGHT_SKY
        vec3 c = toCelestialFrame(dir, sunDir);
  #if NIGHT_STYLE == 1
        // Milky Way as bright as the dark sky around it (it is unresolved starlight).
        sky += (milkyWay(c) * (0.05 / (1.0 + 6.0 * moonWash)) + planets(c) + airglow(dir) * 0.3 + shootingStars(dir)) * night;
  #else
        sky += (milkyWay(c) + planets(c) + airglow(dir) + shootingStars(dir)) * night;
  #endif
#endif
#if AURORA > 0
        float amount = auroraAmount();
        if (amount > 0.01) sky += aurora(dir, dither) * night * amount;
#endif
    }
    return sky;
}

// Depth-aware upsample of the half-resolution AO (colortex5: r = AO, g = linear depth,
// b = canopy cover). Returns (AO, canopy cover).
vec2 upsampleAo(vec2 fragCoord, float dist) {
#if AO_MODE == 0
    return vec2(1.0, 0.0);
#else
    vec2 p = fragCoord * 0.5 - 0.5;
    ivec2 base = ivec2(floor(p));
    vec2 f = fract(p);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    vec2 sum = vec2(0.0);
    float wsum = 0.0;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i & 1, i >> 1);
        vec3 s = texelFetch(colortex5, clamp(base + o, ivec2(0), maxPx), 0).rgb;
        float wb = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        float wd = exp(-abs(s.y - dist) / (0.02 * dist + 0.05) * 2.0);
        float w = wb * wd + 1e-5;
        sum += s.rb * w;
        wsum += w;
    }
    return sum / wsum;
#endif
}

// Multi-bounce approximation (Jimenez et al. 2016): bright albedos lose less light.
vec3 multiBounceAo(float ao, vec3 albedo) {
    vec3 a = 2.0404 * albedo - 0.3324;
    vec3 b = -4.7951 * albedo + 0.6417;
    vec3 c = 2.7552 * albedo + 0.6903;
    return max(vec3(ao), ((ao * a + b) * ao + c) * ao);
}

#ifdef CONTACT_SHADOWS
// Short screen-space march towards the light. It catches what the shadow map is too
// coarse for: the foot of grass and flowers, ledges, items and entities on the ground.
// Returns the visibility of the light (1 = lit).
float contactShadow(vec3 viewPos, vec3 lightView, float dither) {
    float dist = -viewPos.z;
    if (dist > 96.0) return 1.0;
    const int steps = 8;
    // Longer rays far away so they still cover a few pixels.
    float len = clamp(dist * 0.03, 0.14, 0.9);
    vec3 stepV = lightView * (len / float(steps));
    vec3 p = viewPos + stepV * (0.35 + dither);
    float bias = 0.012 + 0.0025 * dist;
    float thickness = 0.12 + 0.02 * dist;
    for (int i = 0; i < steps; ++i) {
        if (p.z > -near) break;
        vec3 s = viewToScreen(p);
        if (any(lessThan(s.xy, vec2(0.0))) || any(greaterThanEqual(s.xy, vec2(1.0)))) break;
        float d = texelFetch(depthtex0, ivec2(s.xy * viewSize), 0).r;
        if (!isHand(d)) {
            float behind = -p.z - linearDepth(d);
            if (behind > bias && behind < thickness) {
                // Fade with the distance along the ray (soft tip) and far from the camera.
                float along = (float(i) + dither) / float(steps);
                return mix(1.0, smoothstep(0.55, 1.0, along), linearStep(96.0, 64.0, dist));
            }
        }
        p += stepV;
    }
    return 1.0;
}
#endif

#if defined HAND_LIGHT && defined HAND_LIGHT_SHADOWS
// Shadows cast by the light held in hand: a screen-space march from the surface to the
// hand. The light sits beside the eyes, so objects get a thin shadow on their far side,
// like under a real torch. Returns the visibility of the held light.
float handLightShadow(vec3 viewPos, float dither) {
    vec3 lightView = mat3(gbufferModelView) * heldLightPosition(heldBlockLightValue >= heldBlockLightValue2 ? 1.0 : -1.0);
    vec3 toLight = lightView - viewPos;
    float len = length(toLight);
    if (len < 0.6 || len > 14.0) return 1.0;
    const int steps = 10;
    vec3 stepV = toLight * (0.92 / float(steps));
    vec3 p = viewPos + stepV * (0.3 + dither);
    for (int i = 0; i < steps - 1; ++i) {
        if (p.z > -near * 2.0) break;
        vec3 s = viewToScreen(p);
        if (any(lessThan(s.xy, vec2(0.0))) || any(greaterThanEqual(s.xy, vec2(1.0)))) break;
        float d = texelFetch(depthtex0, ivec2(s.xy * viewSize), 0).r;
        if (!isHand(d)) {
            float behind = -p.z - linearDepth(d);
            if (behind > 0.03 - 0.012 * p.z && behind < 1.5) return 0.15;
        }
        p += stepV;
    }
    return 1.0;
}
#endif

#if defined WORLD_OVERWORLD && defined LIGHTNING_FLASH && LIGHTNING_STYLE == 1 && LIGHTNING_DETAIL >= 2
// Shadows of the lightning flash: a screen-space march from the surface towards the
// channel, with growing steps (about 15 blocks in all). Walls, trees and houses then
// cast their shadow away from the bolt. Returns the visibility of the flash.
float lightningShadow(vec3 viewPos, vec3 lightView, float dither) {
    float dist = -viewPos.z;
    const int steps = 12;
    float stepLen = 0.12 + 0.004 * dist;
    vec3 p = viewPos + lightView * (stepLen * (0.5 + dither));
    float bias = 0.02 + 0.003 * dist;
    for (int i = 0; i < steps; ++i) {
        if (p.z > -near) break;
        vec3 s = viewToScreen(p);
        if (any(lessThan(s.xy, vec2(0.0))) || any(greaterThanEqual(s.xy, vec2(1.0)))) break;
        float d = texelFetch(depthtex0, ivec2(s.xy * viewSize), 0).r;
        if (!isHand(d)) {
            float behind = -p.z - linearDepth(d);
            // Thick enough for trunks and walls, not for the whole landscape behind.
            if (behind > bias && behind < 2.5 + 0.03 * dist) return 0.0;
        }
        p += lightView * stepLen;
        stepLen *= 1.35;
    }
    return 1.0;
}
#endif

// True while shading the far terrain of a LOD mod (lib/common/lod.glsl): the buffers
// computed per pixel from the game's depth (path tracing, ray-traced block light,
// contact shadows) hold nothing there.
bool lodSurface = false;

vec3 shadeOpaque(GBuffer g, vec3 playerPos, vec3 viewDirWorld, float ssao, float canopy) {
    vec3 worldPos = playerPos + cameraPosition;
    // Rain: darker, glossier materials and puddles (composite repeats this for reflections).
    Wetness wet = surfaceWetness(worldPos, g.flatNormal, g.lightmap.y, g.id);
    applyWetness(wet, g.porosity, g.albedo, g.smoothness);
    float rainSplash;
    g.normal = wetSurfaceNormal(wet, g.normal, g.flatNormal, worldPos, g.smoothness, rainSplash);
#ifdef USE_UNDERWATER_LIGHT
    // Camera under water, submerged surface: vanilla sky light loses a level per block of
    // water, so a deep floor would get neither the sun (leak guard below) nor the sky. Give
    // the water back to the light level and fade the sky light with the depth instead, red
    // first, as the daylight really does (composite then leaves the colour of this surface
    // alone). Seen from above the water, the classic lighting is kept.
    bool underwaterView = isEyeInWater == 1;
    float waterAbove = !underwaterView || lodSurface || g.id == MAT_HAND ? 0.0 : submergedDepth(playerPos, lightDir);
    if (waterAbove > 0.0) g.lightmap.y = min(g.lightmap.y + waterAbove / 15.0, 1.0);
#endif

    vec3 v = -viewDirWorld;
    vec3 n = g.normal;
    float roughness = roughnessFromSmoothness(g.smoothness);
    bool metal = isMetal(g.f0);
    vec3 f0 = materialF0(g.f0, g.albedo);
    float NoV = max(dot(n, v), 1e-4);
#if AO_MODE > 0
    float vanillaAoWeight = VANILLA_AO * 0.6;
#else
    float vanillaAoWeight = VANILLA_AO;
#endif
    float aoScalar = mix(1.0, g.ao, vanillaAoWeight) * pow(ssao, AO_STRENGTH);
    vec3 aoColor = multiBounceAo(aoScalar, g.albedo);
    float ao = aoScalar;

    if (g.id == MAT_UNLIT) return g.albedo * 0.5;
    // End portal / gateway: a window on space, it takes no light from the world.
    if (g.id == MAT_END_PORTAL) return g.albedo * g.emission * emissionScale * 0.45;

    // Direct light (sun or moon) with soft colored shadows.
    float NoL = dot(n, lightDir);
    float flatNoL = dot(g.flatNormal, lightDir);
    vec3 shadow = vec3(1.0);
    float thickness = 0.0;
#ifdef USE_SHADOWS
    // No sky light at all (caves): the leak guard below would zero the sun anyway,
    // so the whole shadow lookup is skipped.
    if (g.lightmap.y < 0.004) {
        shadow = vec3(0.0);
    } else if (maxOf(lightColor) > 1e-5 && (flatNoL > 0.0 || g.sss > 0.0)) {
        float dither = ignTemporal(gl_FragCoord.xy, frameCounter);
        ShadowSample sh = sampleShadows(playerPos, g.flatNormal, flatNoL, dither);
        shadow = sh.light;
        thickness = sh.thickness;
#ifdef WATER_CAUSTICS
        // Light that went through water is focused by the waves.
  #ifdef USE_UNDERWATER_LIGHT
        // Sharper network of lines, the same as the shafts seen under water
        // (lib/water/underwater.glsl), at the vertical depth of this point.
        if (underwaterView && sh.waterDepth > 0.0 && maxOf(shadow) > 0.004) {
            float d = sh.waterDepth * lightDir.y;
            float c = underwaterCaustics(worldPos, underwaterLightDir(lightDir), d, 0.0, 7);
            shadow *= max(mix(1.0, c, mix(0.4, 1.0, exp(-d / 12.0)) * CAUSTICS_STRENGTH), 0.0);
        } else if (sh.waterDepth > 0.0 && maxOf(shadow) > 0.004) shadow *= waterCaustics(worldPos + lightDir * sh.waterDepth, sh.waterDepth);
  #else
        if (sh.waterDepth > 0.0 && maxOf(shadow) > 0.004) shadow *= waterCaustics(worldPos + lightDir * sh.waterDepth, sh.waterDepth);
  #endif
#endif
#ifdef CONTACT_SHADOWS
        // Plants light up by transmission and the hand has its own depth range: skip both.
        if (g.sss <= 0.0 && g.id != MAT_HAND && !lodSurface && maxOf(shadow) > 0.02) {
            shadow *= contactShadow(playerToView(playerPos), mat3(gbufferModelView) * lightDir, dither);
        }
#endif
    } else if (g.sss <= 0.0) {
        shadow = vec3(0.0);
    }
#else
    // No shadow map: approximate with the sky lightmap.
    shadow = vec3(linearStep(0.6, 0.95, g.lightmap.y));
#endif
#ifdef WORLD_OVERWORLD
    shadow *= cloudShadow(worldPos, lightDir);
#endif
    // Far terrain is beyond the shadow map: its sky light stands in for the shadows.
    if (lodSurface) {
        shadow *= linearStep(0.5, 0.95, g.lightmap.y);
#if defined USE_LOD && defined LOD_SHADOWS
        if (flatNoL > 0.0 && maxOf(shadow) > 0.02 && maxOf(lightColor) > 1e-5) {
            shadow *= lodShadow(playerPos, g.flatNormal, lightDir, ignTemporal(gl_FragCoord.xy, frameCounter));
        }
#endif
    }
    // Light leaking guard: deep inside caves the sun never reaches.
    shadow *= linearStep(0.0, 0.25, g.lightmap.y);
    vec3 direct = lightColor * shadow;

    // Self-shadowing of normal-mapped detail on surfaces facing away from the light.
    float NoLc = saturate(NoL) * step(0.0, flatNoL);
    vec3 diffuse = direct * NoLc;

    // Subsurface scattering (leaves, grass, snow): light transmitted through thin
    // matter, attenuated by the occluder thickness from the shadow map.
    if (g.sss > 0.0) {
#if SHADOW_FILTER == 2 && defined USE_SHADOWS
        // The realistic filter measures the matter crossed right in front of the receiver.
        // A leaf block is mostly air between a few leaves: it lets more light through
        // than a solid slab of the same depth (backlit canopies glow at their edges).
        float density = g.id == MAT_LEAVES ? 1.3 : 2.2;
        float transmit = exp(-thickness * density / g.sss);
#else
        float transmit = exp(-thickness * 2.2 / g.sss);
#endif
        vec3 transmitted = lightColor * transmit;
        float VoL = dot(-v, lightDir);
        float phase = hgPhase(VoL, 0.45) * 4.0 * PI;
#ifdef FOLIAGE_GLOW
        // Leaves and grass against a low sun: the light crossing them comes out
        // stronger and yellow-green (chlorophyll absorbs the blue and the red).
        if (isPlant(g.id)) {
            float low = 1.0 - smoothstep(0.08, 0.5, lightDir.y);
            float against = saturate(VoL * 0.5 + 0.5);
            transmitted *= mix(vec3(1.0), vec3(1.25, 1.1, 0.55), 0.6 * low) * (1.0 + 1.3 * low * against);
        }
#endif
        diffuse += transmitted * g.sss * SSS_STRENGTH * 0.22 * mix(1.0, phase, 0.6) * linearStep(0.0, 0.25, g.lightmap.y);
    }
#ifdef USE_REFLECTED_CAUSTICS
    // Sunlight mirrored by the water nearby, rippling (lib/water/reflected_caustics.glsl).
    if (!lodSurface && g.id != MAT_HAND) {
        float pixelSize = length(playerPos) * 2.0 / (viewSize.y * gbufferProjection[1][1]);
        diffuse += waterReflectedLight(playerPos, g.flatNormal, n, g.lightmap.y, lightDir, lightColor, pixelSize);
    }
#endif
    // Inside a room (lib/lighting/indoor.glsl): under a roof (voxel volume), else covered
    // and near the eye while the eye itself is in a room (not a dense forest).
    float indoor = 0.0;
#ifdef USE_INDOOR_SKY
    float covered = indoorSurface(g.lightmap.y);
    if (covered > 0.0 && !lodSurface) {
  #ifdef USE_INDOOR_ROOF
        indoor = covered * roofCover(playerPos, g.flatNormal);
  #else
        indoor = covered * eyeEnclosure() * roomness * (1.0 - smoothstep(16.0, 32.0, length(playerPos)));
  #endif
    }
#endif
    // Ambient sky light, occluded by the skylight lightmap and AO.
    vec3 skyLight = skyIrradiance(n);
#if defined WORLD_NETHER && NETHER_STYLE == 1
    // Deep Nether: a dimmer ambient (the haze is dark with ash), and the lava ocean
    // lighting the ceilings and the walls from below.
    skyLight = skyLight * 0.7 + netherLavaBounce(n, worldPos.y);
#endif
#ifdef USE_ROOM_LIGHT
    // Indoors the light comes through the openings, near the horizon: sky and sunlit
    // ground outside, whatever way the surface faces.
    skyLight = mix(skyLight, skyConstant(SKYC_SH0), indoor);
#endif
    vec3 ambient = skyLight * skylightFalloff(g.lightmap.y) * aoColor;
#ifdef USE_UNDERWATER_LIGHT
    ambient *= exp(-waterExtinction() * (UNDERWATER_KD * waterAbove));
#endif
    float canopyShade = 1.0;
#if defined CANOPY_SHADE && AO_MODE > 0
    // Foliage and roofs overhead hide most of the sky (see canopyCover in deferred_ao).
    canopyShade = 1.0 - 0.6 * canopy;
#endif
    // Sky light that really reaches a point under a roof.
    float indoorSky = 1.0;
#if defined USE_ROOM_LIGHT
    indoorSky = mix(1.0, indoorSkyDirect(g.lightmap.y), indoor);
#elif defined USE_INDOOR_SKY
    indoorSky = mix(1.0, indoorSkyFalloff(g.lightmap.y), indoor);
#endif
    // Under a roof the canopy estimate and the indoor falloff see the same occluder.
    ambient *= min(canopyShade, indoorSky);
#ifdef USE_SSGI
    // --- SSGI (lib/lighting/ssgi.glsl): the light of the surfaces in view. ---
    // The surfaces it found beyond the reach of the AO hide sky (unless the sky term
    // already assumes less sky than what is left), and in their directions their own
    // light replaces the room light and the sun bounce (ssgiOpen = share left to them).
    vec4 ssgi = vec4(0.0), ssgiSun = vec4(0.0);
    float ssgiOpen = 1.0;
    if (g.id != MAT_HAND && !lodSurface) {
        ssgi = sampleSsgi(gl_FragCoord.xy, -playerToView(playerPos).z, g.flatNormal, ssgiSun);
        float open = max(ao - ssgi.a, 0.0);
        float assumedSky = skylightFalloff(g.lightmap.y) * min(canopyShade, indoorSky) * ao;
        ambient *= min(1.0, open / max(assumedSky, 1e-4));
        ssgiOpen = open / max(ao, 1e-4);
    }
#endif
#ifdef USE_ROOM_LIGHT
    // The room lights itself: its average first light, sent around by the rest of the room.
    vec3 roomLight = roomFirst * roomInterreflection(roomSeenAlbedo(roomAlbedo, g.albedo), roomAlbedo) * roomWeight;
    // Never below the flat share of indoorSkyFalloff: indoors is never darker than without it.
    float flatShare = indoorSkyFalloff(g.lightmap.y) - indoorSkyDirect(g.lightmap.y);
    roomLight = roomLightAtLeast(roomLight, skyLight * (skylightFalloff(g.lightmap.y) * flatShare));
  #if CAVE_STYLE == 1
    // Dark caves: no daylight at all where the sky light is 0 (a sealed cave).
    roomLight *= linearStep(0.0, 2.0 / 15.0, g.lightmap.y);
  #endif
  #ifdef USE_SSGI
    roomLight *= ssgiOpen;
  #endif
    ambient += roomLight * indoor * aoColor;
#endif
    // Block light: vanilla intensity, floodfill color and direction, flame flicker,
    // plus the light held in hand.
    vec3 blockLight = blockLighting(g.lightmap.x, playerPos, g.flatNormal, n);
#ifdef BLOCK_SHADOWS_FILTER
    // Shadows of the block light, light variant (BLOCKLIGHT_SHADOWS, lib/lighting/block_shadows.glsl).
    if (g.id != MAT_HAND && !lodSurface && maxOf(blockLight) > 1e-5) {
        blockLight *= sampleBlockShadowLite(gl_FragCoord.xy, -playerToView(playerPos).z, g.flatNormal, playerPos);
    }
#endif
#ifdef USE_PATH_TRACING
    // Path-traced sky light and bounce light: the rays already found the large-scale
    // occlusion, AO only adds the small contact shadows.
    if (g.id != MAT_HAND && !lodSurface) {
  #ifdef USE_RT_BLOCKLIGHT_SHADOW
        // Ray-traced shadows of the block light (RT_BLOCKLIGHT), filtered in the same
        // pass over the half-resolution texels.
        float blockShadow;
        vec4 pt = samplePathTracedBlock(gl_FragCoord.xy, -playerToView(playerPos).z, g.flatNormal, maxOf(blockLight) > 1e-5, blockShadow);
        blockLight *= blockShadow;
  #else
        vec4 pt = samplePathTraced(gl_FragCoord.xy, -playerToView(playerPos).z, g.flatNormal);
  #endif
        float fineAo = mix(1.0, g.ao, vanillaAoWeight * 0.5) * pow(ssao, AO_STRENGTH * 0.5);
        ambient = mix(ambient, pt.rgb * multiBounceAo(fineAo, g.albedo), pt.a);
    }
#elif defined USE_SSGI
    if (g.id != MAT_HAND && !lodSurface) {
  #ifdef USE_SUN_BOUNCE
        // The sun bounce keeps the first bounce of the sunlight (the SSGI leaves it out);
        // its later bounces only for the directions the SSGI found nothing in.
        float fineAo = mix(1.0, g.ao, vanillaAoWeight * 0.5) * pow(ssao, AO_STRENGTH * 0.5);
        float laterBounces = SUN_BOUNCE_MULTI;
    #ifdef USE_ROOM_LIGHT
        laterBounces = mix(SUN_BOUNCE_MULTI, 1.0, indoor * roomWeight);
    #endif
        laterBounces = 1.0 + (laterBounces - 1.0) * ssgiOpen;
        ambient += ssgiSun.rgb * (ssgiSun.a * laterBounces) * multiBounceAo(fineAo, g.albedo);
  #endif
        ambient += ssgi.rgb * SSGI_STRENGTH;
    }
#elif defined USE_SUN_BOUNCE
    // Sunlight sent back by sunlit surfaces under cover (window patches, cave mouths),
    // added to the sky light. A broad light: only the small contact shadows of the AO.
    if (g.id != MAT_HAND && !lodSurface) {
        vec4 bounce = samplePathTraced(gl_FragCoord.xy, -playerToView(playerPos).z, g.flatNormal);
        float fineAo = mix(1.0, g.ao, vanillaAoWeight * 0.5) * pow(ssao, AO_STRENGTH * 0.5);
        float laterBounces = SUN_BOUNCE_MULTI;
  #ifdef USE_ROOM_LIGHT
        // In a room the room light sends the later bounces around.
        laterBounces = mix(SUN_BOUNCE_MULTI, 1.0, indoor * roomWeight);
  #endif
        ambient += bounce.rgb * (bounce.a * laterBounces) * multiBounceAo(fineAo, g.albedo);
    }
#endif
    diffuse += ambient;
#ifdef HAND_LIGHT
    vec3 held = handLighting(playerPos, n);
  #ifdef HAND_LIGHT_SHADOWS
    if (maxOf(held) > 1e-4 && g.id != MAT_HAND) {
        held *= handLightShadow(playerToView(playerPos), ignTemporal(gl_FragCoord.xy + 31.0, frameCounter));
    }
  #endif
    blockLight += held;
#endif
    blockLight *= aoColor;
#if NETHER_STYLE == 1
    // Lava (lib/misc/lava_surface.glsl) shines by its own heat: the light of the lava
    // around adds little to it (it would only redden the molten parts), a little to the crust.
    if (g.id == MAT_LAVA_LIGHT) blockLight *= 0.25;
#endif
    diffuse += blockLight;
    // Cave floor light; under the open night sky the sky is the ambient (NIGHT_STYLE 1).
    vec3 minLight = minimumLightSky(g.lightmap.y, nightAmount(sunDir.y));
    diffuse += minLight * aoColor;
#if defined WORLD_OVERWORLD && defined LIGHTNING_FLASH && LIGHTNING_STYLE == 1
    // The flash, from the channel (lib/atmosphere/lightning.glsl): direct light from the
    // bolt's side, shadowed away from it, plus the glow of the cloud deck it lights. Under
    // a roof only what comes in by the openings (sky light).
    vec3 boltDir = vec3(0.0, 1.0, 0.0);
    vec3 boltDirect = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float open = skylightFalloff(g.lightmap.y);
        if (open > 0.0) {
            vec3 flash = lightningSurfaceLight(playerPos, n, boltDir, boltDirect);
  #if LIGHTNING_DETAIL >= 2
            if (maxOf(boltDirect) > 1e-4 && g.id != MAT_HAND && !lodSurface) {
                float lit = lightningShadow(playerToView(playerPos), mat3(gbufferModelView) * boltDir,
                                            ignTemporal(gl_FragCoord.xy + 17.0, frameCounter));
                flash -= boltDirect * (1.0 - lit);
                boltDirect *= lit;
            }
  #endif
            diffuse += flash * (open * aoColor);
            boltDirect *= open;
        }
    }
#elif defined WORLD_OVERWORLD && defined LIGHTNING_FLASH
    {
        // The light comes from the channel, high above the point struck: faces turned
        // to it are lit hard, the others only by what the clouds and the rain send back.
        vec3 toBolt = normalize(lightningBoltPosition.xyz + vec3(0.0, 50.0, 0.0) - playerPos);
        float facing = 0.3 + 0.9 * saturate(dot(g.normal, toBolt));
        diffuse += LIGHTNING_COLOR * lightningFlash(playerPos) * 0.02 * facing * skylightFalloff(g.lightmap.y) * aoColor;
    }
#endif

    vec2 envBrdf = envBrdfApprox(NoV, roughness);
    vec3 specAlbedo = (f0 * envBrdf.x + envBrdf.y) * specularTint(NoV, g.f0, g.albedo);
    vec3 color = metal ? vec3(0.0) : g.albedo * diffuse * (1.0 - specAlbedo);

    // Specular highlight from the sun/moon (lib/lighting/specular.glsl).
    color += direct * sunSpecular(n, v, lightDir, roughness, f0, g.f0, g.albedo,
                                  maxOf(direct) > 0.0 ? specularAaAlpha2(colortex2, roughness) : 0.0);
#if defined WORLD_OVERWORLD && defined LIGHTNING_FLASH && LIGHTNING_STYLE == 1
    // The flash glints on wet ground and shiny blocks (the channel is long: a wider lobe).
    if (maxOf(boltDirect) > 0.0) {
        float boltNoL = saturate(dot(n, boltDir) * 0.9 + 0.1);
        color += boltDirect / boltNoL * specularGGX(n, v, boltDir, sqrt(roughness * roughness + 0.01), f0);
    }
#endif
#ifdef SNOW_SPARKLE
    // Snow crystals: each tiny facet faces its own way; the few that mirror the sun
    // towards the eye flash, and others take over as the view moves.
    if (g.id == MAT_SNOW && maxOf(direct) > 1e-4) {
        float fade = 1.0 - smoothstep(10.0, 36.0, length(playerPos));
        if (fade > 0.0) {
            vec3 h = hash33(uvec3(ivec3(floor(worldPos * 40.0)) & 8191));
            vec3 facet = normalize(g.flatNormal + (h - 0.5) * 1.7);
            float aligned = dot(facet, normalize(lightDir + v));
            color += direct * (smoothstep(0.988, 0.998, aligned) * fade * 5.0 * step(0.0, flatNoL));
        }
    }
#endif

    // Sky reflection (no SSR yet), occluded by the skylight and the AO (specular.glsl).
    vec3 r = reflect(-v, n);
    r.y = abs(r.y) * 0.5 + r.y * 0.5; // avoid sampling the dark ground for grazing reflections
    vec3 envSky = mix(sampleSkyView(r), skyIrradiance(r), sqrt(roughness));
    // Smooth surfaces get screen-space reflections in composite instead.
    float ssrShare = ssrCoverage(roughness, metal, g.id, wet.puddle);
    // indoorSky dims the sky seen in the reflection under a roof (INDOOR_SKY); the fill
    // from the room uses `ambient`, which already carries it (and the room light).
    color += envSpecular(envSky * indoorSky, specAlbedo, g.lightmap.y, ao, n, g.flatNormal, v, roughness, ambient) * (1.0 - ssrShare);
    // Nearby block lights seen in glossy surfaces (keeps metals readable in caves).
    color += (blockLight + minLight * ao) * specAlbedo;

#if defined RAIN_SPLASHES && RAIN_STYLE == 0
    // Spray of the rain drops bursting on the ground: a faint matte haze, never a white
    // mark (the wave they push in the water film does most of the work). RAIN_STYLE 1
    // has none: the drops land on the ground as on the water (craters, droplets).
    color += vec3(0.25) * diffuse * rainSplash;
#endif

    // Emission.
#if BLOCKLIGHT_STYLE == 2
    if (isLampEmitter(g.id) || g.id == MAT_FURNACE_LIT) {
        // Soft style: the glowing texels keep the colour of the texture (only a touch
        // whiter at the very core), the whole flame glows (linear in the emission, not
        // only its core); the furnace mouth glows like an ember bed, dimmer than a flame.
        vec3 glow = mix(g.albedo, vec3(maxOf(g.albedo)), 0.1 * g.emission * g.emission);
        color += glow * g.emission * (lampEmissionScale * (g.id == MAT_FURNACE_LIT ? 0.5 : 1.0));
    } else
#elif BLOCKLIGHT_STYLE == 1
    if (isLampEmitter(g.id)) {
        // The brightest texels of a light source (the core of a flame, the crystals of a
        // glowstone) turn white-hot; the others keep the color of the texture.
        // Square curve: the dim texels still glow a little in their own color, so the
        // block reads as a source and not as a lit block.
        float hot = g.emission * g.emission;
        vec3 glow = mix(g.albedo, vec3(maxOf(g.albedo)), 0.25 * hot);
        color += glow * hot * lampEmissionScale;
    } else
#endif
#if NETHER_STYLE == 1
    // Lava (lib/misc/lava_surface.glsl): far brighter than the rocks it lights; its
    // emission curve keeps the red parts dim, so only its hot veins burn. The far lava
    // of a LOD mod keeps the vanilla texture and its own emission (about the same mean).
    if (g.id == MAT_LAVA_LIGHT && !lodSurface) color += g.albedo * g.emission * (emissionScale * 3.0);
    else
#endif
    color += g.albedo * g.emission * emissionScale;
    return color;
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec2 uv = gl_FragCoord.xy / viewSize;
    float depth = texelFetch(depthtex0, px, 0).r;
    vec3 viewPos = screenToView(uv, depth);
    vec3 playerPos = viewToPlayer(viewPos);
    vec3 dir = normalize(mat3(gbufferModelViewInverse) * viewPos);

    GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
#ifdef USE_LOD
    // Nothing drawn by the game here: maybe the far terrain of a LOD mod.
    if (depth >= 1.0 && g.id != 0) {
        float lodDepth = lodDepthDeferred(uv);
        if (lodDepth < 1.0) {
            lodSurface = true;
            playerPos = lodScreenToPlayer(uv, lodDepth);
  #if defined VOXY && !defined DISTANT_HORIZONS
            // Voxy draws its translucent LODs right after its opaque ones, before this
            // pass: under far water or glass the g-buffer already holds that surface and
            // the ground behind it is gone. A plain bed stands in for it (the composite
            // pass lays the water or the glass over the result).
            if (g.id >= MAT_WATER && g.id <= MAT_TINTED_GLASS) {
                g.albedo = vec3(0.16, 0.14, 0.11);
                g.id = MAT_DEFAULT;
                g.normal = g.flatNormal = vec3(0.0, 1.0, 0.0);
                g.ao = 1.0;
                g.smoothness = 0.1; g.f0 = 0.04; g.emission = 0.0; g.sss = 0.0; g.porosity = 0.0;
            }
  #endif
        }
    }
#endif
    vec3 color;
    if (g.id == 0 || (depth >= 1.0 && !lodSurface)) {
        color = renderSky(dir, ignTemporal(gl_FragCoord.xy, frameCounter));
    } else {
        vec2 ao = isHand(depth) || lodSurface ? vec2(1.0, 0.0) : upsampleAo(gl_FragCoord.xy, linearDepth(depth));
        color = shadeOpaque(g, playerPos, dir, ao.x, ao.y);
    }
#ifndef DEBUG_VIEW
    if (any(isnan(color)) || any(isinf(color))) color = vec3(0.0);
    color = min(color, vec3(1e4));
#endif
    outColor = vec4(max(color, 0.0), 1.0);
}
#endif
