// Shadows of the block light, light variant (BLOCKLIGHT_SHADOWS): torches, lanterns and
// lamps cast soft shadows without path tracing. RT_BLOCKLIGHT (deferred_pt.glsl) takes over
// when path tracing runs.
//
// Trace (deferred1, half resolution, BLOCK_SHADOWS_TRACE): the shadow pass lists the
// emitting blocks in light bins (lib/lighting/voxel.glsl). Up to 4 of the lights in the
// 27 bins around the point are weighed, one is drawn with a probability proportional to
// the light it would bring (resampled importance sampling) and one ray walks the voxel
// volume towards a random point of it:
//  - a torch or a lantern is a small flame, a lamp block (glowstone, sea lantern...) a
//    wide source: the shadows are sharp at the foot of a pillar and widen with the
//    distance to it (contact hardening comes from the size of the source);
//  - opaque and partial blocks stop the ray, closed doors with openings let a share of
//    the rays through (DOOR_LIGHT, same rule as RT_BLOCKLIGHT), leaves one in two, glass
//    and ice tint it (the shadow pass stores the light they let through);
//  - only the lights the face really gets light from are weighed. Vanilla light spreads by
//    Manhattan distance: a light that should bring several levels more than the face holds
//    is held back by walls on every path, and the floodfill (or BLOCKLIGHT_OCCLUSION)
//    already darkened the face for it. Without that test a torch on the other side of a
//    wall would darken the floor of a lit room near the wall.
// The result is averaged over frames with the history of the pass (reprojected with it),
// colortex12: rgb = light let through x share of frames with a light in reach, a = that
// share.
//
// Filter (deferred lighting, BLOCK_SHADOWS_FILTER): 3x3 depth- and normal-aware filter of
// the half-resolution result. The shadowed light keeps 1 - BLOCKLIGHT_SHADOW_STRENGTH of
// its level: without path tracing nothing else brings back the light bounced by the room.
// Areas lit only around a corner (vanilla light wraps around, real light bounces) get
// the same floor, so a wall reads as one surface with a soft shadow edge.
//
// Requires: settings, uniforms, math, color, noise, materials, flood.glsl (voxel volume),
// lighting.glsl; the trace also voxel_rt.glsl (DOOR_RAY_PASS) and `lightBinSampler`.
#ifndef SOLSTICE_BLOCK_SHADOWS
#define SOLSTICE_BLOCK_SHADOWS

#if defined BLOCK_SHADOWS_LITE && defined USE_FLOOD

// Frames of history: a torch placed or broken shows in about a quarter of a second.
const float BLOCK_SHADOW_HISTORY = 16.0;

#ifndef VOXEL_SAMPLER_DECLARED
#define VOXEL_SAMPLER_DECLARED
uniform usampler3D voxelSampler;
#endif

#ifdef BLOCK_SHADOWS_TRACE
// Lights weighed per texel and frame, longest ray (blocks crossed).
#define BLOCK_SHADOW_CANDIDATES 4
#define BLOCK_SHADOW_STEPS 24

// Light let through by a glass or ice block (stored as sqrt by the shadow pass).
vec3 glassTransmit(uint v) {
    vec3 t = voxelColor(v);
    return t * t;
}

