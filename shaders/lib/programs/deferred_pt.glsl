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
// Without path tracing, SUN_BOUNCE uses the same pass, buffers, history and filter for
// the sunlight bounced by sunlit surfaces under cover (reflective shadow map,
// lib/lighting/sun_bounce.glsl): colortex10 then holds that bounce light only, added to
// the sky ambient by deferred lighting instead of replacing it.
//
// The pass also traces the shadows of the block light: RT_BLOCKLIGHT with path tracing,
// else the light variant BLOCKLIGHT_SHADOWS (lib/lighting/block_shadows.glsl), which keeps
// the pass running even when it has no indirect light to gather (then colortex10 only
// counts the frames).
// Screen-space GI (SSGI, lib/lighting/ssgi.glsl), without path tracing: gathered here too,
// into colortex14, with the same history (frame count in colortex10.a) and filter.
//
// Outputs (bottom-left quarter, persistent):
//   colortex10 rgb = indirect irradiance (divided by pi, like skyIrradiance), a = frames accumulated
//   colortex11 r = linear depth, gb = flat normal (octahedral), a = weight of the path-traced
//              result (fades to 0 at the border of the voxel volume)
//   colortex12 block light shadows (see lib/common/buffers.glsl)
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

// What this pass computes: path-traced light, else the sun bounce (same choice as
// lib/lighting/path_traced.glsl), else nothing.
#if defined USE_VOXEL_RT && defined PATH_TRACING
#define GI_PATH_TRACED
#elif defined SUN_BOUNCE && defined USE_SHADOWS && defined WORLD_OVERWORLD
#define GI_SUN_BOUNCE
#include "/lib/common/encoding.glsl"
#include "/lib/clouds/clouds.glsl"
#include "/lib/lighting/sun_bounce.glsl"
#endif

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex10;
uniform sampler2D colortex11;
uniform sampler2D depthtex0;

#define SSGI_GATHER
#ifdef GI_SUN_BOUNCE
#define SSGI_SUN_SPLIT
#endif
#include "/lib/lighting/ssgi.glsl"
#if defined USE_SSGI && !defined GI_PATH_TRACED
#define GI_SSGI
uniform sampler2D colortex14;
#endif

#if defined RT_BLOCKLIGHT && defined USE_FLOOD && defined GI_PATH_TRACED
#define USE_RT_BLOCKLIGHT
#elif defined BLOCK_SHADOWS_LITE && defined USE_FLOOD
// --- BLOCKLIGHT_SHADOWS (light variant): one shadow ray per texel and frame.
#define BLOCK_SHADOWS_TRACE
#endif
#if defined USE_RT_BLOCKLIGHT || defined BLOCK_SHADOWS_TRACE
#define BLOCK_SHADOW_PASS
uniform sampler2D colortex12;
uniform usampler3D lightBinSampler;
  #ifdef GI_SSGI
/* RENDERTARGETS: 10,11,12,14 */
layout(location = 0) out vec4 outGi;
layout(location = 1) out vec4 outData;
layout(location = 2) out vec4 outBlockShadow;
layout(location = 3) out vec4 outSsgi;
  #else
/* RENDERTARGETS: 10,11,12 */
layout(location = 0) out vec4 outGi;
layout(location = 1) out vec4 outData;
layout(location = 2) out vec4 outBlockShadow;
  #endif
#elif defined GI_SSGI
/* RENDERTARGETS: 10,11,14 */
layout(location = 0) out vec4 outGi;
layout(location = 1) out vec4 outData;
layout(location = 2) out vec4 outSsgi;
#else
/* RENDERTARGETS: 10,11 */
layout(location = 0) out vec4 outGi;
layout(location = 1) out vec4 outData;
#endif
#ifdef BLOCK_SHADOWS_TRACE
#include "/lib/lighting/block_shadows.glsl"
#endif

#if defined GI_PATH_TRACED || defined GI_SUN_BOUNCE || defined BLOCK_SHADOW_PASS || defined GI_SSGI
const float PT_HISTORY = 24.0;
#endif

#ifdef GI_PATH_TRACED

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
    // Doors with openings: a share of the rays go through (sky and bounce light seen
    // through their windows).
    VoxelHit h = traceVoxels(origin, dir, PT_STEPS, 1, leafNoise, DOOR_RAY_PASS);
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

