// Main composite: water (refraction, absorption, scattering, reflections), glass,
// screen-space reflections of smooth opaque surfaces, forward translucents, then the
// medium between the camera and the scene (volumetric light + fog, or water / lava /
// powder snow when the camera is inside them).
// Output: colortex0.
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
#include "/lib/atmosphere/fog.glsl"
#include "/lib/atmosphere/volumetrics.glsl"
#include "/lib/atmosphere/celestial.glsl"
#include "/lib/atmosphere/end_sky.glsl"
#include "/lib/atmosphere/sky_extras.glsl"
#if defined NETHER_EMBERS && defined WORLD_NETHER && NETHER_STYLE == 1
#include "/lib/misc/nether_particles.glsl"
#endif

#ifdef VSH
flat out vec3 lightDir;
flat out vec3 lightColor;

void main() {
    gl_Position = ftransform();
    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightColor = skyConstant(SKYC_LIGHT);
}
#endif

#ifdef FSH
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/specular.glsl"
#include "/lib/water/water_optics.glsl"
#include "/lib/water/waves.glsl"
#define WETNESS_SHORE_VOXELS
#include "/lib/lighting/wetness.glsl"
#include "/lib/lighting/ssr.glsl"
#if defined RAIN_SPLASH_DROPLETS && RAIN_STYLE == 1 && defined WORLD_OVERWORLD
#define RAIN_WANT_DROPLETS
#endif
#include "/lib/atmosphere/rain.glsl"
#if defined SHADOWS && !defined WORLD_NETHER
#define USE_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif
#if UNDERWATER_STYLE == 1 && !defined WORLD_NETHER
#define USE_UNDERWATER
  #ifdef USE_SHADOWS
  // With the camera under water, deferred lighting already faded the daylight of the
  // submerged surfaces it found under open water (submergedDepth): composite only dims
  // the others.
  #define USE_UNDERWATER_LIGHT
  #endif
#include "/lib/water/underwater.glsl"
#endif

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D colortex6;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;

flat in vec3 lightDir;
flat in vec3 lightColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

// Ray-traced reflections: what screen-space reflections cannot see (off screen, behind
// something, behind the camera) is found by tracing the reflected ray through the voxel
// volume, textured from the block atlas and lit like the scene (sun + shadow map, block
// light, sky). Screen space keeps the exact image where it has it.
#if defined RT_REFLECTIONS && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define VOXEL_RT_TEXTURED
#include "/lib/lighting/flood.glsl"
#include "/lib/lighting/voxel_rt.glsl"
#elif (defined WATER_REFLECTION_OCCLUSION || defined GLOSSY_REFLECTION_OCCLUSION) && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
// Light version for the water, and the glossy blocks and the glass (GLOSSY_REFLECTION_
// OCCLUSION): a short untextured ray (average block colors).
#include "/lib/lighting/flood.glsl"
#include "/lib/lighting/voxel_rt.glsl"
#endif
#if defined USE_VOXEL_RT && defined RT_REFLECTIONS
#define USE_RT_REFLECTIONS
#else
  #if defined USE_VOXEL_RT && defined WATER_REFLECTION_OCCLUSION
    #define USE_WATER_OCCLUSION
  #endif
  #if defined USE_VOXEL_RT && defined GLOSSY_REFLECTION_OCCLUSION
    #define USE_GLOSSY_OCCLUSION
  #endif
#endif
#if defined USE_RT_REFLECTIONS || defined USE_WATER_OCCLUSION || defined USE_GLOSSY_OCCLUSION

// rgb = radiance leaving the block hit along -r (not fogged), a = 1 if a block was hit,
// 0 if the ray found nothing (the caller keeps its sky); hitDist = length of the
// reflected segment. skyAccess: sky light of the reflecting surface. roughness widens
// the texture filtering.
// openSky (wantOpen only): when the ray met nothing, 1 if it came out under the open sky
// (out of a window or a door, past the eaves: the sky seen there is not occluded), 0
// when that is unknown (a long room, a ray leaving the volume right away).
vec4 rtReflection(vec3 originPlayer, vec3 r, float viewDist, float skyAccess, float roughness, out float hitDist,
                  bool wantOpen, out float openSky) {
    hitDist = 0.0;
    openSky = 0.0;
    vec3 origin = playerToVoxel(originPlayer);
    ivec3 start = ivec3(floor(origin));
    if (!insideVoxelVolume(start)) return vec4(0.0);
    VoxelHit h = traceVoxels(origin, r, RT_STEPS, 2, 0.0, 0.0);
    if (!h.hit) {
        if (wantOpen) {
            // Open sky above the last cell the ray reached (leaves count as a cover).
            ivec3 c = ivec3(floor(origin + r * max(h.t - 0.5, 0.0)));
            float open = smoothstep(2.0, 6.0, h.t);
            for (int i = 1; i <= 12 && open > 0.0; ++i) {
                ivec3 q = c + ivec3(0, i, 0);
                if (!insideVoxelVolume(q)) break;
                uint v = texelFetch(voxelSampler, q, 0).r;
                if (v != 0u && (voxelBlocksRays(v) || int(v & 255u) == MAT_LEAVES)) open = 0.0;
            }
            openSky = open;
        }
        return vec4(0.0);
    }
    vec3 hitVoxel = origin + r * h.t;
    vec3 hitPlayer = voxelToPlayer(hitVoxel);
    // Size of one screen pixel at the end of the reflected path, in blocks.
    float pixelAngle = 2.0 / (viewSize.y * gbufferProjection[1][1]);
    float footprint = (viewDist + h.t) * pixelAngle + roughness * h.t * 0.25;
    vec3 albedo = voxelSurface(h, hitVoxel, footprint);
    vec3 color = albedo * voxelHitIrradiance(h, hitPlayer, skyAccess) + voxelEmission(h, albedo);
    hitDist = h.t;
    // Fade out towards the border of the volume, where blocks are missing.
    vec3 edgeDist = min(hitVoxel, vec3(VOXEL_SIZE) - hitVoxel);
    float edge = saturate(minOf(edgeDist) / 6.0);
    return vec4(color, edge);
}

// The open-sky test is only used by the specular occlusion.
#ifdef SPECULAR_OCCLUSION
const bool RT_WANT_OPEN_SKY = true;
#else
const bool RT_WANT_OPEN_SKY = false;
#endif

vec4 rtReflection(vec3 originPlayer, vec3 r, float viewDist, float skyAccess, float roughness, out float hitDist) {
    float unusedOpen;
    return rtReflection(originPlayer, r, viewDist, skyAccess, roughness, hitDist, false, unusedOpen);
}
#endif

#include "/lib/common/upsample.glsl"
#include "/lib/clouds/clouds.glsl"
#if defined AMBIENT_LIFE && defined WORLD_OVERWORLD
#include "/lib/misc/ambient_life.glsl"
#endif
#if defined WORLD_OVERWORLD
#define USE_CLOUDS
uniform sampler2D colortex7;
#ifdef WORLD_OVERWORLD
uniform sampler2D colortex9;
#endif
#if CLOUD_QUALITY == 1
const float CLOUD_PASS_SCALE = 0.25;
#else
const float CLOUD_PASS_SCALE = 0.5;
#endif
#endif

// Sky seen in a reflection: atmosphere + flat clouds (cheap stand-in for the volumetric ones).
vec3 reflectedSky(vec3 r) {
#ifdef WORLD_END
    return endSky(r);
#endif
    vec3 sky = sampleSkyView(r);
#ifdef USE_CLOUDS
    vec3 ambient = skyIrradiance(vec3(0.0, 1.0, 0.0));
    vec4 c = flatClouds(r, lightDir, lightColor, ambient);
    vec4 ci = cirrusLayer(r, lightDir, lightColor, ambient);
    sky = (sky * ci.a + ci.rgb) * c.a + c.rgb;
#endif
    return sky;
}

#if WATER_STYLE == 1 && defined WORLD_OVERWORLD
#define WATER_SKY_MATCH
#endif

// Sky seen in the water and on glass. Where the reflected direction is on screen and
// shows the sky, the volumetric clouds already rendered for that direction are reused:
// the reflection then matches the real clouds instead of the flat stand-in.
vec3 reflectedSkyWater(vec3 r) {
#ifdef WATER_SKY_MATCH
    // The water mirrors the sky seen above it: the same twilight colors (warm low over
    // the sun) and, off screen, a stand-in for the volumetric clouds as large and as
    // dense as they are (the plain flat layer is wider and much brighter in its core).
    vec3 clear = sampleSkyView(r) * twilightTint(r, normalize(mat3(gbufferModelViewInverse) * sunPosition));
    vec3 sky = clear;
  #ifdef USE_CLOUDS
    vec3 ambient = skyIrradiance(vec3(0.0, 1.0, 0.0));
    #ifdef VOLUMETRIC_CLOUDS
    vec4 c = flatClouds(r, lightDir, lightColor, ambient, true);
    #else
    vec4 c = flatClouds(r, lightDir, lightColor, ambient, false);
    #endif
    vec4 ci = cirrusLayer(r, lightDir, lightColor, ambient);
    sky = (sky * ci.a + ci.rgb) * c.a + c.rgb;
  #endif
#else
    vec3 clear = sampleSkyView(r);
    vec3 sky = reflectedSky(r);
#endif
#if defined USE_CLOUDS && defined VOLUMETRIC_CLOUDS && defined CLOUD_REFLECTIONS
    vec3 rv = mat3(gbufferModelView) * r;
    if (rv.z < -0.05) {
        vec2 suv = viewToScreen(rv * (64.0 / -rv.z)).xy;
        vec2 edge = smoothstep(vec2(0.0), vec2(0.1), suv) * smoothstep(vec2(0.0), vec2(0.1), 1.0 - suv);
        float w = edge.x * edge.y;
        if (w > 0.0 && texelFetch(depthtex0, ivec2(suv * viewSize), 0).r >= 1.0) {
            vec2 cuv = min(suv * CLOUD_PASS_SCALE, vec2(CLOUD_PASS_SCALE) - 1.5 / viewSize);
            vec4 cl = textureLod(colortex7, cuv, 0.0);
            sky = mix(sky, clear * cl.a + cl.rgb, w);
        }
    }
#endif
    return sky;
}

