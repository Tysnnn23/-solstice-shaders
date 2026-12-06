// Ground-truth ambient occlusion (GTAO, Jimenez et al. 2016), half resolution.
// Runs as `deferred` with `scale.deferred = 0.5`: only the bottom-left quarter of
// colortex5 is written. r = visibility, g = linear depth of the source texel (for
// the depth-aware upsample in deferred lighting), b = canopy cover (CANOPY_SHADE).
// AO_MODE 1 = cheap (1 slice, 4 steps), 2 = GTAO (2 slices, 6 steps), 3 = GTAO high (3 x 8).
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/encoding.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

#ifdef VSH
void main() {
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D colortex2;
uniform sampler2D depthtex0;

/* RENDERTARGETS: 5 */
layout(location = 0) out vec4 outAo;

// Alpha tag: colortex5 is shared with the volumetric light pass, whose alpha is a
// transmittance (<= 1). composite_main uses the tag to tell that no VL was written.
#define AO_TAG 2.0

#if AO_MODE == 1
const int AO_SLICES = 1;
const int AO_STEPS = 4;
#elif AO_MODE == 2
const int AO_SLICES = 2;
const int AO_STEPS = 6;
#else
const int AO_SLICES = 3;
const int AO_STEPS = 8;
#endif

#if defined CANOPY_SHADE && defined SHADOWS && !defined WORLD_NETHER
#define USE_CANOPY_SHADE
#include "/lib/lighting/shadow_space.glsl"
uniform sampler2D shadowtex1;

// How much of the sky above a point is hidden by nearby casters (foliage, roofs,
// overhangs): the share of a disk 2 blocks in radius, centred 1.2 blocks out along the
// normal (so a wall does not count itself), seen from the light in the shadow map, that
// has something above it (up to ~16 blocks). Vanilla sky light hardly drops
// under a tree, and the screen-space AO is too short to see a canopy: this gives the
// broad soft shade of a forest floor or a porch. The shadow map only looks along the
// light, so the estimate fades out with a low sun (the casters are then far to the side).
float canopyCover(vec3 playerPos, vec3 n, float noise) {
    vec3 toLight = normalize(transpose(mat3(shadowModelView)) * vec3(0.0, 0.0, 1.0));
    float elevation = smoothstep(0.15, 0.5, toLight.y);
    if (elevation <= 0.0) return 0.0;
    vec3 sv = transformPoint(shadowModelView, playerPos + n * 1.2);
    vec3 clip = projectOrtho(shadowProjection, sv);
    if (max(abs(clip.x), abs(clip.y)) > 0.95) return 0.0;
    vec2 blocksToClip = vec2(shadowProjection[0][0], shadowProjection[1][1]);
    // Receiver depth in the map, and map depth units -> blocks along the light.
    float z0 = 0.5 * SHADOW_DEPTH_SCALE * clip.z + 0.5;
    float blocksPerDepth = 2.0 / (SHADOW_DEPTH_SCALE * abs(shadowProjection[2][2]));
    const int taps = 8;
    float cover = 0.0;
    for (int i = 0; i < taps; ++i) {
        float r = sqrt((float(i) + 0.5) / float(taps)) * 2.0;
        float theta = float(i) * 2.39996323 + noise * TAU;
        vec2 c = clip.xy + r * vec2(cos(theta), sin(theta)) * blocksToClip;
        vec2 uv = c / shadowDistortFactor(c) * 0.5 + 0.5;
        float d = textureLod(shadowtex1, uv, 0.0).r;
        // Height of the caster above the receiver.
        float h = (z0 - d) * blocksPerDepth * toLight.y;
        cover += smoothstep(0.2, 1.2, h) * (1.0 - smoothstep(12.0, 18.0, h));
    }
    return cover / float(taps) * elevation;
}
#endif

vec3 viewPosAt(ivec2 px) {
    vec2 uv = (vec2(px) + 0.5) / viewSize;
    return screenToView(uv, texelFetch(depthtex0, px, 0).r);
}

void main() {
    // Full-resolution texel this half-resolution pixel represents.
    ivec2 lowPx = ivec2(gl_FragCoord.xy);
    ivec2 px = lowPx * 2;
    ivec2 fullSize = ivec2(viewSize);
    if (px.x >= fullSize.x || px.y >= fullSize.y) { outAo = vec4(1.0, 0.0, 0.0, AO_TAG); return; }

    float depth = texelFetch(depthtex0, px, 0).r;
    if (depth >= 1.0 || isHand(depth)) { outAo = vec4(1.0, 1e4, 0.0, AO_TAG); return; }

#if AO_MODE == 0
    outAo = vec4(1.0, linearDepth(depth), 0.0, AO_TAG);
#else
    vec3 vp = viewPosAt(px);
    vec3 nWorld = decodeNormal(texelFetch(colortex2, px, 0).xy);
    vec3 n = normalize(mat3(gbufferModelView) * nWorld);
    vec3 v = normalize(-vp);

    float dist = -vp.z;
    float radius = AO_RADIUS;
    // Screen radius in full-res pixels, capped to keep the cache happy.
    float radiusPx = min(radius * gbufferProjection[1][1] / dist * 0.5 * viewHeight, 0.12 * viewHeight);
    float noiseA = ignTemporal(gl_FragCoord.xy, frameCounter);
    if (radiusPx < 1.5) {
        float coverFar = 0.0;
#ifdef USE_CANOPY_SHADE
        coverFar = canopyCover(viewToPlayer(vp), nWorld, fract(noiseA + 0.37));
#endif
        outAo = vec4(1.0, dist, coverFar, AO_TAG);
        return;
    }

    float noiseB = fract(ign(gl_FragCoord.xy + 37.0) + r1(frameCounter & 63));

    float visibility = 0.0;
    for (int s = 0; s < AO_SLICES; ++s) {
        float phi = (float(s) + noiseA) * (PI / float(AO_SLICES));
        vec2 dir = vec2(cos(phi), sin(phi));

        vec3 dirV = vec3(dir, 0.0);
        vec3 orthoDir = dirV - dot(dirV, v) * v;
        vec3 axis = normalize(cross(dirV, v));
        vec3 projN = n - axis * dot(n, axis);
        float projLen = length(projN) + 1e-5;
        float cosN = saturate(dot(projN, v) / projLen);
        float nAngle = sign(dot(orthoDir, projN)) * acos(cosN);

        float horizonCos[2];
        for (int side = 0; side < 2; ++side) {
            float sgn = side == 0 ? -1.0 : 1.0;
            float maxCos = -1.0;
            for (int i = 0; i < AO_STEPS; ++i) {
                float t = (float(i) + noiseB) / float(AO_STEPS);
                vec2 off = dir * sgn * max(t * t * radiusPx, 1.0 + float(i));
                ivec2 spx = px + ivec2(off);
                if (spx.x < 0 || spx.y < 0 || spx.x >= fullSize.x || spx.y >= fullSize.y) break;
                vec3 sp = viewPosAt(spx);
                vec3 delta = sp - vp;
                float len2 = dot(delta, delta);
                float c = dot(delta, v) * inversesqrt(len2 + 1e-6);
                float falloff = saturate(1.0 - len2 / (radius * radius));
                maxCos = max(maxCos, mix(-1.0, c, falloff));
            }
            horizonCos[side] = maxCos;
        }
        float h0 = -acos(clamp(horizonCos[0], -1.0, 1.0));
        float h1 =  acos(clamp(horizonCos[1], -1.0, 1.0));
        h0 = nAngle + max(h0 - nAngle, -HALF_PI);
        h1 = nAngle + min(h1 - nAngle,  HALF_PI);
        float sinN = sin(nAngle);
        float arc0 = cosN + 2.0 * h0 * sinN - cos(2.0 * h0 - nAngle);
        float arc1 = cosN + 2.0 * h1 * sinN - cos(2.0 * h1 - nAngle);
        visibility += projLen * 0.25 * (arc0 + arc1);
    }
    visibility = saturate(visibility / float(AO_SLICES));
    float cover = 0.0;
#ifdef USE_CANOPY_SHADE
    cover = canopyCover(viewToPlayer(vp), nWorld, fract(noiseA + 0.37));
#endif
    outAo = vec4(visibility, dist, cover, AO_TAG);
#endif
}
#endif
