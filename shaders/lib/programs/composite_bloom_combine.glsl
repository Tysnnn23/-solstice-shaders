// Bloom, second step (`composite9`, scale 0.25): the coarse levels (BLOOM_FIRST + 1 ..
// BLOOM_LAST) are upsampled once, at 1/4 resolution, and averaged with their weights, so
// the full-resolution final pass reads two images (level 2 + this one) instead of seven
// tiles. The coarse levels are at most 1/8 resolution and already smooth: resampling
// them at 1/4 resolution barely widens them. A guard band of BLOOM_GUARD texels repeats
// the edge (lib/post/bloom.glsl).
// Output: colortex9 (bottom-left 1/4, free after the weather and the DOF have used it):
// rgb = weighted average of the coarse levels.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/post/bloom.glsl"

#ifdef VSH
flat out vec4 bloomTiles[BLOOM_LEVELS];

void main() {
    gl_Position = ftransform();
    for (int level = BLOOM_FIRST; level <= BLOOM_LAST; ++level) bloomTiles[level - BLOOM_FIRST] = bloomTileRect(level);
}
#endif

#ifdef FSH
uniform sampler2D colortex8;

flat in vec4 bloomTiles[BLOOM_LEVELS];

/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outCombined;

void main() {
    vec2 size = bloomCombinedSize();
    vec2 uv = clamp((gl_FragCoord.xy - BLOOM_GUARD) / (size - 2.0 * BLOOM_GUARD), 0.0, 1.0);
    vec3 sum = vec3(0.0);
    float w = 0.85;
    for (int level = BLOOM_FIRST + 1; level <= BLOOM_LAST; ++level) {
        vec4 tile = bloomTiles[level - BLOOM_FIRST];
        sum += sampleBicubic(colortex8, tile.xy + uv * tile.zw, viewSize) * w;
        w *= 0.85;
    }
    // Stored as an average: RGBA16F holds the brightest tiles (up to 6e4) without overflow.
    outCombined = vec4(sum / bloomWeightSum(BLOOM_FIRST + 1), 1.0);
}
#endif
