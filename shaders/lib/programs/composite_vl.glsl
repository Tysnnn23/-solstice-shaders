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
#if defined INDOOR_SHAFTS && defined WORLD_OVERWORLD
// Dust in the air of a room by day (lib/lighting/indoor.glsl): denser than the haze
// outside, near the eye only, so the landscape seen through a window keeps its own air.
#define USE_INDOOR_DUST
#include "/lib/lighting/indoor.glsl"
#endif

#if defined USE_FLOOD && defined FOG_BLOCKLIGHT
#define FOG_FLOOD
// In-scattered radiance of a level-15 source one block away (the halo of a torch).
const float FOG_FLOOD_GAIN = 0.3;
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
#endif
    ambientRadiance *= eyeSky * eyeSky;
}
#endif

#ifdef FSH
uniform sampler2D depthtex0;

flat in vec3 lightDir;
flat in vec3 lightColor;
flat in vec3 ambientRadiance;
flat in float mist;
#ifdef USE_INDOOR_DUST
flat in float dustSigma;
flat in vec3 dustAmbient;
#endif

/* RENDERTARGETS: 5 */
layout(location = 0) out vec4 outVolumetric;

// Light of nearby block lights scattered by the medium at a camera-relative position.
vec3 fogBlockLight(vec3 p) {
#ifdef FOG_FLOOD
    vec3 f = floodLightAt(p).rgb;
    float top = maxOf(f);
    if (top < 0.55) return vec3(0.0);
    // The flood stores the light level: turn it back into a distance to a full-strength
    // source and apply an inverse-square falloff, cut after a few blocks so only the air
    // close to a bright source glows (no warm veil over a whole night, none around
    // dim sources such as glow lichen).
    float d = (1.0 - top) * 15.0;
    float halo = saturate(1.0 - d / 6.0) / (1.0 + d * d);
    return f / max(luminance(f), 1e-4) * (halo * FOG_FLOOD_GAIN);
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

    float tPrev = 0.0;
    float cloudVis = 1.0;
    for (int i = 0; i < VL_STEPS; ++i) {
        // Quadratic step distribution: dense near the camera where rays are sharpest.
        float x = (float(i) + jitter) / float(VL_STEPS);
        float t = maxDist * x * x;
        float xn = (float(i) + 1.0) / float(VL_STEPS);
        float dt = maxDist * xn * xn - tPrev;
        tPrev = maxDist * xn * xn;

        vec3 p = dir * t;
  #ifdef WORLD_END
        float sigma = endFogDensity(p + cameraPosition);
  #else
        float sigma = mediumDensity(medium, p.y + cameraPosition.y);
  #endif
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

        float stepT = exp(-sigma * dt);
        vec3 radiance = (sunScatter * visible + ambientHere + fogBlockLight(p)) * albedo;
  #ifdef WORLD_END
        radiance += flashScatter * albedo;
  #endif
        // Energy-conserving integration of a homogeneous segment.
        inscatter += transmittance * radiance * (1.0 - stepT);
        transmittance *= stepT;
    }
#endif
    outVolumetric = vec4(inscatter, transmittance);
}
#endif
