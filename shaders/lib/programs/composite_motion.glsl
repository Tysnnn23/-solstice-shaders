// Motion blur (`composite7`, after the TAA, MOTION_BLUR only): each pixel is averaged along the path
// it followed on screen since the last frame, as a camera shutter would. The path comes
// from the camera movement (depth reprojected with last frame's matrices); the hand is
// left sharp. The blur length is scaled to a fixed shutter time, so it does not depend
// on the frame rate.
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

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec2 uv = gl_FragCoord.xy / viewSize;
    vec3 color = texelFetch(colortex0, px, 0).rgb;
    outColor = vec4(color, 1.0);
#ifdef MOTION_BLUR
    float depth = texelFetch(depthtex0, px, 0).r;
    if (isHand(depth)) return;
    // Where this point was on screen one frame ago.
    vec3 playerPos = viewToPlayer(screenToView(uv, depth));
    // The sky is infinitely far: only the rotation of the camera moves it.
    vec3 moved = depth >= 1.0 ? vec3(0.0) : cameraPosition - previousCameraPosition;
    vec3 prevView = transformPoint(gbufferPreviousModelView, playerPos + moved);
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    if (prevClip.w <= 0.0) return;
    vec2 velocity = uv - (prevClip.xy / prevClip.w * 0.5 + 0.5);
    // Shutter open for 1/120 s at strength 1, whatever the frame rate.
    velocity *= MOTION_BLUR_STRENGTH * (1.0 / 120.0) / clamp(frameTime, 1.0 / 400.0, 1.0 / 15.0);
    float len = length(velocity * viewSize);
    if (len < 1.0) return;
    velocity *= min(1.0, 48.0 / len);
    const int taps = 12;
    float dither = ignTemporal(gl_FragCoord.xy, frameCounter);
    vec3 sum = color;
    float wsum = 1.0;
    for (int i = 0; i < taps; ++i) {
        vec2 q = uv + velocity * ((float(i) + dither) / float(taps) - 0.5);
        if (any(lessThan(q, vec2(0.0))) || any(greaterThanEqual(q, vec2(1.0)))) continue;
        ivec2 qp = ivec2(q * viewSize);
        // The hand does not smear over the scene.
        if (isHand(texelFetch(depthtex0, qp, 0).r)) continue;
        sum += texelFetch(colortex0, qp, 0).rgb;
        wsum += 1.0;
    }
    outColor = vec4(sum / wsum, 1.0);
#endif
}
#endif
