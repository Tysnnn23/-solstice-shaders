// Path-traced global illumination, half resolution (`deferred1`, scale 0.5).
//
// PT_RAYS rays per pixel and per frame, cosine-distributed around the surface normal,
// walk the voxel volume of the colored lights (lib/lighting/voxel_rt.glsl):
//  - a ray that leaves the volume without hitting anything sees the sky;
//  - a ray that hits a block brings back the light that block reflects: its average
//    color (stored by the shadow pass) times the sun or moon reaching it (shadow map),
//    the block light around it (floodfill volume), and the indirect light already
//    gathered there: the hit point is found in last frame's result, so every frame
//    adds one more bounce (light keeps bouncing around a room, as in reality). Off
//    screen, an estimate of the sky it sees stands in.
// That gives green light under the trees, warm light thrown into a room by a sunlit
// floor, a torch tinting the walls, real occlusion of the sky under overhangs and in caves.
// The result is averaged over time (bilinear reprojection, up to PT_HISTORY frames) and
// filtered in deferred lighting (lib/lighting/path_traced.glsl).
//
// Outputs (bottom-left quarter, persistent):
//   colortex10 rgb = indirect irradiance (divided by pi, like skyIrradiance), a = frames accumulated
//   colortex11 r = linear depth, gb = flat normal (octahedral), a = weight of the path-traced
//              result (fades to 0 at the border of the voxel volume)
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
flat in vec3 lightDir;
flat in vec3 lightColor;

#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/flood.glsl"
#if defined SHADOWS && !defined WORLD_NETHER
#define USE_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif
#include "/lib/lighting/emitters.glsl"
#include "/lib/lighting/voxel_rt.glsl"

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex10;
uniform sampler2D colortex11;
uniform sampler2D depthtex0;

/* RENDERTARGETS: 10,11 */
layout(location = 0) out vec4 outGi;
layout(location = 1) out vec4 outData;

#if defined USE_VOXEL_RT && defined PATH_TRACING
const float PT_HISTORY = 24.0;