#ifdef USE_RT_BLOCKLIGHT
// Ray-traced block light: is the light of the nearby blocks blocked on its way here?
// Up to 8 lights are drawn among those listed in the 27 bins around the point
// (lib/lighting/voxel.glsl), one is kept with a probability proportional to the light
// it would bring (resampled importance sampling), and one shadow ray is cast to it
// through the voxels. Averaged over frames, that gives the share of the block light that
// really arrives: hard shadows of pillars and walls in front of a torch, soft ones from
// a wide lamp. Returns vec2(visible, 1), or vec2(0) when no light is in reach.
vec2 blockLightVisibility(vec3 vp, vec3 flatNormal, vec3 normal, uint seed) {
    ivec3 cell = ivec3(floor(vp)) / LIGHT_CELL;
    int counts[27];
    int total = 0;
    for (int i = 0; i < 27; ++i) {
        ivec3 c = cell + ivec3(i % 3, (i / 3) % 3, i / 9) - 1;
        int n = 0;
        if (all(greaterThanEqual(c, ivec3(0))) && all(lessThan(c, LIGHT_CELLS))) {
            n = min(int(texelFetch(lightBinSampler, ivec3(c.x * LIGHT_BIN_STRIDE, c.y, c.z), 0).r), LIGHT_BIN_CAP);
        }
        counts[i] = n;
        total += n;
    }
    if (total == 0) return vec2(0.0);
    int candidates = min(total, 8);
    float wSum = 0.0;
    bool inReach = false;
    vec3 chosen = vec3(0.0);
    ivec3 chosenCell = ivec3(0);
    for (int k = 0; k < candidates; ++k) {
        // Every light once when there are few of them, else random ones.
        int idx = total <= 8 ? k : int(hash11(seed + uint(k) * 7919u) * float(total)) % total;
        int bin = 0;
        for (int i = 0; i < 27; ++i) {
            if (idx < counts[i]) { bin = i; break; }
            idx -= counts[i];
        }
        ivec3 c = cell + ivec3(bin % 3, (bin / 3) % 3, bin / 9) - 1;
        uint lightData = texelFetch(lightBinSampler, ivec3(c.x * LIGHT_BIN_STRIDE + 1 + idx, c.y, c.z), 0).r;
        ivec3 lc = lightPosition(lightData);
        vec3 toLight = vec3(lc) + 0.5 - vp;
        float d = length(toLight);
        float level = float(lightLevel(lightData)) - d;
        if (level <= 0.0) continue;
        inReach = true;
        float facing = saturate(dot(normal, toLight / max(d, 1e-3)) * 0.8 + 0.2) * step(-0.3, dot(flatNormal, toLight));
        float w = blocklightFalloff(level / 15.0) * facing;
        if (w <= 0.0) continue;
        wSum += w;
        if (hash11(seed * 31u + uint(k) * 104729u + 17u) * wSum < w) { chosen = vec3(lc) + 0.5; chosenCell = lc; }
    }
    // Every light listed around was looked at, some are in reach but all behind the face
    // (the outer side of a wall with lamps inside): fully in shadow. With more than 8
    // lights the candidates are a random subset, so "none in front" may be a miss: no
    // information this frame, as when no light is in reach.
    if (wSum <= 0.0) return (inReach && total <= 8) ? vec2(0.0, 1.0) : vec2(0.0);
    // Shadow ray towards a random point of the light block (a little softness).
    vec3 jitter = (hash33(uvec3(seed, seed * 3u + 1u, 77u)) - 0.5) * 0.5;
    vec3 target = chosen + jitter;
    vec3 origin = vp + flatNormal * 0.06;
    vec3 dir = normalize(target - origin);
    ivec3 o = ivec3(floor(origin));
    ivec3 delta = abs(chosenCell - o);
    int steps = delta.x + delta.y + delta.z - 1;
    if (steps <= 0) return vec2(1.0, 1.0);
#ifdef USE_DIR_FLOOD
    // The floodfill already took its share of the light crossing a door with openings
    // (BLOCKLIGHT_OCCLUSION): the shadow rays go through, or it would be counted twice.
    const float doorPass = 1.0;
#else
    const float doorPass = DOOR_RAY_PASS;
#endif
    VoxelHit h = traceVoxels(origin, dir, min(steps, 48), 1, hash11(seed + 911u), doorPass);
    bool blocked = h.hit && h.cell != chosenCell;
    return vec2(blocked ? 0.0 : 1.0, 1.0);
}
#endif

