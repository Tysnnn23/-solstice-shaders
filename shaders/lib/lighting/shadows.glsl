// Shadow map lookups: PCF, PCSS or realistic PCSS (planar receiver, sun-sized penumbrae),
// colored shadows through glass and water, and the blocker distance used for subsurface
// scattering.
// Requires: uniforms.glsl, math.glsl, color.glsl, shadow_space.glsl.
#ifndef SOLSTICE_SHADOWS
#define SOLSTICE_SHADOWS

#include "/lib/water/water_optics.glsl"

uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
#ifdef IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS
uniform sampler2DShadow shadowtex0HW;
uniform sampler2DShadow shadowtex1HW;
#endif

// Tangent of the apparent sun radius used for penumbrae. The real sun is ~0.0047;
// slightly wider reads better at Minecraft scales. The End light is diffuse: wide penumbrae.
#ifdef WORLD_END
const float SUN_PENUMBRA = 0.05;
#else
const float SUN_PENUMBRA = 0.018;
#endif

// Bilinear depth comparison (1 = lit).
float compareOpaque(vec3 c) {
#ifdef IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS
    return texture(shadowtex1HW, c);
#else
    vec2 res = vec2(shadowMapResolution);
    vec2 t = c.xy * res - 0.5;
    vec2 f = fract(t);
    vec4 d = textureGather(shadowtex1, (floor(t) + 1.0) / res, 0);
    vec4 s = step(vec4(c.z), d);
    return mix(mix(s.w, s.z, f.x), mix(s.x, s.y, f.x), f.y);
#endif
}
float compareAll(vec3 c) {
#ifdef IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS
    return texture(shadowtex0HW, c);
#else
    vec2 res = vec2(shadowMapResolution);
    vec2 t = c.xy * res - 0.5;
    vec2 f = fract(t);
    vec4 d = textureGather(shadowtex0, (floor(t) + 1.0) / res, 0);
    vec4 s = step(vec4(c.z), d);
    return mix(mix(s.w, s.z, f.x), mix(s.x, s.y, f.x), f.y);
#endif
}

// Shadow-map depth difference (0..1 units) -> blocks along the light direction.
float shadowDepthToBlocks(float d) {
    return d * 2.0 / (SHADOW_DEPTH_SCALE * abs(shadowProjection[2][2]));
}

vec2 vogelDisk(int i, int n, float phi) {
    float r = sqrt((float(i) + 0.5) / float(n));
    float theta = float(i) * 2.39996323 + phi;
    return r * vec2(cos(theta), sin(theta));
}

struct ShadowSample {
    vec3 light;       // colored visibility of the light source
    float thickness;  // blocks of opaque matter between the light and the receiver (for SSS)
    float waterDepth; // blocks of water crossed by the light (< 0: none), for caustics
};

#if SHADOW_FILTER == 2
// ---------------------------------------------------------------------------------------
// Realistic contact-hardening shadows (PCSS with a planar receiver).
// Every tap is placed in the undistorted shadow-view plane (in blocks), its expected depth
// comes from the plane of the receiver, then it is distorted into the map. So:
//  - no self-shadowing of tilted receivers whatever the kernel size (no acne), and a bias
//    of one texel along the normal is enough (no peter-panning, no leaks under thin walls);
//  - penumbrae have the same width in blocks in every direction and everywhere in the map
//    (the radial distortion stretches the map unevenly, the taps follow it);
//  - the penumbra is the image of the sun disk: radius = blocker distance * tan(radius).
// The light source is the sun disk (angular radius 0.27 deg, tan 0.00465) plus its
// aureole: the haze scatters a little of the sunlight forward into a bright glow a few
// disk radii wide. So a quarter of the filter taps spread from 1 to 4 disk radii, with a
// density falling outwards: shadow edges get a sharp core with a soft fringe, as in real
// photos. Clouds spread the light further when it rains. The End light is a diffuse glow.
#ifdef WORLD_END
const float SUN_TAN_R = 0.015;
#else
const float SUN_TAN_R = 0.00465;
#endif
const float SUN_AUREOLE = 4.0; // outer radius of the aureole taps, in disk radii
// Occluders farther than this along the light get the same (widest) penumbra: it bounds
// the blocker search to a small disk, dense enough to catch thin casters.
const float SHADOW_SEARCH_DIST = 32.0;

// Tap i of n over the sun disk + aureole (unit = disk radius), rotated by phi.
vec2 sunDiskTap(int i, int n, float phi) {
    float u = (float(i) + 0.5) / float(n);
    float t = (u - 0.75) * 4.0;
    float r = u < 0.75 ? sqrt(u / 0.75) : 1.0 + (SUN_AUREOLE - 1.0) * t * t;
    float theta = float(i) * 2.39996323 + phi;
    return r * vec2(cos(theta), sin(theta));
}