// Cosine-weighted direction around n.
vec3 cosineHemisphere(vec3 n, vec2 xi) {
    vec3 t = normalize(cross(n, abs(n.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    vec3 b = cross(n, t);
    float r = sqrt(xi.y);
    float phi = TAU * xi.x;
    return normalize(t * (r * cos(phi)) + b * (r * sin(phi)) + n * sqrt(max(1.0 - xi.y, 0.0)));
}

// Player position -> last frame's half-resolution PT texel (x < 0 if off screen).
// expectedDist = distance to the camera the history should hold there.
ivec2 previousPtTexel(vec3 playerPos, out float expectedDist) {
    vec3 prevView = transformPoint(gbufferPreviousModelView, playerPos + cameraPosition - previousCameraPosition);
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    expectedDist = -prevView.z;
    if (prevClip.w <= 0.0) return ivec2(-1);
    vec2 prevUv = prevClip.xy / prevClip.w * 0.5 + 0.5;
    if (any(lessThan(prevUv, vec2(0.0))) || any(greaterThanEqual(prevUv, vec2(1.0)))) return ivec2(-1);
    return clamp(ivec2(prevUv * viewSize * 0.5), ivec2(0), ivec2(viewSize * 0.5) - 1);
}

// Indirect light gathered last frame at the hit point, if it was on screen.
// a = 1 when found.
vec4 previousBounce(vec3 hitPlayer, vec3 normal) {
    float expected;
    ivec2 p = previousPtTexel(hitPlayer, expected);
    if (p.x < 0) return vec4(0.0);
    vec4 data = texelFetch(colortex11, p, 0);
    vec4 hist = texelFetch(colortex10, p, 0);
    bool same = abs(data.r - expected) < 0.05 * expected + 0.3
             && dot(decodeNormal(data.gb), normal) > 0.5
             && hist.a >= 2.0 && data.a > 0.0;
    return same ? vec4(max(hist.rgb, vec3(0.0)), 1.0) : vec4(0.0);
}

// Radiance coming back along a ray (sky, or light reflected by the block it hit).
vec3 traceRadiance(vec3 originPlayer, vec3 dir, float skyAccess, float leafNoise) {
    vec3 origin = playerToVoxel(originPlayer);
    VoxelHit h = traceVoxels(origin, dir, PT_STEPS, 1, leafNoise);
    if (!h.hit) {
#ifdef WORLD_OVERWORLD
        vec3 sky = sampleSkyView(dir);
#else
        vec3 sky = skyIrradiance(dir);
#endif
        // Ran out of steps inside the volume: probably closed in, half the sky.
        return sky * skyAccess * (h.exited ? 1.0 : 0.5);
    }
    vec3 albedo = voxelAverageAlbedo(h.voxel);
    vec3 hitVoxel = origin + dir * h.t;
    vec3 hitPlayer = voxelToPlayer(hitVoxel);

    vec3 irradiance = vec3(0.0);
#ifdef USE_SHADOWS
    float NoL = dot(h.normal, lightDir);
    bool leaves = int(h.voxel & 255u) == MAT_LEAVES;
    float facing = leaves ? abs(NoL) * (NoL > 0.0 ? 1.0 : 0.45) : NoL;
    if (facing > 0.0 && maxOf(lightColor) > 1e-5) {
        irradiance += lightColor * facing * shadowSimple(hitPlayer + h.normal * (NoL > 0.0 ? 0.15 : -0.6));
    }
#endif
    vec4 f = sampleFlood(vec3(h.cell) + h.normal + 0.5);
    float level = maxOf(f.rgb);
    if (level > 0.03) irradiance += f.rgb / max(luminance(f.rgb), 1e-4) * blocklightFalloff(level) * BLOCKLIGHT_INTENSITY;
    irradiance = (irradiance + minimumLight()) * PT_BOUNCE;
    // Light that already bounced to the hit point (last frame), else a sky estimate.
    // Not boosted by PT_BOUNCE: the loop gain stays below 1 (albedo <= 0.9), so light
    // bouncing around a closed room converges instead of building up.
    vec4 bounce = previousBounce(hitPlayer, h.normal);
    irradiance += bounce.a > 0.0 ? bounce.rgb * 0.95 : skyIrradiance(h.normal) * skyAccess * 0.4 * PT_BOUNCE;
    // No emission term: the block light of the surface itself already comes from the floodfill.
    return albedo * irradiance;
}
#endif

void main() {
    ivec2 lowPx = ivec2(gl_FragCoord.xy);
    ivec2 px = lowPx * 2;
    ivec2 fullSize = ivec2(viewSize);
    outGi = vec4(0.0);
    outData = vec4(1e4, 0.5, 0.5, 0.0);
    if (px.x >= fullSize.x || px.y >= fullSize.y) return;
    float depth = texelFetch(depthtex0, px, 0).r;
    if (depth >= 1.0 || isHand(depth)) return;

#if defined USE_VOXEL_RT && defined PATH_TRACING
    GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
    if (g.id == 0 || g.id == MAT_HAND) return;
    vec2 uv = (vec2(px) + 0.5) / viewSize;
    vec3 viewPos = screenToView(uv, depth);
    vec3 playerPos = viewToPlayer(viewPos);
    float dist = -viewPos.z;
    outData.r = dist;
    outData.gb = encodeNormal(g.flatNormal);

    // Fade out towards the border of the voxel volume.
    vec3 vp = playerToVoxel(playerPos);
    vec3 edgeDist = min(vp, vec3(VOXEL_SIZE) - vp);
    float weight = saturate(minOf(edgeDist) / 12.0 - 0.15);
    if (weight <= 0.0) return;
    outData.a = weight;

    // Sky the surface can see at all (0 deep underground): rays that leave the volume
    // horizontally in a cave must not bring the daylight sky back.
    float skyAccess = smoothstep(0.0, 0.55, g.lightmap.y);

    vec3 radiance = vec3(0.0);
    // Pitch-dark places (no sky, no block light around): nothing to gather, skip the rays.
    float localLight = skyAccess + maxOf(sampleFlood(vp + g.flatNormal * 2.0).rgb) * 4.0 + g.lightmap.x;
    if (localLight > 0.01) {
        vec3 n = g.normal;
        if (dot(n, g.flatNormal) < 0.2) n = g.flatNormal;
        vec3 origin = playerPos + g.flatNormal * 0.04;
        vec2 blue = vec2(ign(gl_FragCoord.xy), ign(gl_FragCoord.xy + vec2(47.0, 13.0)));
        for (int k = 0; k < PT_RAYS; ++k) {
            vec2 xi = fract(r2((frameCounter * PT_RAYS + k) & 1023) + blue);
            vec3 dir = cosineHemisphere(n, xi);
            // Never below the geometric surface.
            if (dot(dir, g.flatNormal) < 0.02) dir = normalize(reflect(dir, g.flatNormal) + g.flatNormal * 0.02);
            radiance += traceRadiance(origin, dir, skyAccess, hash12(uvec2(lowPx) + uvec2(frameCounter * 7919 + k * 131, 0)));
        }
        radiance /= float(PT_RAYS);
    }

    // --- temporal accumulation: bilinear history, each tap checked on its own ---
    vec3 gi = radiance;
    float count = 1.0;
    vec3 prevView = transformPoint(gbufferPreviousModelView, playerPos + cameraPosition - previousCameraPosition);
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    if (prevClip.w > 0.0) {
        vec2 halfSize = viewSize * 0.5;
        vec2 prevPx = (prevClip.xy / prevClip.w * 0.5 + 0.5) * halfSize - 0.5;
        ivec2 base = ivec2(floor(prevPx));
        vec2 fr = prevPx - vec2(base);
        float expected = -prevView.z;
        vec4 histSum = vec4(0.0);
        float wSum = 0.0;
        for (int i = 0; i < 4; ++i) {
            ivec2 o = ivec2(i & 1, i >> 1);
            ivec2 p = base + o;
            if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, ivec2(halfSize)))) continue;
            vec4 histData = texelFetch(colortex11, p, 0);
            if (abs(histData.r - expected) > 0.04 * expected + 0.08) continue;
            if (dot(decodeNormal(histData.gb), g.flatNormal) < 0.85) continue;
            vec4 hist = texelFetch(colortex10, p, 0);
            if (hist.a < 1.0 || any(lessThan(hist.rgb, vec3(0.0)))) continue;
            float w = (o.x == 1 ? fr.x : 1.0 - fr.x) * (o.y == 1 ? fr.y : 1.0 - fr.y) + 1e-4;
            histSum += hist * w;
            wSum += w;
        }
        if (wSum > 0.05) {
            vec4 hist = histSum / wSum;
            // Part of the footprint was rejected (an edge): trust the history a bit less.
            count = min(hist.a * min(wSum * 1.2, 1.0) + 1.0, PT_HISTORY);
            // Clamp lone very bright samples (sky through a small gap) against the history.
            float histLum = luminance(hist.rgb);
            float lum = luminance(radiance);
            float cap = histLum * 6.0 + 0.05;
            if (count > 4.0 && lum > cap) radiance *= cap / lum;
            gi = mix(hist.rgb, radiance, 1.0 / count);
        }
    }
    if (any(isnan(gi)) || any(isinf(gi))) { gi = vec3(0.0); count = 0.0; }
    outGi = vec4(min(gi, vec3(1e3)), count);
#endif
}
#endif
