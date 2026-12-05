// Physically based bloom: the scene is blurred at several scales and a small fraction of
// it is spread around, like the point-spread function of a lens/eye (no threshold).
// Tile atlas in colortex8: level L (2..BLOOM_LAST) holds the scene at 1/2^L resolution.
//   level 2 at the bottom-left corner, levels 3+ side by side in a row above it.
// Everything fits in the bottom-left quarter, so the tile pass runs at scale 0.5.
// The coarse levels (3..BLOOM_LAST) are then upsampled once and summed at 1/4 resolution
// (composite9, colortex9), so the full-resolution final pass reads two images, not seven.
// Requires: uniforms, math.
#ifndef SOLSTICE_BLOOM
#define SOLSTICE_BLOOM

const int BLOOM_FIRST = 2;
const int BLOOM_LAST = 8;
const int BLOOM_LEVELS = BLOOM_LAST - BLOOM_FIRST + 1;
const float BLOOM_PAD = 4.0;  // texels between tiles: blur taps and bilinear never bleed
// Level L weighs 0.85^(L - BLOOM_FIRST). Sum of the weights of the levels from `first`
// to BLOOM_LAST (constant-folded).
float bloomWeightSum(int first) {
    float wsum = 0.0, w = 1.0;
    for (int level = BLOOM_FIRST; level <= BLOOM_LAST; ++level) {
        if (level >= first) wsum += w;
        w *= 0.85;
    }
    return wsum;
}

vec2 bloomTileSize(int level) { return ceil(viewSize / exp2(float(level))); }

vec2 bloomTileOffset(int level) {
    if (level == BLOOM_FIRST) return vec2(BLOOM_PAD);
    float x = BLOOM_PAD;
    for (int k = BLOOM_FIRST + 1; k < level; ++k) x += bloomTileSize(k).x + 2.0 * BLOOM_PAD;
    return vec2(x, 3.0 * BLOOM_PAD + bloomTileSize(BLOOM_FIRST).y);
}

// Tile rectangle of a level: xy = offset, zw = size (texels). Constant over the frame:
// the passes compute them once in the vertex shader (flat varyings).
vec4 bloomTileRect(int level) { return vec4(bloomTileOffset(level), bloomTileSize(level)); }

// Sum of the coarse levels at 1/4 resolution (composite9, scale 0.25): an image of
// bloomCombinedSize() texels whose outer BLOOM_GUARD texels repeat the edge, so the
// bicubic taps of the final pass never read outside it.
const float BLOOM_GUARD = 2.0;
vec2 bloomCombinedSize() { return floor(viewSize * 0.25); }

// Cubic B-spline sampling from 4 bilinear taps (Sigg & Hadwiger 2005): smooth
// reconstruction of the small tiles, no blocky upscaling. p in texels.
vec3 sampleBicubic(sampler2D tex, vec2 p, vec2 texSize) {
    p -= 0.5;
    vec2 i = floor(p), f = p - i;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
    vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
    vec2 w3 = f3 / 6.0;
    vec2 g0 = w0 + w1, g1 = w2 + w3;
    vec2 h0 = (i - 0.5 + w1 / g0) / texSize;
    vec2 h1 = (i + 1.5 + w3 / g1) / texSize;
    return g0.y * (g0.x * textureLod(tex, h0, 0.0).rgb + g1.x * textureLod(tex, vec2(h1.x, h0.y), 0.0).rgb)
         + g1.y * (g0.x * textureLod(tex, vec2(h0.x, h1.y), 0.0).rgb + g1.x * textureLod(tex, h1, 0.0).rgb);
}

#endif
