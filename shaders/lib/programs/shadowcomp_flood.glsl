// Colored light floodfill (compute, once per frame after the shadow pass).
// The volume follows the rule of vanilla light: a voxel takes the brightest of its 6
// neighbours from the previous frame (shifted when the camera crosses a block boundary)
// minus one light level, emitters inject their hue at their own level, opaque blocks
// stop the light. So at any point the color is the one of the source that
// actually gives the vanilla light level there; a big lava lake no longer tints a cave
// 30 blocks away (a sum of sources would). Ping-pong: even frames read floodA, write floodB.
// The result is used for the *color* of block light; its intensity still comes from
// the vanilla light level.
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

    // rgb = hue * light level / 15 (brightest channel = level), a = same for flames only.
    vec4 light = vec4(0.0);
    if (!solid) {
        ivec3 p = v + shift;
        vec4 n[6] = vec4[6](
            readPrevious(p + ivec3(1, 0, 0), even), readPrevious(p - ivec3(1, 0, 0), even),
            readPrevious(p + ivec3(0, 1, 0), even), readPrevious(p - ivec3(0, 1, 0), even),
            readPrevious(p + ivec3(0, 0, 1), even), readPrevious(p - ivec3(0, 0, 1), even));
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
}
#else
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
#endif
