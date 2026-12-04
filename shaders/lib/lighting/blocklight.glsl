// Block light shared by deferred and forward shading.
//  - Intensity: vanilla light level (it already handles occlusion and distance).
//  - Color: floodfill volume when COLORED_LIGHTS is on (see shadowcomp_flood.glsl),
//    otherwise one blackbody color.
//  - Direction: gradient of the floodfill, so normal maps and faces turned away from a
//    source darken a little (DIRECTIONAL_BLOCKLIGHT).
//  - Flames flicker; the light held in hand lights the surroundings (HAND_LIGHT).
// Requires: settings, uniforms, math, color, materials, lighting.glsl.
#ifndef SOLSTICE_BLOCKLIGHT
#define SOLSTICE_BLOCKLIGHT

#include "/lib/lighting/emitters.glsl"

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
#endif

struct BlockLight {
    vec3 color;   // tint with luminance ~1
    float dir;    // directional factor in [0, 1]
    float flame;  // share of the light coming from flames (for the flicker)
};

BlockLight blockLightAt(vec3 playerPos, vec3 flatNormal, vec3 normal) {
    BlockLight b;
    b.color = blackbody(float(BLOCKLIGHT_TEMP));
    b.dir = 1.0;
    b.flame = 1.0;
#ifdef USE_FLOOD
    vec3 vp = playerToVoxel(playerPos + flatNormal * 0.5);
    vec3 size = vec3(VOXEL_SIZE);
    if (all(greaterThan(vp, vec3(1.5))) && all(lessThan(vp, size - 1.5))) {
        vec4 f = sampleFlood(vp);
        float lum = luminance(f.rgb);
        if (lum > 1e-7) {
            // Fade to the default color near the border of the volume.
            vec3 edgeDist = min(vp, size - vp);
            float edge = saturate(minOf(edgeDist) / 8.0 - 0.2);
            b.color = mix(b.color, f.rgb / lum, edge);
            b.flame = mix(1.0, saturate(f.a / lum), edge);
            // Constant-folded away when the option is 0 (float macros cannot go in #if).
            if (DIRECTIONAL_BLOCKLIGHT > 0.0) {
            vec3 grad = vec3(
                luminance(sampleFlood(vp + vec3(1, 0, 0)).rgb) - luminance(sampleFlood(vp - vec3(1, 0, 0)).rgb),
                luminance(sampleFlood(vp + vec3(0, 1, 0)).rgb) - luminance(sampleFlood(vp - vec3(0, 1, 0)).rgb),
                luminance(sampleFlood(vp + vec3(0, 0, 1)).rgb) - luminance(sampleFlood(vp - vec3(0, 0, 1)).rgb));
            float g = length(grad);
            if (g > 1e-9) {
                vec3 l = grad / g;
                // Strong gradients = a nearby dominant source; flat fields stay omni.
                float w = float(DIRECTIONAL_BLOCKLIGHT) * saturate(g / lum * 1.5) * edge;
                b.dir = mix(1.0, saturate(dot(normal, l) * 0.6 + 0.6), w);
            }
            }
        }
    }
#endif
    return b;
}

// Irradiance (divided by pi, like every other light) from the vanilla block lightmap.
vec3 blockLighting(float lmBlock, vec3 playerPos, vec3 flatNormal, vec3 normal) {
    float intensity = blocklightFalloff(lmBlock) * BLOCKLIGHT_INTENSITY;
    if (intensity <= 0.0) return vec3(0.0);
    BlockLight b = blockLightAt(playerPos, flatNormal, normal);
    float flicker = mix(1.0, flameFlicker(0.0), b.flame);
    return b.color * intensity * b.dir * flicker;
}

#ifdef HAND_LIGHT
// Light held by the player (either hand), treated as a point light at the camera.
// No occlusion: like vanilla dynamic-light mods, it goes through walls.
vec3 handLighting(vec3 playerPos, vec3 normal) {
    int level = max(heldBlockLightValue, heldBlockLightValue2);
    if (level <= 0) return vec3(0.0);
    int id = heldBlockLightValue >= heldBlockLightValue2 ? heldItemId : heldItemId2;
    // Held slightly below and in front of the eyes.
    vec3 toLight = vec3(0.0, -0.3, 0.0) - playerPos;
    float dist = length(toLight);
    float lm = saturate((float(level) - dist) / 15.0);
    float intensity = blocklightFalloff(lm) * HAND_LIGHT_INTENSITY * BLOCKLIGHT_INTENSITY;
    if (intensity <= 0.0) return vec3(0.0);
    vec3 l = toLight / max(dist, 1e-3);
    float lambert = mix(saturate(dot(normal, l)), 1.0, 0.25);
    vec4 e = isEmitter(id) ? emitterLight(id) : vec4(blackbody(float(BLOCKLIGHT_TEMP)), 1.0);
    float flicker = emitterFlickers(id) ? flameFlicker(3.0) : 1.0;
    return e.rgb * intensity * lambert * flicker;
}
#endif

#endif
