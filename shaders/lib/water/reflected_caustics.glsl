// Sunlight mirrored by the water onto what stands next to it (WATER_REFLECTED_CAUSTICS):
// the rippling light on a wall by a pool, under a bridge or a pier, on a boat hull.
//
// A still water surface mirrors the sun: the light it sends up seems to come from the
// mirrored sun, m = (light.x, -light.y, light.z) seen from the receiver. So a surface
// facing m looks for the water along m:
//  - the water blocks are marked in the voxel volume by the shadow pass (as for WET_SHORE);
//    the ray along m is cut by the planes of the water tops (y + 8/9) below the point, one
//    voxel read per block of height, until it finds water, meets the ground, or has gone
//    16 blocks;
//  - a grid walk then checks that nothing stands between the water and the receiver (no
//    light through a wall or a floor), and the shadow map that the sun reaches that patch
//    of water (the shade of a bridge on the water sends nothing up; no sun underground);
//  - the amount is the Fresnel reflectance of water for the sun's angle (2 % with the sun
//    overhead, about 40 % at 10 degrees: strongest with a low sun), times the clouds;
//  - the ripples: the waves tilt the mirror, a reflected ray turns by twice the tilt, so a
//    receiver `t` blocks from the water gets the light of a patch mapped through
//    x + 2 t grad(h). The brightness is the inverse of the area change of that mapping
//    (as for the refraction caustics in waves.glsl). Along the sun's azimuth the beam
//    leaves the water at a grazing angle, which multiplies that focusing by 1 / sin(sun
//    height) and divides it across: long bright bands that run along the walls. The
//    pattern washes out with the distance to the water, under rain and on choppy water.
// Requires: settings, uniforms, math, color, noise, materials, water/waves.glsl,
// shadows.glsl (USE_SHADOWS), clouds.glsl.
#ifndef SOLSTICE_REFLECTED_CAUSTICS
#define SOLSTICE_REFLECTED_CAUSTICS

#if defined WATER_REFLECTED_CAUSTICS && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES && defined USE_SHADOWS && defined WORLD_OVERWORLD
#define USE_REFLECTED_CAUSTICS
#include "/lib/lighting/voxel.glsl"
#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif

// Top of a water block (still water: 8/9 of a block).
const float WATER_TOP = 0.889;
// Longest path from the water to the receiver (blocks), and the fade before it.
const float RC_MAX_PATH = 16.0;
const float RC_FADE_PATH = 10.0;

// Brightness of the ripple pattern (1 = even light) for light mirrored at waterXZ (world)
// reaching a receiver pathLen blocks away. blur = smallest wavelength kept (blocks).
float reflectedRipples(vec2 waterXZ, float pathLen, vec3 lightDir, float blur) {
    float sinE = max(lightDir.y, 0.05);
    vec2 s = lightDir.xz / max(length(lightDir.xz), 1e-4);   // along the sun's azimuth
    vec2 c = vec2(-s.y, s.x);                                 // across it
    // The ripples that make the dancing light: a little shorter than the swell.
    const float scale = 1.6;
    const float e = 0.1;
    float t = waveTime() * 1.3;
    int oct = min(WATER_OCTAVES, 5);
    float unused;
    vec2 p = waterXZ * scale;
    vec4 warp = waveWarp(p);
    vec2 g0 = waterWaves(p, t, oct, blur * scale, warp, unused).yz;
    vec2 gx = waterWaves(p + vec2(e, 0.0), t, oct, blur * scale, warp, unused).yz;
    vec2 gz = waterWaves(p + vec2(0.0, e), t, oct, blur * scale, warp, unused).yz;
    float hxx = (gx.x - g0.x) / e;
    float hzz = (gz.y - g0.y) / e;
    float hxz = 0.5 * ((gx.y - g0.y) + (gz.x - g0.x)) / e;
    // Curvatures along and across the sun's azimuth.
    float hss = s.x * s.x * hxx + 2.0 * s.x * s.y * hxz + s.y * s.y * hzz;
    float hcc = c.x * c.x * hxx + 2.0 * c.x * c.y * hxz + c.y * c.y * hzz;
    float hsc = s.x * c.x * hxx + (s.x * c.y + s.y * c.x) * hxz + s.y * c.y * hzz;
    // Focal strengths (curvature per block = amplitude x scale^2 x the normalized one),
    // then saturated: past the focus the pattern only gets denser, not brighter.
    float focus = 2.0 * pathLen * WAVE_AMPLITUDE * WATER_WAVE_HEIGHT * waveWeather() * scale * scale;
    float ks = focus / sinE;
    float kc = focus * sinE;
    const float kMax = 4.0;
    ks = kMax * (1.0 - exp(-ks / kMax));
    kc = kMax * (1.0 - exp(-kc / kMax));
    float det = (1.0 + ks * hss) * (1.0 + kc * hcc) - ks * kc * hsc * hsc;
    return min(0.8 / max(abs(det), 0.15), 4.0);
}

