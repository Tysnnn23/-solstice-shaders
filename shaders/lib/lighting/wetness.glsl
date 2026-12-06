// Rain-wet surfaces and puddles. Deterministic from world position, normal and skylight,
// so deferred (shading) and composite (screen-space reflections) agree on the result.
// Requires: settings, uniforms, math, noise, materials, water/waves.glsl.
#ifndef SOLSTICE_WETNESS
#define SOLSTICE_WETNESS

#if PUDDLE_DRY_TIME > 0
// Custom uniform (shaders.properties): rain strength that dries out over hours, not seconds.
uniform float puddleWetness;
#endif

struct Wetness {
    float wet;     // 0 = dry, 1 = soaked
    float puddle;  // standing water on flat ground
};

#if defined WET_SHORE && defined WETNESS_SHORE_VOXELS && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define USE_SHORE_WETNESS
#include "/lib/lighting/voxel.glsl"
#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif

// Sand soaked by the water next to it: 1 against the water, 0 about two blocks away.
// The shadow pass marks the water blocks in the voxel volume (WET_SHORE); the distance
// to the closest one around the sand block gives the wet band, which breathes a little
// with the waves.
float shoreWetness(vec3 worldPos, vec3 flatNormal) {
    vec3 vp = playerToVoxel(worldPos - cameraPosition - flatNormal * 0.5);
    ivec3 c = ivec3(floor(vp));
    if (any(lessThan(c, ivec3(3))) || any(greaterThanEqual(c, VOXEL_SIZE - 3))) return 0.0;
    // Sand under water is soaked.
    if (int(texelFetch(voxelSampler, c + ivec3(0, 1, 0), 0).r & 255u) == MAT_WATER) return 1.0;
    float best = 9.0;
    for (int i = 0; i < 12; ++i) {
        // The 8 neighbors, then the 4 blocks two steps away along the axes.
        ivec2 o = i < 8 ? ivec2((i + (i >= 4 ? 1 : 0)) % 3 - 1, (i + (i >= 4 ? 1 : 0)) / 3 - 1)
                        : ivec2(i == 8 ? 2 : (i == 9 ? -2 : 0), i == 10 ? 2 : (i == 11 ? -2 : 0));
        for (int dy = -1; dy <= 0; ++dy) {
            ivec3 q = c + ivec3(o.x, dy, o.y);
            if (int(texelFetch(voxelSampler, q, 0).r & 255u) != MAT_WATER) continue;
            // Horizontal distance from the point to that block of water.
            vec2 d = max(max(vec2(q.xz) - vp.xz, vp.xz - vec2(q.xz) - 1.0), 0.0);
            best = min(best, length(d) + (dy < 0 ? 0.5 : 0.0));
        }
    }
    if (best > 8.0) return 0.0;
    float lap = 0.2 * sin(frameTimeCounter * 0.7 + valueNoise2(worldPos.xz * 0.7) * 6.0);
    float grain = valueNoise2(worldPos.xz * 5.0) * 0.25;
    return 1.0 - smoothstep(0.25, 1.5, best + lap + grain);
}
#endif

