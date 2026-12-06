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
//    height) and divides it across: long bright bands that run along the walls.
//    REFLECTED_CAUSTICS_STYLE 0 (soft, 1.11/1.12) uses the swell of the visible water,
//    washed out with the distance and under rain. Style 1 (sharp, default) uses the
//    short ripples that really draw the network, kept at their focus, filtered only by
//    the sun disk and the pixel, and moved by the tilt of the water (see
//    reflectedRipplesSharp); it also lights receivers that hardly see the sky.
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
#if REFLECTED_CAUSTICS_STYLE == 1
// Sky light below which a surface is taken for underground, and the fade above it.
const float RC_MIN_SKY = 0.04;
const float RC_FULL_SKY = 0.15;
#endif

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

#if REFLECTED_CAUSTICS_STYLE == 1
// ---------------------------------------------------------------- Sharp style
// The light network on a wall by the water comes from the short ripples (a few tenths of
// a block to ~2 blocks), not from the swell: a ripple of slope s and wave number k
// focuses the mirrored sun at a distance sin(sun height) / (2 s k) along the sun's
// azimuth, a few tenths of a block. Past that focus every ripple draws its own pair of
// fold lines per period: the network keeps its contrast with the distance, its lines
// only get blurred by the sun disk (0.53 degree) and by the pixel.
// Capillary ripples have sharp troughs and round crests (Crapper's profile): the troughs
// are the concave mirrors that focus, so the profile is the peaked exp(sin x - 1) of
// waves.glsl turned upside down.
// The wave vectors lie on the lattice of a 240-block tile (as the natural waves of
// waves.glsl): exact sines far from the world origin, no jump when Iris shifts the camera
// position by 30000 blocks.
const float RC_TILE = 240.0;
const int RC_RIPPLES = 6;
// Wavelengths 2.4 to 0.5 block (geometric), in the fan of directions of the wind waves.
const ivec2 RC_K[RC_RIPPLES] = ivec2[RC_RIPPLES](
    ivec2(75, 66), ivec2(130, -42), ivec2(40, 183), ivec2(243, 82), ivec2(267, -228), ivec2(274, 394));
// Slope of each ripple at WATER_WAVE_HEIGHT = 1 (a breeze on a pool or a lake).
const float RC_SLOPE = 0.05;
// Focal strength a ripple keeps past its focus: its fold lines, not a brighter light.
const float RC_FOCUS_CAP = 0.6;
// Brightest point of a fold line (relative to the mean) before the blur of the sun disk.
const float RC_MIN_DET = 0.08;
// Angular diameter of the sun (radians).
const float RC_SUN_DISK = 0.0093;

// Two value noises tiling over `cells` cells (q in cells).
vec2 rcTiledNoise2(vec2 q, int cells) {
    vec2 i = floor(q);
    vec2 f = q - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    ivec2 c0 = ivec2(mod(i, float(cells)));
    ivec2 c1 = (c0 + 1) % cells;
    vec2 a = hash22(uvec2(c0));
    vec2 b = hash22(uvec2(c1.x, c0.y));
    vec2 d = hash22(uvec2(c0.x, c1.y));
    vec2 e = hash22(uvec2(c1));
    return mix(mix(a, b, u.x), mix(d, e, u.x), u.y);
}

