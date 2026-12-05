// Bloom tiles (`composite8`, scale 0.5): each texel of tile L is a tent-filtered (9 taps)
// sample of the scene's mip level L-1, which together with the box-filtered mip chain
// approximates a Gaussian at that scale (cf. Jimenez 2014). The first level uses a
// Karis average so single very bright pixels do not flicker.
// Output: colortex8 (layout in lib/post/bloom.glsl).
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/color.glsl"
#include "/lib/post/bloom.glsl"

#ifdef VSH
// Tile rectangles (constant over the frame), and the corner of the area they cover.
flat out vec4 bloomTiles[BLOOM_LEVELS];
flat out vec2 bloomExtent;

void main() {
    gl_Position = ftransform();
    for (int level = BLOOM_FIRST; level <= BLOOM_LAST; ++level) bloomTiles[level - BLOOM_FIRST] = bloomTileRect(level);
    vec4 first = bloomTileRect(BLOOM_FIRST), last = bloomTileRect(BLOOM_LAST);
    // Level 2 spans the bottom row, the others sit in one row above it (lib/post/bloom.glsl).
    bloomExtent = vec2(max(first.x + first.z, last.x + last.z), bloomTileRect(BLOOM_FIRST + 1).y + bloomTileRect(BLOOM_FIRST + 1).w) + BLOOM_PAD;
}
#endif

#ifdef FSH
// Iris generates colortex0's mip chain before this pass.
const bool colortex0MipmapEnabled = true;
uniform sampler2D colortex0;

flat in vec4 bloomTiles[BLOOM_LEVELS];
flat in vec2 bloomExtent;

/* RENDERTARGETS: 8 */
layout(location = 0) out vec4 outBloom;

void main() {
    vec2 p = gl_FragCoord.xy;
    // Most of the pass area holds no tile: nothing to do there.
    if (any(greaterThan(p, bloomExtent))) {
        outBloom = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
    for (int level = BLOOM_FIRST; level <= BLOOM_LAST; ++level) {
        vec2 size = bloomTiles[level - BLOOM_FIRST].zw;
        vec2 local = p - bloomTiles[level - BLOOM_FIRST].xy;
        if (any(lessThan(local, vec2(-BLOOM_PAD))) || any(greaterThan(local, size + BLOOM_PAD))) continue;
        // The padding repeats the tile edge.
        vec2 uv = clamp(local / size, 0.0, 1.0);
        vec2 texel = 1.0 / size;
        float lod = float(level - 1);
        vec3 sum = vec3(0.0);
        float wsum = 0.0;
        for (int y = -1; y <= 1; ++y) {
            for (int x = -1; x <= 1; ++x) {
                vec3 c = textureLod(colortex0, uv + vec2(x, y) * texel, lod).rgb;
                float w = (x == 0 ? 2.0 : 1.0) * (y == 0 ? 2.0 : 1.0);
                if (level == BLOOM_FIRST) w /= 1.0 + luminance(c);
                sum += c * w;
                wsum += w;
            }
        }
        vec3 c = sum / wsum;
        // Guard against NaN/Inf reaching the whole screen through the bloom.
        if (any(isnan(c)) || any(isinf(c))) c = vec3(0.0);
        outBloom = vec4(min(c, vec3(6e4)), 1.0);
        return;
    }
    outBloom = vec4(0.0, 0.0, 0.0, 1.0);
}
#endif