Wetness rainWetness(vec3 worldPos, vec3 flatNormal, float skyLight, int id) {
    Wetness w = Wetness(0.0, 0.0);
#ifdef RAIN_PUDDLES
    // Only rainy biomes, only surfaces that see the sky.
    float biomeRain = biome_precipitation == 1 ? 1.0 : 0.0;
    float exposed = linearStep(0.87, 0.97, skyLight);
    float amount = wetness * biomeRain * exposed;
#if PUDDLE_DRY_TIME > 0
    // The ground dries in minutes, the water standing in its hollows takes hours: the
    // puddles shrink from their edges, the small ones go first.
    float pond = max(puddleWetness, wetness) * biomeRain * exposed;
#else
    float pond = amount;
#endif
    if (pond <= 0.001 || id == MAT_WATER || isPlant(id)) return w;
    // Faces turned down stay dry, walls get streaks of water.
    w.wet = amount * mix(0.55, 1.0, saturate(flatNormal.y));
    if (flatNormal.y > 0.9) {
        amount = pond;
        float n = valueNoise2(worldPos.xz * 0.11) * 0.65 + valueNoise2(worldPos.xz * 0.37 + 13.7) * 0.35;
        float threshold = 0.62 - 0.12 * PUDDLE_AMOUNT;
  #ifdef MINI_PUDDLES
        // Puddles form: water first gathers in the small hollows of the ground, the
        // spots spread as the rain goes on, then the large puddles fill up around them.
        // The thresholds come down with the time it has been raining (wetness).
        float small = valueNoise2(worldPos.xz * 1.7 + 41.3) * 0.6 + valueNoise2(worldPos.xz * 4.3 + 7.1) * 0.4;
        small = mix(small, n, 0.25);  // more of them where the ground is already low
        float fillSmall = smoothstep(0.08, 0.7, amount);
        float fillLarge = smoothstep(0.3, 1.0, amount);
        float tSmall = mix(0.92, 0.69 - 0.07 * PUDDLE_AMOUNT, fillSmall);
        float tLarge = mix(0.9, threshold, fillLarge);
        w.puddle = max(smoothstep(tSmall, tSmall + 0.035, small) * step(0.01, fillSmall),
                       smoothstep(tLarge, tLarge + 0.1, n) * step(0.01, fillLarge));
  #else
        w.puddle = smoothstep(threshold, threshold + 0.1, n) * smoothstep(0.3, 0.9, amount);
  #endif
    }
#endif
    return w;
}

Wetness surfaceWetness(vec3 worldPos, vec3 flatNormal, float skyLight, int id) {
    Wetness w = rainWetness(worldPos, flatNormal, skyLight, id);
#ifdef USE_SHORE_WETNESS
    if (id == MAT_SAND && flatNormal.y > -0.5) w.wet = max(w.wet, shoreWetness(worldPos, flatNormal) * 0.9);
#endif
    return w;
}

// Wet materials get darker (water fills the pores) and glossier (Lagarde 2013).
void applyWetness(Wetness w, float porosity, inout vec3 albedo, inout float smoothness) {
    if (w.wet <= 0.0 && w.puddle <= 0.0) return;
    float darken = mix(1.0, 0.55, w.wet * mix(0.35, 1.0, porosity));
    albedo *= darken;
    smoothness = mix(smoothness, max(smoothness, 0.82), w.wet * 0.8);
    smoothness = mix(smoothness, 0.97, w.puddle);
    albedo *= mix(1.0, 0.85, w.puddle);
}

