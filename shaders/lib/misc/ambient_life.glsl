// Life in the air of the Overworld (AMBIENT_LIFE):
//  - by day, pollen and dust drift with the wind; they only show where the sun hits
//    them, and glitter when looking towards the sun (strong forward scattering);
//  - on clear nights, fireflies wander and blink just above the ground, in warm and
//    temperate places.
// Like the Nether embers, the specks live in a lattice fixed in the world (one speck at
// most per cell, drifting slowly): the view ray walks the cells it crosses, so they keep
// their place in space when the player moves.
// Requires: uniforms, math, color, noise, atmosphere (sky_extras for coldSmooth),
// lightDir / lightColor, and shadows.glsl when USE_SHADOWS is defined.
#ifndef SOLSTICE_AMBIENT_LIFE
#define SOLSTICE_AMBIENT_LIFE

#if defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define LIFE_VOXELS
#include "/lib/lighting/voxel.glsl"
#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif

// Ground (a solid block) within 3 blocks below, and free air here.
bool aboveGround(vec3 playerPos) {
    ivec3 v = ivec3(floor(playerToVoxel(playerPos)));
    if (!insideVoxelVolume(v) || v.y < 4) return false;
    if (voxelBlocksRays(texelFetch(voxelSampler, v, 0).r)) return false;
    for (int i = 1; i <= 3; ++i) {
        if (voxelBlocksRays(texelFetch(voxelSampler, v - ivec3(0, i, 0), 0).r)) return true;
    }
    return false;
}
#endif

// mode 0 = pollen (day), 1 = fireflies (night). Returns added radiance.
vec3 lifeSpecks(vec3 dir, float dist, int mode, float amount) {
    float t = frameTimeCounter;
    float cellSize = mode == 0 ? 1.7 : 2.6;
    float density = mode == 0 ? 0.35 : 0.32;
    float reach = mode == 0 ? 14.0 : 24.0;
    // Pollen drifts with the wind, fireflies hang around.
    vec3 drift = mode == 0 ? vec3(0.8, 0.05, 0.6) * (t * 0.35) : vec3(0.0);
    vec3 o = (cameraPosition - drift) / cellSize;
    float maxT = min(dist, reach) / cellSize;
    vec3 cell = floor(o);
    vec3 stepSign = vec3(dir.x < 0.0 ? -1.0 : 1.0, dir.y < 0.0 ? -1.0 : 1.0, dir.z < 0.0 ? -1.0 : 1.0);
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-5));
    vec3 tMax = (cell + max(stepSign, 0.0) - o) * stepSign * tDelta;
    vec3 sum = vec3(0.0);
    float forward = mode == 0 ? min(hgPhase(dot(dir, lightDir), 0.75) * 4.0 * PI, 12.0) : 0.0;
    for (int i = 0; i < 20; ++i) {
        vec3 h = hash33(uvec3(ivec3(cell) & 2047) + uvec3(0, 0, uint(mode) * 4099u));
        bool candidate = h.z < density;
        if (candidate && mode == 0) {
            // Pollen only counts when glow * fade > 0.01, i.e. within 2.15 r (r <= 0.0294
            // block) of the ray, and its wander moves it by 0.31 block at most: specks
            // whose resting place is farther than 0.25 cell (0.425 block) from the ray
            // add nothing. Skips the trigonometry for nearly all of them.
            vec3 rest = cell + 0.2 + 0.6 * vec3(h.y, fract(h.x * 7.1), fract(h.x * 13.7)) - o;
            vec3 across = rest - dot(rest, dir) * dir;
            candidate = dot(across, across) < 0.0625;
        }
        if (candidate) {
            vec3 wander = mode == 0
                ? 0.18 * vec3(sin(t * 0.9 + h.x * 40.0), sin(t * 1.3 + h.y * 30.0), cos(t * 0.8 + h.y * 40.0))
                : 0.45 * vec3(sin(t * 0.37 + h.x * 40.0) + 0.5 * sin(t * 0.91 + h.y * 17.0),
                              0.6 * sin(t * 0.53 + h.y * 23.0),
                              cos(t * 0.31 + h.y * 40.0) + 0.5 * sin(t * 0.77 + h.x * 13.0));
            vec3 toSpeck = cell + 0.2 + 0.6 * vec3(h.y, fract(h.x * 7.1), fract(h.x * 13.7)) + wander / cellSize - o;
            float along = dot(toSpeck, dir);
            if (along > 0.6 / cellSize && along < maxT) {
                vec3 playerPos = toSpeck * cellSize;
                float d2 = max(dot(toSpeck, toSpeck) - along * along, 0.0) * cellSize * cellSize;
                float alongB = along * cellSize;
                float fade = smoothstep(0.6, 1.6, alongB) * (1.0 - smoothstep(reach * 0.7, reach, alongB));
                if (mode == 0) {
                    // About a pixel wide: a fleck of dust caught in the light.
                    float r = max(0.012, 0.0021 * alongB);
                    float glow = exp(-d2 / (r * r));
                    if (glow * fade > 0.01) {
                        float lit = 1.0;
#ifdef USE_SHADOWS
                        lit = shadowSimple(playerPos);
#endif
                        float twinkle = 0.55 + 0.45 * sin(t * (3.0 + 5.0 * h.x) + h.y * TAU);
                        sum += lightColor * (glow * fade * lit * twinkle * (0.07 + 0.1 * forward));
                    }
                } else {
                    bool ok = true;
#ifdef LIFE_VOXELS
                    ok = aboveGround(playerPos);
#else
                    // Without the voxel volume: around the height of the player's legs.
                    ok = abs(playerPos.y + 0.9) < 1.6;
#endif
                    if (ok) {
                        float r = max(0.035, 0.0026 * alongB);
                        float glow = exp(-d2 / (r * r)) + 0.12 * exp(-d2 / (r * r * 16.0));
                        // Slow pulses of light with dark pauses in between.
                        float pulse = sin(t * (0.9 + 0.8 * h.x) + h.y * 40.0);
                        pulse = pow(saturate(pulse), 3.0);
                        sum += vec3(0.62, 1.0, 0.2) * (glow * fade * pulse * 0.09);
                    }
                }
            }
        }
        float tNext = min(tMax.x, min(tMax.y, tMax.z));
        if (tNext > maxT) break;
        vec3 mask = vec3(tMax.x <= tNext ? 1.0 : 0.0, tMax.y <= tNext && tMax.x > tNext ? 1.0 : 0.0,
                         tMax.z <= tNext && tMax.x > tNext && tMax.y > tNext ? 1.0 : 0.0);
        cell += stepSign * mask;
        tMax += tDelta * mask;
    }
    return sum * amount;
}

vec3 ambientLife(vec3 dir, float dist) {
    if (isEyeInWater != 0) return vec3(0.0);
    float open = eyeSkyLight();
    float clear = 1.0 - rainStrength;
    if (open < 0.2 || clear < 0.05) return vec3(0.0);
    vec3 sunDirW = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    float day = smoothstep(0.02, 0.18, sunDirW.y);
    float night = smoothstep(-0.02, -0.15, sunDirW.y) * (1.0 - clamp(coldSmooth, 0.0, 1.0));
    vec3 c = vec3(0.0);
    if (day > 0.01) c += lifeSpecks(dir, dist, 0, day * clear * open);
#ifdef FIREFLIES
    if (night > 0.01) c += lifeSpecks(dir, dist, 1, night * clear * clear * open);
#endif
    return c;
}

#endif
