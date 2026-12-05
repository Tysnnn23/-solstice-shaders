// Volumetric clouds at reduced resolution (scale.composite1: 1/2, or 1/4 at CLOUD_QUALITY 1).
// Output: colortex7 rgb = scattered light, a = transmittance (upsampled in composite2).
#define CLOUD_VOLUME_PASS
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"
#include "/lib/common/lod.glsl"

uniform sampler2D colortex4;
#define SKY_LUT_SAMPLER colortex4
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/clouds/clouds.glsl"

#if CLOUD_QUALITY == 1
const float CLOUD_PASS_SCALE = 0.25;
#else
const float CLOUD_PASS_SCALE = 0.5;
#endif

#ifdef VSH
flat out vec3 lightDir;
flat out vec3 lightColor;
flat out vec3 ambient;
flat out vec3 groundAmbient;

void main() {
    gl_Position = ftransform();
    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    lightColor = skyConstant(SKYC_LIGHT);
    ambient = skyIrradiance(vec3(0.0, 1.0, 0.0));
    // Light coming up from the ground below the layer (the sunlit landscape and the haze).
    groundAmbient = skyIrradiance(vec3(0.0, -1.0, 0.0));
}
#endif

#ifdef FSH
uniform sampler2D depthtex0;

flat in vec3 lightDir;
flat in vec3 lightColor;
flat in vec3 ambient;
flat in vec3 groundAmbient;

/* RENDERTARGETS: 7 */
layout(location = 0) out vec4 outClouds;

void main() {
    vec2 uv = gl_FragCoord.xy / (viewSize * CLOUD_PASS_SCALE);
    ivec2 fullPx = min(ivec2(uv * viewSize), ivec2(viewSize) - 1);
    float depth = texelFetch(depthtex0, fullPx, 0).r;
    vec3 viewPos = screenToView(uv, depth);
    vec3 dir = normalize(mat3(gbufferModelViewInverse) * viewPos);
    float maxDist = depth >= 1.0 ? 1e6 : length(viewPos);
#ifdef USE_LOD
    // Far mountains of a LOD mod stand in front of the clouds behind them.
    if (depth >= 1.0) {
        float lodDepth = lodDepth0(uv);
        if (lodDepth < 1.0) maxDist = length(lodScreenToPlayer(uv, lodDepth));
    }
#endif
    // Below the layer and looking down: nothing to do.
    if (dir.y <= 0.0 && cameraPosition.y < float(CLOUD_ALTITUDE) || isHand(depth)) {
        outClouds = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
    float dither = ignTemporal(gl_FragCoord.xy, frameCounter);
    outClouds = renderClouds(dir, maxDist, dither, lightDir, lightColor, ambient, groundAmbient);
}
#endif
