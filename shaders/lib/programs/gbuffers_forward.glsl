// Forward-shaded programs drawn after the deferred passes: translucent terrain
// (water, glass, ice...), particles, weather, emissive overlays.
// Variants: PROG_TRANSLUCENT, PROG_PARTICLES, PROG_WEATHER, PROG_EMISSIVE, PROG_LIGHTNING,
//           PROG_GLINT, PROG_DAMAGE, PROG_CLOUDS, PROG_SKY.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/taa_jitter.glsl"
#include "/lib/common/space.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"

#ifdef VSH
in vec4 mc_Entity;
in vec4 at_tangent;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 vertexColor;
out vec3 worldNormal;
out vec3 playerPos;
flat out int materialId;
flat out vec3 lightDir;
flat out vec3 lightColor;

void main() {
#ifdef PROG_SKY
    gl_Position = vec4(-10.0, -10.0, -10.0, 1.0);
    return;
#endif
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp((lmcoord - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0);
    lmcoord.y = skyLightmap(lmcoord.y);
    vertexColor = gl_Color;

    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    playerPos = viewToPlayer(viewPos);
    worldNormal = mat3(gbufferModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);

#ifdef PROG_TRANSLUCENT
    materialId = int(mc_Entity.x + 0.5);
    if (materialId < MAT_WATER || materialId > MAT_TINTED_GLASS) {
        materialId = (materialId == MAT_NETHER_PORTAL_LIGHT) ? MAT_NETHER_PORTAL : MAT_GLASS;
    }
#else
    materialId = MAT_PARTICLE;
#endif

    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightColor = skyConstant(SKYC_LIGHT);

    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    gl_Position.xy += taaClipOffset(frameCounter, viewSize) * gl_Position.w;
}
#endif

#ifdef FSH
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/blocklight.glsl"
#include "/lib/water/waves.glsl"

uniform sampler2D gtexture;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 vertexColor;
in vec3 worldNormal;
in vec3 playerPos;
flat in int materialId;
flat in vec3 lightDir;
flat in vec3 lightColor;

#ifdef PROG_TRANSLUCENT
/* RENDERTARGETS: 6,1,2 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outGbufferA;
layout(location = 2) out vec4 outGbufferB;
#else
/* RENDERTARGETS: 6 */
layout(location = 0) out vec4 outColor;
#endif

vec3 ambientAndBlock(vec3 n, vec2 lm) {
    vec3 light = skyIrradiance(n) * skylightFalloff(lm.y) + minimumLight();
    light += blockLighting(lm.x, playerPos, n, n);
#ifdef HAND_LIGHT
    light += handLighting(playerPos, n);
#endif
    return light;
}

void main() {
#ifdef PROG_SKY
    discard;
#else
    vec4 albedo = texture(gtexture, texcoord);
  #ifdef TERRAIN_VERTEX
    // separateAo: vertex alpha is ambient occlusion, not opacity.
    albedo.rgb *= vertexColor.rgb;
  #else
    albedo *= vertexColor;
  #endif

  #if defined PROG_CLOUDS
    #ifndef VANILLA_CLOUDS
    discard;
    #endif
    vec3 c = srgbToLinear(albedo.rgb);
    outColor = vec4(c * (skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.5 + lightColor * 0.4), albedo.a * 0.85);

  #elif defined PROG_LIGHTNING
    // The bolt is untextured: vertex color only, very bright, additive.
    outColor = vec4(vertexColor.rgb * vec3(0.8, 0.9, 1.25) * 60.0 * vertexColor.a, 0.0);
    return;

  #elif defined PROG_EMISSIVE || defined PROG_GLINT
    if (albedo.a < 0.01) discard;
    vec3 c = srgbToLinear(albedo.rgb) * EMISSION_STRENGTH;
    #ifdef PROG_GLINT
    c *= 0.4;
    #endif
    outColor = vec4(c * albedo.a, albedo.a);

  #elif defined PROG_DAMAGE
    if (albedo.a < 0.01) discard;
    // Vanilla multiplies the crack texture over the block: emulate by darkening.
    outColor = vec4(vec3(0.0), (1.0 - luminance(albedo.rgb)) * albedo.a * 0.6);

  #elif defined PROG_WEATHER
    if (albedo.a < 0.01) discard;
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 light = skyIrradiance(vec3(0.0, 1.0, 0.0)) * 1.6 * skylightFalloff(lmcoord.y) + lightColor * 0.15;
    outColor = vec4(c * light, albedo.a * 0.35);

  #elif defined PROG_PARTICLES
    if (albedo.a < 0.1) discard;
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 light = lightColor * 0.6 + ambientAndBlock(vec3(0.0, 1.0, 0.0), lmcoord);
    outColor = vec4(c * light, albedo.a);

  #elif defined PROG_TRANSLUCENT
    if (albedo.a < 0.01) discard;
    int id = materialId;
    vec3 n = normalize(worldNormal);
    if (!gl_FrontFacing) n = -n;
    vec3 c = srgbToLinear(albedo.rgb);

    vec3 forward = vec3(0.0);
    float alpha = albedo.a;
    vec3 flatN = n;
    if (id == MAT_WATER) {
        // Water is fully shaded in composite (refraction, absorption, reflections).
        alpha = 0.0;
        if (abs(n.y) > 0.5) {
            float exposed = linearStep(0.87, 0.97, lmcoord.y);
            vec3 wn = waterNormal(playerPos + cameraPosition, length(playerPos), exposed);
            n = n.y > 0.0 ? wn : -wn;
        }
    } else {
        vec3 diffuse = lightColor * saturate(dot(n, lightDir)) + ambientAndBlock(n, lmcoord);
        forward = c * diffuse;
        if (id == MAT_NETHER_PORTAL) forward += c * EMISSION_STRENGTH * 0.6;
        // Glass transmits most light: the visible "body" color is weaker than its alpha.
        if (id == MAT_GLASS || id == MAT_STAINED_GLASS || id == MAT_ICE) alpha *= 0.45;
    }
    outColor = vec4(forward, alpha);

    // G-buffer data for composite (blending disabled for these buffers).
    float smoothness = id == MAT_WATER ? 0.98 : 0.95;
    outGbufferA = vec4(
        pack2x8(albedo.r, albedo.g),
        pack2x8(albedo.b, float(id) / 255.0),
        pack2x8(lmcoord),
        pack2x8(albedo.a, encodeNormalByte(flatN))
    );
    outGbufferB = vec4(encodeNormal(n), pack2x8(smoothness, 0.04), pack2x8(0.0, 0.0));
  #else
    discard;
  #endif
#endif
}
#endif
