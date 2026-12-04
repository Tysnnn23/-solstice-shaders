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
uniform sampler2D colortex6;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;

flat in vec3 lightDir;
flat in vec3 lightColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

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

    color = applyAtmosphericFog(color, playerPos0, depth0 >= 1.0);
    outColor = vec4(color, 1.0);
}
#endif
