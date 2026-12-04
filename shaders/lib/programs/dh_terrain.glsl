// Far terrain drawn by Distant Horizons. Iris runs these programs when the mod is there:
// dh_terrain (opaque LODs), dh_water (PROG_DH_WATER: translucent LODs) and dh_generic
// (other objects of the mod, same output). A LOD is a plain colored face: no texture, no
// normal map. It is written in the same g-buffer as the game's terrain, so the deferred
// and composite passes light it, fog it and shade its water like everything else
// (lib/common/lod.glsl). No dh_shadow program: LODs cast no shadow.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/taa_jitter.glsl"

#ifdef VSH
out vec2 lmcoord;
out vec4 vertexColor;
out vec3 worldNormal;
out vec3 playerPos;
flat out int materialId;

void main() {
    // Iris hands the DH light levels over as (level + 0.5) / 16.
    lmcoord = clamp((gl_MultiTexCoord1.xy - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0);
    lmcoord.y = skyLightmap(lmcoord.y);
    vertexColor = gl_Color;

    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    playerPos = transformPoint(gbufferModelViewInverse, viewPos);
    worldNormal = mat3(gbufferModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);

    // DH only tells broad families of blocks apart.
    int m = dhMaterialId;
    materialId = MAT_DEFAULT;
    if (m == DH_BLOCK_LEAVES) materialId = MAT_LEAVES;
    else if (m == DH_BLOCK_WATER) materialId = MAT_WATER;
    else if (m == DH_BLOCK_SNOW) materialId = MAT_SNOW;
    else if (m == DH_BLOCK_SAND) materialId = MAT_SAND;
    else if (m == DH_BLOCK_METAL) materialId = MAT_METAL;
    else if (m == DH_BLOCK_LAVA) materialId = MAT_LAVA_LIGHT;
    else if (m == DH_BLOCK_ILLUMINATED) materialId = MAT_GLOWSTONE;

    gl_Position = gl_ProjectionMatrix * vec4(viewPos, 1.0);
    gl_Position.xy += taaClipOffset(frameCounter, viewSize) * gl_Position.w;
}
#endif

#ifdef FSH
#include "/lib/lighting/material.glsl"

in vec2 lmcoord;
in vec4 vertexColor;
in vec3 worldNormal;
in vec3 playerPos;
flat in int materialId;

#ifdef PROG_DH_WATER
/* RENDERTARGETS: 6,1,2 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outGbufferA;
layout(location = 2) out vec4 outGbufferB;
#else
/* RENDERTARGETS: 1,2 */
layout(location = 0) out vec4 outGbufferA;
layout(location = 1) out vec4 outGbufferB;
#endif

void main() {
#ifndef LOD_TERRAIN
    // Option off: the far terrain is not drawn at all.
    discard;
#endif
    // The game draws its own terrain up to its render distance, over the LODs: they
    // only need to start a little before it ends. The chunks are whole columns, hence
    // the horizontal distance.
#ifndef PROG_DH_GENERIC
    if (length(playerPos.xz) < max(far - 24.0, far * 0.8)) discard;
#endif

    int id = materialId;
    vec3 n = normalize(worldNormal);
    vec3 albedo = vertexColor.rgb;
#ifdef PROG_DH_WATER
    if (id == MAT_WATER) {
        // Shaded in composite like the water nearby. The waves are far smaller than a
        // pixel out there: a flat surface, their slopes folded into its roughness.
        outColor = vec4(0.0);
        outGbufferA = vec4(pack2x8(albedo.r, albedo.g), pack2x8(albedo.b, float(MAT_WATER) / 255.0),
                           pack2x8(lmcoord), pack2x8(0.0, encodeNormalByte(n)));
        outGbufferB = vec4(encodeNormal(n), pack2x8(1.0 - sqrt(0.1), 0.04), pack2x8(0.0, 0.0));
        return;
    }
    // Other translucent LODs (glass, ice): a thin colored film over what is behind.
    outColor = vec4(srgbToLinear(albedo) * 0.1, vertexColor.a * 0.45);
    outGbufferA = vec4(pack2x8(albedo.r, albedo.g), pack2x8(albedo.b, float(MAT_GLASS) / 255.0),
                       pack2x8(lmcoord), pack2x8(vertexColor.a, encodeNormalByte(n)));
    outGbufferB = vec4(encodeNormal(n), pack2x8(0.95, 0.04), pack2x8(0.0, 0.0));
#else
    // A little grain breaks up the flat colors (a LOD face covers several blocks).
    vec3 wp = playerPos + cameraPosition;
    vec3 cell = floor(wp - n * 0.5);
    float grain = hash13(uvec3(ivec3(cell) & 1023));
    albedo *= 0.94 + 0.1 * grain;
    // Water drawn opaque (DH transparency turned off): a smooth blue surface.
    bool opaqueWater = id == MAT_WATER;
    if (opaqueWater) id = MAT_DEFAULT;
    Material mat = defaultMaterial(id, albedo);
    if (opaqueWater) { mat.smoothness = 0.85; mat.f0 = 0.02; mat.porosity = 0.0; }
    if (id == MAT_LAVA_LIGHT) mat.emission = 0.9;
    else if (id == MAT_GLOWSTONE) mat.emission = 0.6;
    outGbufferA = vec4(pack2x8(albedo.r, albedo.g), pack2x8(albedo.b, float(id) / 255.0),
                       pack2x8(lmcoord), pack2x8(1.0, encodeNormalByte(n)));
    outGbufferB = vec4(encodeNormal(n), pack2x8(mat.smoothness, mat.f0),
                       pack2x8(mat.emission, pack2x4(vec2(mat.sss, mat.porosity))));
#endif
}
#endif
