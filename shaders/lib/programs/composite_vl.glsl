// Volumetric media, half resolution. Runs as `composite` with `scale.composite = 0.5`.
//  - Overworld: god rays, raymarched in shadow space so leaves and branches carve them.
//  - Nether: no sun, no shadow map. Biome-tinted haze and drifting smoke, lit by the
//    dimension ambient, the lava ocean below and the block lights around (floodfill).
//  - End: violet haze in layers, rays of the cold End light through the shadow map,
//    End flashes, block lights (portals, end rods).
// Output colortex5 (bottom-left quarter): rgb = in-scattered radiance, a = transmittance.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/space.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/atmosphere/volumetrics.glsl"
#include "/lib/atmosphere/dimension_fog.glsl"
#ifndef WORLD_NETHER
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif
#include "/lib/clouds/clouds.glsl"
#include "/lib/lighting/flood.glsl"
#if defined UNDERWATER_RAYS && UNDERWATER_STYLE == 1 && !defined WORLD_NETHER
// Deep underwater look: shafts along the refracted sun (lib/water/underwater.glsl).
#define USE_SHADOWS
#define USE_UNDERWATER
#include "/lib/water/underwater.glsl"
#endif
#if defined INDOOR_SHAFTS && defined WORLD_OVERWORLD
// Dust in the air of a room by day (lib/lighting/indoor.glsl): denser than the haze
// outside, near the eye only, so the landscape seen through a window keeps its own air.
#define USE_INDOOR_DUST
#include "/lib/lighting/indoor.glsl"
  #ifdef INDOOR_BEAMS
  // Brighter beams, forward-scattering dust, steps gathered in the room.
  #define USE_INDOOR_BEAMS
  #endif
  #if defined REFLECTED_SUNBEAMS && defined SHADOWS
  // Second beam and patch of light mirrored by a glossy floor (lib/lighting/mirror_sun.glsl).
  #define USE_MIRROR_BEAMS
  #endif
#endif

#ifdef USE_MIRROR_BEAMS
uniform sampler2D depthtex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
#include "/lib/common/encoding.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/gbuffer.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/material.glsl"
#include "/lib/lighting/mirror_sun.glsl"
#endif

#if defined USE_FLOOD && defined FOG_BLOCKLIGHT
#define FOG_FLOOD
// In-scattered radiance of a level-15 source one block away (the halo of a torch).
const float FOG_FLOOD_GAIN = 0.3;
  #if defined VL_LAMP_HALOS && defined WORLD_OVERWORLD
  // Halos of the lamps in rain, fog and humid air (haloSigma).
  #define USE_VL_HALOS
  #endif
#endif

#ifdef VSH
flat out vec3 lightDir;
flat out vec3 lightColor;
flat out vec3 ambientRadiance;
flat out float mist;
#ifdef USE_INDOOR_DUST
flat out float dustSigma;
flat out vec3 dustAmbient;
#endif
#ifdef USE_INDOOR_BEAMS
flat out float dustAmbientShare;
#endif
#ifdef USE_MIRROR_BEAMS
flat out float mirrorFloor;
flat out float mirrorWeight;
#endif
#ifdef USE_VL_HALOS
flat out float haloSigma;
#endif

void main() {
    gl_Position = ftransform();
    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    // Irradiances are stored divided by pi: multiply back for the phase function.
    lightColor = skyConstant(SKYC_LIGHT) * PI;
#ifdef WORLD_OVERWORLD
    mist = mistFactor(sunDir);
#else
    mist = 0.0;
#endif
    // Isotropic in-scatter of skylight: average sky radiance over the sphere.
    ambientRadiance = 0.5 * (skyIrradiance(vec3(0.0, 1.0, 0.0)) + skyIrradiance(vec3(0.0, -1.0, 0.0)));
    float eyeSky = eyeSkyLight();
#ifdef USE_INDOOR_DUST
    // About 0.6% of the light scattered per block (dusty indoor air), and the dust lit by
    // the sky light that really reaches the room, which is little.
    dustSigma = 0.006 * INDOOR_DUST * indoorDaylight();
    dustAmbient = ambientRadiance * pow(eyeSky, 2.6) * indoorSkyFalloff(eyeSky);
  #ifdef USE_INDOOR_BEAMS
    // More dust at low sun and in humid air. The diffuse light of the room it scatters
    // stays at the 1.11 level: only the beams brighten, the room keeps its contrast.
    float dustGain = indoorDustAmount(sunDir, mist);
    dustSigma = 0.006 * INDOOR_DUST * indoorDustDaylight() * dustGain;
    dustAmbientShare = 1.0 / dustGain;
  #endif
#endif
#ifdef USE_MIRROR_BEAMS
    mirrorFloor = mirrorFloorHeight();
  #ifdef USE_INDOOR_BEAMS
    mirrorWeight = indoorDustDaylight();
  #else
    mirrorWeight = indoorDaylight();
  #endif
#endif
#ifdef USE_VL_HALOS
    // Extra scattering of the block light by water droplets: rain, mist and the humid air
    // after the rain; a trace (0.06 % per block) in clear air.
    haloSigma = LAMP_HALO_STRENGTH * (0.0006 + 0.012 * rainStrength + 0.006 * wetness + 0.004 * mist);
#endif
    ambientRadiance *= eyeSky * eyeSky;
}
#endif

