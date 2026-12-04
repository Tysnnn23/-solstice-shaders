// Optical properties of water (per block = per meter).
// Absorption close to pure water (red is absorbed within a few meters, blue travels far),
// plus a little scattering from suspended particles that gives deep water its blue-green
// body color. WATER_CLARITY divides both.
#ifndef SOLSTICE_WATER_OPTICS
#define SOLSTICE_WATER_OPTICS

const vec3 WATER_ABSORPTION_BASE = vec3(0.30, 0.065, 0.040);
const vec3 WATER_SCATTERING_BASE = vec3(0.010, 0.020, 0.022);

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