struct ShadowFrame {
    vec2 clipXY;       // receiver in undistorted shadow clip space
    vec2 blocksToClip; // shadow-view blocks -> clip
    float z0;          // receiver depth in shadow map units (biased)
    vec2 dz;           // depth change per block along the receiver plane
    float cone;        // depth bias per block of tap offset (see shadowTap)
};

// Distorted shadow uv + expected receiver depth for an offset o (blocks) in the plane.
// A tap o blocks to the side only counts casters farther than SHADOW_CONE * |o| along the
// light: the light reaching the receiver is a narrow cone, so a caster that close could
// not shade it from there. It removes the false contact lines where the plane of a
// receiver, extended under a wall facing the sun, passes behind that wall.
const float SHADOW_CONE = 2.0;
vec3 shadowTap(ShadowFrame F, vec2 o) {
    vec2 c = F.clipXY + o * F.blocksToClip;
    return vec3(c / shadowDistortFactor(c) * 0.5 + 0.5, F.z0 + dot(F.dz, o) - F.cone * length(o));
}

// playerPos: receiver in player space, n: geometric normal (world), NoL: dot(n, light),
// dither: per-pixel noise in [0,1).
ShadowSample sampleShadows(vec3 playerPos, vec3 n, float NoL, float dither) {
    ShadowSample result = ShadowSample(vec3(1.0), 0.0, -1.0);
    vec3 clip0 = projectOrtho(shadowProjection, transformPoint(shadowModelView, playerPos));
    float texelWorld = shadowTexelWorld(clip0.xy);
    // Two-sided receivers (plants, SSS lit from behind): the plane faces the light.
    vec3 nf = n * sign(NoL + 1e-4);
    // One texel along the normal: with the planar receiver this is the whole bias (it
    // becomes texel / NoL along the light, slope-scaled for free).
    vec3 sv = transformPoint(shadowModelView, playerPos + nf * texelWorld);
    vec3 clip = projectOrtho(shadowProjection, sv);
    float edge = max(abs(clip.x), abs(clip.y));
    if (edge >= 1.0) return result;
    float fade = linearStep(0.85, 1.0, edge);

    ShadowFrame F;
    F.clipXY = clip.xy;
    F.blocksToClip = vec2(shadowProjection[0][0], shadowProjection[1][1]);
    // coord.z = 0.5 * DEPTH_SCALE * clip.z + 0.5 and clip.z = P22 * z + P32 (z: shadow view).
    float zToCoord = 0.5 * SHADOW_DEPTH_SCALE * shadowProjection[2][2];
    F.z0 = 0.5 * SHADOW_DEPTH_SCALE * clip.z + 0.5 - 1e-6;
    vec3 ns = mat3(shadowModelView) * nf;
    // Grazing receivers: clamp the slope (their diffuse light is ~0 anyway).
    F.dz = -ns.xy / max(ns.z, 0.03) * zToCoord;
    F.cone = SHADOW_CONE * abs(zToCoord);

    float phi = dither * TAU;
    float blocksPerDepth = 2.0 / (SHADOW_DEPTH_SCALE * abs(shadowProjection[2][2]));
    float tanR = SUN_TAN_R * SHADOW_SOFTNESS * (1.0 + 2.0 * rainStrength);

    // --- blocker search, only as wide as the widest penumbra allowed ---
    // Below one texel the map cannot resolve the edge: that is the narrowest filter.
    float minRadius = texelWorld * 0.9;
    float searchRadius = tanR * SUN_AUREOLE * SHADOW_SEARCH_DIST + minRadius;
    float blockerSum = 0.0, blockerCount = 0.0;
    float opaqueSum = 0.0, opaqueCount = 0.0;
    // The first tap is the receiver itself: a thin caster (fence rail, grass blade) whose
    // shadow falls between the disk taps is still found when the pixel lies in it.
    const int searchSamples = 8;
    for (int i = 0; i < searchSamples; ++i) {
        vec2 o = i == 0 ? vec2(0.0) : vogelDisk(i - 1, searchSamples - 1, phi) * searchRadius;
        vec3 c = shadowTap(F, o);
        float d1 = textureLod(shadowtex1, c.xy, 0.0).r;
        if (d1 < c.z) { opaqueSum += c.z - d1; opaqueCount += 1.0; }
#ifdef COLORED_SHADOWS
        float d0 = textureLod(shadowtex0, c.xy, 0.0).r;
        if (d0 < c.z) { blockerSum += c.z - d0; blockerCount += 1.0; }
#endif
    }
#ifndef COLORED_SHADOWS
    blockerSum = opaqueSum; blockerCount = opaqueCount;
#endif
    // Opaque matter between the light and the receiver, for subsurface scattering.
    if (opaqueCount > 0.0) result.thickness = opaqueSum / opaqueCount * blocksPerDepth;

    float lit = 1.0, litAll = 1.0;
    if (blockerCount > 0.0) {
        float blockerDist = blockerSum / blockerCount * blocksPerDepth;
        float radius = clamp(blockerDist * tanR, minRadius, searchRadius / SUN_AUREOLE);
        // Every search tap behind an opaque caster: deep shade, but leaf holes and gaps
        // between the taps can still let the sun through, so filter with fewer taps
        // rather than returning 0 (that would erase the light spots under the trees).
        int taps = opaqueCount == float(searchSamples) ? max(SHADOW_SAMPLES / 2, 4) : SHADOW_SAMPLES;
        float rot = phi + 1.3;
        lit = 0.0; litAll = 0.0;
        for (int i = 0; i < taps; ++i) {
            vec3 c = shadowTap(F, sunDiskTap(i, taps, rot) * radius);
            float o = compareOpaque(c);
            lit += o;
#ifdef COLORED_SHADOWS
            // shadowtex0 is never deeper than shadowtex1: behind an opaque caster the
            // translucent lookup is 0 too (skipped, same sum).
            if (o > 0.0) litAll += compareAll(c);
#endif
        }
        lit /= float(taps);
#ifdef COLORED_SHADOWS
        litAll /= float(taps);
#else
        litAll = lit;
#endif
    }

    vec3 light = vec3(litAll);
#ifdef COLORED_SHADOWS
    float translucentShadowed = max(lit - litAll, 0.0);
    if (translucentShadowed > 1e-3) {
        vec3 c = shadowTap(F, vec2(0.0));
        vec4 tint = textureLod(shadowcolor0, c.xy, 0.0);
        vec3 transmit = tint.rgb;
        if (tint.a < 0.5) {
            // Water: Beer-Lambert absorption over the depth below the surface.
            float surface = textureLod(shadowtex0, c.xy, 0.0).r;
            float depthBelow = shadowDepthToBlocks(max(c.z - surface, 0.0));
            transmit = exp(-waterExtinction() * depthBelow);
            result.waterDepth = depthBelow;
        }
        light += translucentShadowed * transmit;
    }
#endif
    result.light = mix(light, vec3(1.0), fade);
    return result;
}