// Nothing that stops light between origin and the water block `water` (at most
// `steps` blocks, axis-aligned grid walk). Leaves let half of it through.
float mirroredPathClear(vec3 origin, vec3 dir, ivec3 water, int steps) {
    vec3 sd = vec3(dir.x >= 0.0 ? 1.0 : -1.0, dir.y >= 0.0 ? 1.0 : -1.0, dir.z >= 0.0 ? 1.0 : -1.0);
    vec3 d = sd * max(abs(dir), vec3(1e-5));
    ivec3 cell = ivec3(floor(origin));
    vec3 tDelta = 1.0 / abs(d);
    vec3 tMax = (vec3(cell) + max(sd, 0.0) - origin) / d;
    ivec3 stepI = ivec3(sd);
    float clear = 1.0;
    for (int i = 0; i < 28; ++i) {
        if (i >= steps) break;
        ivec3 axis;
        if (tMax.x < tMax.y && tMax.x < tMax.z) axis = ivec3(1, 0, 0);
        else if (tMax.y < tMax.z)               axis = ivec3(0, 1, 0);
        else                                    axis = ivec3(0, 0, 1);
        cell += axis * stepI;
        tMax += vec3(axis) * tDelta;
        if (cell == water || !insideVoxelVolume(cell)) break;
        uint v = texelFetch(voxelSampler, cell, 0).r;
        if (v == 0u) continue;
        if (voxelBlocksRays(v)) return 0.0;
        if (int(v & 255u) == MAT_LEAVES) clear *= 0.5;
    }
    return clear;
}

// Irradiance (like `direct` in deferred lighting) of the sunlight mirrored by the water
// on a surface. pixelSize = size of a screen pixel on the surface (blocks).
vec3 waterReflectedLight(vec3 playerPos, vec3 flatNormal, vec3 normal, float skyLight,
                         vec3 lightDir, vec3 lightColor, float pixelSize) {
    // The sun (or the moon) up, a surface that sees the sky a little, facing the mirrored
    // light, not too far.
    if (lightDir.y < 0.03 || skyLight < 0.25 || maxOf(lightColor) < 1e-5) return vec3(0.0);
    vec3 m = vec3(lightDir.x, -lightDir.y, lightDir.z);
    float facing = dot(flatNormal, m);
    float dist = length(playerPos);
    if (facing < 0.02 || dist > 64.0) return vec3(0.0);
    vec3 origin = playerPos + flatNormal * 0.05;
    vec3 vp = playerToVoxel(origin);
    ivec3 start = ivec3(floor(vp));
    if (any(lessThan(start, ivec3(1))) || any(greaterThanEqual(start, VOXEL_SIZE - 1))) return vec3(0.0);
    // Under water: the refraction caustics take over.
    if (int(texelFetch(voxelSampler, start, 0).r & 255u) == MAT_WATER) return vec3(0.0);

    // Water along m: one read per water level below the point.
    float path = -1.0;
    ivec3 water = ivec3(0);
    int top = int(floor(vp.y - WATER_TOP));
    for (int k = 0; k < 8; ++k) {
        int y = top - k;
        float t = (vp.y - (float(y) + WATER_TOP)) / lightDir.y;
        if (t > RC_MAX_PATH) break;
        vec3 q = vp + m * t;
        ivec3 c = ivec3(int(floor(q.x)), y, int(floor(q.z)));
        if (!insideVoxelVolume(c)) break;
        uint v = texelFetch(voxelSampler, c, 0).r;
        if (int(v & 255u) == MAT_WATER) { path = t; water = c; break; }
        // The ray meets the ground (or a block) before any water.
        if (voxelBlocksRays(v)) break;
    }
    if (path < 0.0) return vec3(0.0);

    ivec3 dm = abs(water - start);
    float clear = mirroredPathClear(vp, m, water, dm.x + dm.y + dm.z);
    if (clear <= 0.0) return vec3(0.0);
    // The sun on that patch of water.
    vec3 waterPlayer = origin + m * path;
    float sun = shadowSimple(waterPlayer + vec3(0.0, 0.05, 0.0)) * cloudShadow(waterPlayer + cameraPosition, lightDir);
    if (sun <= 0.0) return vec3(0.0);

    // Fresnel reflectance of water (F0 = 0.02) for the light's angle on a flat surface.
    float fresnel = 0.02 + 0.98 * pow(1.0 - lightDir.y, 5.0);
    // Ripples, filtered to what a pixel can show: a pixel on a wall covers a patch of
    // water stretched by 1 / sin(sun height); the sun disk blurs them with the distance.
    float blur = max(pixelSize / max(lightDir.y, 0.1), 0.15) + path * 0.01;
    float ripples = reflectedRipples(waterPlayer.xz + cameraPosition.xz, path, lightDir, blur);
    // Washes out with the distance to the water and under rain (broken surface).
    float contrast = exp(-path * 0.06) * (1.0 - 0.7 * rainStrength);
    ripples = mix(1.0, ripples, contrast);

    float fade = (1.0 - smoothstep(RC_FADE_PATH, RC_MAX_PATH, path)) * (1.0 - smoothstep(48.0, 64.0, dist))
               * smoothstep(0.25, 0.5, skyLight);
    float NoM = saturate(dot(normal, m)) * step(0.0, facing);
    return lightColor * (fresnel * NoM * sun * clear * ripples * fade * REFLECTED_CAUSTICS_STRENGTH);
}
#endif

#endif
