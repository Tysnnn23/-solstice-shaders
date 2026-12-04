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
// zero at level 0.
float blocklightFalloff(float lm) {
    float level = saturate(lm) * 15.0;
    float dist = max(14.5 - level, 0.0);
    float inv = 1.0 / (1.0 + dist * dist * BLOCKLIGHT_FALLOFF * 0.18);
    return inv * linearStep(0.0, 3.0, level);
}

// Minimum ambient so caves are dark but never a black void (eye adaptation does the rest).
vec3 minimumLight() {
    return vec3(0.55, 0.65, 1.0) * (0.0012 * MIN_LIGHT) + vec3(0.25, 0.3, 0.25) * nightVision * 0.25;
}

#endif
