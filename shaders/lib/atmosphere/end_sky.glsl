// The End sky: black space, dense stars, a faint nebula band and the End flashes.
// Requires: settings, uniforms, math, noise, color, celestial.glsl, dimension_fog.glsl.
#ifndef SOLSTICE_END_SKY
#define SOLSTICE_END_SKY

#ifdef WORLD_END
vec3 endSky(vec3 dir) {
    // Deep violet-black, a little lighter towards the horizon (haze of the void).
    vec3 sky = mix(vec3(0.0016, 0.0009, 0.0026), vec3(0.0005, 0.0003, 0.0009), saturate(abs(dir.y) * 1.5));

    // Nebula: domain-warped noise along a tilted band, two hues, darker dust lanes.
    const vec3 bandNormal = vec3(0.3486, 0.7967, -0.4938);
    float b = dot(dir, bandNormal);
    float band = exp(-b * b * 7.0);
    if (END_NEBULA > 0.0 && band > 0.01) {
        vec3 q = dir * 3.0;
        vec3 w = vec3(valueNoise3(q + 1.7), valueNoise3(q + 9.2), valueNoise3(q + 4.4)) - 0.5;
        float n = valueNoise3(q * 1.7 + w * 1.6) * 0.55 + valueNoise3(q * 4.1 + w * 2.2) * 0.3
                + valueNoise3(q * 9.3 + w) * 0.15;
        float nebula = smoothstep(0.38, 0.85, n) * band;
        float dust = smoothstep(0.5, 0.72, valueNoise3(q * 6.0 + w * 3.0));
        vec3 hue = mix(vec3(0.55, 0.22, 1.0), vec3(0.18, 0.5, 0.95), smoothstep(0.35, 0.75, valueNoise3(q * 0.8 + 3.0)));
        sky += hue * nebula * (1.0 - 0.65 * dust) * 0.03 * END_NEBULA;
        // Wide, faint glow around the band: the sky is never a flat black.
        sky += mix(vec3(0.4, 0.2, 0.9), vec3(0.15, 0.4, 0.8), n) * band * 0.004 * END_NEBULA;
    }

    // No atmosphere: stars are brighter than in the Overworld, more of them in the band.
    sky += starField(dir, vec3(0.0, 1.0, 0.0)) * (1.8 + 2.5 * band);

    // End flash: a bright violet bloom in the sky, with a wide halo.
    float flash = endFlash();
    if (flash > 0.0) {
        float mu = dot(dir, endFlashDir());
        // Soft bloom, no hard disc: a bright center fading into a wide halo.
        float glow = exp((mu - 1.0) * 300.0) * 1.2 + exp((mu - 1.0) * 30.0) * 0.18 + exp((mu - 1.0) * 4.0) * 0.025;
        sky += END_FLASH_COLOR * flash * glow;
    }
    return sky;
}
#endif

#endif
