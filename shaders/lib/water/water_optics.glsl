// Optical properties of water (per block = per meter).
// Absorption close to pure water (red is absorbed within a few meters, blue travels far),
// plus a little scattering from suspended particles that gives deep water its body color.
// WATER_CLARITY divides both. The biome water color (vertex tint of the water) then
// shifts them per water body: see waterMedium().
#ifndef SOLSTICE_WATER_OPTICS
#define SOLSTICE_WATER_OPTICS

// WATER_TYPE (coefficients per meter, after measured natural waters: pure water absorbs
// ~0.35-0.45 in the red, ~0.06 in the green, ~0.01-0.02 in the blue; dissolved organic
// matter absorbs the blue and particles scatter):
//   0 clear (tropical sea, mountain lake): almost pure water, turquoise over light sand;
//   1 lake (default): a little organic matter and plankton, blue, dark when deep;
//   2 ocean: deep blue, little scattering;
//   3 murky (swamp, river after rain): brown-green, a few blocks of visibility.
// Scattering is low: deep water is a dark body under the reflection of the sky, and the
// bottom of shallow water stays clear.
#if WATER_TYPE == 0
const vec3 WATER_ABSORPTION_BASE = vec3(0.38, 0.062, 0.016);
const vec3 WATER_SCATTERING_BASE = vec3(0.003, 0.006, 0.010);
#elif WATER_TYPE == 2
const vec3 WATER_ABSORPTION_BASE = vec3(0.40, 0.16, 0.035);
const vec3 WATER_SCATTERING_BASE = vec3(0.006, 0.018, 0.028);
#elif WATER_TYPE == 3
const vec3 WATER_ABSORPTION_BASE = vec3(0.55, 0.20, 0.34);
const vec3 WATER_SCATTERING_BASE = vec3(0.07, 0.08, 0.055);
#else
const vec3 WATER_ABSORPTION_BASE = vec3(0.38, 0.14, 0.05);
const vec3 WATER_SCATTERING_BASE = vec3(0.008, 0.022, 0.024);
#endif

vec3 waterAbsorption() { return WATER_ABSORPTION_BASE / WATER_CLARITY; }
vec3 waterScattering() { return WATER_SCATTERING_BASE / WATER_CLARITY; }
vec3 waterExtinction() { return waterAbsorption() + waterScattering(); }

// The medium of one water body.
struct WaterMedium {
    vec3 absorption;
    vec3 scattering;
};

// Default biome water color (#3F76E4: plains, rivers, forests and most other biomes).
// With it the water is exactly WATER_TYPE; other colors shift it from there.
const vec3 WATER_DEFAULT_TINT = vec3(0.247, 0.463, 0.894);

// Medium of a water body whose biome water color (sRGB vertex tint, any brightness) is
// `biomeColor`. The color tells what is dissolved and suspended in the water:
//  - its hue, compared with the default color, moves the absorption: where the biome
//    color is relatively darker the water absorbs more, where it is brighter it absorbs
//    less. A greener color (warm and lukewarm oceans, mangroves) lets the green through
//    and turns turquoise, a deeper blue one (cold and frozen oceans) absorbs the green;
//  - a dull, greyish color (swamps) means turbid water: organic matter that absorbs the
//    blue and the green, and sediment that scatters: olive brown, a few blocks of
//    visibility.
// A plain grey or white tint carries no biome information (some mods, resource packs):
// the default water is kept.
WaterMedium waterMedium(vec3 biomeColor) {
    WaterMedium m = WaterMedium(waterAbsorption(), waterScattering());
    vec3 c = max(biomeColor, vec3(1e-3));
    c /= maxOf(c);
    float sat = 1.0 - minOf(srgbToLinear(c));  // saturation (the brightest channel is 1)
    float weight = smoothstep(0.06, 0.2, sat) * WATER_BIOME_TINT;
    if (weight > 0.0) {
        // Optical density of the color minus that of the default color, per channel.
        vec3 density = log(WATER_DEFAULT_TINT / maxOf(WATER_DEFAULT_TINT)) - log(c);
        float murk = 1.0 - smoothstep(0.45, 0.8, sat);
        // Clearer channels shift less than darker ones: a turquoise sea stays blue-green.
        density *= mix(vec3(0.11), vec3(0.13), step(0.0, density));
        vec3 a = m.absorption + (density + murk * vec3(0.10, 0.26, 0.55)) * (weight / WATER_CLARITY);
        m.absorption = max(a, m.absorption * 0.25);
        m.scattering += murk * vec3(0.035, 0.03, 0.018) * (weight / WATER_CLARITY);
    }
    return m;
}

