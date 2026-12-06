// Far terrain drawn by Voxy. Voxy appends this source to its own fragment shader (GLSL
// 4.60 core) and calls voxy_emitFragment for every LOD fragment that the game's terrain
// does not cover. VOXY_TRANSLUCENT selects the translucent pass. The outputs follow the
// draw buffers listed in voxy.json: (1, 2) for the opaque pass, (6, 1, 2) for the
// translucent one, so the far terrain lands in the same g-buffer as the game's terrain
// and the deferred and composite passes light it, fog it and shade its water like
// everything else (lib/common/lod.glsl).
//
// Rules of this file: core GLSL only, no uniform or sampler declaration (Voxy generates
// them from the lists of voxy.json), no screen-space derivative, no RENDERTARGETS.
#include "/lib/settings.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/lighting/material.glsl"

#ifdef VOXY_TRANSLUCENT
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outGbufferA;
layout(location = 2) out vec4 outGbufferB;
#else
layout(location = 0) out vec4 outGbufferA;
layout(location = 1) out vec4 outGbufferB;
#endif

// Voxy numbers the faces down, up, north, south, west, east.
vec3 voxyFaceNormal(uint face) {
    uint axis = face >> 1u;
    float s = (face & 1u) == 1u ? 1.0 : -1.0;
    return axis == 0u ? vec3(0.0, s, 0.0) : (axis == 1u ? vec3(0.0, 0.0, s) : vec3(s, 0.0, 0.0));
}

void voxy_emitFragment(VoxyFragmentParameters parameters) {
#ifndef LOD_TERRAIN
    discard;
#else
    // The texture comes untinted (grass, leaves, water get their biome color here).
    vec4 color = parameters.sampledColour * parameters.tinting;
    vec3 albedo = color.rgb;
    vec3 n = voxyFaceNormal(parameters.face);
    // Same convention as the game's light levels: (level + 0.5) / 16.
    vec2 lm = clamp((parameters.lightMap - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0);
  #if defined WORLD_NETHER || defined WORLD_END
    lm.y = 1.0; // no sky light there: see skyLightmap() in lib/common/uniforms.glsl
  #endif
    // The id of block.properties, as mc_Entity.x in the game's terrain.
    int id = waterBlockId(int(parameters.customId));

  #ifdef VOXY_TRANSLUCENT
    if (id < MAT_WATER || id > MAT_TINTED_GLASS) {
        id = (id == MAT_NETHER_PORTAL_LIGHT) ? MAT_NETHER_PORTAL : MAT_GLASS;
    }
    if (id == MAT_WATER) {
        // Shaded in composite like the water nearby. The waves are far smaller than a
        // pixel out there: a flat surface, their slopes folded into its roughness.
        outColor = vec4(0.0);
        outGbufferA = vec4(pack2x8(albedo.r, albedo.g), pack2x8(albedo.b, float(MAT_WATER) / 255.0),
                           pack2x8(lm), pack2x8(0.0, encodeNormalByte(n)));
        outGbufferB = vec4(encodeNormal(n), pack2x8(1.0 - sqrt(0.1), 0.04), pack2x8(0.0, 0.0));
        return;
    }
    // Glass, ice, slime, honey, portals: a thin colored film over what is behind.
    float film = id == MAT_NETHER_PORTAL ? 0.8 : 0.1;
    outColor = vec4(srgbToLinear(albedo) * film, color.a * 0.45);
    outGbufferA = vec4(pack2x8(albedo.r, albedo.g), pack2x8(albedo.b, float(id) / 255.0),
                       pack2x8(lm), pack2x8(color.a, encodeNormalByte(n)));
    outGbufferB = vec4(encodeNormal(n), pack2x8(0.95, 0.04), pack2x8(0.0, 0.0));
  #else
    if (id <= 0 || id > 255) id = MAT_DEFAULT;
    // Water drawn opaque: a smooth blue surface.
    bool opaqueWater = id == MAT_WATER;
    if (opaqueWater) id = MAT_DEFAULT;
    Material mat = defaultMaterial(id, albedo);
    if (opaqueWater) { mat.smoothness = 0.85; mat.f0 = 0.02; mat.porosity = 0.0; }
    // Ice or glass drawn opaque keeps its shine, but not its id: in the far terrain the
    // translucent ids mark what the translucent pass wrote (see deferred_lighting.glsl).
    if (id >= MAT_WATER && id <= MAT_TINTED_GLASS) id = MAT_DEFAULT;
    outGbufferA = vec4(pack2x8(albedo.r, albedo.g), pack2x8(albedo.b, float(id) / 255.0),
                       pack2x8(lm), pack2x8(1.0, encodeNormalByte(n)));
    outGbufferB = vec4(encodeNormal(n), pack2x8(mat.smoothness, mat.f0),
                       pack2x8(mat.emission, pack2x4(vec2(mat.sss, mat.porosity))));
  #endif
#endif
}
