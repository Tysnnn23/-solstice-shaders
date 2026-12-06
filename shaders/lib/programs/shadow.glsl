// Shadow pass. Variants: default = terrain (shadow, solid + cutout), PROG_SHADOW_WATER =
// translucent terrain (shadow_water, writes the light tint to shadowcolor0),
// PROG_SHADOW_ENTITY = entities / block entities (no voxelization).
// With COLORED_LIGHTS the terrain variants also voxelize the blocks around the player
// for the floodfill (see lib/lighting/voxel.glsl). In the Nether there is no sun: the
// pass only voxelizes and never rasterizes anything (same when SHADOWS is off).
//   shadowtex1 = opaque casters only, shadowtex0 = opaque + translucent.
//   shadowcolor0 rgb = transmittance of the closest translucent caster,
//                a   = 1 for glass-like casters, 0 for water (absorption computed later).
// Cleared to white by Iris, so texels without a translucent caster read as "no tint".
//   shadowcolor1 (SUN_BOUNCE, opaque casters only): rgb = sqrt(linear albedo * cover),
//                a = normal (encodeNormalByte). cover = 1 under a roof, 0 under the open sky
//                (see lib/lighting/sun_bounce.glsl). Read only where shadowtex1 holds a caster.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/waving.glsl"
#include "/lib/lighting/shadow_space.glsl"

// Reflective shadow map for the sun bounce: the opaque casters also store their albedo
// and normal. The translucent pass leaves it alone (a pane above a sunlit floor must not
// hide the floor), so it keeps a single render target. Not needed when the path tracer
// runs (it bounces the sun itself, see lib/lighting/path_traced.glsl).
#if defined SUN_BOUNCE && defined SHADOWS && defined WORLD_OVERWORLD && !defined PROG_SHADOW_WATER && !(defined PATH_TRACING && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES)
#define SHADOW_RSM
#include "/lib/common/encoding.glsl"
#endif

#if defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES && !defined PROG_SHADOW_ENTITY
#define VOXELIZE
#include "/lib/lighting/voxel.glsl"
#endif

#if defined COLORED_LIGHTS && defined ENTITY_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES && defined PROG_SHADOW_ENTITIES
// Light carried around: glowing mobs, and whatever players, mobs or item frames hold
// (and items lying on the ground). Written into the same voxel volume as the blocks,
// so it spreads, takes its color and is stopped by walls like any other light.
#define VOXELIZE_ENTITY
#include "/lib/lighting/voxel.glsl"
#endif

// Death of the Ender Dragon: the shadow dissolves with the body.
#if defined DRAGON_DEATH_FX && defined PROG_SHADOW_ENTITIES
#define DRAGON_DISSOLVE
#include "/lib/common/noise.glsl"
#include "/lib/misc/dragon_death.glsl"
#endif

#ifdef VSH
in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_midBlock;
#if defined DRAGON_DISSOLVE && !defined VOXELIZE_ENTITY
uniform int entityId;
#endif
#ifdef DRAGON_DISSOLVE
flat out float dragonAlpha;  // 1 = not a dying dragon
#endif
#ifdef VOXELIZE
layout(r32ui) uniform writeonly uimage3D voxelMap;
#if defined VOXEL_COLORS || defined BLOCK_SHADOWS_LITE
uniform sampler2D gtexture;
#endif
#ifdef RT_REFLECTIONS
layout(r32ui) uniform writeonly uimage3D voxelTex;
#endif
#ifdef LIGHT_BINS
layout(r32ui) uniform uimage3D lightBins;
layout(r32ui) uniform uimage3D lightFlags;

