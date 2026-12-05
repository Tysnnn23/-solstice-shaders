// Daylight indoors.
//  - indoorSkyDirect / indoorSkyFalloff: the vanilla sky light drops by one level per
//    block away from the nearest opening, but the sky seen through a window shrinks much
//    faster (its solid angle falls about as 1/distance^2): d blocks inside, a point sees
//    about 0.96 / (1 + (d / 0.9)^2) of the open-sky light directly. What the walls send
//    around comes on top: a flat 0.04 (indoorSkyFalloff), or the room light below.
//  - Room light (INDOOR_BOUNCE): a room is lit again and again by its own walls, like an
//    integrating sphere (split-flux method of daylighting): on top of the first arrival,
//    every point gets the room-average first arrival times rho / (1 - rho), rho being the
//    average albedo of the room. A flat surface does not light itself: what comes back to
//    it was last reflected by the rest of the room (roomSeenAlbedo). A plank room thus
//    fills with warm light, a white one with neutral light, and a stone floor in a plank
//    room takes the warm light of its walls.
//    Light only enters through the openings, near the horizon: the sky light of a covered
//    point is the average over horizontal directions (sky near the horizon and sunlit
//    ground outside), not the blue zenith its normal points to.
//  - The room estimate: averages over the covered surfaces in view (8 x 6 grid, jittered),
//    taken by the TAA pass (composite_taa) and smoothed over time like the eye adaptation,
//    so the room light neither flickers nor jumps when the view turns. The first light
//    is the sky through the openings plus the sunlight the room reflects: the sun bounce
//    (single bounce, SUN_BOUNCE; the room light then replaces its flat SUN_BOUNCE_MULTI)
//    or, without it, the sunlit surfaces in view (one shadow-map tap each). It is kept in
//    colortex3 texels (2,0)..(10,0).a for the lighting of the next frame (readRoomEstimate).
//  - Inside a room: with the voxel volume, under a real roof (a block that stops light
//    right above, leaves excepted: roofCover in deferred_lighting). Without it the eye
//    stands in (eyeEnclosure): the eye itself is in a room, so the covered surfaces around
//    it are the room, unless most of them are foliage (a dense forest, roomLikelihood).
//  - indoorDaylight: the eye stands in a room by day. The eye adaptation then adapts
//    fully and the air of the room shows the dust in the sunbeams.
// Requires: settings, uniforms, math, color; atmosphere.glsl for indoorDaylight.
#ifndef SOLSTICE_INDOOR
#define SOLSTICE_INDOOR

// Which indoor estimates apply, the same in every program that includes this file.
// Not with the path tracer, which finds the indoor light by itself.
#if defined INDOOR_SKY && defined WORLD_OVERWORLD && !(defined PATH_TRACING && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES)
#define USE_INDOOR_SKY
  #if defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
  // Roof test in the voxel volume of the colored lights (lib/lighting/flood.glsl).
  #define USE_INDOOR_ROOF
  #endif
  #ifdef INDOOR_BOUNCE
  #define USE_ROOM_LIGHT
    #if defined SUN_BOUNCE && defined SHADOWS
    // The sun bounce (colortex10, deferred1) is part of the light entering the room.
    #define USE_ROOM_BOUNCE
    #endif
  #endif
  #if defined USE_ROOM_LIGHT || !defined USE_INDOOR_ROOF
  #define USE_ROOM_ESTIMATE
  #endif
#endif

// Share of the open-sky light a point under a roof sees directly, from its sky lightmap
// (0-1). Level 14 is the opening itself (a window or a doorway).
float indoorSkyShare(float skyLightmap) {
    float d = max(14.0 - skyLightmap * 15.0, 0.0) / 0.9;
    return 0.96 / (1.0 + d * d);
}

// The same relative to the vanilla falloff (skylightFalloff). Never above 1: the indoor
// light only ever darkens.
float indoorSkyDirect(float skyLightmap) {
    return min(indoorSkyShare(skyLightmap) / max(pow(saturate(skyLightmap), 2.6), 1e-4), 1.0);
}

// Direct share plus a flat 0.04 for the light sent around by the walls.
float indoorSkyFalloff(float skyLightmap) {
    return min((0.04 + indoorSkyShare(skyLightmap)) / max(pow(saturate(skyLightmap), 2.6), 1e-4), 1.0);
}

// How much a surface belongs to a room: covered (sky level 13 or less, faded to none at
// 14.5). Surfaces in the open (and the outside seen through a window) are left alone.
float indoorSurface(float skyLightmap) {
    return 1.0 - smoothstep(13.5 / 15.0, 14.5 / 15.0, skyLightmap);
}

// Share of a surface's view taken by its own plane: a floor sees the walls and the
// ceiling, never itself.
const float ROOM_SELF_SHARE = 0.25;

// Average albedo of what a surface of albedo selfAlbedo sees of the room.
vec3 roomSeenAlbedo(vec3 roomAlbedo, vec3 selfAlbedo) {
    return max(roomAlbedo - ROOM_SELF_SHARE * selfAlbedo, 0.0) / (1.0 - ROOM_SELF_SHARE);
}

