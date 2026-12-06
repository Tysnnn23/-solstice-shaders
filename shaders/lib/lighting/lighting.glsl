// Light transport helpers shared by deferred and forward shading.
#ifndef SOLSTICE_LIGHTING
#define SOLSTICE_LIGHTING

// Skylight from the vanilla lightmap: steeper than linear so cave mouths darken
// quickly, like a real occluded sky.
float skylightFalloff(float sky) {
    return pow(saturate(sky), 2.6);
}

#if BLOCKLIGHT_STYLE >= 1
// Realistic block light (BLOCKLIGHT_STYLE 1; the soft style 2 changes the curves below).
// Vanilla light drops one level per block from a level-15 source, so 15 - level is the
// distance to the light (by the Manhattan path: pools keep the diamond shape of vanilla
// light, softened by smooth lighting).
//  - Direct light: inverse square of the distance, with a source radius so it stays
//    finite at the lamp (flames and lamp blocks are not points, and the vanilla level is
//    smoothed over the faces), windowed to reach zero at a finite distance (Karis 2013,
//    "Real Shading in Unreal Engine 4"). 1 at one block from the source, and no more
//    closer: what lies in the block of the lamp (the frame of a lantern, the floor
//    under it) is its own body or in its shadow.
//  - Bounced light: a short, soft tail. Walls and ground near a lamp send part of its
//    light around; far from it nothing is left (no uniform wash between lamps).
#if BLOCKLIGHT_STYLE == 2
// Soft style (BLOCKLIGHT_STYLE 2): a lamp is a soft source that lights a warm pool in
// the dark. A wider source radius and a floor of 1.5 blocks take the hot core away (no
// burned-out blocks next to a flame); a gentle extinction steepens the falloff in the
// middle distance, so the pools stay pools (a dark space between two torches, not an
// evenly lit room); the window reaches the end of the vanilla light, so each pool
// fades into the dark over a long faint tail. Tuned for the eye adaptation of a dark
// cave (CAVE_STYLE 1): a stone wall 2 blocks from a torch sits on the shoulder of the
// display curve, 6 blocks away in its middle, 12 blocks away near black.
#define BL_SOURCE_RADIUS 1.3
#define BL_PEAK 1.5
#define BL_MIN_DIST 1.5
// Extinction per block of the soft style.
#define BL_SOFT_EXTINCTION (0.165 * BLOCKLIGHT_FALLOFF)
float blockLightReach() { return 15.0 / sqrt(BLOCKLIGHT_FALLOFF); }
#else
#define BL_SOURCE_RADIUS 0.75
#define BL_PEAK 1.0
// Distance (blocks) where the direct light of a lamp has faded out.
float blockLightReach() { return 7.0 / sqrt(BLOCKLIGHT_FALLOFF); }
#endif

float blockLightDirect(float dist) {
    const float r2 = BL_SOURCE_RADIUS * BL_SOURCE_RADIUS;
#if BLOCKLIGHT_STYLE == 2
    dist = max(dist, BL_MIN_DIST);
#endif
    float x = dist / blockLightReach();
    float window = saturate(1.0 - x * x * x * x);
#if BLOCKLIGHT_STYLE == 2
    return (BL_PEAK * (1.0 + r2)) / (dist * dist + r2) * (window * window) * exp(-BL_SOFT_EXTINCTION * (dist - 1.0));
#else
    return (BL_PEAK * (1.0 + r2)) / (dist * dist + r2) * window * window;
#endif
}

// level = vanilla light level (0-15).
float blockLightBounce(float level) {
    float l = saturate(level / 15.0);
#if BLOCKLIGHT_STYLE == 2
    // Soft style: a wider, gentler fill around the lamps.
    return BLOCKLIGHT_BOUNCE * 0.03 * l * l * l;
#else
    l *= l;
    return BLOCKLIGHT_BOUNCE * 0.05 * l * l;
#endif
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
#if CAVE_STYLE == 1 && defined WORLD_OVERWORLD
    // Dark caves (CAVE_STYLE 1): the eye adaptation stops CAVE_DARKNESS x 2 stops short in
    // the dark (composite_taa); the floor light gets seven eighths of that back (in EV), so an
    // unlit cave stays near black on screen but its shapes still show. Outdoors at night:
    // unchanged.
    float floorGain = mix(1.0, exp2(1.75 * CAVE_DARKNESS), caveAdaptation(night));
#else
    const float floorGain = 1.0;
#endif
#if NIGHT_STYLE == 1
    if (night > 0.0) {
        float open = night * 0.85 * skylightFalloff(sky);
        return vec3(0.55, 0.65, 1.0) * (0.0012 * MIN_LIGHT * floorGain) * (1.0 - open) + vec3(0.25, 0.3, 0.25) * nightVision * 0.25;
    }
#endif
#if CAVE_STYLE == 1 && defined WORLD_OVERWORLD
    return vec3(0.55, 0.65, 1.0) * (0.0012 * MIN_LIGHT * floorGain) + vec3(0.25, 0.3, 0.25) * nightVision * 0.25;
#else
    return minimumLight();
#endif
}

#endif
