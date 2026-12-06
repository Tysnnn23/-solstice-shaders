// Voxel volume around the player used by the colored-light floodfill.
// The shadow pass writes one uint per block into `voxelMap` (cleared every frame):
//   bits 0-7  material id (block.properties), bits 8-11 vanilla light emission (0-15),
//   bit 12    opaque full block (stops light; partial blocks such as slabs, stairs and
//             open doors are stored without it, see voxelBlocksRays, and so are closed
//             doors and trapdoors with openings when DOOR_LIGHT is on),
//   bits 13-30 average albedo of the block, sRGB 6:6:6 (read by the path tracer).
// Leaves are stored without the solid bit when PATH_TRACING, RT_REFLECTIONS,
// WATER_REFLECTION_OCCLUSION or GLOSSY_REFLECTION_OCCLUSION is on: the floodfill ignores them, the ray tracers treat
// them as a (partial) occluder.
// With RT_REFLECTIONS a second volume, `voxelTex` (R32UI, 4x wider, cleared each frame),
// tells where the texture of each face lies in the block atlas, one texel per face
// direction (x * 4 + slot): 0 = east/west sides, 1 = top, 2 = bottom, 3 = north/south.
//   bits 0-12 / 13-25 center of the sprite in atlas texels / 2, bits 26-29 log2 of its
//   size, bit 30 biome-tinted face, bit 31 always set (0 = no face stored).
// shadowcomp propagates light between two persistent RGBA16F volumes (ping-pong).
#ifndef SOLSTICE_VOXEL
#define SOLSTICE_VOXEL

#include "/lib/common/materials.glsl"

#if COLORED_LIGHTS_RANGE == 1
#define VOXEL_SIZE ivec3(192, 96, 192)
// Iris directive: with "shadow.culling = reversed" every chunk closer than this is
// rendered in the shadow pass (so lights behind the player stay voxelized), the rest
// keeps the normal shadow frustum culling.
const float voxelDistance = 96.0;
#else
#define VOXEL_SIZE ivec3(128, 64, 128)
const float voxelDistance = 64.0;
#endif

#define VOXEL_SOLID_BIT 4096u
// Partial blocks (MAT_PARTIAL in lib/common/materials.glsl: slabs, stairs, open doors...)
// are stored without the solid bit: light goes through them, rays and the ground tests
// do not.
#define VOXEL_PARTIAL_ID 35u
// Closed doors and trapdoors with see-through openings (MAT_OPENINGS, MAT_METAL_OPENINGS):
// with DOOR_LIGHT they are stored without the solid bit as well. The floodfill lets light
// through them at a cost of DOOR_LIGHT_LOSS more levels (shadowcomp_flood.glsl); the ray
// tracers stop on them, except the light rays, which go through a part of the time
// (traceVoxels in voxel_rt.glsl).
#define VOXEL_OPENINGS_ID 38u
#define VOXEL_METAL_OPENINGS_ID 39u

bool voxelHasOpenings(uint v) {
    uint id = v & 255u;
    return (v & VOXEL_SOLID_BIT) == 0u && (id == VOXEL_OPENINGS_ID || id == VOXEL_METAL_OPENINGS_ID);
}

bool voxelBlocksRays(uint v) {
    return (v & VOXEL_SOLID_BIT) != 0u || (v & 255u) == VOXEL_PARTIAL_ID || voxelHasOpenings(v);
}

// Player-space position -> voxel coordinate (continuous, voxel centers at .5).
vec3 playerToVoxel(vec3 playerPos) {
    return playerPos + fract(cameraPosition) + vec3(VOXEL_SIZE / 2);
}

bool insideVoxelVolume(ivec3 v) {
    return all(greaterThanEqual(v, ivec3(0))) && all(lessThan(v, VOXEL_SIZE));
}

uint encodeVoxel(int id, int emission, bool solid) {
    return uint(clamp(id, 0, 255)) | (uint(clamp(emission, 0, 15)) << 8u) | (solid ? VOXEL_SOLID_BIT : 0u);
}

uint encodeVoxel(int id, int emission, bool solid, vec3 srgbColor) {
    uvec3 c = uvec3(clamp(srgbColor, 0.0, 1.0) * 63.0 + 0.5);
    return encodeVoxel(id, emission, solid) | (c.r << 13u) | (c.g << 19u) | (c.b << 25u);
}

// sRGB albedo stored by encodeVoxel (0 when the writer gave none).
vec3 voxelColor(uint v) {
    return vec3((v >> 13u) & 63u, (v >> 19u) & 63u, (v >> 25u) & 63u) / 63.0;
}

// Block colors (and leaves) for the ray tracers, the water and glossy reflections included.
#if defined PATH_TRACING || defined RT_REFLECTIONS || defined WATER_REFLECTION_OCCLUSION || defined GLOSSY_REFLECTION_OCCLUSION
#define VOXEL_COLORS
#endif

ivec3 voxelFaceSlot(ivec3 v, vec3 normal) {
    int slot = abs(normal.x) > 0.5 ? 0 : (normal.y > 0.5 ? 1 : (normal.y < -0.5 ? 2 : 3));
    return ivec3(v.x * 4 + slot, v.y, v.z);
}

// Light sources for the ray-traced block light (RT_BLOCKLIGHT): the shadow pass lists
// every emitting block in `lightBins`, one bin per 16x16x16 cell of the volume:
// texel x = cell.x * 32 holds the count, the next 31 texels the lights (position in
// the volume + light level). `lightFlags` (one bit per block) keeps a block from being
// listed once per face. Both are cleared every frame.
#define LIGHT_CELL 16
#define LIGHT_BIN_STRIDE 32
#define LIGHT_BIN_CAP 31
#define LIGHT_CELLS (VOXEL_SIZE / LIGHT_CELL)

// Light variant of the block light shadows (BLOCKLIGHT_SHADOWS, lib/lighting/block_shadows.glsl):
// runs when the path-traced one (RT_BLOCKLIGHT with PATH_TRACING) does not. It reads the
// same light bins, and the shadow pass also stores glass and ice in `voxelMap` (not solid,
// id kept, the light they let through in place of the average color) so its rays take
// their tint.
#if defined BLOCKLIGHT_SHADOWS && !(defined RT_BLOCKLIGHT && defined PATH_TRACING)
#define BLOCK_SHADOWS_LITE
#endif
#if defined RT_BLOCKLIGHT || defined BLOCK_SHADOWS_LITE
#define LIGHT_BINS
#endif

// Glass and ice stored for BLOCK_SHADOWS_LITE (water, slime, honey and portals are not).
bool voxelIsGlass(int id) {
    return (id >= MAT_ICE && id <= MAT_STAINED_GLASS) || id == MAT_TINTED_GLASS;
}

uint packLight(ivec3 v, int level) {
    return uint(v.x) | (uint(v.y) << 8u) | (uint(v.z) << 15u) | (uint(clamp(level, 0, 15)) << 23u);
}
ivec3 lightPosition(uint p) { return ivec3(p & 255u, (p >> 8u) & 127u, (p >> 15u) & 255u); }
int lightLevel(uint p) { return int((p >> 23u) & 15u); }

uint encodeVoxelFace(vec2 midTexel, float spritePx, bool tinted) {
    uvec2 m = uvec2(clamp(round(midTexel * 0.5), vec2(0.0), vec2(8191.0)));
    uint sz = uint(clamp(round(log2(max(spritePx, 1.0))), 0.0, 15.0));
    return m.x | (m.y << 13u) | (sz << 26u) | (tinted ? (1u << 30u) : 0u) | (1u << 31u);
}

#endif
