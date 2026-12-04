// Optical properties of water (per block = per meter).
// Absorption close to pure water (red is absorbed within a few meters, blue travels far),
// plus a little scattering from suspended particles that gives deep water its blue-green
// body color. WATER_CLARITY divides both.
#ifndef SOLSTICE_WATER_OPTICS
#define SOLSTICE_WATER_OPTICS

// WATER_TYPE (coefficients per meter, after measured natural waters: pure water absorbs
// ~0.35-0.45 in the red, ~0.06 in the green, ~0.01-0.02 in the blue; dissolved organic
// matter absorbs the blue and particles scatter):
//   0 clear (tropical sea, mountain lake): almost pure water, turquoise over light sand;
//   1 lake (default): a little organic matter and plankton, blue-green;
//   2 ocean: deep blue, little scattering;
//   3 murky (swamp, river after rain): brown-green, a few blocks of visibility.
#if WATER_TYPE == 0
const vec3 WATER_ABSORPTION_BASE = vec3(0.38, 0.062, 0.016);
const vec3 WATER_SCATTERING_BASE = vec3(0.004, 0.008, 0.013);
#elif WATER_TYPE == 2
const vec3 WATER_ABSORPTION_BASE = vec3(0.40, 0.066, 0.024);
const vec3 WATER_SCATTERING_BASE = vec3(0.006, 0.014, 0.030);
#elif WATER_TYPE == 3
const vec3 WATER_ABSORPTION_BASE = vec3(0.55, 0.20, 0.34);
const vec3 WATER_SCATTERING_BASE = vec3(0.07, 0.08, 0.055);
#else
const vec3 WATER_ABSORPTION_BASE = vec3(0.33, 0.066, 0.042);
const vec3 WATER_SCATTERING_BASE = vec3(0.011, 0.021, 0.023);
#endif

vec3 waterAbsorption() { return WATER_ABSORPTION_BASE / WATER_CLARITY; }
vec3 waterScattering() { return WATER_SCATTERING_BASE / WATER_CLARITY; }
vec3 waterExtinction() { return waterAbsorption() + waterScattering(); }

// Biome water color (vertex tint) nudges the scattering color.
vec3 waterScatterTint(vec3 biomeColor) {
    vec3 c = biomeColor / max(luminance(biomeColor), 1e-3);
    return mix(vec3(1.0), clamp(c, 0.0, 3.0), WATER_BIOME_TINT);
}

// Light scattered towards the eye over `dist` blocks of water lit by `ambient`
// (irradiance / pi, i.e. the radiance of a uniform environment) and `sun` (direct
// light reaching the water body). Isotropic phase for the ambient, forward-peaked for the sun.
vec3 waterInscatter(float dist, vec3 ambient, vec3 sun, float sunPhase, vec3 tint) {
    vec3 sigmaT = waterExtinction();
    vec3 albedo = waterScattering() / sigmaT;
    vec3 opacity = 1.0 - exp(-sigmaT * dist);
    return albedo * opacity * tint * (ambient + sun * sunPhase);
}

vec3 waterTransmittance(float dist) {
    return exp(-waterExtinction() * dist);
}

#endif
