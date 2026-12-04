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
#include "/lib/common/gbuffer.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/atmosphere/celestial.glsl"

#ifdef VSH
flat out vec3 sunDir;
flat out vec3 moonDir;
flat out vec3 lightDir;
flat out vec3 lightColor;
flat out vec3 sunTransmittance;
flat out vec3 zenithTransmittance;

void main() {
    gl_Position = ftransform();
    sunDir   = normalize(mat3(gbufferModelViewInverse) * sunPosition);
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

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D depthtex0;

flat in vec3 sunDir;
flat in vec3 moonDir;
flat in vec3 lightDir;
flat in vec3 lightColor;
flat in vec3 sunTransmittance;
flat in vec3 zenithTransmittance;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

vec3 renderSky(vec3 dir) {
#if defined WORLD_NETHER
    return sampleSkyLut(dir);
#elif defined WORLD_END
    return sampleSkyLut(dir) + starField(dir, vec3(0.0, 1.0, 0.0)) * 0.6;
#endif
    vec3 sky = sampleSkyLut(dir);
    float horizonFade = smoothstep(-0.02, 0.02, dir.y);
    // Approximate view transmittance from the zenith one (plane-parallel air mass).
    vec3 viewT = pow(zenithTransmittance, vec3(1.0 / max(dir.y, 0.035))) * horizonFade;
    sky += sunDisk(dir, sunDir, sunTransmittance * horizonFade);
    sky += moonDisk(dir, moonDir, viewT);
    sky += starField(dir, sunDir) * viewT * (1.0 - rainStrength);
    return sky;
}

vec3 shadeOpaque(GBuffer g, vec3 playerPos, vec3 viewDirWorld) {
    vec3 v = -viewDirWorld;
    vec3 n = g.normal;
    float roughness = roughnessFromSmoothness(g.smoothness);
    bool metal = isMetal(g.f0);
    vec3 f0 = materialF0(g.f0, g.albedo);
    float NoV = max(dot(n, v), 1e-4);
    float ao = mix(1.0, g.ao, VANILLA_AO);

    if (g.id == MAT_UNLIT) return g.albedo * 0.5;

    // Direct light (sun or moon). Shadows arrive in phase 2.
    float NoL = dot(n, lightDir);
    float shadow = 1.0;
    vec3 direct = lightColor * shadow;

    vec3 diffuse = direct * saturate(NoL);
    // Ambient sky light, occluded by the skylight lightmap and AO.
    diffuse += skyIrradiance(n) * skylightFalloff(g.lightmap.y) * ao;
    // Block light (single warm color until phase 4).
    vec3 blockLight = blackbody(float(BLOCKLIGHT_TEMP)) * BLOCKLIGHT_INTENSITY * blocklightFalloff(g.lightmap.x) * ao;
    diffuse += blockLight;
    diffuse += minimumLight() * ao;

    vec2 envBrdf = envBrdfApprox(NoV, roughness);
    vec3 specAlbedo = f0 * envBrdf.x + envBrdf.y;
    vec3 color = metal ? vec3(0.0) : g.albedo * diffuse * (1.0 - specAlbedo);

    // Specular highlight from the sun/moon.
    color += direct * specularGGX(n, v, lightDir, roughness, f0);

    // Sky reflection (no SSR yet), occluded by the skylight.
    vec3 r = reflect(-v, n);
    r.y = abs(r.y) * 0.5 + r.y * 0.5; // avoid sampling the dark ground for grazing reflections
    vec3 envSky = mix(sampleSkyLut(r), skyIrradiance(r), sqrt(roughness));
    color += envSky * specAlbedo * skylightFalloff(g.lightmap.y) * ao;
    // Nearby block lights seen in glossy surfaces (keeps metals readable in caves).
    color += (blockLight + minimumLight() * ao) * specAlbedo;

    // Emission.
    color += g.albedo * g.emission * EMISSION_STRENGTH;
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
    vec3 color;
    if (g.id == 0 || depth >= 1.0) {
        color = renderSky(dir);
    } else {
        color = shadeOpaque(g, playerPos, dir);
    }
    outColor = vec4(max(color, 0.0), 1.0);
}
#endif