// The volumetric pass needs the shadow map, except in the Nether (no sun).
#if defined VOLUMETRIC_LIGHT && (defined SHADOWS || defined WORLD_NETHER)
#define USE_VL
#endif

#if !defined VOLUMETRIC_LIGHT && defined SCREEN_GODRAYS && !defined WORLD_NETHER
// Cheap fallback: radial sky-visibility blur towards the light source on screen.
vec3 screenGodrays(vec2 uv, vec3 dir) {
    vec3 lightView = mat3(gbufferModelView) * lightDir;
    if (lightView.z > -0.05) return vec3(0.0);
    // The result is scaled by these two (below): no march where it would be multiplied
    // by 0 (no sky light at the eye, e.g. in caves, or looking away from the light).
    float mu = dot(dir, lightDir);
    float eyeSky = eyeSkyLight();
    if (mu <= 0.0 || eyeSky <= 0.0) return vec3(0.0);
    vec2 lightUv = viewToScreen(lightView * 100.0).xy;
    const int samples = 12;
    float jitter = ignTemporal(gl_FragCoord.xy, frameCounter);
    vec2 delta = (lightUv - uv) / float(samples);
    vec3 rays = vec3(0.0);
    for (int i = 0; i < samples; ++i) {
        vec2 suv = uv + delta * (float(i) + jitter);
        if (any(lessThan(suv, vec2(0.0))) || any(greaterThan(suv, vec2(1.0)))) break;
        ivec2 sp = ivec2(suv * viewSize);
        // Sky behind the opaque geometry only: windows let the sun through.
        if (texelFetch(depthtex1, sp, 0).r < 1.0) continue;
        if (texelFetch(depthtex0, sp, 0).r >= 1.0) { rays += 1.0; continue; }
        // Glass (or water) in front of the sky: its transmission, as in main() below.
        vec4 a = texelFetch(colortex1, sp, 0);
        vec2 a1 = unpack2x8(a.y);
        int id = int(round(a1.y * 255.0));
        if (id == MAT_TINTED_GLASS) { rays += 0.15; continue; }
        if (id == MAT_GLASS || id == MAT_STAINED_GLASS || id == MAT_ICE) {
            vec3 albedo = srgbToLinear(vec3(unpack2x8(a.x), a1.x));
            rays += mix(vec3(1.0), albedo, unpack2x8(a.w).x);
        } else {
            rays += 1.0;
        }
    }
    rays /= float(samples);
    return lightColor * PI * rays * pow(saturate(mu), 8.0) * 0.04 * VL_DENSITY * eyeSky * (1.0 + 3.0 * wetness);
}
#endif

// Fog over a reflected segment (the camera-to-surface part is fogged later).
vec3 fogReflection(vec3 hitColor, vec3 hitScreen, vec3 surfacePlayer, vec3 r) {
    vec3 hitPlayer = viewToPlayer(screenToView(hitScreen.xy, hitScreen.z));
    float seg = distance(hitPlayer, surfacePlayer);
    return applyAtmosphericFog(hitColor, r * seg, false, 0.0);
}

float sunVisibility(vec3 playerPos, float skyLight) {
#ifdef USE_SHADOWS
    return shadowSimple(playerPos) * linearStep(0.0, 0.25, skyLight);
#else
    return linearStep(0.6, 0.95, skyLight);
#endif
}

// Light available inside a water body (radiance of the environment, /pi convention).
vec3 waterAmbient(float skyLight, float blockLight) {
    return skyIrradiance(vec3(0.0, 1.0, 0.0)) * skylightFalloff(skyLight)
         + blackbody(float(BLOCKLIGHT_TEMP)) * BLOCKLIGHT_INTENSITY * blocklightFalloff(blockLight) * 0.5
         + minimumLight() * 0.4;
}

// Share of the sunlight scattered back up by the water body (water scatters forward).
const float WATER_SUN_PHASE = 0.12;
// Share of the depth of the bottom that the light reaching it crossed (diffuse sky light
// comes down at a slant: more than the vertical depth, but the sun part is already dimmed).
const float WATER_DOWNWELLING = 0.8;
#if WATER_BODY_SCATTER == 1
// Share of the sunlight (normal irradiance) that enters the water on a horizontal plane:
// cosine of the sun height, minus what the surface reflects (Fresnel).
float waterSunEntry() {
    float mu = saturate(lightDir.y);
    return mu * (1.0 - fresnelSchlick(mu, vec3(0.02)).x);
}
#endif

#ifdef USE_UNDERWATER
// Light field around the eye when the camera is under water (UNDERWATER_STYLE 1, set by
// underwaterSetup() in main()).
WaterMedium uwMed;     // the water seen from inside (UNDERWATER_FOG)
float uwEyeDepth;      // blocks of water above the eye
float uwDaylit;        // 1 = open water lit by the sky from above, 0 = under cover (cave)
vec3 uwAmbientEye;     // diffuse light at the eye (radiance, /pi convention)
vec3 uwSunEye;         // sunlight at the eye (irradiance / pi), before shadows and shafts
vec3 uwSunDir;         // refracted direction towards the sun
vec3 uwTint;           // biome nudge of the scattered color (fog color)

void underwaterSetup() {
    uwMed = underwaterMedium();
    vec2 eye = underwaterEye(lightDir);
    uwEyeDepth = eye.x;
    float eyeSky = eyeSkyLight();
    float eyeBlock = saturate(float(eyeBrightnessSmooth.x) / 240.0);
    uwDaylit = max(eye.y, eyeSky);
    // Daylight fades with depth at the rate of the plain water (the floor is lit the same
    // whatever UNDERWATER_FOG); under cover the sky light of the eye stands in for it.
    vec3 sky = skyIrradiance(vec3(0.0, 1.0, 0.0));
    vec3 open = sky * exp(-waterExtinction() * (UNDERWATER_KD * uwEyeDepth));
    uwAmbientEye = mix(sky * skylightFalloff(eyeSky), open, eye.y)
                 + blackbody(float(BLOCKLIGHT_TEMP)) * BLOCKLIGHT_INTENSITY * blocklightFalloff(eyeBlock) * 0.5
                 + minimumLight() * 0.4;
    uwSunDir = underwaterLightDir(lightDir);
    // The direct beam crosses the water along its refracted direction.
    uwSunEye = lightColor * exp(-waterExtinction() * (uwEyeDepth / max(uwSunDir.y, 0.3)));
#ifndef USE_SHADOWS
    uwSunEye *= eyeSky * eyeSky;
#endif
    // The vanilla fog colors are deep, saturated blues: only a nudge of their hue, at
    // constant brightness (the water medium already gives the blue).
    vec3 fogTint = waterScatterTint(srgbToLinear(fogColor));
    uwTint = mix(vec3(1.0), fogTint / max(luminance(fogTint), 1e-3), 0.15);
}

// Daylight on a submerged surface `below` blocks under the surface came down through
// that water: the same dimming as for the lake bed seen from above (shadeWater). Skipped
// where deferred lighting already did it (surface at playerPos found under open water;
// the voxel-traced reflections pass vec3(0.0): their light is computed here, undimmed).
vec3 underwaterDownwelling(float below, vec3 playerPos) {
#ifdef USE_UNDERWATER_LIGHT
    if (playerPos != vec3(0.0) && submergedDepth(playerPos, lightDir) > 0.0) return vec3(1.0);
#endif
    return exp(-waterExtinction() * (WATER_DOWNWELLING * max(below, 0.0) * uwDaylit));
}

// Radiance of the water itself seen along dir from a point `depth` blocks under the
// surface, over dist blocks (no surface behind).
vec3 underwaterGlow(vec3 dir, float dist, float depth) {
    // Light at that depth, from the light at the eye.
    vec3 k = waterExtinction();
    float dz = depth - uwEyeDepth;
    vec3 amb = (uwAmbientEye - minimumLight() * 0.4) * exp(-clamp(k * (UNDERWATER_KD * dz), -30.0, 30.0)) + minimumLight() * 0.4;
    vec3 sun = uwSunEye * exp(-clamp(k * (dz / max(uwSunDir.y, 0.3)), -30.0, 30.0));
    return underwaterInscatter(uwMed, dist, dir, depth, amb, sun, uwSunDir, vec3(1.0)) * uwTint;
}

  #if defined UNDERWATER_RAYS && !(defined USE_VL)
