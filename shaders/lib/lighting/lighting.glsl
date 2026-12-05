// Light transport helpers shared by deferred and forward shading.
#ifndef SOLSTICE_LIGHTING
#define SOLSTICE_LIGHTING

// Skylight from the vanilla lightmap: steeper than linear so cave mouths darken
// quickly, like a real occluded sky.
float skylightFalloff(float sky) {
    return pow(saturate(sky), 2.6);
}

#if BLOCKLIGHT_STYLE == 1
// Realistic block light (BLOCKLIGHT_STYLE 1). Vanilla light drops one level per block
// from a level-15 source, so 15 - level is the distance to the light (by the Manhattan
// path: pools keep the diamond shape of vanilla light, softened by smooth lighting).
//  - Direct light: inverse square of the distance, with a source radius so it stays
//    finite at the lamp (flames and lamp blocks are not points, and the vanilla level is
//    smoothed over the faces), windowed to reach zero at a finite distance (Karis 2013,
//    "Real Shading in Unreal Engine 4"). 1 at one block from the source, and no more
//    closer: what lies in the block of the lamp (the frame of a lantern, the floor
//    under it) is its own body or in its shadow.
//  - Bounced light: a short, soft tail. Walls and ground near a lamp send part of its
//    light around; far from it nothing is left (no uniform wash between lamps).
#define BL_SOURCE_RADIUS 0.75
// Distance (blocks) where the direct light of a lamp has faded out.
float blockLightReach() { return 7.0 / sqrt(BLOCKLIGHT_FALLOFF); }

float blockLightDirect(float dist) {
    const float r2 = BL_SOURCE_RADIUS * BL_SOURCE_RADIUS;
    float x = dist / blockLightReach();
    float window = saturate(1.0 - x * x * x * x);
    return (1.0 + r2) / (dist * dist + r2) * window * window;
}

// level = vanilla light level (0-15).
float blockLightBounce(float level) {
    float l = saturate(level / 15.0);
    l *= l;
    return BLOCKLIGHT_BOUNCE * 0.05 * l * l;
}

// Omnidirectional block light from the lightmap (0-1), for the passes that know nothing
// of the direction (water, rain drops, ray-traced hits, weights of the shadow rays).
float blocklightFalloff(float lm) {
    float level = saturate(lm) * 15.0;
    return blockLightDirect(max(15.0 - level, 1.0)) + blockLightBounce(level);
}
#else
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
#endif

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
