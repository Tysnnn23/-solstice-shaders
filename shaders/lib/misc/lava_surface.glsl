// Surface of lava (NETHER_STYLE 1, every dimension): a slow pattern of heat laid over the
// vanilla texture. Plates of cooled crust, dark and barely glowing, drift on the molten
// lava with molten seams between them; the molten lava glows from deep red through
// orange to yellow in its hottest spots, and churns slowly. On lava falls the pattern
// runs down. The vanilla animation still shows through as a variation of the heat.
// Requires: uniforms, math, noise, color.
#ifndef SOLSTICE_LAVA_SURFACE
#define SOLSTICE_LAVA_SURFACE

// Colour of lava at a heat of 0 (cold crust) to 1 (yellow-hot), sRGB.
vec3 lavaHeatColor(float heat) {
    vec3 crust = vec3(0.2, 0.085, 0.06);
    // The glowing colours are less saturated than they look: the display transform
    // pushes bright, saturated reds towards salmon, these land on red-orange to yellow.
    vec3 red = vec3(0.62, 0.16, 0.04);
    vec3 orange = vec3(1.0, 0.47, 0.1);
    vec3 yellow = vec3(1.0, 0.8, 0.42);
    vec3 c = mix(crust, red, smoothstep(0.0, 0.35, heat));
    c = mix(c, orange, smoothstep(0.35, 0.7, heat));
    return mix(c, yellow, smoothstep(0.78, 1.0, heat));
}

// Plates of crust: Voronoi cells (Worley 1996). x = distance to the nearest seed,
// y = distance to the edge of its cell (approximate: (F2 - F1) / 2), z = id of the cell.
vec3 lavaCells(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    float d1 = 8.0, d2 = 8.0, id = 0.0;
    for (int k = 0; k < 9; ++k) {
        vec2 g = vec2(float(k % 3 - 1), float(k / 3 - 1));
        uvec2 c = uvec2(ivec2(i + g) + 32768);
        vec2 r = g + 0.15 + 0.7 * hash22(c) - f;
        float d = dot(r, r);
        if (d < d1) { d2 = d1; d1 = d; id = hash12(c + 7u); }
        else if (d < d2) d2 = d;
    }
    d1 = sqrt(d1);
    return vec3(d1, 0.5 * (sqrt(d2) - d1), id);
}

// worldPos: position of the fragment, normal: flat normal, dist: distance to the eye.
// albedo (sRGB) and emission are replaced.
void lavaSurface(vec3 worldPos, vec3 normal, float dist, inout vec3 albedo, inout float emission) {
    float t = frameTimeCounter;
    bool pool = abs(normal.y) > 0.5;
    // Pools drift slowly; on the side of a fall the lava runs down.
    vec2 uv = pool ? worldPos.xz : vec2(worldPos.x + worldPos.z, worldPos.y);
    vec2 drift = pool ? vec2(t * 0.03, t * 0.02) : vec2(0.0, t * 0.9);
    vec2 p = uv + drift;
    // Crust gathers in patches a few dozen blocks across; little of it on a fall.
    float patches = valueNoise2(p * 0.09 + 11.0) * 0.7 + valueNoise2(p * 0.31 + 3.0) * 0.3;
    float crustShare = smoothstep(0.22, 0.68, patches) * (pool ? 0.85 : 0.2);
    // Plates about a block across, their outlines warped a little.
    vec2 q = p * 0.85 + (vec2(valueNoise2(p * 0.6), valueNoise2(p * 0.6 + 5.3)) - 0.5) * 0.8;
    vec3 cell = lavaCells(q);
    // Seams between the plates: molten lava, hottest in their middle. Far away they are
    // finer than a pixel: their average glow.
    float fade = smoothstep(20.0, 56.0, dist);
    float seam = mix(1.0 - smoothstep(0.0, 0.09, cell.y), 0.18, fade);
    float rim = mix(1.0 - smoothstep(0.05, 0.25, cell.y), 0.3, fade);
    bool plate = cell.z < crustShare;
    // Molten lava: the vanilla animation (hot spots of the texture) and a slow churning.
    float tex = smoothstep(0.3, 0.85, luminance(albedo));
    float churn = valueNoise2(uv * 0.7 - drift * 1.6 + vec2(4.0, t * 0.05));
    float molten = mix(0.6, 1.0, tex * tex) * mix(0.85, 1.12, churn);
    // A plate is dark and barely glows, a little more towards its rim; the seams burn.
    float crust = 0.04 + 0.18 * rim * (0.5 + 0.5 * cell.x);
    float heat = plate ? mix(crust, molten, seam) : molten;
    heat = saturate(heat);
    albedo = lavaHeatColor(heat);
    // Radiance climbs steeply with the temperature (Stefan-Boltzmann): the crust is
    // dark, the red lava dim, the yellow veins burn.
    emission = 0.01 + 0.5 * pow(heat, 3.0);
}

#endif
