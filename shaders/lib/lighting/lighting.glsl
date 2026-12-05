// Light transport helpers shared by deferred and forward shading.
#ifndef SOLSTICE_LIGHTING
#define SOLSTICE_LIGHTING

// Skylight from the vanilla lightmap: steeper than linear so cave mouths darken
// quickly, like a real occluded sky.
float skylightFalloff(float sky) {
    return pow(saturate(sky), 2.6);
}

// Vanilla block light decreases by one level per block. Convert the level to an
// approximate distance and apply an inverse-square-like falloff that still reaches
// zero at level 0 without a visible edge.
float blocklightFalloff(float lm) {
    float level = saturate(lm) * 15.0;
    float dist = max(14.5 - level, 0.0);
    float inv = 1.0 / (1.0 + dist * dist * BLOCKLIGHT_FALLOFF * 0.6);
    // Fade over the last levels instead of a visible edge where the light ends.
    return inv * smoothstep(0.0, 6.0, level);
}

// Minimum ambient so caves are dark but never a black void (eye adaptation does the rest).
vec3 minimumLight() {
    return vec3(0.55, 0.65, 1.0) * (0.0012 * MIN_LIGHT) + vec3(0.25, 0.3, 0.25) * nightVision * 0.25;
}

// Minimum ambient of a surface with sky light `sky` (lightmap) when the night amount is
// `night` (lib/atmosphere/atmosphere.glsl, 0 by day). NIGHT_STYLE 1: under the open night
// sky the sky itself is the ambient light. The cave floor light, as strong as a third of
// the full moon, filled the moon shadows and made every night a dim overcast day: it
// fades where the sky is open (a share stays, so moonless nights are not pure black).
vec3 minimumLightSky(float sky, float night) {
#if NIGHT_STYLE == 1
    if (night > 0.0) {
        float open = night * 0.85 * skylightFalloff(sky);
        return vec3(0.55, 0.65, 1.0) * (0.0012 * MIN_LIGHT) * (1.0 - open) + vec3(0.25, 0.3, 0.25) * nightVision * 0.25;
    }
#endif
    return minimumLight();
}

#endif