#if RAIN_STYLE == 1
// Puddles are flat (water fills the bumps of the normal map) and carry the ring waves of
// the drops landing in them, as the water of a lake does (lib/water/rain_impacts.glsl:
// same impacts, so the droplets of composite jump out of them). On the thin film of wet
// ground the drops only punch their craters and a faint, quickly damped ring. Rings too
// fine for the pixel turn into roughness (`smoothness` is lowered), never into flicker.
vec3 wetSurfaceNormal(Wetness w, vec3 n, vec3 flatNormal, vec3 worldPos, inout float smoothness, out float splash) {
    splash = 0.0;
  #if defined RAIN_RIPPLES || defined RAIN_SPLASHES
    float falling = rainStrength * saturate(max(w.wet, w.puddle) * 3.0);
    if (falling <= 0.01 || flatNormal.y < 0.9) return w.puddle > 0.0 ? normalize(mix(n, flatNormal, w.puddle)) : n;
    vec3 toSurface = worldPos - cameraPosition;
    float dist = length(toSurface);
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    float footprint = dist * pixelAngle / sqrt(max(abs(toSurface.y) / max(dist, 1e-3), 0.02));
    vec3 rings = vec3(0.0);
    if (w.puddle > 0.0) {
    #ifdef RAIN_RIPPLES
      #ifdef RAIN_SPLASHES
        rings = rainRingWaves(worldPos.xz, frameTimeCounter, footprint, falling, true);
      #else
        rings = rainRingWaves(worldPos.xz, frameTimeCounter, footprint, falling, false);
      #endif
    #endif
    }
    #ifdef RAIN_SPLASHES
    else if (dist < 24.0) {
        // Film of water: the rings die within a few millimetres of travel.
        rings = rainRingWaves(worldPos.xz, frameTimeCounter, footprint, falling * 0.3 * (1.0 - smoothstep(14.0, 24.0, dist)), true);
    }
    #endif
    // GGX alpha of the unresolved ripples, added to the material's own.
    float weight = max(w.puddle, 0.3 * w.wet);
    float a0 = roughnessFromSmoothness(smoothness);
    smoothness = 1.0 - sqrt(sqrt(a0 * a0 + 2.0 * rings.z * weight));
    if (w.puddle <= 0.0) return normalize(n + vec3(-rings.x, 0.0, -rings.y));
    vec3 wn = normalize(vec3(-rings.x, 1.0, -rings.y));
    return normalize(mix(n, wn, w.puddle));
  #else
    return w.puddle > 0.0 ? normalize(mix(n, flatNormal, w.puddle)) : n;
  #endif
}

vec3 wetSurfaceNormal(Wetness w, vec3 n, vec3 flatNormal, vec3 worldPos) {
    float splash;
    float smoothness = 1.0;
    return wetSurfaceNormal(w, n, flatNormal, worldPos, smoothness, splash);
}

#else
// Puddles are flat (water fills the bumps of the normal map) and ripple under rain.
// `splash` returns the white water thrown up by the drops (to be lit by the caller).
vec3 wetSurfaceNormal(Wetness w, vec3 n, vec3 flatNormal, vec3 worldPos, out float splash) {
    splash = 0.0;
#ifdef RAIN_SPLASHES
    vec2 impactSlope = vec2(0.0);
    float falling = rainStrength * w.wet;
    if (falling > 0.02 && flatNormal.y > 0.9) {
        // Too small to see (and to sample) from far away.
        float dist = distance(worldPos, cameraPosition);
        if (dist < 26.0) {
            float pixel = dist * 2.0 / (gbufferProjection[1][1] * viewHeight);
            vec3 hit = rainImpacts(worldPos.xz, frameTimeCounter, pixel) * falling * (1.0 - smoothstep(13.0, 26.0, dist));
            splash = hit.x;
            impactSlope = hit.yz;
        }
    }
#endif
    if (w.puddle <= 0.0) {
#ifdef RAIN_SPLASHES
        // Thin film of water on wet ground: the impacts still push a small wave.
        if (splash > 0.0) n = normalize(n + vec3(-impactSlope.x, 0.0, -impactSlope.y) * 0.35);
#endif
        return n;
    }
    vec3 wn = flatNormal;
    vec2 s = vec2(0.0);
#ifdef RAIN_RIPPLES
    s = rainRipples(worldPos.xz, frameTimeCounter) * rainStrength;
#endif
#ifdef RAIN_SPLASHES
    s += impactSlope * 0.6;
#endif
    wn = normalize(vec3(-s.x, 1.0, -s.y));
    return normalize(mix(n, wn, w.puddle));
}

vec3 wetSurfaceNormal(Wetness w, vec3 n, vec3 flatNormal, vec3 worldPos) {
    float splash;
    return wetSurfaceNormal(w, n, flatNormal, worldPos, splash);
}

// Same call as RAIN_STYLE 1 (the roughness of the ripples is not modelled here).
vec3 wetSurfaceNormal(Wetness w, vec3 n, vec3 flatNormal, vec3 worldPos, inout float smoothness, out float splash) {
    return wetSurfaceNormal(w, n, flatNormal, worldPos, splash);
}
#endif

#endif