// Lists an emitting block in the bin of its cell, once (see voxel.glsl).
void registerLight(ivec3 v, int level) {
    uint bit = 1u << uint(v.x & 31);
    uint old = imageAtomicOr(lightFlags, ivec3(v.x >> 5, v.y, v.z), bit);
    if ((old & bit) != 0u) return;
    ivec3 cell = v / LIGHT_CELL;
    ivec3 countTexel = ivec3(cell.x * LIGHT_BIN_STRIDE, cell.y, cell.z);
    uint slot = imageAtomicAdd(lightBins, countTexel, 1u);
    if (slot < uint(LIGHT_BIN_CAP)) imageStore(lightBins, countTexel + ivec3(1 + int(slot), 0, 0), uvec4(packLight(v, level)));
}
#endif

void voxelize(vec3 playerPos, int id) {
    vec3 offset = at_midBlock.xyz / 64.0;
    vec3 center = playerPos + offset;
    ivec3 v = ivec3(floor(playerToVoxel(center)));
    if (!insideVoxelVolume(v)) return;
    int emission = int(at_midBlock.w + 0.5);
    // A vertex sitting on a corner of the unit cube means a full block.
    bool fullCube = all(greaterThan(abs(offset), vec3(0.49)));
    // Partial blocks (slabs, stairs, open doors...: MAT_PARTIAL) reach the corners too,
    // but vanilla light goes through them: stored without the solid bit, so the floodfill
    // passes; the ray tracers still stop on them, as on any other block. Same for closed
    // doors and trapdoors with openings when DOOR_LIGHT is on (the floodfill charges them
    // more, see voxel.glsl); otherwise they are walls like any closed door.
#ifdef DOOR_LIGHT
    bool openings = id == MAT_OPENINGS || id == MAT_METAL_OPENINGS;
#else
    const bool openings = false;
#endif
    bool partial = fullCube && (id == MAT_PARTIAL || openings);
    bool solid = fullCube && !(id >= MAT_GRASS && id <= MAT_TINTED_GLASS) && id != MAT_PARTIAL && !openings;
#ifdef LIGHT_BINS
    if (emission > 0) registerLight(v, emission);
#endif
#if defined WET_SHORE || defined WATER_REFLECTED_CAUSTICS
    // Water blocks are marked (not solid, no light): the sand next to them gets wet, the
    // sun mirrored by the water ripples on the walls around (WATER_REFLECTED_CAUSTICS).
    if (id == MAT_WATER && emission == 0) {
        imageStore(voxelMap, v, uvec4(encodeVoxel(MAT_WATER, 0, false)));
        return;
    }
#endif
#ifdef BLOCK_SHADOWS_LITE
    // Glass and ice (not solid): the light they let through, as the shadow pass computes it
    // for the sun (fragment stage below), stored as sqrt in the color bits. The shadow
    // rays of the block light take its tint (lib/lighting/block_shadows.glsl).
    if (voxelIsGlass(id) && emission == 0) {
        vec4 avg = textureLod(gtexture, mc_midTexCoord, 4.0);
        vec3 c = srgbToLinear(avg.rgb * gl_Color.rgb);
        vec3 hue = c / max(maxOf(c), 1e-3);
        vec3 transmit = mix(vec3(1.0), hue, saturate(avg.a * 1.6)) * (1.0 - 0.35 * avg.a);
        if (id == MAT_TINTED_GLASS) transmit = vec3(0.04);
        imageStore(voxelMap, v, uvec4(encodeVoxel(id, 0, false, sqrt(transmit))));
        return;
    }
#endif
#ifdef VOXEL_COLORS
    // Leaves and partial blocks: occluders for the ray tracers, not walls for the floodfill.
    if (!solid && emission == 0 && id != MAT_LEAVES && !partial) return;
    // Average color of the face: a coarse mip of its sprite, times the biome tint.
    vec4 avg = textureLod(gtexture, mc_midTexCoord, 4.0);
    vec3 color = avg.rgb * gl_Color.rgb;
    imageStore(voxelMap, v, uvec4(encodeVoxel(max(id, 0), emission, solid, color)));
#ifdef RT_REFLECTIONS
    // Where this face's texture lies in the atlas. Mostly transparent quads (the grass
    // overlay on the sides of grass blocks) would hide the real face: skipped.
    if (avg.a > 0.45 || id == MAT_LEAVES) {
        vec2 atlasPx = vec2(textureSize(gtexture, 0));
        vec2 tc = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
        vec2 halfPx = abs(tc - mc_midTexCoord) * atlasPx;
        float spritePx = 2.0 * max(halfPx.x, halfPx.y);
        bool tinted = any(lessThan(gl_Color.rgb, vec3(0.97)));
        uint face = encodeVoxelFace(mc_midTexCoord * atlasPx, spritePx, tinted);
        imageStore(voxelTex, voxelFaceSlot(v, gl_Normal), uvec4(face));
    }
#endif
#else
    if (!solid && emission == 0 && !partial) return;
    imageStore(voxelMap, v, uvec4(encodeVoxel(max(id, 0), emission, solid)));
#endif
}
#endif