// Brightness of the light network (mean ~1) for the sun mirrored at tileXZ (world
// position wrapped into the 240-block tile) reaching a receiver pathLen blocks away.
// facing = cosine between the receiver and the mirrored light; pixelSize = size of a
// pixel on the receiver (blocks).
// The mirrored rays leave the water at the sun's height E: a tilt g of the surface turns
// them by 2 g, i.e. moves them by 2 t g on a receiver t blocks away, across the beam:
// along the sun's azimuth (s) the water is seen foreshortened by sin E, across it (c)
// the beam keeps its width. The brightness is the inverse of the area change of that
// mapping (as for the refraction caustics of waves.glsl):
//   det = (1 - 2t/sinE h_ss) (1 - 2t sinE h_cc) - 4 t^2 h_sc^2.
float reflectedRipplesSharp(vec2 tileXZ, float pathLen, vec3 lightDir, float facing, float pixelSize) {
    float sinE = max(lightDir.y, 0.05);
    vec2 s = lightDir.xz / max(length(lightDir.xz), 1e-4);
    vec2 c = vec2(-s.y, s.x);
#ifdef WATER_WAVES
    float slope = RC_SLOPE * WATER_WAVE_HEIGHT * waveWeather();
#else
    float slope = 0.0;
#endif
    float ks = 2.0 * pathLen / sinE;
    float kc = 2.0 * pathLen * sinE;
    // Blur on the water (blocks): the sun disk seen from the receiver and the pixel,
    // across the beam, then stretched by 1 / sinE along the azimuth.
    float sunBlur = pathLen * RC_SUN_DISK;
    float blurS = length(vec2(pixelSize * facing, sunBlur)) / sinE;
    float blurC = length(vec2(pixelSize, sunBlur));
    // Bent crests: the phase of every ripple is shifted by two slow noise fields.
    vec2 q = tileXZ * (1.0 / RC_TILE);
    vec2 warpA = rcTiledNoise2(q * 52.0, 52) - 0.5;
    vec2 warpB = rcTiledNoise2(q * 141.0, 141) - 0.5;
    float t = waveTime();
    // 1. Each ripple: phase, visibility and focal strengths (along and across the beam,
    //    kept at the focus past it); the displacement of the light they cause.
    float phase[RC_RIPPLES];
    float vis[RC_RIPPLES];
    float fs[RC_RIPPLES];
    float fc[RC_RIPPLES];
    vec2 shift = vec2(0.0);
    float focused = 0.0;
    for (int i = 0; i < RC_RIPPLES; ++i) {
        vec2 kv = vec2(RC_K[i]) * (TAU / RC_TILE);
        float k = length(kv);
        vec2 d = kv / k;
        float ds = dot(d, s), dc = dot(d, c);
        // Filtered once the blur covers a good part of a wavelength.
        vis[i] = 1.0 - smoothstep(0.2, 0.5, length(vec2(blurS * ds, blurC * dc)) * k * (1.0 / TAU));
        // Deep-water dispersion, as the natural waves of waves.glsl.
        phase[i] = dot(kv, tileXZ) + sqrt(9.8 * k) * 0.55 * t + float(i) * 2.39996
                 + dot(warpA, d.yx) * 10.0 + dot(warpB, d.yx) * 5.0;
        float qs = ks * slope * k, qc = kc * slope * k;
        fs[i] = RC_FOCUS_CAP * (1.0 - exp(-qs / RC_FOCUS_CAP));
        fc[i] = RC_FOCUS_CAP * (1.0 - exp(-qc / RC_FOCUS_CAP));
        focused += vis[i] * (1.0 - exp(-(qs * ds * ds + qc * dc * dc) / RC_FOCUS_CAP));
        // The light leaving this point lands 2 t grad(h) further across the beam (seen on
        // the water: / sinE along the azimuth, x sinE across it).
        float slopeDir = cos(phase[i]) * exp(sin(phase[i]) - 1.0) * vis[i] / k;
        shift += slopeDir * (fs[i] * ds * s + fc[i] * dc * c);
    }
    // 2. The receiver sees the water patch whose light lands on it (one step of the
    //    inverse mapping): the network moves and bends with the tilt of the longer
    //    ripples, magnified by the distance, which makes it dance. Curvatures there.
    float Kss = 0.0, Kcc = 0.0, Ksc = 0.0, Kcs = 0.0;
    for (int i = 0; i < RC_RIPPLES; ++i) {
        if (vis[i] <= 0.0) continue;
        vec2 kv = vec2(RC_K[i]) * (TAU / RC_TILE);
        vec2 d = normalize(kv);
        float ds = dot(d, s), dc = dot(d, c);
        float x = phase[i] - dot(kv, shift);
        float sx = sin(x);
        float cx = cos(x);
        // Curvature / (slope k), positive in the sharp troughs.
        float curv = (sx - cx * cx) * exp(sx - 1.0) * vis[i];
        Kss += fs[i] * curv * ds * ds;
        Kcc += fc[i] * curv * dc * dc;
        Ksc += fs[i] * curv * ds * dc;
        Kcs += fc[i] * curv * ds * dc;
    }
    float det = (1.0 - Kss) * (1.0 - Kcc) - Ksc * Kcs;
    // Evaluated this way the inverse of the area change still averages to a little more
    // than 1 once the ripples focus: divided by that mean (fitted on the pattern for sun
    // heights of 8 to 80 degrees and distances of 0.2 to 14 blocks, within ~5 %), the
    // network keeps the energy the flat water reflects.
    focused *= 1.0 / float(RC_RIPPLES);
    float mean = 1.0 + 0.4 * min(1.0, 0.33 + 1.3 * sinE) * pow(focused, 2.5);
    return 1.0 / (max(abs(det), RC_MIN_DET) * mean);
}
#endif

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
#if REFLECTED_CAUSTICS_STYLE == 1
    // The grid walk and the shadow map on the water already say whether the light gets
    // there: the sky light only rules out what lies deep underground (a boathouse or a
    // pier deck hardly sees the sky, yet catches the light of the water by its opening).
    if (lightDir.y < 0.03 || skyLight < RC_MIN_SKY || maxOf(lightColor) < 1e-5) return vec3(0.0);
#else
    if (lightDir.y < 0.03 || skyLight < 0.25 || maxOf(lightColor) < 1e-5) return vec3(0.0);
#endif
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
#if REFLECTED_CAUSTICS_STYLE == 1
    // The light network of the ripples (filtered by the sun disk and the pixel); rain
    // breaks the surface and washes it out.
    vec2 tileXZ = mod(waterPlayer.xz + mod(cameraPosition.xz, RC_TILE), RC_TILE);
    float ripples = reflectedRipplesSharp(tileXZ, path, lightDir, facing, pixelSize);
    float contrast = 1.0 - 0.7 * rainStrength;
    ripples = mix(1.0, ripples, contrast);
    float fade = (1.0 - smoothstep(RC_FADE_PATH, RC_MAX_PATH, path)) * (1.0 - smoothstep(48.0, 64.0, dist))
               * smoothstep(RC_MIN_SKY, RC_FULL_SKY, skyLight);
#else
    // Ripples, filtered to what a pixel can show: a pixel on a wall covers a patch of
    // water stretched by 1 / sin(sun height); the sun disk blurs them with the distance.
    float blur = max(pixelSize / max(lightDir.y, 0.1), 0.15) + path * 0.01;
    float ripples = reflectedRipples(waterPlayer.xz + cameraPosition.xz, path, lightDir, blur);
    // Washes out with the distance to the water and under rain (broken surface).
    float contrast = exp(-path * 0.06) * (1.0 - 0.7 * rainStrength);
    ripples = mix(1.0, ripples, contrast);

    float fade = (1.0 - smoothstep(RC_FADE_PATH, RC_MAX_PATH, path)) * (1.0 - smoothstep(48.0, 64.0, dist))
               * smoothstep(0.25, 0.5, skyLight);
#endif
    float NoM = saturate(dot(normal, m)) * step(0.0, facing);
    return lightColor * (fresnel * NoM * sun * clear * ripples * fade * REFLECTED_CAUSTICS_STRENGTH);
}
#endif

#endif
