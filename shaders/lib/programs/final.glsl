// final: exposure, white balance, tonemap, grading, vignette, dithering.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/tonemap.glsl"

uniform sampler2D colortex3;
uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"

#ifdef VSH
out vec2 texcoord;
flat out float exposure;
flat out vec3 whiteBalance;

void main() {
    gl_Position = ftransform();
    texcoord = gl_MultiTexCoord0.xy;

    // Exposure computed by composite2 (automatic eye adaptation or manual estimate).
    exposure = texelFetch(colortex3, ivec2(0), 0).a * exp2(EXPOSURE_BIAS);
    if (!(exposure > 0.0 && exposure < 1e4)) exposure = 1.0;

    // Von Kries-like white balance in RGB: neutralize the chosen scene white.
    vec3 wb = blackbody(6500.0) / blackbody(float(WHITE_BALANCE));
    whiteBalance = wb / luminance(wb);
}
#endif

#ifdef FSH
uniform sampler2D colortex0;

in vec2 texcoord;
flat in float exposure;
flat in vec3 whiteBalance;

layout(location = 0) out vec4 outColor;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 color = texelFetch(colortex0, px, 0).rgb;
#ifdef TAA
    // Contrast-adaptive sharpening to recover the detail TAA blurs away.
    if (TAA_SHARPNESS > 0.0) {
        ivec2 maxPx = ivec2(viewSize) - 1;
        vec3 n = texelFetch(colortex0, clamp(px + ivec2(0, 1), ivec2(0), maxPx), 0).rgb;
        vec3 s = texelFetch(colortex0, clamp(px - ivec2(0, 1), ivec2(0), maxPx), 0).rgb;
        vec3 e = texelFetch(colortex0, clamp(px + ivec2(1, 0), ivec2(0), maxPx), 0).rgb;
        vec3 w = texelFetch(colortex0, clamp(px - ivec2(1, 0), ivec2(0), maxPx), 0).rgb;
        vec3 mn = min(color, min(min(n, s), min(e, w)));
        vec3 mx = max(color, max(max(n, s), max(e, w)));
        // Unsharp mask, weaker where local contrast is already high (avoids halos),
        // clamped to the neighborhood range.
        float contrast = (luminance(mx) - luminance(mn)) / (luminance(mx) + 1e-5);
        vec3 detail = color - 0.25 * (n + s + e + w);
        color = clamp(color + detail * TAA_SHARPNESS * 0.9 * (1.0 - contrast), mn, mx);
    }
#endif

    // Purkinje shift: in very dim light the eye relies on rods, which see no color
    // and peak in the blue-green. Applied on absolute scene luminance.
    if (PURKINJE > 0.0) {
        float lum = luminance(color);
        float scotopic = dot(color, vec3(0.04, 0.55, 0.41));
        float rods = PURKINJE / (1.0 + pow(lum / 0.006, 1.5));
        const vec3 rodTint = vec3(0.62, 0.78, 1.0) / 0.762;
        color = mix(color, scotopic * rodTint, rods);
    }

    color *= exposure * whiteBalance;
    color = tonemap(color);

    // Grading in display space.
    color = saturateColor(color, SATURATION);
    color = saturate((color - 0.5) * CONTRAST + 0.5);

    // Vignette.
    vec2 c = texcoord - 0.5;
    color *= 1.0 - VIGNETTE * smoothstep(0.25, 0.9, dot(c, c) * 2.0);

    // Triangular dither against 8-bit banding.
    float n = ign(gl_FragCoord.xy) + ign(gl_FragCoord.xy + 71.0) - 1.0;
    color += n / 255.0;

    outColor = vec4(color, 1.0);
}
#endif