// Cheap shafts (no volumetric pass): share of the sunlight reaching the view ray, a few
// steps of shadow map and shaft pattern (its 4 longest waves) weighted like the
// in-scatter integral; the temporal filter smooths the dithered steps.
vec3 underwaterShaftsCheap(vec3 dir, float dist, float dither) {
    const int steps = 4;
    float toSurface = dir.y > 1e-3 ? uwEyeDepth / dir.y : 1e9;
    float len = min(min(dist, toSurface), 32.0);
    float a = waterExtinction(uwMed).g - waterExtinction().g / max(uwSunDir.y, 0.3) * dir.y;
    #ifdef USE_SHADOWS
    // The shadow projection is affine: project the two ends once, step in clip space.
    vec3 c0 = projectOrtho(shadowProjection, transformPoint(shadowModelView, vec3(0.0)));
    vec3 c1 = projectOrtho(shadowProjection, transformPoint(shadowModelView, dir * len));
    #endif
    float sum = 0.0, wsum = 0.0;
    for (int i = 0; i < steps; ++i) {
        float x = (float(i) + dither) / float(steps);
        float t = len * x;
        float w = exp(-clamp(a * t, -30.0, 30.0));
        vec3 p = dir * t;
        float vis = 1.0;
    #ifdef USE_SHADOWS
        vec3 clip = mix(c0, c1, x);
        if (max(abs(clip.x), abs(clip.y)) < 1.0) {
            vec3 coord = distortShadowClip(clip) * 0.5 + 0.5;
            vis = compareOpaque(vec3(coord.xy, coord.z - 1e-4));
        }
    #endif
        if (vis > 0.0) vis *= underwaterShaftPattern(p + cameraPosition, uwSunDir, uwEyeDepth - p.y, 4);
        sum += vis * w;
        wsum += w;
    }
    return vec3(sum / max(wsum, 1e-6));
}
  #endif
#endif