// Grid walk (Amanatides & Woo 1987) from origin towards a point of the light block
// lightCell, at most `steps` blocks. Returns the light let through (0 = blocked).
vec3 lightRayTransmit(vec3 origin, vec3 dir, ivec3 lightCell, int steps, float noise, float doorPass) {
    vec3 sd = vec3(dir.x >= 0.0 ? 1.0 : -1.0, dir.y >= 0.0 ? 1.0 : -1.0, dir.z >= 0.0 ? 1.0 : -1.0);
    vec3 d = sd * max(abs(dir), vec3(1e-5));
    ivec3 cell = ivec3(floor(origin));
    vec3 tDelta = 1.0 / abs(d);
    vec3 tMax = (vec3(cell) + max(sd, 0.0) - origin) / d;
    ivec3 stepI = ivec3(sd);
    vec3 transmit = vec3(1.0);
    for (int i = 0; i < BLOCK_SHADOW_STEPS; ++i) {
        if (i >= steps) break;
        ivec3 axis;
        if (tMax.x < tMax.y && tMax.x < tMax.z) axis = ivec3(1, 0, 0);
        else if (tMax.y < tMax.z)               axis = ivec3(0, 1, 0);
        else                                    axis = ivec3(0, 0, 1);
        cell += axis * stepI;
        tMax += vec3(axis) * tDelta;
        if (cell == lightCell || !insideVoxelVolume(cell)) break;
        uint v = texelFetch(voxelSampler, cell, 0).r;
        if (v == 0u) continue;
        float r = fract(noise + float(i) * 0.618034);
        if (voxelBlocksRays(v)) {
#ifdef DOOR_LIGHT
            if (doorPass > 0.0 && voxelHasOpenings(v) && fract(r + 0.5) < doorPass) continue;
#endif
            return vec3(0.0);
        }
        int id = int(v & 255u);
        if (id == MAT_LEAVES) {
            if (r < 0.5) return vec3(0.0);
        } else if (voxelIsGlass(id)) {
            transmit *= glassTransmit(v);
        }
    }
    return transmit;
}

// One shadow sample at voxel position vp (on the surface). faceLevel = block light level
// (0-15) of the face, after BLOCKLIGHT_OCCLUSION. Returns rgb = light let through by the
// ray, a = 1 when a light was in reach (vec4(0) = no information this frame).
vec4 blockShadowSample(vec3 vp, vec3 flatNormal, vec3 normal, float faceLevel, uint seed) {
    if (!insideVoxelVolume(ivec3(floor(vp)))) return vec4(0.0);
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
    if (total == 0) return vec4(0.0);
    // The block in front of the face: its vanilla light level is the one of the face.
    ivec3 front = ivec3(floor(vp + flatNormal * 0.5));
    int candidates = min(total, BLOCK_SHADOW_CANDIDATES);
    float wSum = 0.0;
    bool provider = false;
    vec3 chosen = vec3(0.0);
    ivec3 chosenCell = ivec3(0);
    for (int k = 0; k < candidates; ++k) {
        // Every light once when there are few of them, else random ones.
        int idx = total <= BLOCK_SHADOW_CANDIDATES ? k : int(hash11(seed + uint(k) * 7919u) * float(total)) % total;
        int bin = 0;
        for (int i = 0; i < 27; ++i) {
            if (idx < counts[i]) { bin = i; break; }
            idx -= counts[i];
        }
        ivec3 c = cell + ivec3(bin % 3, (bin / 3) % 3, bin / 9) - 1;
        uint lightData = texelFetch(lightBinSampler, ivec3(c.x * LIGHT_BIN_STRIDE + 1 + idx, c.y, c.z), 0).r;
        ivec3 lc = lightPosition(lightData);
        int emitted = lightLevel(lightData);
        vec3 toLight = vec3(lc) + 0.5 - vp;
        float d = length(toLight);
        float level = float(emitted) - d;
        if (level <= 0.0) continue;
        // Level this light gives the face by the shortest (Manhattan) path, against the
        // level the face holds: far more = held back by walls, already shaded.
        ivec3 dm = abs(lc - front);
        float pathLevel = float(emitted - (dm.x + dm.y + dm.z));
        if (pathLevel <= 0.0) continue;
        float provides = 1.0 - smoothstep(1.5, 3.5, pathLevel - faceLevel);
        if (provides <= 0.0) continue;
        provider = true;
        float facing = saturate(dot(normal, toLight / max(d, 1e-3)) * 0.8 + 0.2) * step(-0.3, dot(flatNormal, toLight));
        float w = blocklightFalloff(level / 15.0) * facing * provides;
        if (w <= 0.0) continue;
        wSum += w;
        if (hash11(seed * 31u + uint(k) * 104729u + 17u) * wSum < w) { chosen = vec3(lc) + 0.5; chosenCell = lc; }
    }
    // The lights the face gets its light from all lie behind it (the far side of a
    // pillar): in shadow. With more lights than candidates the subset may have missed one
    // in front: no information this frame.
    if (wSum <= 0.0) return (provider && total <= BLOCK_SHADOW_CANDIDATES) ? vec4(0.0, 0.0, 0.0, 1.0) : vec4(0.0);

    vec3 origin = vp + flatNormal * 0.06;
    vec3 jitter = hash33(uvec3(seed, seed * 3u + 1u, 77u)) - 0.5;
    vec3 target;
    if ((texelFetch(voxelSampler, chosenCell, 0).r & VOXEL_SOLID_BIT) != 0u) {
        // Lamp block (glowstone, sea lantern, redstone lamp...): it shines from its whole
        // faces, a point of the half turned to the receiver.
        vec3 side = vec3(greaterThanEqual(origin, chosen)) * 2.0 - 1.0;
        target = chosen + abs(jitter) * side * 0.9;
    } else {
        // Torch, lantern, candle, fire: a small flame a little above the block center.
        target = chosen + vec3(0.0, 0.1, 0.0) + jitter * 0.3;
    }
    ivec3 delta = abs(chosenCell - ivec3(floor(origin)));
    int steps = delta.x + delta.y + delta.z;
    if (steps <= 1) return vec4(1.0);
#ifdef USE_DIR_FLOOD
    // The floodfill already took its share of the light crossing a door with openings
    // (BLOCKLIGHT_OCCLUSION): the rays go through, or it would be counted twice.
    const float doorPass = 1.0;
#else
    const float doorPass = DOOR_RAY_PASS;
#endif
    vec3 transmit = lightRayTransmit(origin, normalize(target - origin), chosenCell, steps, hash11(seed + 911u), doorPass);
    return vec4(transmit, 1.0);
}
#endif

