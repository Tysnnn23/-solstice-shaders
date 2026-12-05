// Bloom, second step (`composite9`, scale 0.25): the coarse levels (BLOOM_FIRST + 1 ..
// BLOOM_LAST) are upsampled once, at 1/4 resolution, and averaged with their weights, so
// the full-resolution final pass reads two images (level 2 + this one) instead of seven
// tiles. The coarse levels are at most 1/8 resolution and already smooth: resampling
// them at 1/4 resolution barely widens them. A guard band of BLOOM_GUARD texels repeats
// the edge (lib/post/bloom.glsl).
// Output: colortex9 (bottom-left 1/4, free after the weather and the DOF have used it):
// rgb = weighted average of the coarse levels.
// FOG_BLOOM_HALOS: at night and in the dark, the lights get a halo from the droplets in
// the air (rain, mist, humid air after the rain) or the water between them and the eye:
// the middle levels (1/8 to 1/32 resolution, a few degrees wide) are added again, in
// proportion to the share of light the medium in front of the pixel scatters,
// 1 - exp(-sigma * distance) (single scattering: the halo of a source grows with the
// optical depth in front of it; the pixel's own depth stands in for the source's).
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/post/bloom.glsl"
#ifdef FOG_BLOOM_HALOS
#include "/lib/common/space.glsl"
#endif

#ifdef VSH
flat out vec4 bloomTiles[BLOOM_LEVELS];
#ifdef FOG_BLOOM_HALOS
flat out float haloSigma;
flat out float haloGain;
#endif

void main() {
    gl_Position = ftransform();
    for (int level = BLOOM_FIRST; level <= BLOOM_LAST; ++level) bloomTiles[level - BLOOM_FIRST] = bloomTileRect(level);
#ifdef FOG_BLOOM_HALOS
    // Scattering of the air in front of the lights (per block): a trace in clear air,
    // droplets in rain, in the humid air after it, much more under water.
    haloSigma = 0.0008 + 0.03 * rainStrength + 0.012 * wetness + (isEyeInWater == 1 ? 0.08 : 0.0);
    // Only where the lights stand out from the dark: at night, in caves, under water.
    float sunUp = dot(normalize(sunPosition), normalize(upPosition));
    float night = 1.0 - smoothstep(-0.12, 0.05, sunUp);
    float dark = 1.0 - float(eyeBrightnessSmooth.y) / 240.0;
    float darkness = max(max(night, dark), isEyeInWater == 1 ? 1.0 : 0.0);
    haloGain = 3.0 * LAMP_HALO_STRENGTH * darkness;
#endif
}
#endif

#ifdef FSH
uniform sampler2D colortex8;
#ifdef FOG_BLOOM_HALOS
uniform sampler2D depthtex0;
flat in float haloSigma;
flat in float haloGain;
#endif

flat in vec4 bloomTiles[BLOOM_LEVELS];

/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outCombined;

void main() {
    vec2 size = bloomCombinedSize();
    vec2 uv = clamp((gl_FragCoord.xy - BLOOM_GUARD) / (size - 2.0 * BLOOM_GUARD), 0.0, 1.0);
    vec3 sum = vec3(0.0);
#ifdef FOG_BLOOM_HALOS
    vec3 halo = vec3(0.0);
    float haloAmount = 0.0;
    if (haloGain > 0.0) {
        float d = texelFetch(depthtex0, ivec2(uv * viewSize), 0).r;
        float dist = d >= 1.0 ? 64.0 : min(linearDepth(d), 64.0);
        haloAmount = haloGain * (1.0 - exp(-haloSigma * dist));
    }
#endif
    float w = 0.85;
    for (int level = BLOOM_FIRST + 1; level <= BLOOM_LAST; ++level) {
        vec4 tile = bloomTiles[level - BLOOM_FIRST];
        vec3 c = sampleBicubic(colortex8, tile.xy + uv * tile.zw, viewSize);
        sum += c * w;
#ifdef FOG_BLOOM_HALOS
        // Levels 3 to 5 (weights 1, 0.7, 0.4).
        if (level <= BLOOM_FIRST + 3) halo += c * (1.3 - 0.3 * float(level - BLOOM_FIRST));
#endif
        w *= 0.85;
    }
#ifdef FOG_BLOOM_HALOS
    sum += halo * (haloAmount / 2.1);
#endif
    // Stored as an average: RGBA16F holds the brightest tiles (up to 6e4) without overflow.
    outCombined = vec4(sum / bloomWeightSum(BLOOM_FIRST + 1), 1.0);
}
#endif