vec3 shadeWater(GBuffer g, ivec2 px, vec2 uv, float depth0, vec3 viewPos0, vec3 playerPos0, vec3 dir, float dither) {
    bool fromBelow = isEyeInWater == 1;
    vec3 n = g.normal;
    vec3 v = -dir;
    float dist0 = length(viewPos0);
    // The albedo slot of water holds the biome water color (vertex tint).
    WaterMedium med = waterMedium(linearToSrgb(g.albedo));
    float sunVis = sunVisibility(playerPos0, g.lightmap.y);
#ifdef WORLD_OVERWORLD
    // Clouds drift over the water as they do over the land.
    sunVis *= cloudShadow(playerPos0 + cameraPosition, lightDir);
#endif
    vec3 ambient = waterAmbient(g.lightmap.y, g.lightmap.x);
    vec3 sun = lightColor * sunVis;

    // --- refraction: shift the lookup by the wave tilt, scaled by the depth behind it.
    float depth1 = texelFetch(depthtex1, px, 0).r;
    float waterDepth = depth1 >= 1.0 ? 64.0 : distance(viewPos0, screenToView(uv, depth1));
    // Only the front face of the water is known. Through a top face the water goes on down
    // to whatever lies behind; through a side face (waterfall, flowing sheet) it is about
    // one block thick, however far the wall behind it is.
    // The same holds for flowing sheets on slopes (flow factor in the emission slot).
    float flow = g.emission;
    float foam = g.ao;
#if WATER_FLOW_STYLE == 1
    // Falling sheet (upright face of flowing water).
    bool sheet = flow > 0.0 && abs(g.flatNormal.y) < 0.5;
    // Flowing tops: only the steep runs (SSS slot, lib/water/flow.glsl) are a thin layer
    // over the step below; on gentle slopes the bed is right under the surface (the depth
    // buffer knows it).
    float maxThickness = abs(g.flatNormal.y) > 0.5 ? mix(64.0, 1.2, g.sss) : 1.2;
    // Their normal is upright plus ripples (lib/water/flow.glsl): refract by the ripples only.
    vec3 baseN = flow > 0.0 && !sheet ? vec3(0.0, sign(g.flatNormal.y), 0.0) : g.flatNormal;
#else
    float maxThickness = abs(g.flatNormal.y) > 0.5 ? mix(64.0, 1.2, flow) : 1.2;
    vec3 baseN = g.flatNormal;
#endif
    waterDepth = min(waterDepth, maxThickness);
    vec3 tiltView = mat3(gbufferModelView) * (n - baseN);
    vec2 offsetView = tiltView.xy * min(waterDepth, 6.0) * 0.3 * WATER_REFRACTION;
#if WATER_WAVE_STYLE == 2
    // The swell's slopes are about three times those of the classic ripples, its short
    // waves included: shifted by all of it, a shallow bed wobbles like jelly. Keep the
    // shift of the classic ripples (same RMS tilt), so the bed stays readable through
    // the waves while the surface still shows them in its reflections. (Seen from below,
    // the underwater view keeps its own.)
    if (!fromBelow) offsetView *= 0.35;
#endif
    vec2 refrUv = uv + offsetView / max(-viewPos0.z, 0.5) * vec2(gbufferProjection[0][0], gbufferProjection[1][1]) * 0.5;
    refrUv = clamp(refrUv, vec2(0.0), vec2(1.0) - 1.0 / viewSize);
    float depthR = texelFetch(depthtex1, ivec2(refrUv * viewSize), 0).r;
    if (depthR <= depth0) { refrUv = uv; depthR = depth1; }  // would sample something in front
    vec3 behind = textureLod(colortex0, refrUv, 0.0).rgb;

    vec3 body;
    if (!fromBelow) {
        vec3 bedView = screenToView(refrUv, depthR);
        float d = depthR >= 1.0 ? 64.0 : distance(viewPos0, bedView);
        d = min(d, maxThickness);
        // The light that lit the bottom came down through the water too. The sun is
        // already dimmed by the shadow pass (default water), the sky light only by the
        // light level: dim it with the color of this water body over the depth of the
        // bottom below the surface. Bottom steps then show as bands that darken quickly.
        float below = depthR >= 1.0 ? 0.0 : min(max(playerPos0.y - viewToPlayer(bedView).y, 0.0), maxThickness);
        behind *= waterTransmittance(med, below * WATER_DOWNWELLING);
#if WATER_BODY_SCATTER == 1
        body = behind * waterTransmittance(med, d) + waterBackInscatter(med, d, ambient, sun * waterSunEntry());
#else
        body = behind * waterTransmittance(med, d) + waterInscatter(med, d, ambient, sun, WATER_SUN_PHASE);
#endif
    } else {
        body = behind;  // air above; the water between the eye and the surface is fogged later
        // Snell's window: the whole sky is squeezed into a cone of ~97 degrees overhead.
        vec3 t = refract(dir, -n, 1.33);
        if (depthR >= 1.0 && dot(t, t) > 0.0) {
#ifdef USE_UNDERWATER
            // The sky as it is above the water, clouds included.
            body = reflectedSkyWater(t) + sun * pow(saturate(dot(t, lightDir)), 900.0) * 60.0;
#else
            body = sampleSkyView(t) + sun * pow(saturate(dot(t, lightDir)), 900.0) * 60.0;
#endif
        }
    }

    // --- reflection
    float NoV = abs(dot(n, v));
    vec3 F;
    vec3 refl;
    if (!fromBelow) {
        // Flowing water is churned: it never turns into a mirror at grazing angles.
#if WATER_FLOW_STYLE == 1
        // Moving water keeps most of its reflection, softened; a falling sheet less.
        // (SSS slot of a sheet: 1 = falling water, 0 = a glassy lip over an edge.)
        F = fresnelSchlick(NoV, vec3(0.02)) * mix(1.0, sheet ? mix(0.8, 0.5, g.sss) : 0.85, flow);
#else
        F = fresnelSchlick(NoV, vec3(0.02)) * mix(1.0, 0.35, flow);
#endif
        vec3 r = reflect(-v, n);
        // Waves too small for the pixel (filtered out of the normal, kept as roughness):
        // spread the reflected ray over part of their lobe, TAA averages the samples. The
        // far water then mirrors the clouds softly instead of as a flat sheet of glass.
#if WATER_FLOW_STYLE == 1
        // Flowing water: its roughness is that of its own ripples (set in gbuffers_water).
        float waveRough = sqrt(max(sqr(roughnessFromSmoothness(g.smoothness)) - 0.0025, 0.0)) * (sheet ? 0.0 : 1.0);
#else
        float waveRough = sqrt(max(sqr(roughnessFromSmoothness(g.smoothness)) - 0.0025, 0.0)) * (1.0 - flow);
#endif
        if (waveRough > 0.005) {
            vec2 xi = vec2(dither, ign(gl_FragCoord.xy + 29.0 + float(frameCounter & 63) * 5.3));
            vec2 j = vec2(cos(xi.x * TAU), sin(xi.x * TAU)) * sqrt(xi.y) * waveRough * 0.6;
#if WATER_WAVE_STYLE == 2
            // A tilt across the view turns the reflected ray sideways by only tan(view
            // elevation) of what the same tilt along the view does to its height: at a
            // grazing angle the reflections of the shore stretch into vertical streaks.
            j.x *= clamp(r.y / max(length(r.xz), 1e-3), 0.15, 1.0);
#endif
            vec3 t1 = normalize(cross(r, vec3(0.0, 1.0, 0.0)) + vec3(1e-4, 0.0, 0.0));
            r = normalize(r + t1 * j.x + cross(r, t1) * j.y);
        }
        r.y = abs(r.y);  // steep waves must not reflect the water itself
        refl = reflectedSkyWater(r);
#if WATER_FLOW_STYLE == 1
        // A falling sheet is rough: it mirrors the light of the sky, not its details.
        // A flowing top keeps a blurred mirror (rough rays above, averaged by the TAA).
        float flowDiffuse = sheet ? mix(0.5, 0.85, g.sss) : 0.2 * flow;
        float flowSsr = sheet ? 0.0 : 1.0 - 0.3 * flow;
#else
        float flowDiffuse = 0.85 * flow;
        float flowSsr = flow < 0.9 ? 1.0 - flow : 0.0;
#endif
        if (flow > 0.0) refl = mix(refl, skyIrradiance(r), flowDiffuse);
        refl *= skylightFalloff(g.lightmap.y);
        float ssrA = 0.0;
#if SSR_MODE >= 1
        if (flowSsr > 0.0) {
            vec3 hit;
            vec4 ssr = traceScreenSpace(viewPos0, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
            ssrA = ssr.a * flowSsr;
            if (ssr.a > 0.0) refl = mix(refl, fogReflection(ssr.rgb, hit, playerPos0, r), ssrA);
        }
#endif
#if defined USE_RT_REFLECTIONS || defined USE_WATER_OCCLUSION
        // Without RT_REFLECTIONS (USE_WATER_OCCLUSION), the same ray, untextured (average
        // block colors), still finds the shore and the trees the screen does not show
        // (above its top edge, behind the camera): the water mirrors them darkly instead
        // of the bright sky behind them.
        // Looking straight down, water reflects 2 % of the light: not worth a ray.
        if (ssrA < 0.99 && flowSsr > 0.0 && F.g > 0.03) {
            float seg;
            vec4 rt = rtReflection(playerPos0 + g.flatNormal * 0.02, r, dist0, smoothstep(0.0, 0.55, g.lightmap.y), 0.0, seg);
            if (rt.a > 0.0) refl = mix(refl, applyAtmosphericFog(rt.rgb, r * seg, false, 0.0), rt.a * (1.0 - ssrA) * flowSsr);
        }
#endif
    } else {
        // Water -> air: total internal reflection outside Snell's window.
        float sinT2 = 1.33 * 1.33 * (1.0 - NoV * NoV);
        F = sinT2 >= 1.0 ? vec3(1.0) : fresnelSchlick(sqrt(1.0 - sinT2), vec3(0.02));
        // Mirror of the water below: the deep-water glow in the reflected direction
        // (darker straight down), and the lake bed where the ray finds it on screen.
        vec3 r = reflect(dir, n);
        r.y = -abs(r.y);
#ifdef USE_UNDERWATER
        // The depths seen from the surface: the glow of the water below, dark looking down.
        float surfDepth = max(uwEyeDepth - playerPos0.y, 0.0);
        refl = underwaterGlow(r, 64.0, surfDepth);
#else
        refl = waterInscatter(med, 64.0, ambient, sun, WATER_SUN_PHASE) * mix(0.25, 0.6, saturate(1.0 + r.y * 1.5));
#endif
        float ssrA = 0.0;
#if SSR_MODE >= 1
        vec3 hit;
        vec4 ssr = traceScreenSpace(viewPos0, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
        ssrA = ssr.a;
        if (ssr.a > 0.0) {
            vec3 hitPlayer = viewToPlayer(screenToView(hit.xy, hit.z));
            float seg = distance(hitPlayer, playerPos0);
  #ifdef USE_UNDERWATER
            // Lit through the water above it, then seen through seg blocks of water.
            vec3 bed = ssr.rgb * underwaterDownwelling(uwEyeDepth - hitPlayer.y, hitPlayer) * waterTransmittance(uwMed, seg)
                     + underwaterGlow(r, seg, surfDepth);
  #else
            vec3 bed = ssr.rgb * waterTransmittance(med, seg) + waterInscatter(med, seg, ambient, sun, WATER_SUN_PHASE);
  #endif
            refl = mix(refl, bed, ssr.a);
        }
#endif
#ifdef USE_RT_REFLECTIONS
        if (ssrA < 0.99) {
            float seg;
            vec4 rt = rtReflection(playerPos0 - g.flatNormal * 0.02, r, dist0, smoothstep(0.0, 0.55, g.lightmap.y), 0.0, seg);
            if (rt.a > 0.0) {
                // The block is seen through water: same absorption as the lake bed.
  #ifdef USE_UNDERWATER
                vec3 bed = rt.rgb * underwaterDownwelling(uwEyeDepth - playerPos0.y - r.y * seg, vec3(0.0)) * waterTransmittance(uwMed, seg)
                         + underwaterGlow(r, seg, surfDepth);
  #else
                vec3 bed = rt.rgb * waterTransmittance(med, seg) + waterInscatter(med, seg, ambient, sun, WATER_SUN_PHASE);
  #endif
                refl = mix(refl, bed, rt.a * (1.0 - ssrA));
            }
        }
#endif
    }
#if defined WATER_SSS && !defined WORLD_NETHER
    if (!fromBelow && flow < 0.9) {
        // Sunlight crossing the thin top of the waves: looking towards a low sun, the
        // slopes of the crests that face the eye glow with the color of the water.
        vec2 toSun = normalize(lightDir.xz + vec2(1e-4));
        vec2 look = normalize(dir.xz + vec2(1e-4));
        float against = pow(saturate(dot(look, toSun)), 3.0);
        float low = 1.0 - smoothstep(0.15, 0.7, lightDir.y);
  #if WATER_STYLE == 1
        // The light scattered on its way through a crest grows with the thickness it
        // crosses, the real height of the waves: (1 - e^(-ext t)) * scattering / ext,
        // about scattering * t for thin crests. A few centimetres of lake ripple carry
        // almost nothing; tall storm waves glow faintly. The slope facing the eye fades
        // it in gently (a hard mask drew one cyan streak per ripple).
        float crest = WAVE_CREST_HEIGHT * WATER_WAVE_HEIGHT * waveWeather();
        vec3 ext = waterExtinction(med);
        vec3 glow = med.scattering / ext * (1.0 - exp(-ext * crest));
        float facing = saturate(dot((n - g.flatNormal).xz, -look) * 4.0);
  #else
        vec3 glow = med.scattering / waterExtinction(med) * waterTransmittance(med, 0.8);
        float facing = saturate(dot((n - g.flatNormal).xz, -look) * 10.0);
  #endif
        body += sun * glow * (against * facing * (0.25 + 0.75 * low) * 2.5);
    }
#endif
#if defined WATER_SHORE_FOAM && !defined WORLD_NETHER
    if (!fromBelow && flow < 0.9 && g.flatNormal.y > 0.5) {
        // Foam lapping against the shore. It needs waves to break: none on a calm
        // pond, a broken line in the wind and the rain. The distance to the shore is
        // measured in the world (solid blocks around this water block in the voxel
        // volume), never along the view ray: it must not depend on where the camera is,
        // nor catch plants, entities or blocks lying just under the surface.
        float shoreDist = 9.0;
  #ifdef USE_SHORE_WETNESS
        vec3 vp = playerToVoxel(playerPos0 - vec3(0.0, 0.1, 0.0));
        ivec3 c = ivec3(floor(vp));
        if (all(greaterThanEqual(c, ivec3(1))) && all(lessThan(c, VOXEL_SIZE - 1))) {
            for (int i = 0; i < 9; ++i) {
                if (i == 4) continue;
                ivec3 q = c + ivec3(i % 3 - 1, 0, i / 3 - 1);
                if (!voxelBlocksRays(texelFetch(voxelSampler, q, 0).r)) continue;
                vec2 d = max(max(vec2(q.xz) - vp.xz, vp.xz - vec2(q.xz) - 1.0), 0.0);
                shoreDist = min(shoreDist, length(d));
            }
        }
  #endif
        float waves = saturate(max(rainStrength, thunderStrength)) * linearStep(0.87, 0.97, g.lightmap.y);
        if (waves > 0.01 && shoreDist < 1.0) {
            vec3 wp = playerPos0 + cameraPosition;
            float t = frameTimeCounter;
            float lace = valueNoise2(wp.xz * 2.6 + vec2(t * 0.15, -t * 0.11)) * 0.6
                       + valueNoise2(wp.xz * 6.1 - vec2(t * 0.23, t * 0.05)) * 0.4;
            float lap = 0.5 + 0.5 * sin(t * 1.3 + lace * 4.0);
            float edge = 1.0 - smoothstep(0.04, 0.12 + 0.18 * lap * waves, shoreDist);
            // A band a few pixels wide at most: fade it where it shrinks below a pixel.
            float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
            float footprint = dist0 * pixelAngle / max(abs(dir.y), 0.05);
            edge *= 1.0 - smoothstep(0.05, 0.2, footprint);
            float shore = edge * smoothstep(0.45, 0.75, lace + 0.2 * lap);
            foam = max(foam, shore * 0.4 * waves);
        }
    }
#endif
    vec3 color = mix(body, refl, F);
    // Sun / moon glint.
    if (!fromBelow) {
        float alpha = roughnessFromSmoothness(g.smoothness);
        color += sun * specularGGX(n, v, lightDir, alpha, vec3(0.02));
        // Glitter path: the steeper facets of the chop catch the sun a little away from
        // its mirror image, a wide soft lobe around the sharp glint (long under a low sun).
        if (flow < 0.9) color += sun * specularGGX(n, v, lightDir, alpha + 0.16, vec3(0.02)) * 0.12;
    }
    // White water: diffuse, lit like a bright matte surface.
    if (foam > 0.0) color = mix(color, vec3(0.85) * (ambient + sun * 0.6), foam);
    return color;
}

#if defined RAIN_DEPTH && defined REALISTIC_RAIN && defined WORLD_OVERWORLD
// Rain beyond the few blocks around the player where the game draws it. Three curtains
// of drops stand at 12, 19 and 30 blocks (cylinders around the eye, fixed in height in
// the world): the rain gains depth and veils the distance instead of stopping short.
// Each drop is a fine streak falling at its own speed, leaning with the wind, thinner
// than a pixel out there. Returns rgb = light of the drops, a = coverage.
vec4 farRain(vec3 dir, float sceneDist) {
    float l = length(dir.xz);
    if (l < 0.08) return vec4(0.0);
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    // Wind, as for the rain nearby: only its part along the curtain shows.
    vec2 tangent = vec2(-dir.z, dir.x) / l;
    float lean = dot(tangent, vec2(0.8, 0.6)) * RAIN_WIND * (0.22 + 0.18 * thunderStrength);
    float angle = atan(dir.z, dir.x);
    float coverage = 0.0;
    for (int layer = 0; layer < 3; ++layer) {
        float radius = layer == 0 ? 12.0 : (layer == 1 ? 19.0 : 30.0);
        float t = radius / l;
        if (t > sceneDist) break;
        float worldY = dir.y * t + cameraPosition.y;
        if (worldY > float(CLOUD_ALTITUDE)) continue;
        // Position along the curtain, in blocks; the columns close up around the circle.
        // Closer columns once the amount asks for more drops than a column can hold.
        const float grid = RAIN_AMOUNT > 2.0 ? 0.11 : 0.16;
        float columns = floor(TAU * radius / grid);
        float x = (angle / TAU + 0.5) * columns + lean * mod(worldY, 64.0) / grid;
        float column = floor(x);
        uint ci = uint(mod(column, columns));
        vec3 h = hash33(uvec3(ci, 131u + uint(layer), 9u));
        const float rowHeight = 2.2;
        float fall = (mod(worldY, 256.0) + frameTimeCounter * (8.0 + 3.0 * h.z)) / rowHeight + h.x * 9.0;
        float row = floor(fall);
        vec3 k = hash33(uvec3(ci + (uint(row) & 1023u) * 4096u, 17u + uint(layer), 3u));
        if (k.z > 0.5 * RAIN_AMOUNT * (1.0 + 0.45 * thunderStrength)) continue;
#if RAIN_STYLE == 1
        // Same drops as nearby: the blur of 1/30 s, uniform, 1.5 to 4 mm across, drawn at
        // least half a pixel wide and fading in proportion.
        float speed = 6.0 + 3.5 * h.z;
        float len = speed / 30.0 / rowHeight;
        float y = (fract(fall) - (1.0 - len) * fract(k.y * 7.3)) / len;
        if (y <= 0.0 || y >= 1.0) continue;
        float body = smoothstep(0.0, 0.1, y) * (1.0 - smoothstep(0.9, 1.0, y));
        float pixel = t * pixelAngle;
        float dropR = 0.0008 + 0.0012 * k.x;
        float w = max(dropR, 0.5 * pixel);
        float d = abs(x - column - 0.2 - 0.6 * k.x) * grid;
        coverage += (1.0 - smoothstep(0.35 * w, w, d)) * (dropR / w) * body * (0.6 + 0.4 * k.y);
#else
        float len = (0.5 + 0.7 * k.x) / rowHeight;
        float y = (fract(fall) - (1.0 - len) * fract(k.y * 7.3)) / len;
        if (y <= 0.0 || y >= 1.0) continue;
        float body = smoothstep(0.0, 0.12, y) * (1.0 - smoothstep(0.35, 1.0, y));
        // A drop is thinner than a pixel at this distance: it keeps one pixel and fades.
        float pixel = t * pixelAngle;
        float w = max(0.006, 0.6 * pixel);
        float d = abs(x - column - 0.2 - 0.6 * k.x) * grid;
        float line = (1.0 - smoothstep(0.3 * w, w, d)) * min(1.0, 0.012 / (0.6 * pixel));
        coverage += line * body * (0.55 + 0.45 * k.y);
#endif
    }
    if (coverage <= 0.0) return vec4(0.0);
#if RAIN_STYLE == 1
    {
        vec3 L = rainDropLight(dir, lightDir, lightColor, 1.0, vec3(0.0));
  #ifdef LIGHTNING_FLASH
        L += LIGHTNING_COLOR * lightningFlash(dir * 19.0) * 0.05;
  #endif
        // Thin drops a long way off: a faint streaky veil, not lines.
        return vec4(L, min(coverage * RAIN_STREAK_OPACITY * 0.4, 0.5));
    }
#endif
    // Lit like the drops nearby: the sky seen through a small lens, a glitter towards the
    // sun or the moon, and the lightning.
    vec3 skyBehind = sampleSkyView(normalize(vec3(dir.x, abs(dir.y) + 0.4, dir.z)));
    vec3 light = skyIrradiance(vec3(0.0, 1.0, 0.0)) * 3.0 + skyBehind * 4.2
               + lightColor * (0.1 + 0.8 * pow(saturate(dot(dir, lightDir)), 6.0));
#ifdef LIGHTNING_FLASH
    light += LIGHTNING_COLOR * lightningFlash(dir * 19.0) * 0.12;
#endif
    return vec4(vec3(0.82, 0.87, 0.94) * light, min(coverage, 1.0) * 0.6);
}
#endif

#ifdef USE_LOD
// Water of the far terrain (LOD mods): the same body and the same sky in it as the water
// nearby, without what works in screen space (refraction, reflections of the scene):
// there is nothing to work with out there.
vec3 shadeLodWater(GBuffer g, vec3 behind, vec3 playerPos, vec3 dir, float thickness) {
    vec3 v = -dir;
    vec3 n = g.normal;
    WaterMedium med = waterMedium(linearToSrgb(g.albedo));
    float sunVis = linearStep(0.6, 0.95, g.lightmap.y);
#ifdef WORLD_OVERWORLD
    sunVis *= cloudShadow(playerPos + cameraPosition, lightDir);
#endif
    vec3 ambient = waterAmbient(g.lightmap.y, g.lightmap.x);
    vec3 sun = lightColor * sunVis;
    float d = min(thickness, 64.0);
#if WATER_BODY_SCATTER == 1
    vec3 body = behind * waterTransmittance(med, d) + waterBackInscatter(med, d, ambient, sun * waterSunEntry());
#else
    vec3 body = behind * waterTransmittance(med, d) + waterInscatter(med, d, ambient, sun, WATER_SUN_PHASE);
#endif
    vec3 F = fresnelSchlick(abs(dot(n, v)), vec3(0.02));
    vec3 r = reflect(-v, n);
    r.y = abs(r.y);
    vec3 refl = reflectedSkyWater(r) * skylightFalloff(g.lightmap.y);
    vec3 color = mix(body, refl, F);
    color += sun * specularGGX(n, v, lightDir, roughnessFromSmoothness(g.smoothness), vec3(0.02));
    return color;
}
#endif

#if defined WATER_MIST && defined WORLD_OVERWORLD
// Mist lying on the water at dawn (and thinner at dusk and by night): a layer less than
// two blocks thick that the view crosses on its way to the water. Seen from above it is
// a faint veil, at a grazing angle it hides the far end of the lake. Wisps drift slowly.
vec3 waterMist(vec3 color, vec3 playerPos, vec3 dir, float skyLight) {
    float eyeAbove = -playerPos.y;   // height of the eye above this water
    if (eyeAbove <= 0.05) return color;
    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    float amount = mistFactor(sunDir) * (1.0 - 0.7 * rainStrength) * (0.5 + clamp(humiditySmooth, 0.0, 1.0))
                 * linearStep(0.6, 0.95, skyLight);
    if (amount < 0.01) return color;
    const float thickness = 1.8;
    // Part of the view ray inside the layer.
    float path = min(length(playerPos) * min(thickness, eyeAbove) / eyeAbove, 90.0);
    vec3 wp = playerPos + cameraPosition;
    float t = frameTimeCounter;
    float wisps = valueNoise2(wp.xz * 0.045 + vec2(t * 0.02, t * 0.013)) * 0.65
                + valueNoise2(wp.xz * 0.17 - vec2(t * 0.035, 0.0)) * 0.35;
    float density = 0.05 * WATER_MIST_DENSITY * amount * (0.25 + 0.75 * smoothstep(0.25, 0.75, wisps));
    float f = 1.0 - exp(-density * path);
    // Lit by the sky and by the low sun, brighter towards it (forward scattering).
    vec3 radiance = skyIrradiance(vec3(0.0, 1.0, 0.0)) * 0.8
                  + lightColor * (0.25 + 1.5 * hgPhase(dot(dir, lightDir), 0.6)) * cloudShadow(wp, lightDir);
    return mix(color, radiance, f);
}
#endif

#ifdef GLASS_REFLECTIONS
// Reflection on glass and ice, applied on top of the glass body. A pane has two faces:
// light is reflected by the front one, and again by the back one (2R / (1 + R) in all).
// The scene is found in screen space, then through the voxel volume (RT_REFLECTIONS),
// else the sky; the sun and moon leave a sharp glint. Returns the radiance to mix in
// with weight F.
vec3 glassReflection(GBuffer g, vec3 viewPos0, vec3 playerPos0, vec3 dir, float dither, out vec3 F) {
    vec3 n = g.normal;
    if (dot(n, dir) > 0.0) n = -n;
    vec3 v = -dir;
    bool ice = g.id == MAT_ICE;
    {
        // Real panes are never perfectly flat: drawn glass has slow waves that bend the
        // reflected scenery (most visible at grazing angles), ice is uneven.
        vec3 wp = playerPos0 + cameraPosition;
        vec3 t1 = abs(n.y) > 0.5 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(-n.z, 0.0, n.x));
        vec3 t2 = cross(n, t1);
        vec2 q = vec2(dot(wp, t1), dot(wp, t2));
        float scale = ice ? 2.5 : 0.9;
        vec2 bend = vec2(valueNoise2(q * scale + 13.1), valueNoise2(q * scale + 57.3)) - 0.5;
        float amount = ice ? 0.06 : (g.id == MAT_GLASS ? 0.012 : 0.025);
        n = normalize(n + (t1 * bend.x + t2 * bend.y) * amount);
    }
    float NoV = max(dot(n, v), 1e-4);
    vec3 f0 = vec3(ice ? 0.018 : 0.04);
    vec3 R = fresnelSchlick(NoV, f0);
    F = ice ? R : 2.0 * R / (1.0 + R);
    vec3 r = reflect(dir, n);
    float skyLight = g.lightmap.y;
    vec3 skyR = reflectedSkyWater(r);
    // Occluded by the sky light of the side the viewer stands on (lib/lighting/specular.glsl).
    vec3 refl = skyR * glassSkyVisibility(skyLight, length(viewPos0));
    float ssrA = 0.0;
#if SSR_MODE >= 1
    vec3 hit;
    vec4 ssr = traceScreenSpace(viewPos0, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
    ssrA = ssr.a;
    if (ssr.a > 0.0) refl = mix(refl, fogReflection(ssr.rgb, hit, playerPos0, r), ssr.a);
#endif
#if defined USE_RT_REFLECTIONS || defined USE_GLOSSY_OCCLUSION
    // Without RT_REFLECTIONS (USE_GLOSSY_OCCLUSION) the same ray, untextured.
    if (ssrA < 0.99) {
        float seg, open;
        vec4 rt = rtReflection(playerPos0 + n * 0.02, r, length(viewPos0), smoothstep(0.0, 0.55, skyLight), 0.0, seg, RT_WANT_OPEN_SKY, open);
        if (rt.a > 0.0) refl = mix(refl, applyAtmosphericFog(rt.rgb, r * seg, false, 0.0), rt.a * (1.0 - ssrA));
  #ifdef SPECULAR_OCCLUSION
        // Nothing in the way, open sky out there: the sky is seen in full.
        else if (open > 0.0) refl = mix(refl, skyR, open * (1.0 - ssrA));
  #endif
    }
#endif
    // Sun / moon glint: radiance of the mirror image, divided by F (mixed with weight F).
    vec3 glint = lightColor * sunVisibility(playerPos0, skyLight) * sunSpecular(n, v, lightDir, 0.03, f0, 0.0, vec3(1.0), 0.0);
    return refl + glint * (ice ? 1.0 : 2.0) / max(F, vec3(1e-3));
}
#endif

// Screen-space reflections of smooth opaque surfaces (their sky reflection share was
// left out by deferred lighting, see ssrCoverage).
vec3 opaqueReflections(vec3 color, ivec2 px, vec3 viewPos, vec3 playerPos, vec3 dir, float dither) {
#if SSR_MODE >= 2
    GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
    if (g.id == 0 || g.id == MAT_UNLIT || g.id == MAT_HAND) return color;
    vec3 worldPos = playerPos + cameraPosition;
    Wetness wet = surfaceWetness(worldPos, g.flatNormal, g.lightmap.y, g.id);
    applyWetness(wet, g.porosity, g.albedo, g.smoothness);
    bool metal = isMetal(g.f0);
    // The rain ripples below only ever roughen the surface, and the coverage never grows
    // with roughness: no reflection before them means none after (skips the ripples on
    // every matte pixel in the rain).
    if (ssrCoverage(roughnessFromSmoothness(g.smoothness), metal, g.id, wet.puddle) <= 0.0) return color;
    float unusedSplash;
    vec3 n = wetSurfaceNormal(wet, g.normal, g.flatNormal, worldPos, g.smoothness, unusedSplash);
    float roughness = roughnessFromSmoothness(g.smoothness);
    float share = ssrCoverage(roughness, metal, g.id, wet.puddle);
    if (share <= 0.0) return color;

    vec3 v = -dir;
    vec3 f0 = materialF0(g.f0, g.albedo);
    float NoV = max(dot(n, v), 1e-4);
    vec2 envBrdf = envBrdfApprox(NoV, roughness);
    vec3 specAlbedo = (f0 * envBrdf.x + envBrdf.y) * specularTint(NoV, g.f0, g.albedo);
    // Ambient and horizon occlusion of the lobe, before the ray is jittered (specular.glsl).
    float specAo = envSpecularAo(g.ao, n, g.flatNormal, v, roughness);

    vec3 r = reflect(-v, n);
    // Glossy surfaces: jitter the ray inside the lobe, TAA averages the samples.
    vec2 xi = vec2(dither, ign(gl_FragCoord.xy + 17.0 + float(frameCounter & 63) * 3.1));
    vec3 jitter = vec3(cos(xi.x * TAU), sin(xi.x * TAU), 0.0) * sqrt(xi.y);
    r = normalize(r + (jitter.x * normalize(cross(r, vec3(0.0, 1.0, 0.1))) + jitter.y * normalize(cross(r, vec3(1.0, 0.0, 0.0)))) * roughness * 1.5);
    if (dot(r, g.flatNormal) < 0.0) r = reflect(r, g.flatNormal);

    vec3 sky = mix(reflectedSky(r), skyIrradiance(r), sqrt(roughness));
#ifdef SPECULAR_OCCLUSION
    // Hidden sky: the room around instead (its diffuse sky light, as in deferred lighting).
    float skyVis = skyReflectionVisibility(g.lightmap.y);
    vec3 refl = (sky * skyVis + occludedSkyFill(skyIrradiance(n) * skylightFalloff(g.lightmap.y) * g.ao, skyVis)) * specAo;
#else
    vec3 refl = sky * skyReflectionVisibility(g.lightmap.y) * specAo;
#endif
    vec3 hit;
    vec4 ssr = traceScreenSpace(viewPos, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
    if (ssr.a > 0.0) refl = mix(refl, fogReflection(ssr.rgb, hit, playerPos, r), ssr.a);
#if defined USE_RT_REFLECTIONS || defined USE_GLOSSY_OCCLUSION
    // Rays only where the reflection shows (and, in the light mode, on smooth surfaces).
    // Without RT_REFLECTIONS (USE_GLOSSY_OCCLUSION), the same ray untextured, light mode.
  #if defined RT_ROUGH_REFLECTIONS && defined USE_RT_REFLECTIONS
    const float rtMaxRoughness = 1.0;
  #else
    const float rtMaxRoughness = 0.3;
  #endif
    if (ssr.a < 0.99 && maxOf(specAlbedo) * share > 0.02 && roughness <= rtMaxRoughness) {
        float seg, open;
        vec4 rt = rtReflection(playerPos + g.flatNormal * 0.03, r, length(viewPos), smoothstep(0.0, 0.55, g.lightmap.y), roughness, seg, RT_WANT_OPEN_SKY, open);
        if (rt.a > 0.0) refl = mix(refl, applyAtmosphericFog(rt.rgb, r * seg, false, 0.0) * g.ao, rt.a * (1.0 - ssr.a));
  #ifdef SPECULAR_OCCLUSION
        // Nothing in the way, open sky out there (a window, a door): the sky is seen in full
        // by the smooth surfaces (openSkyWeight).
        else if (open > 0.0) refl = mix(refl, sky * specAo, open * openSkyWeight(roughness) * (1.0 - ssr.a));
  #endif
    }
#endif
    return color + refl * specAlbedo * share;
#else
    return color;
#endif
}

// Camera inside water: absorption + scattering between the eye and the scene.
vec3 underwaterFog(vec3 color, float dist, vec3 dir, vec3 shafts) {
    float eyeSky = eyeSkyLight();
    float eyeBlock = saturate(float(eyeBrightnessSmooth.x) / 240.0);
    vec3 ambient = waterAmbient(eyeSky, eyeBlock);
    vec3 sun = lightColor * eyeSky * eyeSky * shafts;
    // Forward scattering makes the water glow towards the sun.
    float phase = min(hgPhase(dot(dir, lightDir), 0.6) * 4.0 * PI, 6.0);
    vec3 tint = waterScatterTint(srgbToLinear(fogColor));
    return color * waterTransmittance(dist) + waterInscatter(dist, ambient, sun, 0.25 * phase, tint);
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec2 uv = gl_FragCoord.xy / viewSize;
    float depth0 = texelFetch(depthtex0, px, 0).r;
    float depth1 = texelFetch(depthtex1, px, 0).r;
    vec3 viewPos0 = screenToView(uv, depth0);
    vec3 playerPos0 = viewToPlayer(viewPos0);
    vec3 dir = normalize(playerPos0);
    float dither = ignTemporal(gl_FragCoord.xy, frameCounter);
    // Nothing at all behind this pixel: the sky.
    bool sky = depth0 >= 1.0;
#ifdef USE_LOD
    // Nothing drawn by the game, but maybe the far terrain of a LOD mod.
    bool lod = false;
    float lodD0 = 1.0;
    if (sky) {
        lodD0 = lodDepth0(uv);
        if (lodD0 < 1.0) {
            lod = true;
            sky = false;
            playerPos0 = lodScreenToPlayer(uv, lodD0);
            viewPos0 = playerToView(playerPos0);
        }
    }
#endif
    // Distance along the view axis, for the depth-aware upsampling of the half-resolution passes.
    float linearDepth0 = sky ? 1e4 : linearDepth(depth0);
#ifdef USE_LOD
    if (lod) linearDepth0 = -viewPos0.z;
#endif

    vec3 color = texelFetch(colortex0, px, 0).rgb;
    vec4 forward = texelFetch(colortex6, px, 0);
#ifdef USE_UNDERWATER
    if (isEyeInWater == 1) {
        underwaterSetup();
        // A submerged surface in plain view: its daylight came down through the water.
        if (!sky && depth0 >= depth1 && !isHand(depth0)) color *= underwaterDownwelling(uwEyeDepth - playerPos0.y, playerPos0);
    }
#endif

    // Glass reflection, laid over the glass body after the forward blend.
    vec3 glassRefl = vec3(0.0);
    vec3 glassF = vec3(0.0);
    if (depth0 < depth1) {
        GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
        vec3 n = g.normal;
        vec3 v = -dir;
        float NoV = saturate(dot(n, v));
        if (g.id == MAT_WATER) {
            color = shadeWater(g, px, uv, depth0, viewPos0, playerPos0, dir, dither);
#if defined WATER_MIST && defined WORLD_OVERWORLD
            if (isEyeInWater == 0 && g.flatNormal.y > 0.5) color = waterMist(color, playerPos0, dir, g.lightmap.y);
#endif
        } else if (g.id == MAT_STAINED_GLASS || g.id == MAT_GLASS || g.id == MAT_ICE || g.id == MAT_TINTED_GLASS) {
            // Colored transmission: the background is filtered by the glass color.
            float coverage = g.ao; // translucent programs store texture alpha here
#ifdef GLASS_REFRACTION
            // What lies behind is bent on its way through: ice is uneven (frozen ripples,
            // trapped bubbles), and a pane of stained glass is never perfectly flat.
            {
                vec3 wp = playerPos0 + cameraPosition;
                // Coordinates in the plane of the face.
                vec2 q = abs(g.flatNormal.y) > 0.5 ? wp.xz : vec2(wp.x + wp.z, wp.y);
                bool ice = g.id == MAT_ICE;
                float scale = ice ? 5.0 : 1.7;
                vec2 bend = vec2(valueNoise2(q * scale + 3.7), valueNoise2(q * scale + 31.1)) - 0.5;
                if (ice) bend += 0.5 * (vec2(valueNoise2(q * 17.0 + 5.3), valueNoise2(q * 17.0 + 47.9)) - 0.5);
                float behind = depth1 >= 1.0 ? 8.0 : min(distance(viewPos0, screenToView(uv, depth1)), 8.0);
                float amount = (ice ? 0.05 : (g.id == MAT_GLASS ? 0.004 : 0.012)) * behind;
                vec2 refrUv = uv + bend * amount / max(-viewPos0.z, 0.5) * vec2(gbufferProjection[0][0], gbufferProjection[1][1]) * 0.5;
                refrUv = clamp(refrUv, vec2(0.0), vec2(1.0) - 1.0 / viewSize);
                // Never pick something that stands in front of the glass.
                if (texelFetch(depthtex1, ivec2(refrUv * viewSize), 0).r > depth0) {
                    color = textureLod(colortex0, refrUv, 0.0).rgb;
                }
            }
#endif
            vec3 tint = g.id == MAT_TINTED_GLASS ? vec3(0.15) : mix(vec3(1.0), g.albedo, coverage);
            color *= tint;
#ifdef GLASS_REFLECTIONS
            glassRefl = glassReflection(g, viewPos0, playerPos0, dir, dither, glassF);
#else
            vec3 F = fresnelSchlick(NoV, vec3(0.04));
            color = mix(color, sampleSkyView(reflect(-v, n)) * skylightFalloff(g.lightmap.y), F);
#endif
        }
    } else if (depth0 < 1.0 && !isHand(depth0)) {
        color = opaqueReflections(color, px, viewPos0, playerPos0, dir, dither);
    }
#ifdef USE_LOD
    if (lod && isEyeInWater == 0) {
        // Water of the far terrain, over the opaque LODs.
        float lodD1 = lodDepth1(uv);
        if (lodD0 < lodD1) {
            GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
            if (g.id == MAT_WATER) {
                float thickness = lodD1 >= 1.0 ? 64.0 : distance(playerPos0, lodScreenToPlayer(uv, lodD1));
                color = shadeLodWater(g, color, playerPos0, dir, thickness);
  #if defined WATER_MIST && defined WORLD_OVERWORLD
                color = waterMist(color, playerPos0, dir, g.lightmap.y);
  #endif
            }
        }
    }
#endif
#ifdef RAIN_WANT_DROPLETS
    // Droplets thrown up where the drops land on the water and on wet ground, in front of
    // the surface (lib/atmosphere/rain.glsl).
    if (rainStrength > 0.02 && biome_precipitation == 1 && isEyeInWater == 0 && depth0 < 1.0 && !isHand(depth0)
        && dot(playerPos0, playerPos0) < 16.0 * 16.0 && dir.y < -0.02) {
        GBuffer gd = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
        float strength = rainStrength * linearStep(0.87, 0.97, gd.lightmap.y) * (1.0 - smoothstep(10.0, 16.0, length(playerPos0)));
        if (gd.id != MAT_WATER) {
            // Drops bounce off any ground in the rain, more once it is wet.
            bool solid = gd.id != 0 && gd.id != MAT_HAND && !isPlant(gd.id) && depth0 >= depth1;
            Wetness wd = surfaceWetness(playerPos0 + cameraPosition, gd.flatNormal, gd.lightmap.y, gd.id);
            strength *= solid ? 0.5 + 0.5 * saturate(max(wd.wet, wd.puddle) * 2.0) : 0.0;
        }
        if (strength > 0.01 && gd.flatNormal.y > 0.9) {
            float drops = rainDroplets(playerPos0, dir, strength);
            if (drops > 0.0) {
                vec3 block = blocklightFalloff(gd.lightmap.x) * BLOCKLIGHT_INTENSITY * blackbody(float(BLOCKLIGHT_TEMP));
                vec3 L = rainDropLight(dir, lightDir, lightColor, skylightFalloff(gd.lightmap.y), block);
                color = mix(color, L, drops);
            }
        }
    }
#endif
    // Forward translucents (premultiplied alpha).
    color = color * (1.0 - forward.a) + forward.rgb;
    color = mix(color, glassRefl, glassF);

    float dist = sky ? far : length(viewPos0);

#ifdef USE_CLOUDS
    // Clouds in front of the sky / distant terrain.
  #ifdef VOLUMETRIC_CLOUDS
    #if defined USE_VL && CLOUD_QUALITY != 1
    // Clouds and volumetric light are both at half resolution: one set of depth taps
    // and weights for the two (the light is used further down).
    #define VL_UPSAMPLED
    vec4 clouds, vlUpsampled;
    upsampleBilateral2(colortex7, colortex5, gl_FragCoord.xy, linearDepth0, 0.5, clouds, vlUpsampled);
    #else
    vec4 clouds = upsampleBilateral(colortex7, gl_FragCoord.xy, linearDepth0, CLOUD_PASS_SCALE);
    #endif
  #else
    vec4 clouds = vec4(0.0, 0.0, 0.0, 1.0);
    if (sky) {
        vec3 ambient = skyIrradiance(vec3(0.0, 1.0, 0.0));
        vec4 ci = cirrusLayer(dir, lightDir, lightColor, ambient);
        vec4 cu = flatClouds(dir, lightDir, lightColor, ambient);
        clouds = vec4(ci.rgb * cu.a + cu.rgb, ci.a * cu.a);
    }
  #endif
    color = color * clouds.a + clouds.rgb;
  #if defined LIGHTNING_FLASH && LIGHTNING_STYLE == 0
    if (sky) color += LIGHTNING_COLOR * lightningFlash(vec3(0.0)) * 0.004 * saturate(dir.y * 4.0 + 0.3);
  #endif
#endif
#if defined NETHER_EMBERS && defined WORLD_NETHER && NETHER_STYLE == 1
    // Deep Nether: sparks rising from the lava and falling ash (lib/misc/nether_particles.glsl).
    if (isEyeInWater == 0) color = netherParticles(color, dir, dist, skyConstant(SKYC_SH0));
#elif defined NETHER_EMBERS && defined WORLD_NETHER
    // Embers: glowing specks rising in the hot air. They live in a lattice fixed in the
    // world (it only drifts upwards), one ember at most per cell; the view ray walks the
    // cells it crosses and adds the embers it passes close to. Being anchored in the
    // world, they stay put when the player walks, turns or jumps.
    if (isEyeInWater == 0) {
        vec3 embers = vec3(0.0);
        float t = frameTimeCounter;
        const float cellSize = 1.25;
        vec3 o = (cameraPosition - vec3(0.0, t * 0.4, 0.0)) / cellSize;
        float maxT = min(dist, 16.0) / cellSize;
        vec3 cell = floor(o);
        vec3 stepSign = vec3(dir.x < 0.0 ? -1.0 : 1.0, dir.y < 0.0 ? -1.0 : 1.0, dir.z < 0.0 ? -1.0 : 1.0);
        vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-5));
        vec3 tMax = (cell + max(stepSign, 0.0) - o) * stepSign * tDelta;
        for (int i = 0; i < 18; ++i) {
            vec3 h = hash33(uvec3(ivec3(cell) & 2047));
            if (h.z < 0.2) {
                vec3 sway = 0.1 * vec3(sin(t * 0.7 + h.x * 40.0), 0.0, cos(t * 0.6 + h.y * 40.0));
                vec3 toEmber = cell + 0.25 + 0.5 * vec3(h.y, h.x, fract(h.x * 13.7)) + sway - o;
                float along = dot(toEmber, dir);
                if (along > 0.5 / cellSize && along < maxT) {
                    // A few pixels wide whatever the distance, never smaller than a real ember.
                    float r = max(0.012 / cellSize, 0.0024 * along);
                    float d2 = max(dot(toEmber, toEmber) - along * along, 0.0);
                    float glow = exp(-d2 / (r * r));
                    float blink = 0.6 + 0.4 * sin(t * (2.0 + 4.0 * h.x) + h.y * TAU);
                    float fade = smoothstep(0.4, 1.2, along) * (1.0 - smoothstep(10.0 / cellSize, 16.0 / cellSize, along));
                    embers += blackbody(mix(1500.0, 2300.0, h.x)) * (glow * blink * fade);
                }
            }
            // Next cell along the ray.
            float tNext = min(tMax.x, min(tMax.y, tMax.z));
            if (tNext > maxT) break;
            vec3 mask = vec3(tMax.x <= tNext ? 1.0 : 0.0, tMax.y <= tNext && tMax.x > tNext ? 1.0 : 0.0,
                             tMax.z <= tNext && tMax.x > tNext && tMax.y > tNext ? 1.0 : 0.0);
            cell += stepSign * mask;
            tMax += tDelta * mask;
        }
        color += embers * 0.35;
    }
#endif
#if defined AMBIENT_LIFE && defined WORLD_OVERWORLD
    color += ambientLife(dir, dist);
#endif
#if defined RAINBOW && defined WORLD_OVERWORLD
    // Rainbow: while the rain thins out and just after it, with the sun low behind the
    // viewer. Drawn over the sky, the clouds and the far landscape (the drops are in
    // the air between them and the eye).
    {
        float drops = wetness * (1.0 - rainStrength) * step(sunAngle, 0.5) * eyeSkyLight();
        float far0 = sky ? 1.0 : linearStep(60.0, 160.0, dist);
        if (drops * far0 > 0.01 && isEyeInWater == 0) {
            vec3 tintBow = rainbowTint(dir, lightDir);
            color += tintBow * lightColor * (0.22 * drops * far0 * smoothstep(-0.05, 0.08, dir.y));
        }
    }
#endif
    if (isEyeInWater == 1) {
        vec3 shafts = vec3(1.0);
#if defined USE_VL && defined UNDERWATER_RAYS && !defined WORLD_NETHER
  #ifdef VL_UPSAMPLED
        vec4 rays = vlUpsampled;
  #else
        vec4 rays = upsampleBilateral(colortex5, gl_FragCoord.xy, linearDepth0, 0.5);
  #endif
        // Alpha 2 = the VL pass did not run (see below).
        if (rays.a < 1.5) shafts = rays.rgb;
#endif
#ifdef USE_UNDERWATER
  #if defined UNDERWATER_RAYS && !defined USE_VL
        shafts = underwaterShaftsCheap(dir, dist, dither);
  #elif defined USE_SHADOWS
        // No shafts (or the volumetric pass did not run): the sun is seen or not from the eye.
    #if defined USE_VL && defined UNDERWATER_RAYS
        if (rays.a > 1.5)
    #endif
        shafts = vec3(shadowSimple(vec3(0.0)));
  #endif
        color = color * waterTransmittance(uwMed, dist)
              + underwaterInscatter(uwMed, dist, dir, uwEyeDepth, uwAmbientEye, uwSunEye, uwSunDir, shafts) * uwTint;
#else
        color = underwaterFog(color, dist, dir, shafts);
#endif
    } else if (isEyeInWater == 2) {
        // Lava: thick, self-lit.
        color = mix(color, srgbToLinear(fogColor) * 2.5, 1.0 - exp(-dist * 1.6));
    } else if (isEyeInWater == 3) {
        // Powder snow.
        vec3 snow = vec3(0.85, 0.9, 1.0) * (skyIrradiance(vec3(0.0, 1.0, 0.0)) + minimumLight()) * 1.5;
        color = mix(color, snow, 1.0 - exp(-dist * 1.2));
    } else {
#ifdef USE_VL
  #ifdef WORLD_NETHER
        float vlStart = far;
  #else
        float vlStart = shadowDistance * 0.95;
  #endif
  #ifdef VL_UPSAMPLED
        vec4 vl = vlUpsampled;
  #else
        vec4 vl = upsampleBilateral(colortex5, gl_FragCoord.xy, linearDepth0, 0.5);
  #endif
        // The VL pass did not run (disabled program): colortex5 still holds the ambient
        // occlusion of deferred, tagged with alpha 2. Never read that as light.
        if (vl.a > 1.5) vl = vec4(0.0, 0.0, 0.0, 1.0);
        color = color * vl.a + vl.rgb;
#else
        float vlStart = 0.0;
#endif
#if !defined VOLUMETRIC_LIGHT && defined SCREEN_GODRAYS && !defined WORLD_NETHER
        color += screenGodrays(uv, dir);
#endif
        color = applyAtmosphericFog(color, playerPos0, sky, vlStart);
    }
#if LIGHTNING_STYLE == 1 && defined WORLD_OVERWORLD
    // The bolt: its channel, its glow and the halo of the rain around it, dimmed by the
    // haze in front (lib/atmosphere/lightning.glsl). The sky behind brightens with the
    // flash, most towards the bolt.
    if (lightningBoltPosition.w > 0.5 && isEyeInWater == 0) {
        float sceneDist = sky ? 1e5 : length(viewPos0);
        color += lightningBoltLight(dir, sceneDist);
  #ifdef LIGHTNING_FLASH
        if (sky) {
            vec3 toBolt = normalize(lightningBoltPosition.xyz + vec3(0.0, 60.0, 0.0));
            float around = 0.25 + 0.75 * pow(saturate(dot(dir, toBolt) * 0.5 + 0.5), 4.0);
            color += LIGHTNING_COLOR * (lightningFlash(vec3(0.0)) * 0.004 * around * saturate(dir.y * 4.0 + 0.3));
        }
  #endif
    }
#elif defined LIGHTNING_FLASH && defined WORLD_OVERWORLD
    if (lightningBoltPosition.w > 0.5 && isEyeInWater == 0) {
        // Glow of the channel: the air, the rain and the mist around the bolt scatter its
        // light. Distance from the view ray to the vertical line the bolt follows.
        vec3 bolt = lightningBoltPosition.xyz;
        float l = length(dir.xz);
        if (l > 1e-3) {
            float along = dot(bolt.xz, dir.xz) / (l * l);
            if (along > 0.0) {
                float miss = abs(bolt.x * dir.z - bolt.z * dir.x) / l;
                float y = dir.y * along;
                float top = float(CLOUD_ALTITUDE) - cameraPosition.y;
                float inside = smoothstep(bolt.y - 6.0, bolt.y + 2.0, y) * (1.0 - smoothstep(top, top + 40.0, y));
                // The bolt zigzags a few blocks around that line: a soft halo, no hard beam.
                float glow = 0.3 * exp(-miss / 4.5) + 0.1 * exp(-miss / 16.0);
                // Behind a wall only the part of the glow in front of it remains.
                float sceneDist = sky ? 1e5 : length(viewPos0);
                float visible = sceneDist > along ? 1.0 : 0.12;
                color += LIGHTNING_COLOR * (lightningStrokes() * glow * inside * visible * 2.5 * (0.5 + 0.5 * rainStrength));
            }
        }
    }
#endif
#if defined RAIN_DEPTH && defined REALISTIC_RAIN && defined WORLD_OVERWORLD
    if (rainStrength > 0.02 && biome_precipitation == 1 && isEyeInWater == 0) {
        float sceneDist = sky ? 1e5 : length(viewPos0);
        // Only where the view ends on something the rain can reach (or on the sky): a
        // cave wall or the inside of a house have no rain in front of them.
        float open = sky ? 1.0
                   : linearStep(0.5, 0.9, decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0)).lightmap.y);
        if (open > 0.0 && sceneDist > 12.0) {
            vec4 rain = farRain(dir, sceneDist);
            color = mix(color, rain.rgb, rain.a * open * rainStrength);
        }
    }
#endif
#ifdef WORLD_OVERWORLD
    // Rain and snow fall right around the player: over the clouds and the fog.
    vec4 weather = texelFetch(colortex9, px, 0);
    color = color * (1.0 - weather.a) + weather.rgb;
#endif
#ifndef DEBUG_VIEW
    if (any(isnan(color)) || any(isinf(color))) color = vec3(0.0);
    color = min(color, vec3(1e4));
#endif
    outColor = vec4(max(color, 0.0), 1.0);
}
#endif