void main() {
    ivec2 lowPx = ivec2(gl_FragCoord.xy);
    ivec2 px = lowPx * 2;
    ivec2 fullSize = ivec2(viewSize);
    outGi = vec4(0.0);
    outData = vec4(1e4, 0.5, 0.5, 0.0);
#ifdef BLOCK_SHADOW_PASS
    outBlockShadow = vec4(0.0);
#endif
#ifdef GI_SSGI
    outSsgi = vec4(0.0);
#endif
    if (px.x >= fullSize.x || px.y >= fullSize.y) return;
    float depth = texelFetch(depthtex0, px, 0).r;
    if (depth >= 1.0 || isHand(depth)) return;

#if defined GI_PATH_TRACED || defined GI_SUN_BOUNCE || defined BLOCK_SHADOW_PASS || defined GI_SSGI
    GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
    if (g.id == 0 || g.id == MAT_HAND) return;
    vec2 uv = (vec2(px) + 0.5) / viewSize;
    vec3 viewPos = screenToView(uv, depth);
    vec3 playerPos = viewToPlayer(viewPos);
    float dist = -viewPos.z;
    outData.r = dist;
    outData.gb = encodeNormal(g.flatNormal);

#ifdef GI_PATH_TRACED
    // Fade out towards the border of the voxel volume.
    vec3 vp = playerToVoxel(playerPos);
    vec3 edgeDist = min(vp, vec3(VOXEL_SIZE) - vp);
    float weight = saturate(minOf(edgeDist) / 12.0 - 0.15);
    if (weight <= 0.0) return;
    outData.a = weight;

    // Sky the surface can see at all (0 deep underground): rays that leave the volume
    // horizontally in a cave must not bring the daylight sky back.
    float skyAccess = smoothstep(0.0, 0.55, g.lightmap.y);
#elif defined GI_SUN_BOUNCE
    // Sun bounce: as far as the shadow map reaches (faded over its last eighth).
    float weight = 1.0 - smoothstep(0.75, 0.875, dist / shadowDistance);
  #if defined BLOCK_SHADOWS_TRACE
    // The block light shadows keep their history beyond it.
  #elif defined GI_SSGI
    // The SSGI goes on beyond the shadow map (no sun bounce there: weight 0).
    if (weight <= 0.0 && ssgiFade(dist) <= 0.0) return;
  #else
    if (weight <= 0.0) return;
  #endif
    outData.a = weight;
#else
    // No sun bounce: block light shadows and/or SSGI only (weight 0).
  #if defined GI_SSGI && !defined BLOCK_SHADOWS_TRACE
    if (ssgiFade(dist) <= 0.0) return;
  #endif
    outData.a = 0.0;
#endif
#ifdef BLOCK_SHADOWS_TRACE
    vec3 vpShadow = playerToVoxel(playerPos);
#endif

    // --- history: bilinear reprojection, each tap checked on its own ---
    vec4 hist = vec4(0.0);  // rgb = irradiance, a = frames it holds
    bool haveHist = false;
#ifdef GI_SSGI
    vec4 ssgiHist = vec4(0.0);
#endif
#ifdef BLOCK_SHADOW_PASS
    vec4 blockHist = vec4(0.0);
#endif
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
            vec4 h = texelFetch(colortex10, p, 0);
            if (h.a < 1.0 || any(lessThan(h.rgb, vec3(0.0)))) continue;
            float w = (o.x == 1 ? fr.x : 1.0 - fr.x) * (o.y == 1 ? fr.y : 1.0 - fr.y) + 1e-4;
            histSum += h * w;
            wSum += w;
#ifdef BLOCK_SHADOW_PASS
            blockHist += texelFetch(colortex12, p, 0) * w;
#endif
#ifdef GI_SSGI
            ssgiHist += texelFetch(colortex14, p, 0) * w;
#endif
        }
        if (wSum > 0.05) {
            hist = histSum / wSum;
            // Part of the footprint was rejected (an edge): trust the history a bit less.
            hist.a *= min(wSum * 1.2, 1.0);
            haveHist = true;
#ifdef BLOCK_SHADOW_PASS
            blockHist /= wSum;
#endif
#ifdef GI_SSGI
            ssgiHist /= wSum;
#endif
        }