vec3 waterExtinction(WaterMedium m) { return m.absorption + m.scattering; }

vec3 waterTransmittance(WaterMedium m, float dist) {
    return exp(-waterExtinction(m) * dist);
}

// Light scattered towards the eye over `dist` blocks of water lit by `ambient`
// (irradiance / pi, i.e. the radiance of a uniform environment) and `sun` (direct
// light reaching the water body). The light itself fades on its way down into the
// water, about as much as the scattered light on its way up (sigmaEff adds most of the
// absorption again): deep water is darker than a uniformly lit medium.
vec3 waterInscatter(WaterMedium m, float dist, vec3 ambient, vec3 sun, float sunPhase) {
    vec3 sigmaT = waterExtinction(m);
    vec3 sigmaEff = sigmaT + m.absorption * 0.8;
    vec3 opacity = (1.0 - exp(-sigmaEff * dist)) / sigmaEff;
    return m.scattering * opacity * (ambient + sun * sunPhase);
}

#if WATER_BODY_SCATTER == 1
// Scattering of pure water (Morel 1974: b(lambda) = 0.00288 (lambda / 500 nm)^-4.32 per
// meter) at 650, 550 and 450 nm. It is molecular: half of it goes backwards.
const vec3 WATER_PURE_SCATTERING = vec3(0.00093, 0.00191, 0.00454);
// Particles scatter mostly forwards: Petzold's average particle phase function sends
// 1.83% of their scattering backwards (Mobley, Light and Water, 1994).
const float WATER_PARTICLE_BACKSCATTER = 0.0183;

// Backscattering coefficient bb of a water body: the medium's scattering is pure water
// plus particles.
vec3 waterBackscatter(WaterMedium m) {
    vec3 particles = max(m.scattering - WATER_PURE_SCATTERING, 0.0);
    return 0.5 * WATER_PURE_SCATTERING + WATER_PARTICLE_BACKSCATTER * particles;
}

// Light the water column sends back up towards the eye, seen from above, over `dist`
// blocks of water (just under the surface, like waterInscatter). Only the light
// scattered backwards by more than 90 degrees turns from the downwelling light towards an
// eye looking down: bb, not b. Ed = pi * ambient + sunIrradiance is the irradiance just
// under the surface (sunIrradiance: the sun on a horizontal plane, through the surface).
// Remote-sensing reflectance of deep water after Lee et al. (1999):
//   rrs = (0.089 + 0.125 u) u,  u = bb / (a + bb)   (radiance / irradiance, per sr),
// faded in over the column as in their shallow-water model (Lee et al. 1998): the light
// goes down and comes back up, each way attenuated by about a + bb (forward-scattered
// light keeps going): 1 - exp(-(Kd + Ku) dist). Lengths are taken along the view ray
// (down and up paths about as slanted). The bottom term (transmittance) is unchanged:
// shallow water gets its color from the bed, not from this.
vec3 waterBackInscatter(WaterMedium m, float dist, vec3 ambient, vec3 sunIrradiance) {
    vec3 bb = waterBackscatter(m);
    vec3 kappa = m.absorption + bb;
    vec3 u = bb / kappa;
    vec3 rrs = (0.089 + 0.125 * u) * u;
    vec3 k = kappa * (1.0 + 1.03 * sqrt(1.0 + 2.4 * u));
    return rrs * (PI * ambient + sunIrradiance) * (1.0 - exp(-k * dist));
}
#endif

// Biome water color (vertex tint) nudges the scattering color (camera under water,
// where the tint comes from the fog color).
vec3 waterScatterTint(vec3 biomeColor) {
    vec3 c = biomeColor / max(luminance(biomeColor), 1e-3);
    return mix(vec3(1.0), clamp(c, 0.0, 3.0), 0.3 * min(WATER_BIOME_TINT, 1.0));
}

// Default medium (no biome information).
vec3 waterInscatter(float dist, vec3 ambient, vec3 sun, float sunPhase, vec3 tint) {
    WaterMedium m = WaterMedium(waterAbsorption(), waterScattering());
    return waterInscatter(m, dist, ambient, sun, sunPhase) * tint;
}

vec3 waterTransmittance(float dist) {
    return exp(-waterExtinction() * dist);
}

#endif
