// Colored light floodfill (compute, once per frame after the shadow pass).
// The volume follows the rule of vanilla light: a voxel takes the brightest of its 6
// neighbours from the previous frame (shifted when the camera crosses a block boundary)
// minus one light level, emitters inject their hue at their own level, opaque blocks
// stop the light. So at any point the color is the one of the source that
// actually gives the vanilla light level there; a big lava lake no longer tints a cave
// 30 blocks away (a sum of sources would). Ping-pong: even frames read floodA, write floodB.
// The result is used for the *color* of block light; its intensity still comes from
// the vanilla light level.
//
// BLOCKLIGHT_OCCLUSION adds a second, directional flood (dirFloodA/B, same ping-pong):
// per voxel, the light level travelling in each of the 8 diagonal octants (4 bits each;
// octant k moves towards -x if bit 0 of k is set, else +x, bit 1 = y, bit 2 = z). Light
// keeps its octant at a cost of one level per block, so it spreads exactly like vanilla
// light (Manhattan distance) as long as its path never turns back; switching octant
// costs BLOCKLIGHT_TURN_LOSS more levels. A face only counts the octants moving into it
// (lib/lighting/flood.glsl), so light that leaves a room by a door or a window and
// wraps around to the outer side of the walls is held back, while convex rooms and
// L-shaped corridors keep their vanilla light. Cells next to an emitter get its light
// in every octant (the emitter's own faces stay lit).
//
// DOOR_LIGHT: closed doors and trapdoors with see-through openings are not walls (see
// lib/lighting/voxel.glsl), but light leaving one loses DOOR_LIGHT_LOSS more levels, in
// both volumes: a rough stand-in for the small open share of the block. The door block
// itself keeps the light of the side it comes from, so the faces around it (door frame,
// threshold, edges of a trapdoor hole) keep the light they had with a closed door.
//
// Each work group first copies the block of voxels it reads (its own 8x8x8 cells plus
// one around) into shared memory: 2 image reads per voxel and volume instead of 6.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/lighting/voxel.glsl"
#include "/lib/lighting/emitters.glsl"

#ifdef CSH
layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
#if defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#if COLORED_LIGHTS_RANGE == 1
const ivec3 workGroups = ivec3(24, 12, 24);
#else
const ivec3 workGroups = ivec3(16, 8, 16);
#endif

layout(r32ui) uniform readonly uimage3D voxelMap;
layout(rgba16f) uniform image3D floodA;
layout(rgba16f) uniform image3D floodB;

#ifdef BLOCKLIGHT_OCCLUSION
#define DIR_FLOOD
layout(r32ui) uniform uimage3D dirFloodA;
layout(r32ui) uniform uimage3D dirFloodB;
#endif

// Shared copy of the previous frame around the work group (10x10x10 cells).
#define TILE 10
#define TILE_CELLS 1000
shared uvec2 tileLight[TILE_CELLS];  // flood rgba as 4 halves
#ifdef DIR_FLOOD
shared uint tileDir[TILE_CELLS];     // directional flood (previous frame, shifted)
#endif
#if defined DIR_FLOOD || defined DOOR_LIGHT
#define TILE_BLOCKS
// Blocks this frame (not shifted): bits 0-3 emission, bit 4 door with openings.
shared uint tileBlock[TILE_CELLS];
#define TILE_DOOR 16u
#endif

int tileIndex(ivec3 t) { return t.x + TILE * (t.y + TILE * t.z); }

// rgb = light, a = luminance of the part emitted by flames (drives the flicker).
vec4 readPrevious(ivec3 v, bool even) {
    if (!insideVoxelVolume(v)) return vec4(0.0);
    return even ? imageLoad(floodA, v) : imageLoad(floodB, v);
}

vec4 tileFlood(ivec3 t) {
    uvec2 p = tileLight[tileIndex(t)];
    return vec4(unpackHalf2x16(p.x), unpackHalf2x16(p.y));
}

// Extra levels lost by the light coming from the block at tile index u.
int leavingLoss(int u) {
#ifdef DOOR_LIGHT
    return (tileBlock[u] & TILE_DOOR) != 0u ? DOOR_LIGHT_LOSS : 0;
#else
    return 0;
#endif
}

#ifdef DIR_FLOOD
uint readPreviousDir(ivec3 v, bool even) {
    if (!insideVoxelVolume(v)) return 0u;
    return even ? imageLoad(dirFloodA, v).r : imageLoad(dirFloodB, v).r;
}

int octantLevel(uint p, int o) { return int((p >> uint(4 * o)) & 15u); }

// New directional light of a free voxel from its 6 neighbours (tile coordinate t).
uint propagateOctants(ivec3 t) {
    const int turnLoss = BLOCKLIGHT_TURN_LOSS;
    // Dark neighbourhood (most of the volume): no light and no emitter around, the
    // result is 0 without the per-octant work below.
    uint around = 0u;
    for (int a = 0; a < 3; ++a) {
        ivec3 e = ivec3(0); e[a] = 1;
        int up = tileIndex(t + e), down = tileIndex(t - e);
        around |= tileDir[up] | tileDir[down] | ((tileBlock[up] | tileBlock[down]) & 15u);
    }
    if (around == 0u) return 0u;
    int level[8] = int[8](0, 0, 0, 0, 0, 0, 0, 0);
    for (int a = 0; a < 3; ++a) {
        for (int side = 0; side < 2; ++side) {
            // Light stepping into this voxel along axis a: from the -a neighbour it moves
            // towards +a (octant bit a clear), from the +a neighbour towards -a (bit set).
            ivec3 e = ivec3(0); e[a] = side == 0 ? -1 : 1;
            int u = tileIndex(t + e);
            uint p = tileDir[u];
            // Next to an emitter: its light, whatever the direction.
            int near = int(tileBlock[u] & 15u) - 1;
            // Out of a door with openings: more levels lost.
            int loss = 1 + leavingLoss(u);
            int best = 0;
            for (int o = 0; o < 8; ++o) {
                if (((o >> a) & 1) != side) continue;
                int l = octantLevel(p, o);
                best = max(best, l);
                level[o] = max(level[o], l - loss);
            }
            // Same step, turning to another octant.
            int turned = best - loss - turnLoss;
            for (int o = 0; o < 8; ++o) {
                if (((o >> a) & 1) != side) continue;
                level[o] = max(level[o], turned);
            }
            // Beside an emitter: its light in every octant.
            for (int o = 0; o < 8; ++o) level[o] = max(level[o], near);
        }
    }
    uint packedLevels = 0u;
    for (int o = 0; o < 8; ++o) packedLevels |= uint(clamp(level[o], 0, 15)) << uint(4 * o);
    return packedLevels;
}
#endif