#ifdef PT_MOTION_FILTER
        else {
            // Just uncovered (the camera moved, something stepped aside, the point was
            // off screen): nothing to reuse under this texel. Borrow the light gathered
            // a few texels away on the same surface: a far better start than one noisy
            // ray, and little trusted, so the texel's own rays take over within a few
            // frames.
#ifdef BLOCK_SHADOW_PASS
            blockHist = vec4(0.0);
#endif
#ifdef GI_SSGI
            ssgiHist = vec4(0.0);
#endif
            ivec2 maxPx = ivec2(halfSize) - 1;
            ivec2 center = clamp(base, ivec2(0), maxPx);
            float offScreen = length(vec2(center - base));
            vec3 nPrev = mat3(gbufferPreviousModelView) * g.flatNormal;
            vec2 invProj = 1.0 / vec2(gbufferPreviousProjection[0][0], gbufferPreviousProjection[1][1]);
            const ivec2 ring[12] = ivec2[12](
                ivec2(-2, 0), ivec2(2, 0), ivec2(0, -2), ivec2(0, 2),
                ivec2(-3, -3), ivec2(3, -3), ivec2(-3, 3), ivec2(3, 3),
                ivec2(-6, 0), ivec2(6, 0), ivec2(0, -6), ivec2(0, 6));
            histSum = vec4(0.0);
            wSum = 0.0;
            for (int i = 0; i < 12; ++i) {
                ivec2 p = center + ring[i];
                if (any(lessThan(p, ivec2(0))) || any(greaterThan(p, maxPx))) continue;
                vec4 histData = texelFetch(colortex11, p, 0);
                if (dot(decodeNormal(histData.gb), g.flatNormal) < 0.85) continue;
                // Same plane as this point, where it was last frame.
                vec2 ndc = (vec2(p) + 0.25) / halfSize * 2.0 - 1.0;
                vec3 tapView = vec3(ndc * invProj * histData.r, -histData.r);
                if (abs(dot(tapView - prevView, nPrev)) > 0.02 * histData.r + 0.1) continue;
                vec4 h = texelFetch(colortex10, p, 0);
                if (h.a < 2.0 || any(lessThan(h.rgb, vec3(0.0)))) continue;
                float w = min(h.a, 12.0) / (1.0 + 0.1 * dot(vec2(ring[i]), vec2(ring[i])));
                histSum += h * w;
                wSum += w;
#ifdef BLOCK_SHADOW_PASS
                blockHist += texelFetch(colortex12, p, 0) * w;
#endif
#ifdef GI_SSGI
                ssgiHist += texelFetch(colortex14, p, 0) * w;
#endif
            }
            if (wSum > 0.0) {
                hist = histSum / wSum;
                hist.a = clamp(hist.a * 0.4, 1.0, 5.0) / (1.0 + offScreen * 0.1);
                haveHist = true;
#ifdef BLOCK_SHADOW_PASS
                blockHist /= wSum;
#endif
#ifdef GI_SSGI
                ssgiHist /= wSum;
#endif
            }
        }
#endif
    }
    float count = haveHist ? min(hist.a + 1.0, PT_HISTORY) : 1.0;

    vec3 radiance = vec3(0.0);
#ifdef GI_SUN_BOUNCE
    if (maxOf(lightColor) > 1e-5 && outData.a > 0.0) {
        float dither = ignTemporal(gl_FragCoord.xy, frameCounter);
        float dither2 = fract(ign(gl_FragCoord.xy + vec2(47.0, 13.0)) + r1(frameCounter & 1023));
        radiance = sunBounce(playerPos, g.flatNormal, lightDir, dither, dither2) * lightColor;
        // The clouds shade the whole neighbourhood alike.
        radiance *= cloudShadow(playerPos + cameraPosition, lightDir);
    }
#elif defined GI_PATH_TRACED
    // Pitch-dark places (no sky, no block light around): nothing to gather, skip the rays.
    float localLight = skyAccess + maxOf(sampleFlood(vp + g.flatNormal * 2.0).rgb) * 4.0 + g.lightmap.x;
    if (localLight > 0.01) {
        vec3 n = g.normal;
        if (dot(n, g.flatNormal) < 0.2) n = g.flatNormal;
        vec3 origin = playerPos + g.flatNormal * 0.04;
        vec2 blue = vec2(ign(gl_FragCoord.xy), ign(gl_FragCoord.xy + vec2(47.0, 13.0)));
#ifdef PT_MOTION_FILTER
        // A texel that starts from nothing gets more rays for its first frame.
        int rays = haveHist ? PT_RAYS : PT_RAYS + 2;
#else
        const int rays = PT_RAYS;
#endif
        for (int k = 0; k < rays; ++k) {
            vec2 xi = fract(r2((frameCounter * PT_RAYS + k + (k >= PT_RAYS ? 509 : 0)) & 1023) + blue);
            vec3 dir = cosineHemisphere(n, xi);
            // Never below the geometric surface.
            if (dot(dir, g.flatNormal) < 0.02) dir = normalize(reflect(dir, g.flatNormal) + g.flatNormal * 0.02);
            radiance += traceRadiance(origin, dir, skyAccess, hash12(uvec2(lowPx) + uvec2(frameCounter * 7919 + k * 131, 0)));
        }
        radiance /= float(rays);
    }