#ifdef VOXELIZE_ENTITY
layout(r32ui) uniform uimage3D voxelMap;
uniform int entityId;
uniform int currentRenderedItemId;

// Vanilla light level of an emitter id carried as an item or worn as a body.
int carriedLightLevel(int id) {
    if (id == MAT_SOUL_FIRE) return 10;
    if (id == MAT_REDSTONE_TORCH || id == MAT_ENCHANTING) return 7;
    if (id == MAT_MAGMA || id == MAT_SEA_PICKLE || id == MAT_AMETHYST) return 6;
    if (id == MAT_GLOW_LICHEN || id == MAT_SCULK || id == MAT_FIREFLY_BUSH) return 4;
    if (id == MAT_FIRE) return 13;
    return 14;
}

void voxelizeEntity(vec3 playerPos) {
    int id = currentRenderedItemId;
    if (id < MAT_EMITTER_FIRST || id > MAT_EMITTER_LAST) id = entityId;
#ifdef DRAGON_DEATH_FX
    // A dying dragon floods the island with violet light.
    if (entityId == MAT_DRAGON && gl_Color.a < 0.999) id = MAT_NETHER_PORTAL_LIGHT;
#endif
    if (id < MAT_EMITTER_FIRST || id > MAT_EMITTER_LAST) return;
    // First person: the player's own light is the hand light.
    if (dot(playerPos.xz, playerPos.xz) < 0.8 && playerPos.y > -2.2 && playerPos.y < 0.6) return;
    ivec3 v = ivec3(floor(playerToVoxel(playerPos)));
    if (!insideVoxelVolume(v)) return;
    // Never replace a wall: a vertex on a block boundary would open a hole in it. Nor a
    // closed door with openings (DOOR_LIGHT): the light would cross it without loss.
    uint old = imageLoad(voxelMap, v).r;
    if ((old & VOXEL_SOLID_BIT) != 0u || voxelHasOpenings(old)) return;
    imageStore(voxelMap, v, uvec4(encodeVoxel(id, carriedLightLevel(id), false)));
}
#endif

out vec2 texcoord;
out vec3 tint;
flat out int materialId;
#ifdef SHADOW_RSM
flat out vec3 rsmNormal;  // world space
flat out float rsmCover;  // 1 = under cover, 0 = open sky (sends no bounce light)
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    tint = gl_Color.rgb;
    materialId = waterBlockId(int(mc_Entity.x + 0.5));
#ifdef SHADOW_RSM
    rsmNormal = mat3(shadowModelViewInverse) * normalize(gl_NormalMatrix * gl_Normal);
  #ifdef PROG_SHADOW_ENTITY
    // Entities move and animate: no bounce light from them (it would flicker).
    rsmCover = 0.0;
  #else
    // Vanilla sky light of the face: 15 under the open sky, less under a roof, in a cave
    // mouth or under leaves. Full weight from level 13 down.
    float skyLevel = clamp(((gl_TextureMatrix[1] * gl_MultiTexCoord1).y - 1.0 / 32.0) * (16.0 / 15.0), 0.0, 1.0) * 15.0;
    rsmCover = 1.0 - smoothstep(13.0, 14.8, skyLevel);
  #endif
