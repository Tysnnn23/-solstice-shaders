// Main composite: translucent surfaces over the lit opaque scene, then fog.
// Output: colortex0.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/materials.glsl"
#include "/lib/common/space.glsl"
#include "/lib/common/gbuffer.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/atmosphere/fog.glsl"

#ifdef VSH
flat out vec3 lightDir;
flat out vec3 lightColor;

void main() {
    gl_Position = ftransform();
    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightColor = skyConstant(SKYC_LIGHT);
}
#endif

#ifdef FSH
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/lighting.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D colortex6;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;

flat in vec3 lightDir;
flat in vec3 lightColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

#if defined VOLUMETRIC_LIGHT && !defined WORLD_NETHER
#define USE_VL
// Depth-aware upsample of the half-resolution volumetric light.
vec4 upsampleVolumetrics(vec2 fragCoord, float dist) {
    vec2 p = fragCoord * 0.5 - 0.5;
    ivec2 base = ivec2(floor(p));
    vec2 f = fract(p);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    vec4 sum = vec4(0.0);
    float wsum = 0.0;
    for (int i = 0; i < 4; ++i) {
        ivec2 o = ivec2(i & 1, i >> 1);
        ivec2 lp = clamp(base + o, ivec2(0), maxPx);
        float d = texelFetch(depthtex0, lp * 2, 0).r;
        float ld = d >= 1.0 ? 1e4 : linearDepth(d);
        float wb = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
        float wd = exp(-abs(ld - dist) / (0.05 * dist + 0.1));
        float w = wb * wd + 1e-4 * wb;
        sum += texelFetch(colortex5, lp, 0) * w;
        wsum += w;
    }
    return sum / max(wsum, 1e-6);
}
#endif

#if !defined VOLUMETRIC_LIGHT && defined SCREEN_GODRAYS && !defined WORLD_NETHER
// Cheap fallback: radial sky-visibility blur towards the light source on screen.
vec3 screenGodrays(vec2 uv, vec3 dir) {
    vec3 lightView = mat3(gbufferModelView) * lightDir;
    if (lightView.z > -0.05) return vec3(0.0);
    vec2 lightUv = viewToScreen(lightView * 100.0).xy;
    const int samples = 12;
    float jitter = ignTemporal(gl_FragCoord.xy, frameCounter);
    vec2 delta = (lightUv - uv) / float(samples);
    float rays = 0.0;
    for (int i = 0; i < samples; ++i) {
        vec2 suv = uv + delta * (float(i) + jitter);
        if (any(lessThan(suv, vec2(0.0))) || any(greaterThan(suv, vec2(1.0)))) break;
        rays += step(1.0, texelFetch(depthtex0, ivec2(suv * viewSize), 0).r);
    }
    rays /= float(samples);
    float mu = dot(dir, lightDir);
    float eyeSky = saturate(float(eyeBrightnessSmooth.y) / 240.0);
    return lightColor * PI * rays * pow(saturate(mu), 8.0) * 0.04 * VL_DENSITY * eyeSky * (1.0 + 3.0 * wetness);
}
#endif

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec2 uv = gl_FragCoord.xy / viewSize;
    float depth0 = texelFetch(depthtex0, px, 0).r;
    float depth1 = texelFetch(depthtex1, px, 0).r;
    vec3 viewPos0 = screenToView(uv, depth0);
    vec3 playerPos0 = viewToPlayer(viewPos0);
    vec3 dir = normalize(playerPos0);

    vec3 color = texelFetch(colortex0, px, 0).rgb;
    vec4 forward = texelFetch(colortex6, px, 0);

    if (depth0 < depth1) {
        GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
        vec3 n = g.normal;
        vec3 v = -dir;
        float NoV = saturate(dot(n, v));
        if (g.id == MAT_WATER) {
            // Placeholder water (phase 5 replaces it): depth-based tint + sky reflection.
            float waterDepth = distance(viewPos0, screenToView(uv, depth1));
            vec3 absorb = exp(-vec3(0.35, 0.09, 0.06) * waterDepth);
            color *= absorb;
            vec3 F = fresnelSchlick(NoV, vec3(0.02));
            vec3 r = reflect(-v, n);
            color = mix(color, sampleSkyView(r) * skylightFalloff(g.lightmap.y), F);
        } else if (g.id == MAT_STAINED_GLASS || g.id == MAT_GLASS || g.id == MAT_ICE || g.id == MAT_TINTED_GLASS) {
            // Colored transmission: the background is filtered by the glass color.
            float coverage = g.ao; // translucent programs store texture alpha here
            vec3 tint = g.id == MAT_TINTED_GLASS ? vec3(0.15) : mix(vec3(1.0), g.albedo, coverage);
            color *= tint;
            vec3 F = fresnelSchlick(NoV, vec3(0.04));
            color = mix(color, sampleSkyView(reflect(-v, n)) * skylightFalloff(g.lightmap.y), F);
        }
    }
    // Forward translucents (premultiplied alpha).
    color = color * (1.0 - forward.a) + forward.rgb;

#ifdef USE_VL
    float vlStart = shadowDistance * 0.95;
    vec4 vl = upsampleVolumetrics(gl_FragCoord.xy, depth0 >= 1.0 ? 1e4 : linearDepth(depth0));
    color = color * vl.a + vl.rgb;
#else
    float vlStart = 0.0;
#endif
#if !defined VOLUMETRIC_LIGHT && defined SCREEN_GODRAYS && !defined WORLD_NETHER
    color += screenGodrays(uv, dir);
#endif

    color = applyAtmosphericFog(color, playerPos0, depth0 >= 1.0, vlStart);
    outColor = vec4(color, 1.0);
}
#endif
