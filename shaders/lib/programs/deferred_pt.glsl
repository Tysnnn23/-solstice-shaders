// Path-traced global illumination, half resolution (`deferred1`, scale 0.5).
//
// One ray per pixel and per frame, cosine-distributed around the surface normal, walks
// the voxel volume of the colored lights (lib/lighting/voxel.glsl) with a DDA:
//  - a ray that leaves the volume without hitting anything sees the sky;
//  - a ray that hits a block brings back the light that block reflects: its average
//    color (stored by the shadow pass) times the sun or moon reaching it (shadow map),
//    the block light around it (floodfill volume) and some sky.
// That is the light bounced once by the surroundings: green light under the trees,
// warm light thrown into a room by a sunlit floor, a torch tinting the walls, real
// occlusion of the sky under overhangs and in caves.
// The result is averaged over time (reprojected, up to PT_HISTORY frames) and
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
#include "/lib/lighting/lighting.glsl"
#include "/lib/lighting/flood.glsl"
#if defined SHADOWS && !defined WORLD_NETHER
#define USE_SHADOWS
#include "/lib/lighting/shadow_space.glsl"
#include "/lib/lighting/shadows.glsl"
#endif

uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex10;
uniform sampler2D colortex11;
uniform sampler2D depthtex0;

flat in vec3 lightDir;
flat in vec3 lightColor;

/* RENDERTARGETS: 10,11 */
layout(location = 0) out vec4 outGi;
layout(location = 1) out vec4 outData;

#if defined USE_FLOOD && defined PATH_TRACING
uniform usampler3D voxelSampler;

const float PT_HISTORY = 24.0;