#endif

#ifdef GI_SSGI
    // Light sent by the surfaces in view (lib/lighting/ssgi.glsl), faded with the distance.
    vec4 ssgi = vec4(0.0);
    float ssgiWeight = ssgiFade(dist);
    if (ssgiWeight > 0.0) {
        vec2 noise = vec2(ignTemporal(gl_FragCoord.xy + vec2(17.0, 5.0), frameCounter),
                          fract(ign(gl_FragCoord.xy + vec2(53.0, 29.0)) + r1(frameCounter & 63)));
        // Brightest plausible diffuse light (white surface in full sun, sky and lamp
        // light): the history also holds sun glints, which must not turn into fireflies.
        float maxLum = 1.5 * (luminance(lightColor) + 2.0 * luminance(skyConstant(SKYC_SH0)) + 2.0 * BLOCKLIGHT_INTENSITY) + 0.01;
        vec3 sunLight = vec3(0.0);
  #ifdef SSGI_SUN_SPLIT
        sunLight = lightColor * cloudShadow(playerPos + cameraPosition, lightDir);
  #endif
        ssgi = ssgiGather(viewPos, mat3(gbufferModelView) * g.flatNormal, px, noise, maxLum, sunLight, lightDir) * ssgiWeight;
    }
#endif

#ifdef USE_RT_BLOCKLIGHT
    vec2 blockVis = vec2(0.0);
    float lmBlock = g.lightmap.x;
#ifdef USE_DIR_FLOOD
    // No ray where the walls already hold the light back (BLOCKLIGHT_OCCLUSION).
    lmBlock = occludedBlockLight(lmBlock, playerPos, g.flatNormal);
#endif
    if (lmBlock > 0.02) {
        vec3 nb = dot(g.normal, g.flatNormal) < 0.2 ? g.flatNormal : g.normal;
        blockVis = blockLightVisibility(vp, g.flatNormal, nb, hashU(uint(lowPx.x) + hashU(uint(lowPx.y) + hashU(uint(frameCounter)))));
    }
#endif
#ifdef BLOCK_SHADOWS_TRACE
    vec4 blockVis = vec4(0.0);
    float lmBlock = g.lightmap.x;
  #ifdef USE_DIR_FLOOD
    // No ray where the walls already hold the light back (BLOCKLIGHT_OCCLUSION).
    lmBlock = occludedBlockLight(lmBlock, playerPos, g.flatNormal);
  #endif
    if (lmBlock > 0.02) {
        vec3 nb = dot(g.normal, g.flatNormal) < 0.2 ? g.flatNormal : g.normal;
        blockVis = blockShadowSample(vpShadow, g.flatNormal, nb, lmBlock * 15.0,
                                     hashU(uint(lowPx.x) + hashU(uint(lowPx.y) + hashU(uint(frameCounter)))));
    }
#endif

    // --- temporal accumulation ---
    vec3 gi = radiance;
    if (haveHist) {
#ifdef GI_PATH_TRACED
        // Clamp lone very bright samples (sky through a small gap) against the history.
        // (The sun bounce is bounded by construction, see SUN_BOUNCE_SOFT.)
        float histLum = luminance(hist.rgb);
        float lum = luminance(radiance);
        float cap = histLum * 6.0 + 0.05;
        if (count > 4.0 && lum > cap) radiance *= cap / lum;
#endif
        gi = mix(hist.rgb, radiance, 1.0 / count);
#ifdef USE_RT_BLOCKLIGHT
        blockVis = mix(blockHist.rg, blockVis, 1.0 / count);
#elif defined BLOCK_SHADOWS_TRACE
        blockVis = mix(blockHist, blockVis, 1.0 / min(count, BLOCK_SHADOW_HISTORY));
#endif
    }
#ifdef USE_RT_BLOCKLIGHT
    outBlockShadow = vec4(saturate(blockVis), 0.0, 1.0);
#elif defined BLOCK_SHADOWS_TRACE
    outBlockShadow = saturate(blockVis);
#endif
#ifdef GI_SSGI
    if (haveHist) ssgi = mix(ssgiHist, ssgi, 1.0 / min(count, SSGI_HISTORY));
    if (any(isnan(ssgi)) || any(isinf(ssgi))) ssgi = vec4(0.0);
    outSsgi = clamp(ssgi, vec4(0.0), vec4(vec3(1e3), 1.0));
#endif
    if (any(isnan(gi)) || any(isinf(gi))) { gi = vec3(0.0); count = 0.0; }
    outGi = vec4(min(gi, vec3(1e3)), count);
#endif
}
#endif
