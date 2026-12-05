// Shadow map lookups: PCF or PCSS (contact-hardening), colored shadows through
// glass and water, and the blocker distance used for subsurface scattering.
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
    } else if (blockerCount == float(searchSamples)) {
        // Every search tap is behind an opaque occluder: deep in shadow, the filter
        // would return 0 as well (big win under trees and in the shade of buildings).
        lit = 0.0;
        litAll = 0.0;
    } else {
        for (int i = 0; i < SHADOW_SAMPLES; ++i) {
            vec3 c = vec3(coord.xy + vogelDisk(i, SHADOW_SAMPLES, phi) * radius, coord.z);
            lit += compareOpaque(c);
#ifdef COLORED_SHADOWS
            litAll += compareAll(c);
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
