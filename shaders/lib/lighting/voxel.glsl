// Voxel volume around the player used by the colored-light floodfill.
// The shadow pass writes one uint per block into `voxelMap` (cleared every frame):
//   bits 0-7  material id (block.properties), bits 8-11 vanilla light emission (0-15),
//   bit 12    opaque full block (stops light).
// shadowcomp propagates light between two persistent RGBA16F volumes (ping-pong).
#ifndef SOLSTICE_VOXEL
#define SOLSTICE_VOXEL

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

#endif