#endif
#ifdef DRAGON_DISSOLVE
    dragonAlpha = entityId == MAT_DRAGON ? gl_Color.a : 1.0;
#endif

    vec3 shadowViewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
#ifdef VOXELIZE
    voxelize(transformPoint(shadowModelViewInverse, shadowViewPos), materialId);
#endif
#ifdef VOXELIZE_ENTITY
    voxelizeEntity(transformPoint(shadowModelViewInverse, shadowViewPos));
#endif
#if defined WORLD_NETHER || !defined SHADOWS
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0); // voxelization only: clip everything
    return;
#endif
#if defined PROG_SHADOW_LIGHTNING && LIGHTNING_STYLE == 1 && defined WORLD_OVERWORLD
    // shadow_lightning: realistic lightning draws its own channel (composite), the vanilla
    // column must not cast a shadow either. Its quads are the only ones colored
    // (0.45, 0.45, 0.5, 0.3); the rays of the dying dragon keep theirs.
    if (all(lessThan(abs(gl_Color - vec4(0.45, 0.45, 0.5, 0.3)), vec4(0.02)))) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        return;
    }
#endif
#ifdef WAVING_PLANTS
    if (isWaving(materialId)) {
        vec3 playerPos = transformPoint(shadowModelViewInverse, shadowViewPos);
        float isTop = texcoord.y < mc_midTexCoord.y ? 1.0 : 0.0;
        playerPos += wavingOffset(playerPos + cameraPosition, materialId, isTop);
        shadowViewPos = transformPoint(shadowModelView, playerPos);
    }
#endif
    vec4 clip = gl_ProjectionMatrix * vec4(shadowViewPos, 1.0);
    clip.xyz = distortShadowClip(clip.xyz);
    gl_Position = clip;
}
#endif

#ifdef FSH
uniform sampler2D gtexture;

in vec2 texcoord;
in vec3 tint;
flat in int materialId;
#ifdef DRAGON_DISSOLVE
flat in float dragonAlpha;
#endif
#ifdef SHADOW_RSM
flat in vec3 rsmNormal;
flat in float rsmCover;
#endif

#ifdef SHADOW_RSM
/* RENDERTARGETS: 0,1 */
layout(location = 0) out vec4 outShadowColor;
layout(location = 1) out vec4 outShadowData;
#else
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outShadowColor;
#endif

void main() {
    vec4 albedo = texture(gtexture, texcoord);
    albedo.rgb *= tint;
#ifdef PROG_SHADOW_WATER
    if (materialId == MAT_WATER) {
        // Absorption depends on the depth below the surface: resolved at lookup time.
        outShadowColor = vec4(1.0, 1.0, 1.0, 0.0);
        return;
    }
    if (albedo.a < 0.02) discard;
    // Stained glass: transmit the glass color, normalized so a saturated pane stays bright.
    vec3 c = srgbToLinear(albedo.rgb);
    vec3 hue = c / max(maxOf(c), 1e-3);
    vec3 transmit = mix(vec3(1.0), hue, saturate(albedo.a * 1.6)) * (1.0 - 0.35 * albedo.a);
    if (materialId == MAT_TINTED_GLASS) transmit = vec3(0.04);
    outShadowColor = vec4(transmit, 1.0);
#else
    if (albedo.a < 0.1) discard;
  #ifdef DRAGON_DISSOLVE
    if (dragonAlpha < 0.999 && dragonDissolveEdge(texcoord, dragonAlpha) < 0.0) discard;
  #endif
    // Opaque casters: black, so the bilinear tint lookup at a glass / wall junction
    // never blends in the white of a texel without translucent caster (light leak).
    outShadowColor = vec4(0.0, 0.0, 0.0, 1.0);
  #ifdef SHADOW_RSM
    outShadowData = vec4(sqrt(srgbToLinear(albedo.rgb) * rsmCover), encodeNormalByte(normalize(rsmNormal)));
  #endif
#endif
}
#endif