#ifdef BLOCK_SHADOWS_FILTER
#if !defined USE_PATH_TRACING && !defined USE_SUN_BOUNCE
uniform sampler2D colortex11;
#endif
uniform sampler2D colortex12;

// Factor (tinted, 1 = fully lit) applied to the block light of this pixel.
vec3 sampleBlockShadowLite(vec2 fragCoord, float dist, vec3 flatNormal, vec3 playerPos) {
    // Near the border of the volume the lights are no longer all listed: fade out.
    vec3 vp = playerToVoxel(playerPos);
    float edge = saturate(minOf(min(vp, vec3(VOXEL_SIZE) - vp)) / 8.0 - 0.2);
    if (edge <= 0.0) return vec3(1.0);
    ivec2 base = ivec2(fragCoord * 0.5);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    vec4 sum = vec4(0.0);
    float wsum = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            ivec2 q = clamp(base + ivec2(x, y), ivec2(0), maxPx);
            vec4 d = texelFetch(colortex11, q, 0);
            float wd = exp(-abs(d.r - dist) / (0.03 * dist + 0.05) * 2.0);
            float wn = pow(saturate(dot(decodeNormal(d.gb), flatNormal)), 8.0);
            float w = wd * wn * ((x == 0 && y == 0) ? 1.0 : 0.6);
            sum += texelFetch(colortex12, q, 0) * w;
            wsum += w;
        }
    }
    // No light in reach around (or no history yet): the block light stays as it is.
    if (wsum < 1e-4 || sum.a < 0.01 * wsum) return vec3(1.0);
    vec3 visible = saturate(sum.rgb / sum.a);
    float trust = saturate(sum.a / wsum * 3.0);
    return mix(vec3(1.0), visible, trust * edge * BLOCKLIGHT_SHADOW_STRENGTH);
}
#endif

#endif

#endif
