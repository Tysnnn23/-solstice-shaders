// Opaque g-buffer writer: terrain, entities, block entities, hand, lines.
// No lighting here: deferred passes light everything from colortex1/2.
// Variants: PROG_TERRAIN, PROG_ENTITIES, PROG_BLOCK, PROG_HAND, PROG_BASIC.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/taa_jitter.glsl"
#include "/lib/common/waving.glsl"

// Parallax occlusion mapping: terrain only, needs the tangent frame.
#if defined POM && defined NORMAL_MAPPING && defined PROG_TERRAIN
#define USE_POM
#endif

#ifdef VSH
in vec4 mc_Entity;
in vec4 at_tangent;
in vec2 mc_midTexCoord;

uniform int entityId;
uniform int blockEntityId;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 vertexColor;
out vec3 worldNormal;
out vec4 worldTangent;
flat out int materialId;
#ifdef USE_POM
out vec4 spriteBounds;  // xy = corner of the sprite in the atlas, zw = its size
out vec3 scenePos;
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp((lmcoord - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0);
    lmcoord.y = skyLightmap(lmcoord.y);
    vertexColor = gl_Color;

    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;

#if defined PROG_TERRAIN
    materialId = int(mc_Entity.x + 0.5);
    if (materialId <= 0 || materialId > 255) materialId = MAT_DEFAULT;
    if (isWaving(materialId)) {
        vec3 playerPos = transformPoint(gbufferModelViewInverse, viewPos);
        float isTop = texcoord.y < mc_midTexCoord.y ? 1.0 : 0.0;
        playerPos += wavingOffset(playerPos + cameraPosition, materialId, isTop);
        viewPos = transformPoint(gbufferModelView, playerPos);
    }
#elif defined PROG_BLOCK
    materialId = blockEntityId > 0 && blockEntityId < 256 ? blockEntityId : MAT_DEFAULT;
#elif defined PROG_ENTITIES
    materialId = entityId > 0 && entityId < 256 ? entityId : MAT_ENTITY;
#elif defined PROG_HAND
    materialId = MAT_HAND;
#else
    materialId = MAT_UNLIT;
#endif

    vec3 viewNormal = normalize(gl_NormalMatrix * gl_Normal);
    worldNormal = mat3(gbufferModelViewInverse) * viewNormal;
    vec3 viewTangent = normalize(gl_NormalMatrix * at_tangent.xyz);
    worldTangent = vec4(mat3(gbufferModelViewInverse) * viewTangent, at_tangent.w < 0.0 ? -1.0 : 1.0);

#ifdef USE_POM
    vec2 mid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord, 0.0, 1.0)).xy;
    vec2 halfSize = abs(texcoord - mid);
    spriteBounds = vec4(mid - halfSize, halfSize * 2.0);
    scenePos = transformPoint(gbufferModelViewInverse, viewPos);
#endif

    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    gl_Position.xy += taaClipOffset(frameCounter, viewSize) * gl_Position.w;
}
#endif

#ifdef FSH
#include "/lib/lighting/material.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform vec4 entityColor;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 vertexColor;
in vec3 worldNormal;
in vec4 worldTangent;
flat in int materialId;

/* RENDERTARGETS: 1,2 */
layout(location = 0) out vec4 outGbufferA;
layout(location = 1) out vec4 outGbufferB;

#ifdef USE_POM
in vec4 spriteBounds;
in vec3 scenePos;

// Parallax occlusion mapping. LabPBR stores the height in the alpha of the normal
// texture (1 = top of the surface, 0 = deepest). The view ray is marched down through
// the height field inside the sprite, wrapping at its borders.
// viewTs: surface-to-eye direction in tangent space (x along +u, y along +v).
vec2 parallaxCoord(vec2 uv, vec3 viewTs, vec2 dx, vec2 dy, float strength) {
    vec2 local = (uv - spriteBounds.xy) / spriteBounds.zw;
    // One sprite is one block: the offset in sprite units is the offset in blocks.
    vec2 stepUv = -viewTs.xy / max(viewTs.z, 0.15) * (POM_DEPTH * strength / float(POM_STEPS));
    float stepH = 1.0 / float(POM_STEPS);
    float rayH = 1.0;
    float h = textureGrad(normals, uv, dx, dy).a;
    float prevH = h;
    vec2 p = local;
    for (int i = 0; i < POM_STEPS && rayH > h; ++i) {
        prevH = h;
        rayH -= stepH;
        p += stepUv;
        h = textureGrad(normals, spriteBounds.xy + fract(p) * spriteBounds.zw, dx, dy).a;
    }
    // Refine between the last two samples (secant).
    float after = h - rayH;
    float before = prevH - (rayH + stepH);
    p -= stepUv * saturate(after / max(after - before, 1e-5));
    return spriteBounds.xy + fract(p) * spriteBounds.zw;
}
#endif

