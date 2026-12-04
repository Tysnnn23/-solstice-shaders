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

Wetness surfaceWetness(vec3 worldPos, vec3 flatNormal, float skyLight, int id) {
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

// Wet materials get darker (water fills the pores) and glossier (Lagarde 2013).
void applyWetness(Wetness w, float porosity, inout vec3 albedo, inout float smoothness) {
    if (w.wet <= 0.0 && w.puddle <= 0.0) return;
    float darken = mix(1.0, 0.55, w.wet * mix(0.35, 1.0, porosity));
    albedo *= darken;
    smoothness = mix(smoothness, max(smoothness, 0.82), w.wet * 0.8);
    smoothness = mix(smoothness, 0.97, w.puddle);
    albedo *= mix(1.0, 0.85, w.puddle);
}

#ifdef RAIN_SPLASHES
// Rain drops hitting the ground. Every cell of a 0.4-block grid gets a drop from time
// to time, at a new place each time. An impact lasts a fifth of a second: a crown of
// water that opens, and the droplet thrown back up in its center.
// Returns x = white water of the splash (0..1), yz = slope of the small wave it pushes.
vec3 rainImpacts(vec2 p, float t) {
    const float cellSize = 0.4;
    vec2 q = p / cellSize - 0.5;
    vec2 base = floor(q);
    vec3 result = vec3(0.0);
    for (int i = 0; i < 4; ++i) {
        vec2 c = base + vec2(i & 1, i >> 1);
        ivec2 ci = ivec2(c) & 4095;
        vec3 h = hash33(uvec3(ci, 91));
        // Each cell has its own rhythm; `turn` numbers its successive drops.
        float period = 0.45 + 0.5 * h.z;
        float clock = t / period + h.x * 7.0;
        float turn = floor(clock);
        vec3 k = hash33(uvec3(ci.x + int(turn) * 131, ci.y + int(turn) * 57, 23));
        if (k.z > 0.55 * RAIN_AMOUNT) continue;
        float age = (clock - turn) * period / 0.2;   // 0..1 over the life of the splash
        if (age >= 1.0) continue;
        vec2 dv = (q - (c + 0.25 + 0.5 * k.xy)) * cellSize;  // blocks, from the impact
        float d = length(dv);
        float radius = 0.015 + 0.1 * sqrt(age);
        float width = 0.008 + 0.012 * age;
        float x = (d - radius) / width;
        float fade = (1.0 - age) * (1.0 - age);
        float ring = exp(-x * x) * fade;
        // Droplet bouncing back: a dot that swells then goes, in the first half.
        float bounce = exp(-d * d / (0.018 * 0.018)) * sin(saturate(age * 2.2) * PI);
        result.x += ring * 0.8 + bounce;
        result.yz += dv / max(d, 1e-4) * (-2.0 * x) * ring * 0.9;
    }
    return result;
}
#endif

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
            vec3 hit = rainImpacts(worldPos.xz, frameTimeCounter) * falling * (1.0 - smoothstep(13.0, 26.0, dist));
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

#endif
