// Ray tracing through the voxel volume of the colored lights (lib/lighting/voxel.glsl).
// Shared by the path tracer (deferred_pt.glsl) and the ray-traced reflections
// (composite_main.glsl).
//  - traceVoxels: exact grid walk (Amanatides & Woo 1987), one block per step.
//  - voxelSurface: color of the face that was hit. With RT_REFLECTIONS the shadow pass
//    also stores, for each block and face direction, where its texture lies in the block
//    atlas, so reflections show the real block textures; otherwise the block's average color.
//  - shadeVoxelHit: light reflected (and emitted) by that face: sun or moon through the
//    shadow map, block light of the floodfill, sky.
// Requires: settings, uniforms, math, color, noise, materials, atmosphere,
// lighting.glsl, flood.glsl; shadows.glsl when USE_SHADOWS; globals lightDir, lightColor.
// Define VOXEL_RT_TEXTURED before including it to get the textured hits (composite).
#ifndef SOLSTICE_VOXEL_RT
#define SOLSTICE_VOXEL_RT

#if defined USE_FLOOD
#define USE_VOXEL_RT
#include "/lib/lighting/emitters.glsl"
#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif
// Textured hits: only where the program asks for them (VOXEL_RT_TEXTURED) and the
// block atlas is bound (texture.composite.blockAtlas in shaders.properties).
#if defined VOXEL_RT_TEXTURED && defined RT_REFLECTIONS
#define USE_VOXEL_TEX
uniform usampler3D voxelTexSampler;
uniform sampler2D blockAtlas;
#endif

struct VoxelHit {
    bool hit;
    bool exited;   // left the volume (rather than running out of steps)
    ivec3 cell;
    vec3 normal;   // face normal (axis aligned)
    float t;       // distance along the ray, in blocks
    uint voxel;
};

// Share of the light rays that go through a closed door or trapdoor with openings
// (DOOR_LIGHT): about the open share of their textures (12 to 28 %), and about what the
// floodfill keeps of the light behind them (DOOR_LIGHT_LOSS levels, the first one
// absorbed by the slack of BLOCKLIGHT_OCCLUSION, about x0.7 each further level).
#define DOOR_RAY_PASS exp2(-0.5 * float(DOOR_LIGHT_LOSS - 1))

// leafMode: 0 = leaves let rays through, 1 = stop one ray in two (soft canopy),
// 2 = always stop (seen in a mirror).
// doorPass: share of the rays that go through a closed door or trapdoor with openings
// (0 = they stop every ray, as seen in a mirror; only with DOOR_LIGHT).
VoxelHit traceVoxels(vec3 origin, vec3 dir, int maxSteps, int leafMode, float noise, float doorPass) {
    VoxelHit h = VoxelHit(false, false, ivec3(0), vec3(0.0), 0.0, 0u);
    vec3 sd = vec3(dir.x >= 0.0 ? 1.0 : -1.0, dir.y >= 0.0 ? 1.0 : -1.0, dir.z >= 0.0 ? 1.0 : -1.0);
    vec3 d = sd * max(abs(dir), vec3(1e-5));
    ivec3 cell = ivec3(floor(origin));
    vec3 tDelta = 1.0 / abs(d);
    vec3 tMax = (vec3(cell) + max(sd, 0.0) - origin) / d;
    ivec3 stepI = ivec3(sd);
    for (int i = 0; i < maxSteps; ++i) {
        vec3 axis;
        if (tMax.x < tMax.y && tMax.x < tMax.z) axis = vec3(1.0, 0.0, 0.0);
        else if (tMax.y < tMax.z)               axis = vec3(0.0, 1.0, 0.0);
        else                                    axis = vec3(0.0, 0.0, 1.0);
        h.t = dot(tMax, axis);
        cell += ivec3(axis) * stepI;
        tMax += axis * tDelta;
        if (!insideVoxelVolume(cell)) { h.exited = true; return h; }
        uint v = texelFetch(voxelSampler, cell, 0).r;
        if (v == 0u) continue;
        bool stop = voxelBlocksRays(v);
        if (!stop && int(v & 255u) == MAT_LEAVES) {
            stop = leafMode == 2 || (leafMode == 1 && fract(noise + float(i) * 0.618034) < 0.5);
        }
#ifdef DOOR_LIGHT
        if (stop && doorPass > 0.0 && voxelHasOpenings(v)) {
            stop = fract(noise + float(i) * 0.618034 + 0.5) >= doorPass;
        }
#endif
        if (stop) {
            h.hit = true;
            h.cell = cell;
            h.normal = -axis * sd;
            h.voxel = v;
            return h;
        }
    }
    return h;
}

vec3 voxelAverageAlbedo(uint v) {
    vec3 albedo = srgbToLinear(voxelColor(v));
    // Unknown color (written by an entity light): a neutral grey.
    if (maxOf(albedo) < 1e-3) albedo = vec3(0.25);
    return min(albedo, vec3(0.9));
}

