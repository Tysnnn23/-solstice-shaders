// Physically based bloom: the scene is blurred at several scales and a small fraction of
// it is spread around, like the point-spread function of a lens/eye (no threshold).
// Tile atlas in colortex8: level L (2..BLOOM_LAST) holds the scene at 1/2^L resolution.
//   level 2 at the bottom-left corner, levels 3+ side by side in a row above it.
// Everything fits in the bottom-left quarter, so the tile pass runs at scale 0.5.
// Requires: uniforms, math.
#ifndef SOLSTICE_BLOOM
#define SOLSTICE_BLOOM

const int BLOOM_FIRST = 2;
const int BLOOM_LAST = 8;
const float BLOOM_PAD = 4.0;  // texels between tiles: blur taps and bilinear never bleed

vec2 bloomTileSize(int level) { return ceil(viewSize / exp2(float(level))); }

vec2 bloomTileOffset(int level) {
    if (level == BLOOM_FIRST) return vec2(BLOOM_PAD);
    float x = BLOOM_PAD;
    for (int k = BLOOM_FIRST + 1; k < level; ++k) x += bloomTileSize(k).x + 2.0 * BLOOM_PAD;
    return vec2(x, 3.0 * BLOOM_PAD + bloomTileSize(BLOOM_FIRST).y);
}

#endif
