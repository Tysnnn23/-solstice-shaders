// Rain-wet surfaces and puddles. Deterministic from world position, normal and skylight,
// so deferred (shading) and composite (screen-space reflections) agree on the result.
// Requires: settings, uniforms, math, noise, materials, water/waves.glsl.
#ifndef SOLSTICE_WETNESS
#define SOLSTICE_WETNESS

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
    if (amount <= 0.001 || id == MAT_WATER || isPlant(id)) return w;
    // Faces turned down stay dry, walls get streaks of water.
    w.wet = amount * mix(0.55, 1.0, saturate(flatNormal.y));
    if (flatNormal.y > 0.9) {
        float n = valueNoise2(worldPos.xz * 0.11) * 0.65 + valueNoise2(worldPos.xz * 0.37 + 13.7) * 0.35;
        float threshold = 0.62 - 0.12 * PUDDLE_AMOUNT;
        w.puddle = smoothstep(threshold, threshold + 0.1, n) * smoothstep(0.3, 0.9, amount);
    }
#endif
    return w;
}

// Wet materials get darker (water fills the pores) and glossier (Lagarde 2013).
void applyWetness(Wetness w, float porosity, inout vec3 albedo, inout float smoothness) {
    if (w.wet <= 0.0) return;
    float darken = mix(1.0, 0.55, w.wet * mix(0.35, 1.0, porosity));
    albedo *= darken;
    smoothness = mix(smoothness, max(smoothness, 0.82), w.wet * 0.8);
    smoothness = mix(smoothness, 0.97, w.puddle);
    albedo *= mix(1.0, 0.85, w.puddle);
}

// Puddles are flat (water fills the bumps of the normal map) and ripple under rain.
vec3 wetSurfaceNormal(Wetness w, vec3 n, vec3 flatNormal, vec3 worldPos) {
    if (w.puddle <= 0.0) return n;
    vec3 wn = flatNormal;
#ifdef RAIN_RIPPLES
    vec2 s = rainRipples(worldPos.xz, frameTimeCounter) * rainStrength;
    wn = normalize(vec3(-s.x, 1.0, -s.y));
#endif
    return normalize(mix(n, wn, w.puddle));
}

#endif
