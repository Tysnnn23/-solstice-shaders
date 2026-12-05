// Participating medium for volumetric light (god rays) in the Overworld and the End.
// Densities are scattering coefficients per block. Requires uniforms, math, atmosphere.
#ifndef SOLSTICE_VOLUMETRICS
#define SOLSTICE_VOLUMETRICS

uniform float humiditySmooth; // custom uniform: smoothed biome rainfall (shaders.properties)

// 0..1: low sun in the morning (and a bit in the evening) brings ground mist.
float mistFactor(vec3 sunDirWorld) {
    float low = smoothstep(-0.02, 0.06, sunDirWorld.y) * (1.0 - smoothstep(0.18, 0.5, sunDirWorld.y));
    float morning = sunAngle < 0.25 || sunAngle > 0.95 ? 1.0 : 0.35;
    // Nights keep a thin mist so moon rays exist too.
    float night = (1.0 - smoothstep(-0.1, 0.02, sunDirWorld.y)) * 0.3;
    return max(low * morning, night);
}

struct Medium {
    float haze;  // altitude-scaled air haze
    float mist;  // ground mist (morning, rain, humid biomes)
};

Medium mediumAt(float mist, float rain) {
    float humidity = clamp(humiditySmooth, 0.0, 1.0);
    Medium m;
    m.haze = 0.0007 * VL_DENSITY * (1.0 + 1.5 * humidity + 3.0 * rain);
    m.mist = (0.010 * VL_MORNING_FOG * mist * (0.5 + humidity) + 0.004 * rain) * VL_DENSITY;
    return m;
}

float mediumDensity(Medium m, float worldY) {
    float h = worldY - 63.0;
    return m.haze * exp(-max(h, -20.0) / 90.0) + m.mist * exp(-max(h, 0.0) / 14.0);
}

// Three-lobe phase: strong forward scattering (rays towards the sun), a wide lobe that
// keeps shafts readable when seen from the side, and a soft back lobe.
float vlPhase(float mu) {
    return 0.6 * hgPhase(mu, 0.72) + 0.28 * hgPhase(mu, 0.15) + 0.12 * hgPhase(mu, -0.25);
}

#endif
