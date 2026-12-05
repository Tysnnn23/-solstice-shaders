// Sunlight mirrored by a glossy floor (REFLECTED_SUNBEAMS), for the volumetric pass.
// A patch of sun on a polished floor, a water surface or a metal block mirrors part of
// the sunlight back up: a second, weaker beam crosses the dusty air of the room and lays
// a patch of light on the walls and the ceiling.
//  - The mirror is the floor under the eye, a horizontal plane (mirrorFloorHeight): seen
//    from a point above it, the mirrored sun lies in the direction mirrorDir = the light
//    direction with y flipped. The ray from a point p towards it meets the floor at
//    q = p + mirrorDir * h / sin(elevation), h being the height of p above the floor.
//    p is lit by the mirror when q is sunlit (one shadow-map tap: q is affine in p, so
//    along a view ray its shadow coordinates are interpolated like the direct ones).
//  - How much the floor mirrors at q: Fresnel (Schlick, LabPBR metals with their tint)
//    times a coherence term of the smoothness (a rough surface spreads its reflection
//    into a wide lobe: diffuse light, already in the sun bounce). Read in the g-buffer
//    where q is on screen and in view, else in the voxel volume of the colored lights
//    (block defaults), else nothing (faded at the screen edge).
//  - The path from q to p is assumed free: q is on the floor of the room the eye is in.
// Requires: settings, uniforms, math, buffers, color, space, encoding, materials,
// gbuffer, brdf, material, shadow_space, shadows; depthtex0, colortex1, colortex2.
#ifndef SOLSTICE_MIRROR_SUN
#define SOLSTICE_MIRROR_SUN

#if defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES
#define MIRROR_VOXELS
#include "/lib/lighting/voxel.glsl"
#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif
#endif

// Height of the eye above the feet of a standing player.
const float EYE_HEIGHT = 1.62;

// Camera-relative height of the floor under the eye: the up-facing surfaces about one
// eye height below it in the lower half of the view (the closest one to the feet),
// else the feet themselves. Run once per frame (vertex shader).
float mirrorFloorHeight() {
    float feet = -EYE_HEIGHT;
    float best = feet, bestErr = 0.75;
    for (int i = 0; i < 16; ++i) {
        vec2 uv = vec2((float(i & 3) + 0.5) / 4.0, (float(i >> 2) + 0.5) / 8.0);
        ivec2 px = ivec2(uv * viewSize);
        float d = texelFetch(depthtex0, px, 0).r;
        if (d >= 1.0 || isHand(d)) continue;
        vec3 n = decodeNormalByte(unpack2x8(texelFetch(colortex1, px, 0).w).y);
        if (n.y < 0.9) continue;
        float y = viewToPlayer(screenToView(uv, d)).y;
        float err = abs(y - feet);
        if (err < bestErr) { best = y; bestErr = err; }
    }
    return best;
}

// Share of the sunlight mirrored as a beam (not spread into a wide lobe) by a surface
// lit at cosSun from its normal.
vec3 mirrorReflectance(float smoothness, float f0Raw, vec3 albedo, float cosSun) {
    float mirrorCoherence = smoothstep(0.45, 0.92, smoothness);
    if (mirrorCoherence <= 0.0) return vec3(0.0);
    return fresnelSchlick(cosSun, materialF0(f0Raw, albedo)) * specularTint(cosSun, f0Raw, albedo) * mirrorCoherence;
}

vec3 mirrorVoxelReflectance(vec3 q, float cosSun) {
#ifdef MIRROR_VOXELS
    ivec3 c = ivec3(floor(playerToVoxel(q - vec3(0.0, 0.25, 0.0))));
    if (!insideVoxelVolume(c)) return vec3(0.0);
    uint v = texelFetch(voxelSampler, c, 0).r;
    int id = int(v & 255u);
    if (id == 0) return vec3(0.0);
    vec3 albedo = srgbToLinear(voxelColor(v));
    if (maxOf(albedo) <= 0.0) albedo = vec3(0.5);
    if (id == MAT_WATER) return mirrorReflectance(0.95, 0.02, albedo, cosSun);
    Material m = defaultMaterial(id, albedo);
    return mirrorReflectance(m.smoothness, m.f0, albedo, cosSun);
#else
    return vec3(0.0);
#endif
}

// How much of the sunlight reaching the floor point q (camera-relative, on the plane
// found by mirrorFloorHeight) the floor mirrors back up as a beam.
vec3 mirrorReflectanceAt(vec3 q, float cosSun) {
    vec3 viewQ = playerToView(q);
    float fallback = 1.0;
    vec3 screenR = vec3(0.0);
    if (viewQ.z < -0.05) {
        vec3 sq = viewToScreen(viewQ);
        vec2 edge = min(sq.xy, 1.0 - sq.xy);
        float onScreen = smoothstep(0.0, 0.04, minOf(edge));
        if (onScreen > 0.0) {
            ivec2 px = ivec2(clamp(sq.xy, 0.0, 0.9999) * viewSize);
            float d = texelFetch(depthtex0, px, 0).r;
            float distQ = -viewQ.z;
            float distS = linearDepth(d);
            float tol = 0.2 + 0.02 * distQ;
            if (d < 1.0 && !isHand(d) && distS > distQ - tol) {
                // In view (nothing in front of it): the g-buffer has the floor, or the
                // floor is not where the plane says (a hole): nothing to mirror.
                fallback = 1.0 - onScreen;
                if (distS < distQ + tol) {
                    GBuffer g = decodeGBuffer(texelFetch(colortex1, px, 0), texelFetch(colortex2, px, 0));
                    // Covered floors only: the patch of sun of the room, not the ground outside.
                    if (g.flatNormal.y > 0.7 && g.lightmap.y < 14.5 / 15.0 && !isEmitter(g.id))
                        screenR = mirrorReflectance(g.smoothness, g.f0, g.albedo, cosSun) * onScreen;
                }
            }
        }
    }
    if (fallback > 0.0) screenR += mirrorVoxelReflectance(q, cosSun) * fallback;
    return screenR;
}

// Sun visibility at the floor point whose shadow clip position is sc. Opaque casters
// only (one hardware compare): the tint of stained glass is left out of the second beam.
vec3 mirrorSunlit(vec3 sc) {
    if (max(abs(sc.x), abs(sc.y)) >= 1.0) return vec3(0.0);
    vec3 coord = distortShadowClip(sc) * 0.5 + 0.5;
    return vec3(compareOpaque(vec3(coord.xy, coord.z - 1e-4)));
}

#endif