// Light sent around a room of average albedo rho, all bounces, for a surface that sees
// the albedo rhoSeen: rhoSeen / (1 - rho).
vec3 roomInterreflection(vec3 rhoSeen, vec3 rho) {
    return min(rhoSeen, 0.75) / (1.0 - min(rho, 0.75));
}

// The room light raised to at least the level of floorLight, in its own colour: a dark
// room (a stone cave mouth) keeps the flat share it had before (indoorSkyFalloff).
vec3 roomLightAtLeast(vec3 roomLight, vec3 floorLight) {
    float have = luminance(roomLight);
    float need = luminance(floorLight);
    if (have >= need) return roomLight;
    return have > 1e-6 ? roomLight * (need / have) : floorLight;
}

#ifdef USE_ROOM_ESTIMATE
// colortex3 texels (ROOM_TEXEL + i, 0).a: 0 = marker (-1 once written), 1-3 = average
// first light (rgb), 4-6 = average albedo (rgb), 7 = weight of the room light (share of
// the view taken by covered surfaces), 8 = room likelihood (1 - foliage).
const int ROOM_TEXEL = 2;
const int ROOM_VALUES = 9;
// Adaptation speed of the room estimate (1/s), about that of the eye adaptation.
const float ROOM_SPEED = 1.5;

// Last frame's room estimate. False before the first one was written.
bool readRoomEstimate(sampler2D history, out vec3 first, out vec3 albedo, out float weight, out float roomness) {
    float v[ROOM_VALUES];
    for (int i = 0; i < ROOM_VALUES; ++i) v[i] = texelFetch(history, ivec2(ROOM_TEXEL + i, 0), 0).a;
    first = vec3(v[1], v[2], v[3]);
    albedo = vec3(v[4], v[5], v[6]);
    weight = v[7];
    roomness = v[8];
    bool ok = abs(v[0] + 1.0) < 0.01;
    for (int i = 1; i < ROOM_VALUES; ++i) ok = ok && v[i] >= 0.0 && v[i] < 1e4;
    if (!ok) { first = vec3(0.0); albedo = vec3(0.4); weight = 0.0; roomness = 0.0; }
    return ok;
}
#endif

#ifdef WORLD_OVERWORLD
// 1 when the eye is in a room: sky light at the eye between 8 and 11 levels (fading out
// by 5 and 13: caves and tunnels, the open air and the shade of a tree are left alone).
float eyeEnclosure() {
    float level = float(eyeBrightnessSmooth.y) / 16.0;
    return smoothstep(4.5, 7.5, level) * (1.0 - smoothstep(11.5, 13.5, level));
}

// 1 by day.
float daylightFactor() {
    float day = smoothstep(0.03, 0.15, luminance(skyConstant(SKYC_LIGHT)) + luminance(skyConstant(SKYC_SH0)));
    // Moonlight never counts as daylight.
    return day * (sunAngle < 0.5 ? 1.0 : 0.0);
}

// 1 when the eye is in a room by day.
float indoorDaylight() {
    return eyeEnclosure() * daylightFactor();
}
#else
float eyeEnclosure() { return 0.0; }
float daylightFactor() { return 0.0; }
float indoorDaylight() { return 0.0; }
#endif

#if defined USE_INDOOR_DUST && defined INDOOR_BEAMS && defined WORLD_OVERWORLD
// Dust in the air of a room (INDOOR_BEAMS), relative to the 1.11 density (0.006 per block):
// a little at any hour (beams faint but present at noon), more when the sun is low (it
// comes in deep and the beams are long and golden), more in humid air: soaked ground
// after the rain (wetness), rain, morning mist (mist, from mistFactor), wet biomes.
// Requires volumetrics.glsl (humiditySmooth).
float indoorDustAmount(vec3 sunDirWorld, float mist) {
    float low = 1.0 - smoothstep(0.12, 0.6, sunDirWorld.y);
    float humid = saturate(0.8 * wetness + 0.5 * rainStrength + mist + 0.25 * saturate(humiditySmooth));
    return 3.0 * (1.0 + 1.5 * low) * (1.0 + 1.2 * humid);
}

// 1 when the eye is in a room by day, for the dust: as indoorDaylight, but up to sky light
// 13 at the eye (next to a window or an open door, vanilla sky light goes through glass
// and doors), faded out by 14.5 (the open air).
float indoorDustDaylight() {
    float level = float(eyeBrightnessSmooth.y) / 16.0;
    float enclosure = smoothstep(4.5, 7.5, level) * (1.0 - smoothstep(12.5, 14.5, level));
    return enclosure * daylightFactor();
}

// Dust grains are large next to the wavelength: most of what they scatter goes a few
// degrees off its way and still reaches the eye from the same direction. Only the rest
// dims the room seen through the dust (the forward peak is left out of the extinction,
// as delta-Eddington scaling does), so the beams brighten without a grey veil.
const float INDOOR_DUST_EXTINCTION = 0.35;
#endif

#endif
