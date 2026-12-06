// The End sky: black space, dense stars, a faint nebula band, the End flashes and the
// ringed planet (END_PLANET, lib/atmosphere/end_planet.glsl).
// Requires: settings, uniforms, math, noise, color, celestial.glsl, dimension_fog.glsl.
#ifndef SOLSTICE_END_SKY
#define SOLSTICE_END_SKY

#ifdef WORLD_END
#include "/lib/atmosphere/end_planet.glsl"

// END_STYLE 0: the End sky of 1.13.
vec3 endSkyClassic(vec3 dir) {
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

#if END_STYLE == 1
// Pixel-sized stars (no atmosphere: they do not twinkle). Each star keeps its flux
// whatever the resolution, drawn as a Gaussian at least a pixel wide: fine points that
// neither shimmer nor vanish under the TAA jitter. density: share of occupied cells.
vec3 endStars(vec3 dir, float pixelAngle, float density) {
#ifdef STARS
    const float cells = 170.0;                       // grid cells per radian
    vec3 p = dir * cells;
    vec3 cell = floor(p);
    uvec3 c = uvec3(ivec3(cell) + 4096);
    if (hash13(c + 17u) > density * STAR_AMOUNT) return vec3(0.0);
    vec3 h = hash33(c);
    vec3 starPos = cell + 0.3 + h * 0.4;
    float d = length(p - starPos) / cells;           // angular distance (rad)
    float sigma = max(0.55 * pixelAngle, 2.5e-4);
    if (d > 3.5 * sigma) return vec3(0.0);
    // Flux: many faint stars, a few bright ones (power law), the brightest clamped.
    float u = max(hash13(c + 31u), 1e-4);
    float flux = min(1.1e-8 * pow(u, -0.85), 4.0e-6);
    float star = flux / (TAU * sigma * sigma) * exp(-0.5 * d * d / (sigma * sigma));
    vec3 color = blackbody(mix(3600.0, 13000.0, pow(hash13(c + 53u), 0.6)));
    return color / max(luminance(color), 1e-4) * star;
#else
    return vec3(0.0);
#endif
}

// END_STYLE 1: a deep sky. Violet-black space with a faint glow of the haze at the
// horizon and a darker abyss below; a nebula with depth: a wide, faint glow, bright
// clouds of several hues along a wavy band, dark dust lanes in front of them that also
// hide the stars behind, a few bright knots; fine stars, denser in the band.
vec3 endSkyDeep(vec3 dir, float pixelAngle) {
    float y = dir.y;
    vec3 sky = endSpaceGradient(dir);

    const vec3 bandNormal = vec3(0.3486, 0.7967, -0.4938);
    // The band meanders across the sky.
    float b = dot(dir, bandNormal) + (valueNoise3(dir * 1.3 + 2.0) - 0.5) * 0.45;
    float wide = exp(-b * b * 3.0);
    float core = exp(-b * b * 10.0);
    float extinction = 1.0;
    if (END_NEBULA > 0.0 && wide > 0.02) {
        vec3 q = dir * 2.6;
        vec3 w = vec3(valueNoise3(q + 1.7), valueNoise3(q + 9.2), valueNoise3(q + 4.4)) - 0.5;
        vec3 qw = q * 1.6 + w * 1.7;
        float n = valueNoise3(qw) * 0.5 + valueNoise3(qw * 2.3 + 3.1) * 0.27
                + valueNoise3(qw * 5.1 + 7.7) * 0.15 + valueNoise3(qw * 11.3 + 1.3) * 0.08;
        float cloud = smoothstep(0.36, 0.82, n) * core;
        // Hues drift slowly along the band: violet, magenta, deep blue-teal.
        float h1 = smoothstep(0.3, 0.75, valueNoise3(q * 0.7 + 3.0));
        float h2 = smoothstep(0.45, 0.8, valueNoise3(q * 0.9 + 11.0));
        vec3 hue = mix(vec3(0.55, 0.24, 1.0), vec3(0.16, 0.45, 0.95), h1);
        hue = mix(hue, vec3(0.95, 0.30, 0.62), h2 * 0.7);
        // Dust lanes: dark filaments (ridged noise) in front of the bright clouds.
        // Soft-edged and patchy: they thin out where a second noise is low.
        float ridge = 1.0 - abs(2.0 * valueNoise3(q * 2.2 + w * 1.6 + 5.0) - 1.0);
        float dust = smoothstep(0.6, 0.97, ridge) * smoothstep(0.35, 0.65, valueNoise3(q * 1.1 + 8.0)) * core;
        extinction = exp(-dust * 1.6);
        // Bright knots where the clouds are densest.
        float knots = pow(saturate(n - 0.55) * 2.2, 4.0) * core;
        sky += (hue * (cloud * 0.028 + knots * 0.05) + mix(vec3(0.38, 0.2, 0.85), vec3(0.14, 0.32, 0.75), h1) * wide * 0.0045)
             * extinction * END_NEBULA;
    }
    // Stars: denser in the band, hidden by the dust, a little fewer in the abyss.
    float density = (0.07 + 0.11 * core) * mix(1.0, 0.7, smoothstep(0.0, -0.8, y));
    sky += endStars(dir, pixelAngle, density) * (2.5 + 3.0 * core) * extinction;
    return sky;
}

#endif

vec3 endSky(vec3 dir) {
#if END_STYLE == 1 || defined END_PLANET
    // Angular size of a pixel: the stars and the planet edges are filtered over it.
    float pixelAngle = 2.0 / (viewHeight * gbufferProjection[1][1]);
#endif
#if END_STYLE == 1
    vec3 sky = endSkyDeep(dir, pixelAngle);
    // End flash: a bright violet bloom in the sky, with a wide halo.
    float flash = endFlash();
    if (flash > 0.0) {
        float mu = dot(dir, endFlashDir());
        float glow = exp((mu - 1.0) * 300.0) * 1.2 + exp((mu - 1.0) * 30.0) * 0.18 + exp((mu - 1.0) * 4.0) * 0.025;
        sky += END_FLASH_COLOR * flash * glow;
    }
#else
    vec3 sky = endSkyClassic(dir);
#endif
#ifdef END_PLANET
    sky = endPlanetOver(sky, dir, pixelAngle);
#endif
    return sky;
}
#endif

#endif
