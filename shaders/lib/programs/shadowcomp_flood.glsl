// Colored light floodfill (compute, once per frame after the shadow pass).
// Each air voxel takes the average of its 6 neighbours from the previous frame
// (shifted when the camera crosses a block boundary), emitters inject their color,
// opaque blocks stop the light. Ping-pong: even frames read floodA and write floodB.
// The result is used for the *color* of block light; its intensity still comes from
// the vanilla light level, which already handles occlusion and distance.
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

#define FLOOD_GAIN 0.995

// rgb = light, a = luminance of the part emitted by flames (drives the flicker).
vec4 readPrevious(ivec3 v, bool even) {
    if (!insideVoxelVolume(v)) return vec4(0.0);
    return even ? imageLoad(floodA, v) : imageLoad(floodB, v);
}

void main() {
    ivec3 v = ivec3(gl_GlobalInvocationID);
    if (!insideVoxelVolume(v)) return;
    bool even = (frameCounter & 1) == 0;
    ivec3 shift = ivec3(floor(cameraPosition) - floor(previousCameraPosition));

    uint voxel = imageLoad(voxelMap, v).r;
    int id = int(voxel & 255u);
    int emission = int((voxel >> 8u) & 15u);
    bool solid = (voxel & VOXEL_SOLID_BIT) != 0u;

    vec4 light = vec4(0.0);
    if (emission > 0) {
        vec4 e = emitterLight(id > 0 ? id : -1);
        light.rgb = e.rgb * e.a * (float(emission) / 15.0);
        light.a = emitterFlickers(id) ? luminance(light.rgb) : 0.0;
    } else if (!solid) {
        ivec3 p = v + shift;
        vec4 sum = readPrevious(p + ivec3(1, 0, 0), even) + readPrevious(p - ivec3(1, 0, 0), even)
                 + readPrevious(p + ivec3(0, 1, 0), even) + readPrevious(p - ivec3(0, 1, 0), even)
                 + readPrevious(p + ivec3(0, 0, 1), even) + readPrevious(p - ivec3(0, 0, 1), even);
        // Gain < 1 keeps the propagation stable: the field decays roughly like
        // exp(-r / 6) / r around a source, so nearby emitters dominate the mix.
        light = sum * (FLOOD_GAIN / 6.0);
    }

    // Persistent volume: an invalid value would spread and never decay.
    if (any(isnan(light)) || any(isinf(light))) light = vec4(0.0);
    light = clamp(light, vec4(0.0), vec4(64.0));

    if (even) imageStore(floodB, v, light);
    else      imageStore(floodA, v, light);
}
#else
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
#endif
