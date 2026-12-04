// final: exposure, white balance, tonemap, grading, vignette, dithering.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/post/tonemap.glsl"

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

    // Manual exposure from the scene illumination (the AUTO_EXPOSURE option replaces it).
    float eyeSky = saturate(float(eyeBrightnessSmooth.y) / 240.0);
    vec3 skyUp = skyConstant(SKYC_SH0) + skyConstant(SKYC_SH2);
    float outdoor = luminance(skyConstant(SKYC_LIGHT)) + luminance(skyUp);
    // Indoors the eye adapts to nearby block light instead of the sky.
    float eyeBlock = saturate(float(eyeBrightnessSmooth.x) / 240.0);
    float indoor = 0.02 + 0.5 * BLOCKLIGHT_INTENSITY * pow(eyeBlock, 3.0);
    float illum = max(mix(indoor, outdoor, eyeSky * eyeSky), indoor) + 1e-5;
    // Partial adaptation: dark scenes stay darker than bright ones.
    exposure = clamp(0.9 * pow(illum, -0.8), 0.3, 30.0) * exp2(EXPOSURE_BIAS);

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
