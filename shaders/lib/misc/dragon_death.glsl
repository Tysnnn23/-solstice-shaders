// Death of the Ender Dragon.
// Minecraft 26 draws the dying dragon with a "dissolve" pipeline: the vertex alpha goes
// from 1 to 0 over the 200 ticks of the death, and a texel is dropped once that alpha
// falls under a mask texture. Iris does not hand that mask to shader packs (the dragon
// would stay whole, then vanish at once), so the mask is rebuilt here from noise.
// Requires: math, noise.
#ifndef SOLSTICE_DRAGON_DEATH
#define SOLSTICE_DRAGON_DEATH

// Moment of the death (0 = first tick, 1 = last) at which a texel of the dragon skin
// burns away. Blotches a few texels wide that spread, with a grain of single texels so
// the edge stays in the pixel grid of the model. uv: skin coordinates (256 x 256).
float dragonDissolveMask(vec2 uv) {
    vec2 texel = floor(uv * 256.0);
    float n = valueNoise2(texel / 13.0) * 0.55
            + valueNoise2(texel / 4.5 + 31.7) * 0.3
            + hash12(uvec2(ivec2(texel) & 1023)) * 0.15;
    return saturate((n - 0.17) * 1.45) * 0.93 + 0.05;
}

// Signed distance (in death time) to the burning front: negative = already gone.
float dragonDissolveEdge(vec2 uv, float vertexAlpha) {
    return dragonDissolveMask(uv) - (1.0 - vertexAlpha) * 1.02;
}

#endif
