// Read access to the colored-light floodfill volume (written by shadowcomp_flood.glsl).
// Requires: settings, uniforms, math.
#ifndef SOLSTICE_FLOOD
#define SOLSTICE_FLOOD

#if defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define USE_FLOOD
#include "/lib/lighting/voxel.glsl"
uniform sampler3D floodSamplerA;
uniform sampler3D floodSamplerB;

// rgb = propagated light color (arbitrary scale), a = part coming from flames.
vec4 sampleFlood(vec3 voxelPos) {
    vec3 uv = voxelPos / vec3(VOXEL_SIZE);
    // shadowcomp wrote floodB on even frames and floodA on odd ones.
    if ((frameCounter & 1) == 0) return textureLod(floodSamplerB, uv, 0.0);
    return textureLod(floodSamplerA, uv, 0.0);
}

// Flood light at a camera-relative position, faded near the border of the volume
// (0 outside). Same scale as sampleFlood().
vec4 floodLightAt(vec3 playerPos) {
    vec3 vp = playerToVoxel(playerPos);
    vec3 edgeDist = min(vp, vec3(VOXEL_SIZE) - vp);
    float edge = saturate(minOf(edgeDist) / 8.0 - 0.2);
    if (edge <= 0.0) return vec4(0.0);
    return sampleFlood(vp) * edge;
}

#ifdef BLOCKLIGHT_OCCLUSION
// Directional flood (see shadowcomp_flood.glsl): 8 octants x 4 bits per voxel.
#define USE_DIR_FLOOD
uniform usampler3D dirFloodSamplerA;
uniform usampler3D dirFloodSamplerB;
#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif

// The vanilla light level may exceed the one found by the flood by this much (the
// vanilla light is smoothed between blocks, the flood is not). Fades in over the first
// level, so a face the flood does not reach at all gets no block light.
#define BLOCKLIGHT_OCCLUSION_SLACK 1.0
float occlusionLimit(float level) {
    return (level + BLOCKLIGHT_OCCLUSION_SLACK * saturate(level)) / 15.0;
}

uint dirFloodAt(ivec3 c) {
    if ((frameCounter & 1) == 0) return texelFetch(dirFloodSamplerB, c, 0).r;
    return texelFetch(dirFloodSamplerA, c, 0).r;
}

// Brightest octant of a cell moving into a face along `axis`: towards -axis when the
// face looks towards +axis (octant bit set), towards +axis otherwise.
int levelInto(uint p, int axis, int bit) {
    int level = 0;
    for (int o = 0; o < 8; ++o) {
        if (((o >> axis) & 1) != bit) continue;
        level = max(level, int((p >> uint(4 * o)) & 15u));
    }
    return level;
}

// One cell of the layer in front of a face: false when it is inside an opaque block
// (an empty cell can also be a dark one: only then is the voxel map read).
bool faceTap(ivec3 c, float w, int axis, int bit, inout float sum, inout float wsum) {
    uint p = dirFloodAt(c);
    if (p == 0u && (texelFetch(voxelSampler, c, 0).r & VOXEL_SOLID_BIT) != 0u) return false;
    sum += float(levelInto(p, axis, bit)) * w;
    wsum += w;
    return true;
}

// Light level (0-15) that reaches an axis-aligned face from the layer of cells in front
// of it (vp = voxel position half a block in front of the face), bilinear over the face
// plane like the vanilla smooth light. Cells inside opaque blocks are left out (inside
// corners), and so is the diagonal cell when both cells beside it are opaque (it lies
// beyond the corner of a wall). When the cell right in front of the face is opaque (a
// face against a partial block, such as the frame of a closed door) the flood cannot
// tell: 15 = no limit.
float faceLevel(vec3 vp, int axis, int bit) {
    ivec3 t1 = axis == 0 ? ivec3(0, 1, 0) : ivec3(1, 0, 0);
    ivec3 t2 = axis == 2 ? ivec3(0, 1, 0) : ivec3(0, 0, 1);
    vec3 fr = fract(vp) - 0.5;
    float o1 = dot(fr, vec3(t1)), o2 = dot(fr, vec3(t2));
    ivec3 s1 = o1 < 0.0 ? -t1 : t1;
    ivec3 s2 = o2 < 0.0 ? -t2 : t2;
    float d1 = abs(o1), d2 = abs(o2);
    ivec3 c = ivec3(floor(vp));
    float sum = 0.0, wsum = 0.0;
    if (!faceTap(c, (1.0 - d1) * (1.0 - d2), axis, bit, sum, wsum)) return 15.0;
    bool open1 = faceTap(c + s1, d1 * (1.0 - d2), axis, bit, sum, wsum);
    bool open2 = faceTap(c + s2, (1.0 - d1) * d2, axis, bit, sum, wsum);
    if (open1 || open2) faceTap(c + s1 + s2, d1 * d2, axis, bit, sum, wsum);
    return sum / max(wsum, 1e-4);
}

// Vanilla block light (lightmap, 0-1) limited to what the directional flood brings to
// this face: light that left the room by an opening and turned back towards the outer
// side of a wall no longer lights it. Faces that are not axis-aligned (entities,
// particles) and points near or beyond the border of the volume keep the vanilla light.
float occludedBlockLight(float lmBlock, vec3 playerPos, vec3 flatNormal) {
    vec3 an = abs(flatNormal);
    if (lmBlock <= 0.0 || maxOf(an) < 0.99) return lmBlock;
    vec3 vp = playerToVoxel(playerPos + flatNormal * 0.5);
    vec3 edgeDist = min(vp, vec3(VOXEL_SIZE) - vp);
    float edge = saturate(minOf(edgeDist) / 8.0 - 0.2);
    if (edge <= 0.0) return lmBlock;
    int axis = an.x > 0.5 ? 0 : (an.y > 0.5 ? 1 : 2);
    int bit = flatNormal[axis] > 0.0 ? 1 : 0;
#ifdef DOOR_LIGHT
    // A face of a closed door or trapdoor with openings that lies inside its own block
    // (3/16 from the boundary; faces on a block boundary end up half a block from it):
    // that block holds the light of both sides of the door, the side this face looks at
    // is one block further.
    if (abs(fract(vp[axis]) - 0.5) > 0.1 && voxelHasOpenings(texelFetch(voxelSampler, ivec3(floor(vp)), 0).r)) {
        vp += flatNormal;
    }
#endif
    float level = faceLevel(vp, axis, bit);
    return min(lmBlock, mix(1.0, occlusionLimit(level), edge));
}

// Same limit for one voxel face (ray-traced hits): cell = the voxel in front of it.
float occludedVoxelLight(float level, ivec3 cell, vec3 normal) {
    if (!insideVoxelVolume(cell)) return level;
    vec3 an = abs(normal);
    int axis = an.x > 0.5 ? 0 : (an.y > 0.5 ? 1 : 2);
    int bit = normal[axis] > 0.0 ? 1 : 0;
    return min(level, occlusionLimit(float(levelInto(dirFloodAt(cell), axis, bit))));
}
#endif
#endif

#endif
