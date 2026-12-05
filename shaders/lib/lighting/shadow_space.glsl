// Shadow map space shared by the shadow pass and every shadow lookup.
// The map is distorted radially so texels concentrate around the player, and the
// depth range is compressed so tall terrain far towards the light still casts.
#ifndef SOLSTICE_SHADOW_SPACE
#define SOLSTICE_SHADOW_SPACE

/*
const float shadowDistanceRenderMul = 1.0;
const bool shadowHardwareFiltering = true;
const bool shadowtex0Nearest = false;
const bool shadowtex1Nearest = false;
const float shadowIntervalSize = 2.0;
*/

const float SHADOW_DISTORT = 0.86;     // 0 = no distortion, -> 1 = strong
const float SHADOW_DEPTH_SCALE = 0.2;  // depth range x5

float shadowDistortFactor(vec2 p) {
    return length(p) * SHADOW_DISTORT + (1.0 - SHADOW_DISTORT);
}

// Shadow clip space -> distorted shadow clip space.
vec3 distortShadowClip(vec3 p) {
    return vec3(p.xy / shadowDistortFactor(p.xy), p.z * SHADOW_DEPTH_SCALE);
}

// Size of one shadow texel in blocks at a given (undistorted) shadow clip position.
float shadowTexelWorld(vec2 clipXY) {
    float f = shadowDistortFactor(clipXY);
    return (2.0 * shadowDistance / float(shadowMapResolution)) * f * f / (1.0 - SHADOW_DISTORT);
}

#endif