void main() {
    vec2 coord = texcoord;
#ifdef USE_POM
    vec2 dx = dFdx(texcoord), dy = dFdy(texcoord);
    {
        float dist = length(scenePos);
        float strength = 1.0 - smoothstep(0.6 * float(POM_DISTANCE), float(POM_DISTANCE), dist);
        bool plant = materialId >= MAT_GRASS && materialId <= MAT_VINE;
        // No height map (alpha = 1, also the default without a resource pack): nothing to do.
        if (strength > 0.0 && !plant && textureGrad(normals, texcoord, dx, dy).a < 0.996) {
            vec3 fn = normalize(worldNormal);
            vec3 t = normalize(worldTangent.xyz - fn * dot(worldTangent.xyz, fn));
            vec3 b = cross(t, fn) * worldTangent.w;
            vec3 v = normalize(-scenePos);
            vec3 viewTs = vec3(dot(v, t), dot(v, b), dot(v, fn));
            if (viewTs.z > 0.0) coord = parallaxCoord(texcoord, viewTs, dx, dy, strength);
        }
    }
    #define SAMPLE_ATLAS(tex) textureGrad(tex, coord, dx, dy)
#else
    #define SAMPLE_ATLAS(tex) texture(tex, coord)
#endif
    vec4 albedo = SAMPLE_ATLAS(gtexture);
#if defined PROG_TERRAIN
    // separateAo: rgb = biome tint, a = vanilla ambient occlusion.
    float vanillaAo = vertexColor.a;
    albedo.rgb *= vertexColor.rgb;
#else
    float vanillaAo = 1.0;
    albedo *= vertexColor;
#endif
#if defined PROG_BASIC
    albedo = vertexColor;
#endif
    if (albedo.a < 0.1) discard;

#if defined PROG_ENTITIES
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
#endif

    int id = materialId;
    vec3 flatNormal = normalize(worldNormal);
    if (!gl_FrontFacing && id >= MAT_GRASS && id <= MAT_VINE) flatNormal = -flatNormal;
    vec3 normal = flatNormal;

#if defined NORMAL_MAPPING && !defined PROG_BASIC
    vec3 nTex = SAMPLE_ATLAS(normals).rgb;
    if (nTex.r + nTex.g > 0.01) {
        vec2 nxy = nTex.rg * 2.0 - 1.0;
        vec3 nTs = vec3(nxy, sqrt(max(1.0 - dot(nxy, nxy), 0.0)));
        vec3 t = normalize(worldTangent.xyz - flatNormal * dot(worldTangent.xyz, flatNormal));
        // Iris: at_tangent.w is +1 when +v runs along cross(tangent, normal). LabPBR
        // normals are in the DirectX convention (green points towards +v).
        vec3 b = cross(t, flatNormal) * worldTangent.w;
        vec3 mapped = mat3(t, b, flatNormal) * nTs;
        if (dot(mapped, mapped) > 0.01) normal = normalize(mapped);
        vanillaAo *= mix(1.0, nTex.b, NORMAL_MAP_AO);
    }
#endif

    vec3 albedoLinear = srgbToLinear(albedo.rgb);
#if defined PROG_BASIC
    Material mat = Material(0.0, 0.0, 0.0, 0.0, 0.0);
#else
    Material mat = readMaterial(SAMPLE_ATLAS(specular), id, albedo.rgb);
#endif

    // Lightmap with a tiny dither to avoid banding from the 8-bit storage.
    vec2 lm = lmcoord;

    outGbufferA = vec4(
        pack2x8(albedo.r, albedo.g),
        pack2x8(albedo.b, float(id) / 255.0),
        pack2x8(lm),
        pack2x8(vanillaAo, encodeNormalByte(flatNormal))
    );
    vec2 n = encodeNormal(normal);
    outGbufferB = vec4(
        n,
        pack2x8(mat.smoothness, mat.f0),
        pack2x8(mat.emission, pack2x4(vec2(mat.sss, mat.porosity)))
    );
}
#endif