#ifdef USE_VOXEL_TEX
// Atlas texture of the face hit, at a mip level matching its footprint on screen.
// Returns rgb = linear albedo, a = 1 if the texture could be used.
vec4 voxelTexture(VoxelHit h, vec3 hitVoxelPos, float footprint) {
    uint s = texelFetch(voxelTexSampler, voxelFaceSlot(h.cell, h.normal), 0).r;
    // That face was not stored (hidden face culled by Sodium, or a cut-out quad): the
    // other faces of the block, sides first.
    if (s == 0u) s = texelFetch(voxelTexSampler, ivec3(h.cell.x * 4 + (abs(h.normal.x) > 0.5 ? 3 : 0), h.cell.yz), 0).r;
    if (s == 0u) s = texelFetch(voxelTexSampler, ivec3(h.cell.x * 4 + 1, h.cell.yz), 0).r;
    ivec2 atlasPx = textureSize(blockAtlas, 0);
    if (s == 0u || atlasPx.x < 64) return vec4(0.0);
    vec2 mid = vec2(s & 8191u, (s >> 13u) & 8191u) * 2.0;
    float spritePx = exp2(float((s >> 26u) & 15u));
    bool tinted = ((s >> 30u) & 1u) != 0u;
    // Position on the face, Minecraft orientation (v grows downwards on the sides).
    vec3 f = fract(hitVoxelPos);
    vec2 fuv;
    if (h.normal.y > 0.5)        fuv = vec2(f.x, f.z);
    else if (h.normal.y < -0.5)  fuv = vec2(f.x, 1.0 - f.z);
    else if (h.normal.x > 0.5)   fuv = vec2(1.0 - f.z, 1.0 - f.y);
    else if (h.normal.x < -0.5)  fuv = vec2(f.z, 1.0 - f.y);
    else if (h.normal.z > 0.5)   fuv = vec2(f.x, 1.0 - f.y);
    else                         fuv = vec2(1.0 - f.x, 1.0 - f.y);
    vec2 texel = mid + (fuv - 0.5) * spritePx;
    // Stay inside the sprite when filtering.
    texel = clamp(texel, mid - spritePx * 0.5 + 0.5, mid + spritePx * 0.5 - 0.5);
    float lod = clamp(log2(max(footprint * spritePx, 1.0)), 0.0, 4.0);
    vec4 c = textureLod(blockAtlas, texel / vec2(atlasPx), lod);
    vec3 albedo = srgbToLinear(c.rgb);
    if (tinted) {
        // Biome tint: recovered from the average color of the block when it is the tinted
        // face that was stored, otherwise a temperate green.
        vec3 avg = srgbToLinear(voxelColor(h.voxel));
        vec3 texAvg = srgbToLinear(textureLod(blockAtlas, mid / vec2(atlasPx), 4.0).rgb);
        vec3 ratio = avg / max(texAvg, vec3(0.02));
        bool usable = avg.g > avg.r * 1.05 && maxOf(ratio) < 1.6 && minOf(ratio) > 0.05;
        albedo *= usable ? ratio : vec3(0.32, 0.55, 0.12) / 0.55;
    }
    // Leaves and other cut-out faces: the holes show the dark inside of the canopy.
    albedo *= mix(0.25, 1.0, c.a);
    return vec4(min(albedo, vec3(0.95)), 1.0);
}
#endif

// Color of the face hit. footprint = blocks covered by one screen pixel at the hit
// (0 = no texture wanted).
vec3 voxelSurface(VoxelHit h, vec3 hitVoxelPos, float footprint) {
#ifdef USE_VOXEL_TEX
    if (footprint > 0.0) {
        vec4 t = voxelTexture(h, hitVoxelPos, footprint);
        if (t.a > 0.0) return t.rgb;
    }
#endif
    return voxelAverageAlbedo(h.voxel);
}

// Irradiance (divided by pi) reaching the face hit. skyAccess: how open to the sky the
// place the ray started from is (the hit face's own skylight is unknown).
vec3 voxelHitIrradiance(VoxelHit h, vec3 hitPlayer, float skyAccess) {
    vec3 irradiance = vec3(0.0);
#ifdef USE_SHADOWS
    float NoL = dot(h.normal, lightDir);
    bool leaves = int(h.voxel & 255u) == MAT_LEAVES;
    // Leaves also glow from behind: light goes through a canopy.
    float facing = leaves ? abs(NoL) * (NoL > 0.0 ? 1.0 : 0.45) : NoL;
    if (facing > 0.0 && maxOf(lightColor) > 1e-5) {
        irradiance += lightColor * facing * shadowSimple(hitPlayer + h.normal * (NoL > 0.0 ? 0.15 : -0.6));
    }
#endif
    irradiance += skyIrradiance(h.normal) * skyAccess * 0.4;
    // Block light in front of the face that was hit.
    vec4 f = sampleFlood(vec3(h.cell) + h.normal + 0.5);
    float level = maxOf(f.rgb);
#ifdef USE_DIR_FLOOD
    // Only the light that moves into that face (BLOCKLIGHT_OCCLUSION).
    if (level > 0.03) level = occludedVoxelLight(level, h.cell + ivec3(h.normal), h.normal);
#endif
    if (level > 0.03) irradiance += f.rgb / max(luminance(f.rgb), 1e-4) * blocklightFalloff(level) * BLOCKLIGHT_INTENSITY;
    irradiance += minimumLight();
    return irradiance;
}

// Light emitted by the block hit (lamps, lava... seen in a reflection).
vec3 voxelEmission(VoxelHit h, vec3 albedo) {
    int emission = int((h.voxel >> 8u) & 15u);
    if (emission == 0) return vec3(0.0);
    int id = int(h.voxel & 255u);
    vec3 tint = isEmitter(id) ? emitterLight(id).rgb : vec3(1.0);
    return (albedo * 0.6 + 0.4 * tint * luminance(albedo)) * (float(emission) / 15.0) * EMISSION_STRENGTH * 0.7;
}

// Voxel position of a hit -> player space.
vec3 voxelToPlayer(vec3 voxelPos) {
    return voxelPos - fract(cameraPosition) - vec3(VOXEL_SIZE / 2);
}
#endif

#endif
