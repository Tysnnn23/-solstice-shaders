// Depth of field (`composite3`, before the TAA which removes its noise, DOF only): what is nearer or farther than the point
// looked at (center of the screen, smoothed by Iris: centerDepthSmooth) goes out of
// focus, like through a real lens. Thin lens model: the blur disk grows with
// |1/focus - 1/distance|. Each pixel gathers 24 taps on a disk (Vogel spiral, rotated
// per pixel and per frame); a tap only counts if its own blur disk reaches the pixel,
// so sharp things in front keep clean edges and blurry ones spread over what is behind.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

#ifdef VSH
void main() {
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
uniform float centerDepthSmooth;

/*
const float centerDepthHalflife = 1.5;
*/

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

#ifdef DOF
// Radius of the blur disk in pixels for a point at `dist` blocks.
float blurRadius(float dist, float focus) {
    float coc = abs(1.0 / focus - 1.0 / dist) * DOF_STRENGTH * 0.035 * viewSize.y;
    return min(coc, 14.0);
}
#endif

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 color = texelFetch(colortex0, px, 0).rgb;
    outColor = vec4(color, 1.0);
#ifdef DOF
    float depth = texelFetch(depthtex0, px, 0).r;
    // The hand stays sharp; a focus on the hand itself (looking at one's own arm) is
    // replaced by a focus far away.
    float focus = isHand(centerDepthSmooth) ? 64.0 : max(linearDepth(centerDepthSmooth), 0.6);
    float dist = isHand(depth) ? focus : linearDepth(depth);
    float radius = blurRadius(dist, focus);
    float angle = ignTemporal(gl_FragCoord.xy, frameCounter) * TAU;
    const int taps = 24;
    vec3 sum = color;
    float wsum = 1.0;
    ivec2 maxPx = ivec2(viewSize) - 1;
    for (int i = 0; i < taps; ++i) {
        float r = sqrt((float(i) + 0.5) / float(taps));
        float a = float(i) * 2.39996323 + angle;
        // Look as far as the largest disk that could reach this pixel.
        vec2 offset = vec2(cos(a), sin(a)) * r * 14.0;
        ivec2 q = clamp(px + ivec2(offset), ivec2(0), maxPx);
        float qDepth = texelFetch(depthtex0, q, 0).r;
        float qDist = isHand(qDepth) ? focus : linearDepth(qDepth);
        float qRadius = blurRadius(qDist, focus);
        // Something behind this pixel cannot blur over it more than this pixel is blurred.
        if (qDist > dist) qRadius = min(qRadius, radius);
        float w = saturate(qRadius - r * 14.0 + 1.0);
        sum += texelFetch(colortex0, q, 0).rgb * w;
        wsum += w;
    }
    outColor = vec4(sum / wsum, 1.0);
#endif
}
#endif
