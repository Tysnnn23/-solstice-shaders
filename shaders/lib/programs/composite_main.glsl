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
#include "/lib/common/gbuffer.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/atmosphere/fog.glsl"
#include "/lib/atmosphere/celestial.glsl"
#include "/lib/atmosphere/end_sky.glsl"
#include "/lib/atmosphere/sky_extras.glsl"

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
#include "/lib/water/water_optics.glsl"
#include "/lib/water/waves.glsl"
#include "/lib/lighting/wetness.glsl"
#include "/lib/lighting/ssr.glsl"
#if defined SHADOWS && !defined WORLD_NETHER
#define USE_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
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
#endif
#if defined USE_VOXEL_RT && defined RT_REFLECTIONS
#define USE_RT_REFLECTIONS

// rgb = radiance leaving the block hit along -r (not fogged), a = 1 if a block was hit,
// 0 if the ray found nothing (the caller keeps its sky); hitDist = length of the
// reflected segment. skyAccess: sky light of the reflecting surface. roughness widens
// the texture filtering.
vec4 rtReflection(vec3 originPlayer, vec3 r, float viewDist, float skyAccess, float roughness, out float hitDist) {
    hitDist = 0.0;
    vec3 origin = playerToVoxel(originPlayer);
    ivec3 start = ivec3(floor(origin));
    if (!insideVoxelVolume(start)) return vec4(0.0);
    VoxelHit h = traceVoxels(origin, r, RT_STEPS, 2, 0.0);
    if (!h.hit) return vec4(0.0);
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

// Sky seen in the water. Where the reflected direction is on screen and shows the sky,
// the volumetric clouds already rendered for that direction are reused: the reflection
// then matches the real clouds instead of the flat stand-in.
vec3 reflectedSkyWater(vec3 r) {
    vec3 sky = reflectedSky(r);
#if defined USE_CLOUDS && defined VOLUMETRIC_CLOUDS && defined CLOUD_REFLECTIONS
    vec3 rv = mat3(gbufferModelView) * r;
    if (rv.z < -0.05) {
        vec2 suv = viewToScreen(rv * (64.0 / -rv.z)).xy;
        vec2 edge = smoothstep(vec2(0.0), vec2(0.1), suv) * smoothstep(vec2(0.0), vec2(0.1), 1.0 - suv);
        float w = edge.x * edge.y;
        if (w > 0.0 && texelFetch(depthtex0, ivec2(suv * viewSize), 0).r >= 1.0) {
            vec2 cuv = min(suv * CLOUD_PASS_SCALE, vec2(CLOUD_PASS_SCALE) - 1.5 / viewSize);
            vec4 cl = textureLod(colortex7, cuv, 0.0);
            sky = mix(sky, sampleSkyView(r) * cl.a + cl.rgb, w);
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
    vec2 lightUv = viewToScreen(lightView * 100.0).xy;
    const int samples = 12;
    float jitter = ignTemporal(gl_FragCoord.xy, frameCounter);
    vec2 delta = (lightUv - uv) / float(samples);
    float rays = 0.0;
    for (int i = 0; i < samples; ++i) {
        vec2 suv = uv + delta * (float(i) + jitter);
        if (any(lessThan(suv, vec2(0.0))) || any(greaterThan(suv, vec2(1.0)))) break;
        rays += step(1.0, texelFetch(depthtex0, ivec2(suv * viewSize), 0).r);
    }
    rays /= float(samples);
    float mu = dot(dir, lightDir);
    float eyeSky = eyeSkyLight();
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

vec3 shadeWater(GBuffer g, ivec2 px, vec2 uv, float depth0, vec3 viewPos0, vec3 playerPos0, vec3 dir, float dither) {
    bool fromBelow = isEyeInWater == 1;
    vec3 n = g.normal;
    vec3 v = -dir;
    float dist0 = length(viewPos0);
    vec3 tint = waterScatterTint(g.albedo);
    float sunVis = sunVisibility(playerPos0, g.lightmap.y);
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
    float maxThickness = abs(g.flatNormal.y) > 0.5 ? mix(64.0, 1.2, flow) : 1.2;
    waterDepth = min(waterDepth, maxThickness);
    vec3 tiltView = mat3(gbufferModelView) * (n - g.flatNormal);
    vec2 offsetView = tiltView.xy * min(waterDepth, 6.0) * 0.3 * WATER_REFRACTION;
    vec2 refrUv = uv + offsetView / max(-viewPos0.z, 0.5) * vec2(gbufferProjection[0][0], gbufferProjection[1][1]) * 0.5;
    refrUv = clamp(refrUv, vec2(0.0), vec2(1.0) - 1.0 / viewSize);
    float depthR = texelFetch(depthtex1, ivec2(refrUv * viewSize), 0).r;
    if (depthR <= depth0) { refrUv = uv; depthR = depth1; }  // would sample something in front
    vec3 behind = textureLod(colortex0, refrUv, 0.0).rgb;

    vec3 body;
    if (!fromBelow) {
        float d = depthR >= 1.0 ? 64.0 : distance(viewPos0, screenToView(refrUv, depthR));
        d = min(d, maxThickness);
        body = behind * waterTransmittance(d) + waterInscatter(d, ambient, sun, 0.35, tint);
    } else {
        body = behind;  // air above; the water between the eye and the surface is fogged later
        // Snell's window: the whole sky is squeezed into a cone of ~97 degrees overhead.
        vec3 t = refract(dir, -n, 1.33);
        if (depthR >= 1.0 && dot(t, t) > 0.0) {
            body = sampleSkyView(t) + sun * pow(saturate(dot(t, lightDir)), 900.0) * 60.0;
        }
    }

    // --- reflection
    float NoV = abs(dot(n, v));
    vec3 F;
    vec3 refl;
    if (!fromBelow) {
        // Flowing water is churned: it never turns into a mirror at grazing angles.
        F = fresnelSchlick(NoV, vec3(0.02)) * mix(1.0, 0.35, flow);
        vec3 r = reflect(-v, n);
        r.y = abs(r.y);  // steep waves must not reflect the water itself
        refl = reflectedSkyWater(r);
        if (flow > 0.0) refl = mix(refl, skyIrradiance(r), flow * 0.85);
        refl *= skylightFalloff(g.lightmap.y);
        float ssrA = 0.0;
#if SSR_MODE >= 1
        if (flow < 0.9) {
            vec3 hit;
            vec4 ssr = traceScreenSpace(viewPos0, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
            ssrA = ssr.a * (1.0 - flow);
            if (ssr.a > 0.0) refl = mix(refl, fogReflection(ssr.rgb, hit, playerPos0, r), ssrA);
        }
#endif
#ifdef USE_RT_REFLECTIONS
        if (ssrA < 0.99 && flow < 0.9) {
            float seg;
            vec4 rt = rtReflection(playerPos0 + g.flatNormal * 0.02, r, dist0, smoothstep(0.0, 0.55, g.lightmap.y), 0.0, seg);
            if (rt.a > 0.0) refl = mix(refl, applyAtmosphericFog(rt.rgb, r * seg, false, 0.0), rt.a * (1.0 - ssrA) * (1.0 - flow));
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
        refl = waterInscatter(64.0, ambient, sun, 0.35, tint) * mix(0.25, 0.6, saturate(1.0 + r.y * 1.5));
        float ssrA = 0.0;
#if SSR_MODE >= 1
        vec3 hit;
        vec4 ssr = traceScreenSpace(viewPos0, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
        ssrA = ssr.a;
        if (ssr.a > 0.0) {
            float seg = distance(viewToPlayer(screenToView(hit.xy, hit.z)), playerPos0);
            vec3 bed = ssr.rgb * waterTransmittance(seg) + waterInscatter(seg, ambient, sun, 0.35, tint);
            refl = mix(refl, bed, ssr.a);
        }
#endif
#ifdef USE_RT_REFLECTIONS
        if (ssrA < 0.99) {
            float seg;
            vec4 rt = rtReflection(playerPos0 - g.flatNormal * 0.02, r, dist0, smoothstep(0.0, 0.55, g.lightmap.y), 0.0, seg);
            if (rt.a > 0.0) {
                // The block is seen through water: same absorption as the lake bed.
                vec3 bed = rt.rgb * waterTransmittance(seg) + waterInscatter(seg, ambient, sun, 0.35, tint);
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
        float facing = saturate(dot((n - g.flatNormal).xz, -look) * 10.0);
        float low = 1.0 - smoothstep(0.15, 0.7, lightDir.y);
        vec3 glow = waterScattering() / waterExtinction() * tint * waterTransmittance(0.8);
        body += sun * glow * (against * facing * (0.25 + 0.75 * low) * 2.5);
    }
#endif
#if defined WATER_SHORE_FOAM && !defined WORLD_NETHER
    if (!fromBelow && flow < 0.9 && abs(g.flatNormal.y) > 0.5) {
        // Thin water against a shore or a wall: a lace of foam lapping in and out.
        float thick = depth1 >= 1.0 ? 64.0 : distance(viewPos0, screenToView(uv, depth1));
        vec3 wp = playerPos0 + cameraPosition;
        float t = frameTimeCounter;
        float lace = valueNoise2(wp.xz * 2.6 + vec2(t * 0.15, -t * 0.11)) * 0.6
                   + valueNoise2(wp.xz * 6.1 - vec2(t * 0.23, t * 0.05)) * 0.4;
        float lap = 0.5 + 0.5 * sin(thick * 14.0 - t * 1.6 + lace * 5.0);
        float edge = 1.0 - smoothstep(0.05, 0.6 + 0.25 * lap, thick);
        float shore = edge * smoothstep(0.35, 0.65, lace + 0.25 * lap);
        foam = max(foam, shore * 0.7);
    }
#endif
    vec3 color = mix(body, refl, F);
    // Sun / moon glint.
    if (!fromBelow) color += sun * specularGGX(n, v, lightDir, roughnessFromSmoothness(g.smoothness), vec3(0.02));
    // White water: diffuse, lit like a bright matte surface.
    if (foam > 0.0) color = mix(color, vec3(0.85) * (ambient + sun * 0.6), foam);
    return color;
}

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
    float NoV = max(dot(n, v), 1e-4);
    bool ice = g.id == MAT_ICE;
    vec3 f0 = vec3(ice ? 0.018 : 0.04);
    vec3 R = fresnelSchlick(NoV, f0);
    F = ice ? R : 2.0 * R / (1.0 + R);
    vec3 r = reflect(dir, n);
    float skyLight = g.lightmap.y;
    vec3 refl = reflectedSky(r) * skylightFalloff(skyLight);
    float ssrA = 0.0;
#if SSR_MODE >= 1
    vec3 hit;
    vec4 ssr = traceScreenSpace(viewPos0, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
    ssrA = ssr.a;
    if (ssr.a > 0.0) refl = mix(refl, fogReflection(ssr.rgb, hit, playerPos0, r), ssr.a);
#endif
#ifdef USE_RT_REFLECTIONS
    if (ssrA < 0.99) {
        float seg;
        vec4 rt = rtReflection(playerPos0 + n * 0.02, r, length(viewPos0), smoothstep(0.0, 0.55, skyLight), 0.0, seg);
        if (rt.a > 0.0) refl = mix(refl, applyAtmosphericFog(rt.rgb, r * seg, false, 0.0), rt.a * (1.0 - ssrA));
    }
#endif
    // Sun / moon glint: radiance of the mirror image, divided by F (mixed with weight F).
    vec3 glint = lightColor * sunVisibility(playerPos0, skyLight) * specularGGX(n, v, lightDir, 0.03, f0);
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
    vec3 n = wetSurfaceNormal(wet, g.normal, g.flatNormal, worldPos);
    float roughness = roughnessFromSmoothness(g.smoothness);
    bool metal = isMetal(g.f0);
    float share = ssrCoverage(roughness, metal, g.id, wet.puddle);
    if (share <= 0.0) return color;

    vec3 v = -dir;
    vec3 f0 = materialF0(g.f0, g.albedo);
    float NoV = max(dot(n, v), 1e-4);
    vec2 envBrdf = envBrdfApprox(NoV, roughness);
    vec3 specAlbedo = f0 * envBrdf.x + envBrdf.y;

    vec3 r = reflect(-v, n);
    // Glossy surfaces: jitter the ray inside the lobe, TAA averages the samples.
    vec2 xi = vec2(dither, ign(gl_FragCoord.xy + 17.0 + float(frameCounter & 63) * 3.1));
    vec3 jitter = vec3(cos(xi.x * TAU), sin(xi.x * TAU), 0.0) * sqrt(xi.y);
    r = normalize(r + (jitter.x * normalize(cross(r, vec3(0.0, 1.0, 0.1))) + jitter.y * normalize(cross(r, vec3(1.0, 0.0, 0.0)))) * roughness * 1.5);
    if (dot(r, g.flatNormal) < 0.0) r = reflect(r, g.flatNormal);

    vec3 refl = mix(reflectedSky(r), skyIrradiance(r), sqrt(roughness)) * skylightFalloff(g.lightmap.y) * g.ao;
    vec3 hit;
    vec4 ssr = traceScreenSpace(viewPos, mat3(gbufferModelView) * r, dither, depthtex1, colortex0, hit);
    if (ssr.a > 0.0) refl = mix(refl, fogReflection(ssr.rgb, hit, playerPos, r), ssr.a);
#ifdef USE_RT_REFLECTIONS
    if (ssr.a < 0.99) {
        float seg;
        vec4 rt = rtReflection(playerPos + g.flatNormal * 0.03, r, length(viewPos), smoothstep(0.0, 0.55, g.lightmap.y), roughness, seg);
        if (rt.a > 0.0) refl = mix(refl, applyAtmosphericFog(rt.rgb, r * seg, false, 0.0) * g.ao, rt.a * (1.0 - ssr.a));
    }
#endif
    return color + refl * specAlbedo * share;
#else
    return color;
#endif
}

// Camera inside water: absorption + scattering between the eye and the scene.
vec3 underwaterFog(vec3 color, float dist, vec3 dir, float shafts) {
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

    vec3 color = texelFetch(colortex0, px, 0).rgb;
    vec4 forward = texelFetch(colortex6, px, 0);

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
        } else if (g.id == MAT_STAINED_GLASS || g.id == MAT_GLASS || g.id == MAT_ICE || g.id == MAT_TINTED_GLASS) {
            // Colored transmission: the background is filtered by the glass color.
            float coverage = g.ao; // translucent programs store texture alpha here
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
    // Forward translucents (premultiplied alpha).
    color = color * (1.0 - forward.a) + forward.rgb;
    color = mix(color, glassRefl, glassF);

    float dist = depth0 >= 1.0 ? far : length(viewPos0);

#ifdef USE_CLOUDS
    // Clouds in front of the sky / distant terrain.
  #ifdef VOLUMETRIC_CLOUDS
    vec4 clouds = upsampleBilateral(colortex7, gl_FragCoord.xy, depth0 >= 1.0 ? 1e4 : linearDepth(depth0), CLOUD_PASS_SCALE);
  #else
    vec4 clouds = vec4(0.0, 0.0, 0.0, 1.0);
    if (depth0 >= 1.0) {
        vec3 ambient = skyIrradiance(vec3(0.0, 1.0, 0.0));
        vec4 ci = cirrusLayer(dir, lightDir, lightColor, ambient);
        vec4 cu = flatClouds(dir, lightDir, lightColor, ambient);
        clouds = vec4(ci.rgb * cu.a + cu.rgb, ci.a * cu.a);
    }
  #endif
    color = color * clouds.a + clouds.rgb;
  #ifdef LIGHTNING_FLASH
    if (depth0 >= 1.0) color += LIGHTNING_COLOR * lightningFlash(vec3(0.0)) * 0.004 * saturate(dir.y * 4.0 + 0.3);
  #endif
#endif
#if defined NETHER_EMBERS && defined WORLD_NETHER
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
        float far0 = depth0 >= 1.0 ? 1.0 : linearStep(60.0, 160.0, dist);
        if (drops * far0 > 0.01 && isEyeInWater == 0) {
            vec3 tintBow = rainbowTint(dir, lightDir);
            color += tintBow * lightColor * (0.22 * drops * far0 * smoothstep(-0.05, 0.08, dir.y));
        }
    }
#endif
    if (isEyeInWater == 1) {
        float shafts = 1.0;
#if defined USE_VL && defined UNDERWATER_RAYS && !defined WORLD_NETHER
        vec4 rays = upsampleBilateral(colortex5, gl_FragCoord.xy, depth0 >= 1.0 ? 1e4 : linearDepth(depth0), 0.5);
        // Alpha 2 = the VL pass did not run (see below).
        if (rays.a < 1.5) shafts = rays.r;
#endif
        color = underwaterFog(color, dist, dir, shafts);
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
        vec4 vl = upsampleBilateral(colortex5, gl_FragCoord.xy, depth0 >= 1.0 ? 1e4 : linearDepth(depth0), 0.5);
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
        color = applyAtmosphericFog(color, playerPos0, depth0 >= 1.0, vlStart);
    }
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
