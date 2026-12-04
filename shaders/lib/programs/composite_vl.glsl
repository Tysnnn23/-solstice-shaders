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

#if defined USE_FLOOD && defined FOG_BLOCKLIGHT
#define FOG_FLOOD
// Flood values -> in-scattered radiance (the flood has an arbitrary scale, see
// shadowcomp_flood.glsl; tuned so a torch makes a halo of a few blocks).
const float FOG_FLOOD_GAIN = 2.0;
#endif

#ifdef VSH
flat out vec3 lightDir;
flat out vec3 lightColor;
flat out vec3 ambientRadiance;
flat out float mist;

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
    ambientRadiance *= eyeSky * eyeSky;
}
#endif

#ifdef FSH
uniform sampler2D depthtex0;

flat in vec3 lightDir;
flat in vec3 lightColor;
flat in vec3 ambientRadiance;
flat in float mist;

/* RENDERTARGETS: 5 */
layout(location = 0) out vec4 outVolumetric;

// Light of nearby block lights scattered by the medium at a camera-relative position.
vec3 fogBlockLight(vec3 p) {
#ifdef FOG_FLOOD
    vec3 f = floodLightAt(p).rgb;
    // The flood decays like exp(-r/6)/r, slower than real inverse-square light: cut its
    // weak tail so only the air close to a source glows (no warm veil over a whole night).
    float l = luminance(f);
    return f * (saturate((l - 0.012) / max(l, 1e-6)) * FOG_FLOOD_GAIN);
#else
    return vec3(0.0);
#endif
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy) * 2;
    if (px.x >= int(viewWidth) || px.y >= int(viewHeight) || isEyeInWater != 0) {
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
    vec3 sunScatter = lightColor * vlPhase(mu);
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
        if (sigma < 1e-7) continue;

        vec3 sc = mix(shadowStart, shadowEnd, t / maxDist);
        vec3 coord = distortShadowClip(sc) * 0.5 + 0.5;
        float visible = 1.0;
        if (max(abs(sc.x), abs(sc.y)) < 1.0) visible = compareOpaque(vec3(coord.xy, coord.z - 1e-4));
  #ifdef WORLD_OVERWORLD
        // Cloud shadows carve shafts in the haze (only every other step: they are smooth).
        if (visible > 0.0 && (i & 1) == 0) cloudVis = cloudShadow(p + cameraPosition, lightDir);
        visible *= cloudVis;
  #endif

        float stepT = exp(-sigma * dt);
        vec3 radiance = (sunScatter * visible + ambientRadiance + fogBlockLight(p)) * albedo;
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
