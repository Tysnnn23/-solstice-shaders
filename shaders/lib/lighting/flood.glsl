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
#endif

#endif