#else
// playerPos: receiver in player space, n: geometric normal (world), NoL: dot(n, light),
// dither: per-pixel noise in [0,1).
ShadowSample sampleShadows(vec3 playerPos, vec3 n, float NoL, float dither) {
    ShadowSample result = ShadowSample(vec3(1.0), 0.0, -1.0);

    vec3 shadowView = transformPoint(shadowModelView, playerPos);
    vec3 clip0 = projectOrtho(shadowProjection, shadowView);
    float texelWorld = shadowTexelWorld(clip0.xy);

    // Normal offset grows at grazing angles; plants (two-sided) push towards the light.
    float sinL = sqrt(saturate(1.0 - NoL * NoL));
    vec3 offset = n * (texelWorld * (0.6 + 1.6 * sinL)) * sign(NoL + 1e-4);
    shadowView = transformPoint(shadowModelView, playerPos + offset);
    vec3 clip = projectOrtho(shadowProjection, shadowView);

    // Fade out at the edge of the shadow distance.
    float edge = max(abs(clip.x), abs(clip.y));
    if (edge >= 1.0) return result;
    float fade = linearStep(0.85, 1.0, edge);

    vec3 dc = distortShadowClip(clip);
    vec3 coord = dc * 0.5 + 0.5;
    coord.z -= 2e-5;

    // Scale from world blocks to shadow uv at this position (radial derivative).
    float f = shadowDistortFactor(clip.xy);
    float uvPerBlock = 0.5 / shadowDistance * (1.0 - SHADOW_DISTORT) / (f * f);
    float texelUv = 1.0 / float(shadowMapResolution);
    float phi = dither * TAU;

    // --- blocker search (average depth of occluders in a disk) ---
    float searchRadius = max(uvPerBlock * 2.5 * SHADOW_SOFTNESS, 3.0 * texelUv);
    float blockerSum = 0.0, blockerCount = 0.0;
    const int searchSamples = 6;
    for (int i = 0; i < searchSamples; ++i) {
        vec2 o = vogelDisk(i, searchSamples, phi) * searchRadius;
        float d = textureLod(shadowtex1, coord.xy + o, 0.0).r;
        if (d < coord.z) { blockerSum += d; blockerCount += 1.0; }
    }
    if (blockerCount > 0.0) {
        float blockerDepth = blockerSum / blockerCount;
        result.thickness = shadowDepthToBlocks(coord.z - blockerDepth);
    }

    // --- filter ---
    float radius = 1.2 * texelUv;
#if SHADOW_FILTER == 1
    if (blockerCount > 0.0) {
        float penumbraBlocks = result.thickness * SUN_PENUMBRA * SHADOW_SOFTNESS;
        radius = clamp(penumbraBlocks * uvPerBlock, 1.2 * texelUv, searchRadius);
    }
#else
    radius = max(1.5 * texelUv, 0.06 * SHADOW_SOFTNESS * uvPerBlock);
#endif

    // Fully lit and no blocker nearby: skip filtering (big win in open terrain).
    float lit = 0.0, litAll = 0.0;
    if (blockerCount == 0.0) {
        lit = 1.0;
#ifdef COLORED_SHADOWS
        litAll = compareAll(coord);
#else
        litAll = 1.0;
#endif
    } else if (blockerCount == float(searchSamples) && compareOpaque(coord) <= 0.0) {
        // Every search tap and the receiver itself are behind an opaque occluder: deep
        // in shadow, the filter would return 0 as well (big win under trees and in the
        // shade of buildings). The receiver tap matters: the search disk is a few blocks
        // wide, so a patch of sun smaller than it (a window on a floor) can have all
        // its search taps in the shade around it.
        lit = 0.0;
        litAll = 0.0;
    } else {
        for (int i = 0; i < SHADOW_SAMPLES; ++i) {
            vec3 c = vec3(coord.xy + vogelDisk(i, SHADOW_SAMPLES, phi) * radius, coord.z);
            float o = compareOpaque(c);
            lit += o;
#ifdef COLORED_SHADOWS
            // Behind an opaque caster the translucent lookup is 0 too (see above).
            if (o > 0.0) litAll += compareAll(c);
#endif
        }
        lit /= float(SHADOW_SAMPLES);
#ifdef COLORED_SHADOWS
        litAll /= float(SHADOW_SAMPLES);
#else
        litAll = lit;
#endif
    }

    vec3 light = vec3(litAll);
#ifdef COLORED_SHADOWS
    float translucentShadowed = max(lit - litAll, 0.0);
    if (translucentShadowed > 1e-3) {
        vec4 tint = textureLod(shadowcolor0, coord.xy, 0.0);
        vec3 transmit = tint.rgb;
        if (tint.a < 0.5) {
            // Water: Beer-Lambert absorption over the depth below the surface.
            float surface = textureLod(shadowtex0, coord.xy, 0.0).r;
            float depthBelow = shadowDepthToBlocks(max(coord.z - surface, 0.0));
            transmit = exp(-waterExtinction() * depthBelow);
            result.waterDepth = depthBelow;
        }
        light += translucentShadowed * transmit;
    }
#endif
    result.light = mix(light, vec3(1.0), fade);
    return result;
}