#ifdef FSH
#ifndef USE_MIRROR_BEAMS
uniform sampler2D depthtex0;
#endif

flat in vec3 lightDir;
flat in vec3 lightColor;
flat in vec3 ambientRadiance;
flat in float mist;
#ifdef USE_INDOOR_DUST
flat in float dustSigma;
flat in vec3 dustAmbient;
#endif
#ifdef USE_INDOOR_BEAMS
flat in float dustAmbientShare;
#endif
#ifdef USE_MIRROR_BEAMS
flat in float mirrorFloor;
flat in float mirrorWeight;
#endif
#ifdef USE_VL_HALOS
flat in float haloSigma;
#endif

/* RENDERTARGETS: 5 */
layout(location = 0) out vec4 outVolumetric;

// Light of nearby block lights scattered by the medium at a camera-relative position.
vec3 fogBlockLight(vec3 p) {
#ifdef FOG_FLOOD
    vec3 f = floodLightAt(p).rgb;
    float top = maxOf(f);
  #if defined WORLD_NETHER && NETHER_STYLE == 1
    if (top < 0.4) return vec3(0.0);
  #else
    if (top < 0.55) return vec3(0.0);
  #endif
    // The flood stores the light level: turn it back into a distance to a full-strength
    // source and apply an inverse-square falloff, cut after a few blocks so only the air
    // close to a bright source glows (no warm veil over a whole night, none around
    // dim sources such as glow lichen).
    float d = (1.0 - top) * 15.0;
  #if defined WORLD_NETHER && NETHER_STYLE == 1
    // Deep Nether: the haze is thick and the sources big (lava pools and falls,
    // glowstone clusters): wider glows, which also light the mist over raised lava.
    float halo = saturate(1.0 - d / 9.0) / (1.0 + 0.45 * d * d);
    return f / max(luminance(f), 1e-4) * (halo * FOG_FLOOD_GAIN * 0.3);
  #else
    float halo = saturate(1.0 - d / 6.0) / (1.0 + d * d);
    return f / max(luminance(f), 1e-4) * (halo * FOG_FLOOD_GAIN);
  #endif
#else
    return vec3(0.0);
#endif
}