void main() {
    bool even = (frameCounter & 1) == 0;
    ivec3 shift = ivec3(floor(cameraPosition) - floor(previousCameraPosition));

    // --- shared copy of the previous frame (the volume is a whole number of groups,
    // so every invocation reaches the barrier) ---
    ivec3 tileOrigin = ivec3(gl_WorkGroupID) * 8 - 1;
    for (int i = int(gl_LocalInvocationIndex); i < TILE_CELLS; i += 512) {
        ivec3 t = ivec3(i % TILE, (i / TILE) % TILE, i / (TILE * TILE));
        vec4 l = readPrevious(tileOrigin + t + shift, even);
        tileLight[i] = uvec2(packHalf2x16(l.rg), packHalf2x16(l.ba));
#ifdef DIR_FLOOD
        tileDir[i] = readPreviousDir(tileOrigin + t + shift, even);
#endif
#ifdef TILE_BLOCKS
        ivec3 q = tileOrigin + t;
        uint block = insideVoxelVolume(q) ? imageLoad(voxelMap, q).r : 0u;
        tileBlock[i] = (block >> 8u) & 15u;
  #ifdef DOOR_LIGHT
        if (voxelHasOpenings(block)) tileBlock[i] |= TILE_DOOR;
  #endif
#endif
    }
    memoryBarrierShared();
    barrier();

    ivec3 v = ivec3(gl_GlobalInvocationID);
    if (!insideVoxelVolume(v)) return;
    ivec3 t = ivec3(gl_LocalInvocationID) + 1;

    uint voxel = imageLoad(voxelMap, v).r;
    int id = int(voxel & 255u);
    int emission = int((voxel >> 8u) & 15u);
    bool solid = (voxel & VOXEL_SOLID_BIT) != 0u;

    // rgb = hue * light level / 15 (brightest channel = level), a = same for flames only.
    vec4 light = vec4(0.0);
    if (!solid) {
        const ivec3 nb[6] = ivec3[6](ivec3(1, 0, 0), ivec3(-1, 0, 0), ivec3(0, 1, 0),
                                     ivec3(0, -1, 0), ivec3(0, 0, 1), ivec3(0, 0, -1));
        vec4 n[6];
        for (int i = 0; i < 6; ++i) {
            n[i] = tileFlood(t + nb[i]);
#ifdef DOOR_LIGHT
            // Out of a door with openings: DOOR_LIGHT_LOSS levels lost, hue kept.
            int loss = leavingLoss(tileIndex(t + nb[i]));
            if (loss > 0) {
                float l = maxOf(n[i].rgb);
                n[i] *= max(l - float(loss) / 15.0, 0.0) / max(l, 1e-4);
            }
#endif
        }
        float top = 0.0;
        for (int i = 0; i < 6; ++i) top = max(top, maxOf(n[i].rgb));
        if (top > 1.0 / 15.0) {
            // The brightest neighbour gives the level, as in vanilla. Its hue wins too:
            // neighbours only blend in when they are about as bright (weight = ratio^6),
            // so two lights mix where they meet and nowhere else.
            vec4 acc = vec4(0.0);
            float wsum = 0.0;
            for (int i = 0; i < 6; ++i) {
                float w = maxOf(n[i].rgb) / top;
                w *= w; w = w * w * w;
                acc += n[i] * w;
                wsum += w;
            }
            acc /= wsum;
            // One level lost per block, hue kept.
            light = acc * ((top - 1.0 / 15.0) / max(maxOf(acc.rgb), 1e-4));
        }
    }
    if (emission > 0) {
        float level = float(emission) / 15.0;
        if (level >= maxOf(light.rgb)) {
            vec4 e = emitterLight(id > 0 ? id : -1);
            light.rgb = e.rgb / maxOf(e.rgb) * level;
            light.a = emitterFlickers(id) ? level : 0.0;
        }
    }

    // Persistent volume: an invalid value would spread and never decay.
    if (any(isnan(light)) || any(isinf(light))) light = vec4(0.0);
    light = clamp(light, vec4(0.0), vec4(1.0));

    if (even) imageStore(floodB, v, light);
    else      imageStore(floodA, v, light);

#ifdef DIR_FLOOD
    // Opaque blocks hold no light; emitters shine in every octant.
    uint dir = solid ? 0u : propagateOctants(t);
    if (emission > 0) {
        for (int o = 0; o < 8; ++o) {
            if (emission > octantLevel(dir, o)) dir = (dir & ~(15u << uint(4 * o))) | (uint(emission) << uint(4 * o));
        }
    }
    if (even) imageStore(dirFloodB, v, uvec4(dir));
    else      imageStore(dirFloodA, v, uvec4(dir));
#endif
}
#else
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
#endif