#endif

// Single bilinear lookup of the opaque shadow (water surfaces, cheap passes). 1 = lit.
float shadowSimple(vec3 playerPos) {
    vec3 clip = projectOrtho(shadowProjection, transformPoint(shadowModelView, playerPos));
    if (max(abs(clip.x), abs(clip.y)) >= 1.0) return 1.0;
    vec3 coord = distortShadowClip(clip) * 0.5 + 0.5;
    coord.z -= 1e-4;
    return compareOpaque(coord);
}

// Colored sun visibility at a single point, no filtering (volumetric light: one tap per
// step). Opaque casters first (shadowtex1), then the translucent caster closest to the
// light (shadowtex0 + shadowcolor0): stained glass tints, tinted glass blocks, water
// absorbs over the depth below its surface when waterAbsorbs is set (the camera is in
// the air) and is left to the caller otherwise (the camera is in that water).
// coord: distorted shadow uv + biased depth. Same tint rules as sampleShadows().
vec3 shadowColoredPoint(vec3 coord, bool waterAbsorbs) {
    float lit = compareOpaque(coord);
#ifdef COLORED_SHADOWS
    if (lit > 0.0) {
        float litAll = compareAll(coord);
        float covered = lit - litAll;
        if (covered > 1e-3) {
            vec4 tint = textureLod(shadowcolor0, coord.xy, 0.0);
            vec3 transmit = tint.rgb;
            if (tint.a < 0.5) {
                transmit = vec3(1.0);
                if (waterAbsorbs) {
                    float surface = textureLod(shadowtex0, coord.xy, 0.0).r;
                    transmit = exp(-waterExtinction() * shadowDepthToBlocks(max(coord.z - surface, 0.0)));
                }
            }
            return vec3(litAll) + covered * transmit;
        }
    }
#endif
    return vec3(lit);
}

#endif
