// Daylight indoors.
//  - indoorSkyFalloff: the vanilla sky light drops by one level per block away from the
//    nearest opening, but the sky seen through a window shrinks much faster (its solid
//    angle falls about as 1/distance^2). Deeper in, what the walls send around takes over
//    and changes little: d blocks inside, a point gets about
//    0.04 + 0.96 / (1 + (d / 0.9)^2) of the open-sky light (close to what the path tracer
//    finds in a room lit by its windows), in place of the vanilla falloff.
//  - roofCover: the vanilla light drops the same way under leaves, which let light
//    through: only points under a real roof (a block that stops light right above them,
//    read in the voxel volume of the colored lights) take the indoor falloff.
//  - indoorDaylight: the eye stands in a room by day. The eye adaptation
//    then adapts fully and the air of the room shows the dust in the sunbeams.
// Requires: settings, uniforms, math, color; atmosphere.glsl for indoorDaylight;
// flood.glsl and materials.glsl for roofCover (define USE_INDOOR_SKY first).
#ifndef SOLSTICE_INDOOR
#define SOLSTICE_INDOOR

// Sky light reaching a point under a roof, relative to the vanilla falloff
// (skylightFalloff), from its sky lightmap (0-1). Level 14 is the opening itself (a window
// or a doorway). Never above 1: the indoor light only ever darkens.
float indoorSkyFalloff(float skyLightmap) {
    float d = max(14.0 - skyLightmap * 15.0, 0.0) / 0.9;
    float indoor = 0.04 + 0.96 / (1.0 + d * d);
    return min(indoor / max(pow(saturate(skyLightmap), 2.6), 1e-4), 1.0);
}

#ifdef USE_INDOOR_SKY
// 1 under a roof: a block that stops light (leaves excepted) less than 10 blocks straight
// above the point, 0 under the open sky or foliage only. Blended over the four nearest
// columns, so the edge of a roof leaves no line. 0 outside the voxel volume.
float roofCover(vec3 playerPos, vec3 flatNormal) {
    vec3 vp = playerToVoxel(playerPos + flatNormal * 0.5);
    vec2 f = vp.xz - 0.5;
    ivec2 base = ivec2(floor(f));
    vec2 w = f - vec2(base);
    int y0 = int(floor(vp.y));
    if (y0 < 0 || y0 >= VOXEL_SIZE.y || any(lessThan(base, ivec2(0))) || any(greaterThanEqual(base + 1, VOXEL_SIZE.xz))) return 0.0;
    float cover = 0.0;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec3 c = ivec3(base.x + o.x, y0, base.y + o.y);
        float roof = 0.0;
        for (int k = 0; k < 10; ++k) {
            c.y += 1;
            if (c.y >= VOXEL_SIZE.y) break;
            uint v = texelFetch(voxelSampler, c, 0).r;
            if (voxelBlocksRays(v) && int(v & 255u) != MAT_LEAVES) { roof = 1.0; break; }
        }
        cover += roof * (o.x == 1 ? w.x : 1.0 - w.x) * (o.y == 1 ? w.y : 1.0 - w.y);
    }
    return cover;
}
#endif

#ifdef WORLD_OVERWORLD
// 1 when the eye is in a room by day: sky light at the eye between 8 and 11 levels (fading
// out by 5 and 13: caves and tunnels keep their partial adaptation, the open air and the
// shade of a tree are left alone), daylight outside.
float indoorDaylight() {
    float level = float(eyeBrightnessSmooth.y) / 16.0;
    float enclosed = smoothstep(4.5, 7.5, level) * (1.0 - smoothstep(11.5, 13.5, level));
    float day = smoothstep(0.03, 0.15, luminance(skyConstant(SKYC_LIGHT)) + luminance(skyConstant(SKYC_SH0)));
    // Moonlight never counts as daylight.
    return enclosed * day * (sunAngle < 0.5 ? 1.0 : 0.0);
}
#else
float indoorDaylight() { return 0.0; }
#endif

#endif
