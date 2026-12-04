// Volumetric light (god rays), half resolution: raymarch from the camera to the first
// surface, testing the shadow map at each step so leaves and branches carve the rays.
// Runs as `composite` with `scale.composite = 0.5`.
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
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#include "/lib/clouds/clouds.glsl"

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
#ifdef WORLD_END
    mist = 0.6;
#else
    mist = mistFactor(sunDir);
#endif
    // Isotropic in-scatter of skylight: average sky radiance over the sphere.
    ambientRadiance = 0.5 * (skyIrradiance(vec3(0.0, 1.0, 0.0)) + skyIrradiance(vec3(0.0, -1.0, 0.0)));
    float eyeSky = saturate(float(eyeBrightnessSmooth.y) / 240.0);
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

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy) * 2;
    if (px.x >= int(viewWidth) || px.y >= int(viewHeight)) { outVolumetric = vec4(0.0, 0.0, 0.0, 1.0); return; }

    float depth = texelFetch(depthtex0, px, 0).r;
    vec2 uv = (vec2(px) + 0.5) / viewSize;
    vec3 playerPos = viewToPlayer(screenToView(uv, depth));
    float sceneDist = length(playerPos);
    vec3 dir = playerPos / max(sceneDist, 1e-4);

    float maxDist = min(depth >= 1.0 ? 1e4 : sceneDist, shadowDistance * 0.95);
    if (isEyeInWater != 0 || maxDist < 0.1) { outVolumetric = vec4(0.0, 0.0, 0.0, 1.0); return; }

    Medium medium = mediumAt(mist, wetness);
    float mu = dot(dir, lightDir);
    vec3 sunScatter = lightColor * vlPhase(mu);

    // March in shadow clip space: the shadow projection is orthographic, so a straight
    // segment stays straight and only the distortion is applied per step.
    vec3 shadowStart = projectOrtho(shadowProjection, transformPoint(shadowModelView, vec3(0.0)));
    vec3 shadowEnd   = projectOrtho(shadowProjection, transformPoint(shadowModelView, dir * maxDist));

    float jitter = ignTemporal(gl_FragCoord.xy, frameCounter);
    vec3 inscatter = vec3(0.0);
    float transmittance = 1.0;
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
        float sigma = mediumDensity(medium, p.y + cameraPosition.y);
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
        vec3 radiance = sunScatter * visible + ambientRadiance;
        // Energy-conserving integration of a homogeneous segment.
        inscatter += transmittance * radiance * (1.0 - stepT);
        transmittance *= stepT;
    }
    outVolumetric = vec4(inscatter, transmittance);
}
#endif