// Cosine-weighted direction around n.
vec3 cosineHemisphere(vec3 n, vec2 xi) {
    vec3 t = normalize(cross(n, abs(n.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    vec3 b = cross(n, t);
    float r = sqrt(xi.y);
    float phi = TAU * xi.x;
    return normalize(t * (r * cos(phi)) + b * (r * sin(phi)) + n * sqrt(max(1.0 - xi.y, 0.0)));
}

struct VoxelHit {
    bool hit;
    ivec3 cell;
    vec3 normal;
    float t;
};

// Amanatides & Woo grid walk in voxel space. Leaves stop a ray one time out of two.
VoxelHit traceVoxels(vec3 origin, vec3 dir, float leafNoise) {
    VoxelHit h = VoxelHit(false, ivec3(0), vec3(0.0), 0.0);
    vec3 sd = vec3(dir.x >= 0.0 ? 1.0 : -1.0, dir.y >= 0.0 ? 1.0 : -1.0, dir.z >= 0.0 ? 1.0 : -1.0);
    vec3 d = sd * max(abs(dir), vec3(1e-5));
    ivec3 cell = ivec3(floor(origin));
    vec3 tDelta = 1.0 / abs(d);
    vec3 tMax = (vec3(cell) + max(sd, 0.0) - origin) / d;
    ivec3 stepI = ivec3(sd);
    for (int i = 0; i < PT_STEPS; ++i) {
        vec3 axis;
        if (tMax.x < tMax.y && tMax.x < tMax.z) axis = vec3(1.0, 0.0, 0.0);
        else if (tMax.y < tMax.z)               axis = vec3(0.0, 1.0, 0.0);
        else                                    axis = vec3(0.0, 0.0, 1.0);
        h.t = dot(tMax, axis);
        cell += ivec3(axis) * stepI;
        tMax += axis * tDelta;
        if (!insideVoxelVolume(cell)) return h;
        uint v = texelFetch(voxelSampler, cell, 0).r;
        bool solid = (v & VOXEL_SOLID_BIT) != 0u;
        bool leaves = int(v & 255u) == MAT_LEAVES;
        if (solid || (leaves && fract(leafNoise + float(i) * 0.618034) < 0.5)) {
            h.hit = true;
            h.cell = cell;
            h.normal = -axis * sd;
            return h;
        }
    }
    return h;
}

// Radiance coming back along a ray (sky, or light reflected by the block it hit).
vec3 traceRadiance(vec3 originPlayer, vec3 dir, float skyAccess, float leafNoise) {
    vec3 origin = playerToVoxel(originPlayer);
    VoxelHit h = traceVoxels(origin, dir, leafNoise);
    if (!h.hit) {
#ifdef WORLD_OVERWORLD
        return sampleSkyView(dir) * skyAccess;
#else
        return skyIrradiance(dir) * skyAccess;
#endif
    }
    uint v = texelFetch(voxelSampler, h.cell, 0).r;
    vec3 albedo = srgbToLinear(voxelColor(v));
    // Unknown color (written by an entity light): a neutral grey.
    if (maxOf(albedo) < 1e-3) albedo = vec3(0.25);
    albedo = min(albedo, vec3(0.9));
    vec3 hitPlayer = origin + dir * h.t - fract(cameraPosition) - vec3(VOXEL_SIZE / 2);

    vec3 irradiance = vec3(0.0);
#ifdef USE_SHADOWS
    float NoL = dot(h.normal, lightDir);
    bool leaves = int(v & 255u) == MAT_LEAVES;
    // Leaves also glow from behind: light goes through a canopy.
    float facing = leaves ? abs(NoL) * (NoL > 0.0 ? 1.0 : 0.45) : NoL;
    if (facing > 0.0 && maxOf(lightColor) > 1e-5) {
        irradiance += lightColor * facing * shadowSimple(hitPlayer + h.normal * (NoL > 0.0 ? 0.15 : -0.6));
    }
#endif
    // The block's own view of the sky is unknown: assume it is partly open.
    irradiance += skyIrradiance(h.normal) * skyAccess * 0.4;
    // Block light in front of the face that was hit.
    vec4 f = sampleFlood(vec3(h.cell) + h.normal + 0.5);
    float level = maxOf(f.rgb);
    if (level > 0.03) irradiance += f.rgb / max(luminance(f.rgb), 1e-4) * blocklightFalloff(level) * BLOCKLIGHT_INTENSITY;
    return albedo * irradiance * PT_BOUNCE;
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

#if defined USE_FLOOD && defined PATH_TRACING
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

    vec2 xi = fract(r2(frameCounter & 1023) + vec2(ign(gl_FragCoord.xy), ign(gl_FragCoord.xy + vec2(47.0, 13.0))));
    vec3 n = g.normal;
    if (dot(n, g.flatNormal) < 0.2) n = g.flatNormal;
    vec3 dir = cosineHemisphere(n, xi);
    // Never below the geometric surface.
    if (dot(dir, g.flatNormal) < 0.02) dir = normalize(reflect(dir, g.flatNormal) + g.flatNormal * 0.02);
    vec3 origin = playerPos + g.flatNormal * 0.04;
    vec3 radiance = traceRadiance(origin, dir, skyAccess, hash12(uvec2(lowPx) + uvec2(frameCounter * 7919, 0)));

    // --- temporal accumulation ---
    vec3 prevView = transformPoint(gbufferPreviousModelView, playerPos + cameraPosition - previousCameraPosition);
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    vec2 prevUv = prevClip.xy / prevClip.w * 0.5 + 0.5;
    vec3 gi = radiance;
    float count = 1.0;
    if (prevClip.w > 0.0 && all(greaterThanEqual(prevUv, vec2(0.0))) && all(lessThan(prevUv, vec2(1.0)))) {
        ivec2 prevPx = clamp(ivec2(prevUv * viewSize * 0.5), ivec2(0), ivec2(viewSize * 0.5) - 1);
        vec4 hist = texelFetch(colortex10, prevPx, 0);
        vec4 histData = texelFetch(colortex11, prevPx, 0);
        float expected = -prevView.z;
        bool sameSurface = abs(histData.r - expected) < 0.04 * expected + 0.08
                        && dot(decodeNormal(histData.gb), g.flatNormal) > 0.85;
        if (sameSurface && hist.a >= 1.0 && all(greaterThanEqual(hist.rgb, vec3(0.0)))) {
            count = min(hist.a + 1.0, PT_HISTORY);
            // Clamp lone very bright samples (sky through a small gap) against the history.
            float histLum = luminance(hist.rgb);
            float lum = luminance(radiance);
            if (count > 4.0 && lum > histLum * 6.0 + 0.05) radiance *= (histLum * 6.0 + 0.05) / lum;
            gi = mix(hist.rgb, radiance, 1.0 / count);
        }
    }
    if (any(isnan(gi)) || any(isinf(gi))) { gi = vec3(0.0); count = 0.0; }
    outGi = vec4(min(gi, vec3(1e3)), count);
#endif
}
#endif