#if defined UNDERWATER_RAYS && !defined WORLD_NETHER
// Bright and dark bands of the light refracted by the waves, in a plane across the light
// direction: constant along a light ray, so the bands read as shafts. Mean ~1.
float shaftPattern(vec3 worldPos) {
    vec2 q = worldPos.xz - lightDir.xz * (worldPos.y / max(lightDir.y, 0.2));
    float t = frameTimeCounter * WATER_WAVE_SPEED;
    float a = valueNoise2(q * 0.55 + vec2(t * 0.22, -t * 0.13));
    float b = valueNoise2(q * 1.7 - vec2(t * 0.31, t * 0.19));
    float s = a * 0.65 + b * 0.35;
    return 0.3 + 2.4 * smoothstep(0.38, 0.72, s);
}
#endif

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy) * 2;
    if (px.x >= int(viewWidth) || px.y >= int(viewHeight)) {
        outVolumetric = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
#if defined UNDERWATER_RAYS && !defined WORLD_NETHER
    if (isEyeInWater == 1) {
  #ifdef USE_UNDERWATER
        // Share of the sunlight reaching the view ray: shadow map and shaft pattern along
        // the refracted sun, each step weighted as in the in-scatter integral of composite
        // (underwaterInscatter): the water in front, the light growing towards the surface.
        float depthU = texelFetch(depthtex0, px, 0).r;
        vec2 uvU = (vec2(px) + 0.5) / viewSize;
        vec3 posU = viewToPlayer(screenToView(uvU, depthU));
        float distU = length(posU);
        vec3 dirU = posU / max(distU, 1e-4);
        vec3 sunR = underwaterLightDir(lightDir);
        float eyeDepth = underwaterEye(lightDir).x;
        float toSurface = dirU.y > 1e-3 ? eyeDepth / dirU.y : 1e9;
        float maxU = min(min(depthU >= 1.0 ? 48.0 : distU, toSurface), 48.0);
        float a = waterExtinction(underwaterMedium()).g - waterExtinction().g / max(sunR.y, 0.3) * dirU.y;
        float jitterU = ignTemporal(gl_FragCoord.xy, frameCounter);
        vec3 s0 = projectOrtho(shadowProjection, transformPoint(shadowModelView, vec3(0.0)));
        vec3 s1 = projectOrtho(shadowProjection, transformPoint(shadowModelView, dirU * maxU));
        const int stepsU = VL_STEPS / 2 + 6;
        vec3 sum = vec3(0.0);
        float wsum = 0.0;
        for (int i = 0; i < stepsU; ++i) {
            float x = (float(i) + jitterU) / float(stepsU);
            float t = maxU * x;
            float w = exp(-clamp(a * t, -30.0, 30.0));
            vec3 sc = mix(s0, s1, x);
            vec3 visible = vec3(1.0);
            if (max(abs(sc.x), abs(sc.y)) < 1.0) {
                vec3 coord = distortShadowClip(sc) * 0.5 + 0.5;
                // The water we are in is handled in composite: glass only.
                visible = shadowColoredPoint(vec3(coord.xy, coord.z - 1e-4), false);
            }
            vec3 p = dirU * t;
            if (maxOf(visible) > 0.0) visible *= underwaterShaftPattern(p + cameraPosition, sunR, eyeDepth - p.y, 7);
            sum += visible * w;
            wsum += w;
        }
        outVolumetric = vec4(sum / max(wsum, 1e-6), 1.0);
        return;
  #else
        // Under water the pass returns, in r, how much of the sun reaches the water along
        // the view ray (shadow map + refraction bands). composite uses it to modulate the
        // light scattered by the water: shafts of light coming down from the surface.
        float depthW = texelFetch(depthtex0, px, 0).r;
        vec2 uvW = (vec2(px) + 0.5) / viewSize;
        vec3 posW = viewToPlayer(screenToView(uvW, depthW));
        float distW = length(posW);
        vec3 dirW = posW / max(distW, 1e-4);
        float maxW = min(depthW >= 1.0 ? 40.0 : distW, 40.0);
        float jitterW = ignTemporal(gl_FragCoord.xy, frameCounter);
        vec3 s0 = projectOrtho(shadowProjection, transformPoint(shadowModelView, vec3(0.0)));
        vec3 s1 = projectOrtho(shadowProjection, transformPoint(shadowModelView, dirW * maxW));
        const int stepsW = VL_STEPS / 2 + 4;
        vec3 sum = vec3(0.0);
        float wsum = 0.0;
        for (int i = 0; i < stepsW; ++i) {
            float x = (float(i) + jitterW) / float(stepsW);
            float t = maxW * x;
            // What reaches the eye from there: the water absorbs the far samples.
            float w = exp(-t * 0.09);
            vec3 sc = mix(s0, s1, x);
            vec3 visible = vec3(1.0);
            if (max(abs(sc.x), abs(sc.y)) < 1.0) {
                vec3 coord = distortShadowClip(sc) * 0.5 + 0.5;
                // The water we are in is handled by the underwater fog: glass only.
                visible = shadowColoredPoint(vec3(coord.xy, coord.z - 1e-4), false);
            }
            if (maxOf(visible) > 0.0) visible *= shaftPattern(dirW * t + cameraPosition);
            sum += visible * w;
            wsum += w;
        }
        outVolumetric = vec4(sum / max(wsum, 1e-4), 1.0);
        return;
  #endif
    }
#endif
    if (isEyeInWater != 0) {
        outVolumetric = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }

    float depth = texelFetch(depthtex0, px, 0).r;
    vec2 uv = (vec2(px) + 0.5) / viewSize;
    vec3 playerPos = viewToPlayer(screenToView(uv, depth));
    float sceneDist = length(playerPos);
    vec3 dir = playerPos / max(sceneDist, 1e-4);
    float jitter = ignTemporal(gl_FragCoord.xy, frameCounter);
    vec3 inscatter = vec3(0.0);
    float transmittance = 1.0;

#ifdef WORLD_NETHER
    // ---------------------------------------------------------------- Nether haze
    float maxDist = min(depth >= 1.0 ? far : sceneDist, far);
  #if NETHER_STYLE == 1
    // Deep Nether (lib/atmosphere/dimension_fog.glsl): haze banks, hot mist and the glow
    // of the lava ocean, the block lights around (lava pools, glowstone, fires).
    vec3 albedo = netherHazeAlbedo();
    vec3 hazeAmbient = ambientRadiance * 0.6;
    const int steps = VL_STEPS + 4;
    float tPrev = 0.0;
    for (int i = 0; i < steps; ++i) {
        float x = (float(i) + jitter) / float(steps);
        float t = maxDist * x * x;
        float xn = (float(i) + 1.0) / float(steps);
        float dt = maxDist * xn * xn - tPrev;
        tPrev = maxDist * xn * xn;

        vec3 p = dir * t;
        vec3 wp = p + cameraPosition;
        float sigma = netherHazeDensity(wp) * netherNearClear(t);
        vec3 radiance = (hazeAmbient + netherLavaLight(wp.y) + fogBlockLight(p)) * albedo;
        float stepT = exp(-sigma * dt);
        inscatter += transmittance * radiance * (1.0 - stepT);
        transmittance *= stepT;
    }
  #else
    // Scattered light is tinted a little by the haze itself (ash, spores).
    vec3 albedo = mix(vec3(1.0), netherFogTint(), 0.35);
    const int steps = VL_STEPS + 4;
    float tPrev = 0.0;
    for (int i = 0; i < steps; ++i) {
        float x = (float(i) + jitter) / float(steps);
        float t = maxDist * x * x;
        float xn = (float(i) + 1.0) / float(steps);
        float dt = maxDist * xn * xn - tPrev;
        tPrev = maxDist * xn * xn;

        vec3 p = dir * t;
        vec3 wp = p + cameraPosition;
        float sigma = netherFogDensity(wp);
        vec3 radiance = ambientRadiance + (netherLavaGlow(wp.y) + fogBlockLight(p)) * albedo;
        float stepT = exp(-sigma * dt);
        inscatter += transmittance * radiance * (1.0 - stepT);
        transmittance *= stepT;
    }
  #endif
#else
    // ---------------------------------------------------------------- Overworld / End
    float maxDist = min(depth >= 1.0 ? 1e4 : sceneDist, shadowDistance * 0.95);
    if (maxDist < 0.1) { outVolumetric = vec4(0.0, 0.0, 0.0, 1.0); return; }

    float mu = dot(dir, lightDir);
    vec3 sunScatter = lightColor * vlPhase(mu) * GODRAY_STRENGTH;
  #ifdef WORLD_END
    vec3 albedo = END_FOG_TINT;
    // The flash lights the haze from its direction (no shadows: it is far and diffuse).
    vec3 flashScatter = END_FLASH_COLOR * endFlash() * (0.08 + 2.5 * hgPhase(dot(dir, endFlashDir()), 0.6));
  #else
    vec3 albedo = vec3(1.0);
    Medium medium = mediumAt(mist, wetness);
  #endif

    // March in shadow clip space: the shadow projection is orthographic, so a straight
    // segment stays straight and only the distortion is applied per step.
    vec3 shadowStart = projectOrtho(shadowProjection, transformPoint(shadowModelView, vec3(0.0)));
    vec3 shadowEnd   = projectOrtho(shadowProjection, transformPoint(shadowModelView, dir * maxDist));

  #if defined USE_INDOOR_BEAMS || defined USE_MIRROR_BEAMS || defined USE_VL_HALOS
    #define VL_SOURCES
  #endif
  #ifdef USE_INDOOR_BEAMS
    // In a room the dust fills the first blocks: half the steps go there, spread almost
    // evenly (the beams cross the room, they do not start at the eye), the rest beyond.
    float roomEnd = dustSigma > 1e-6 ? min(maxDist, 16.0) : 0.0;
    const float DUST_EXT = INDOOR_DUST_EXTINCTION;
    float dustAmbientGain = dustAmbientShare;
  #elif defined VL_SOURCES
    const float DUST_EXT = 1.0;
    const float dustAmbientGain = 1.0;
  #endif
  #ifdef USE_MIRROR_BEAMS
    // The mirrored sun: below the horizon by the sun's elevation, seen from above the floor.
    vec3 mirrorDir = vec3(lightDir.x, -lightDir.y, lightDir.z);
    bool mirrorOn = mirrorWeight > 1e-4 && lightDir.y > 0.05 && sunAngle < 0.5;
    vec3 mirrorScatter = lightColor * vlPhase(dot(dir, mirrorDir)) * GODRAY_STRENGTH;
    // Floor point q(t) mirroring the sun to the point dir * t (lifted 0.1 block for the
    // shadow test): affine in t, as are its shadow clip coordinates.
    float sunSin = max(lightDir.y, 0.05);
    vec3 mirrorSlope = dir + mirrorDir * (dir.y / sunSin);
    vec3 mirrorBase = -mirrorDir * (mirrorFloor / sunSin);
    vec3 mirrorShadowStart = projectOrtho(shadowProjection, transformPoint(shadowModelView, mirrorBase + vec3(0.0, 0.1, 0.0)));
    vec3 mirrorShadowEnd = projectOrtho(shadowProjection, transformPoint(shadowModelView, mirrorBase + mirrorSlope * maxDist + vec3(0.0, 0.1, 0.0)));
    // The floor under one view ray is one material: read once, at the first sunlit point.
    vec3 mirrorR = vec3(0.0);
    bool mirrorKnown = false;
  #endif

    float tPrev = 0.0;
    float cloudVis = 1.0;
    for (int i = 0; i < VL_STEPS; ++i) {
  #ifdef USE_INDOOR_BEAMS
        float x = (float(i) + jitter) / float(VL_STEPS);
        float xn = (float(i) + 1.0) / float(VL_STEPS);
        float t, tNext;
        if (roomEnd <= 0.0) {
            // Quadratic step distribution: dense near the camera where rays are sharpest.
            t = maxDist * x * x;
            tNext = maxDist * xn * xn;
        } else if (roomEnd >= maxDist) {
            t = maxDist * pow(x, 1.3);
            tNext = maxDist * pow(xn, 1.3);
        } else {
            t = x < 0.5 ? roomEnd * pow(2.0 * x, 1.3) : roomEnd + (maxDist - roomEnd) * sqr(2.0 * x - 1.0);
            tNext = xn <= 0.5 ? roomEnd * pow(2.0 * xn, 1.3) : roomEnd + (maxDist - roomEnd) * sqr(2.0 * xn - 1.0);
        }
        float dt = tNext - tPrev;
        tPrev = tNext;
  #else
        // Quadratic step distribution: dense near the camera where rays are sharpest.
        float x = (float(i) + jitter) / float(VL_STEPS);
        float t = maxDist * x * x;
        float xn = (float(i) + 1.0) / float(VL_STEPS);
        float dt = maxDist * xn * xn - tPrev;
        tPrev = maxDist * xn * xn;
  #endif

        vec3 p = dir * t;
  #ifdef WORLD_END
        float sigma = endFogDensity(p + cameraPosition);
  #else
        float sigma = mediumDensity(medium, p.y + cameraPosition.y);
  #endif
  #ifdef VL_SOURCES
        float dust = 0.0;
    #ifdef USE_INDOOR_DUST
        // Within the room: fades out between 6 and 16 blocks from the eye.
        dust = dustSigma * (1.0 - smoothstep(6.0, 16.0, t));
    #endif
        float sigmaT = sigma + dust * DUST_EXT;
        if (sigmaT < 1e-7) continue;
  #else
        vec3 ambientHere = ambientRadiance;
    #ifdef USE_INDOOR_DUST
        // Within the room: fades out between 6 and 16 blocks from the eye.
        float dust = dustSigma * (1.0 - smoothstep(6.0, 16.0, t));
        if (dust > 0.0) {
            ambientHere = (ambientRadiance * sigma + dustAmbient * dust) / (sigma + dust);
            sigma += dust;
        }
    #endif
        if (sigma < 1e-7) continue;
  #endif

        vec3 sc = mix(shadowStart, shadowEnd, t / maxDist);
        vec3 coord = distortShadowClip(sc) * 0.5 + 0.5;
        // Colored: shafts through stained glass take its color, tinted glass and water
        // above the camera (glass roof under a pool) absorb them, like on the surfaces.
        vec3 visible = vec3(1.0);
        if (max(abs(sc.x), abs(sc.y)) < 1.0) visible = shadowColoredPoint(vec3(coord.xy, coord.z - 1e-4), true);
  #ifdef WORLD_OVERWORLD
        // Cloud shadows carve shafts in the haze (only every other step: they are smooth).
        if (maxOf(visible) > 0.0 && (i & 1) == 0) cloudVis = cloudShadow(p + cameraPosition, lightDir);
        visible *= cloudVis;
  #endif

  #ifdef VL_SOURCES
        // Scattering of each medium (haze, dust, droplets around the lamps) over the
        // extinction, which the dust takes only in part (INDOOR_DUST_EXTINCTION).
        vec3 sun = sunScatter * visible;
        vec3 block = fogBlockLight(p);
        vec3 source = sigma * (sun + ambientRadiance + block);
    #ifdef USE_INDOOR_DUST
        if (dust > 0.0) {
            source += dust * (sun + dustAmbient * dustAmbientGain);
      #ifdef USE_MIRROR_BEAMS
            // The second beam, mirrored by the floor.
            if (mirrorOn && p.y - mirrorFloor > 0.05) {
                vec3 lit = mirrorSunlit(mix(mirrorShadowStart, mirrorShadowEnd, t / maxDist));
                if (maxOf(lit) > 0.0) {
                    if (!mirrorKnown) {
                        mirrorR = mirrorReflectanceAt(mirrorBase + mirrorSlope * t, lightDir.y);
                        mirrorKnown = true;
                    }
                    source += dust * mirrorScatter * mirrorR * lit * cloudVis;
                }
            }
      #endif
        }
    #endif
    #ifdef USE_VL_HALOS
        source += haloSigma * block;
    #endif
        float stepT = exp(-sigmaT * dt);
        inscatter += transmittance * source * albedo * ((1.0 - stepT) / sigmaT);
        transmittance *= stepT;
  #else
        float stepT = exp(-sigma * dt);
    #if defined WORLD_END && END_STYLE == 1
        // The void darkens with depth under the haze layers (lib/atmosphere/dimension_fog.glsl).
        vec3 radiance = ((sunScatter * visible + ambientHere) * endHazeLight(p.y + cameraPosition.y) + fogBlockLight(p)) * albedo;
    #else
        vec3 radiance = (sunScatter * visible + ambientHere + fogBlockLight(p)) * albedo;
    #endif
    #ifdef WORLD_END
        radiance += flashScatter * albedo;
    #endif
        // Energy-conserving integration of a homogeneous segment.
        inscatter += transmittance * radiance * (1.0 - stepT);
        transmittance *= stepT;
  #endif
    }
  #ifdef USE_MIRROR_BEAMS
    // Patch of mirrored sunlight on the walls and the ceiling (diffuse, from the floor's
    // mirror image of the sun), added in front of the surface like the in-scatter.
    if (mirrorOn && depth < 1.0 && !isHand(depth) && sceneDist < 24.0) {
        GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
        float h = playerPos.y - mirrorFloor;
        float cosN = dot(g.flatNormal, mirrorDir);
        if (h > 0.15 && cosN > 0.0 && !isTranslucentMat(g.id) && g.id != MAT_HAND && !isEmitter(g.id)) {
            vec3 q = playerPos + mirrorDir * (h / sunSin);
            vec3 lit = mirrorSunlit(projectOrtho(shadowProjection, transformPoint(shadowModelView, q + vec3(0.0, 0.1, 0.0))));
            if (maxOf(lit) > 0.0) {
                vec3 R = mirrorReflectanceAt(q, lightDir.y);
                inscatter += transmittance * g.albedo * (lightColor / PI) * R * lit
                           * (cosN * cloudShadow(q + cameraPosition, lightDir) * mirrorWeight);
            }
        }
    }
  #endif
#endif
    outVolumetric = vec4(inscatter, transmittance);
}
#endif
