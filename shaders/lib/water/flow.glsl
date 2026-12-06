// Flowing and falling water (WATER_FLOW_STYLE 1), gbuffers_water.
// The game draws flowing water as blocks: sloped tops whose slope changes from block to
// block, and upright sheets where it falls or hangs over an edge. Lit with their own face
// normals, neighbouring blocks show as hard bright and dark planes. Here the surface is
// a liquid moving over that geometry:
// - tops keep none of the slope of their face (normal = up + ripples): the reflection is
//   the same on every block, only the ripples, streaks and foam move with the current;
// - streaks are soft noise stretched along the current and scrolled with it, faded out
//   once they get thinner than a pixel;
// - falling sheets are translucent, aerated water: a whitened veil with soft vertical
//   streaks running down, ripples that bend what is seen through them;
// - foam gathers where the water churns: steep slopes, and the rim around the foot of a
//   falling column (the only place where a water top rises above 0.889 of its block).
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_WATER_FLOW
#define SOLSTICE_WATER_FLOW

struct FlowSurface {
    vec3 normal;   // shading normal, world space
    float flow;    // 0 = still surface, 1 = flowing (composite: rough, churned reflection)
    float steep;   // tops: steepness of the flow (thin water layer); sheets: 1 = falling
                   // water, 0 = a glassy side (water over an edge, pool, aquarium wall)
    float foam;    // white water, 0..1
    float rough;   // GGX alpha of the unresolved ripples
};

// Streak pattern of the current: q.x across it, q.y along it (scrolled by the caller).
// Two octaves; `detail` fades the fine one out (sub-pixel). Mean 0.5.
float flowStreaks(vec2 q, float detail) {
    float a = valueNoise2(q);
    float b = valueNoise2(q * vec2(2.3, 2.1) + vec2(7.1, 3.7));
    return mix(a, a * 0.6 + b * 0.4, detail);
}

// wp: world position (camera-relative position plus the camera position wrapped to a few
// hundred blocks: the noise keeps its precision far from the origin); faceN: face normal (front facing); viewDist: distance to the eye;
// pixel: size of a pixel at unit distance (radians); falling: 1 for falling water (its own
// id in block.properties), 0 for sources and water running over the ground.
FlowSurface flowSurface(vec3 wp, vec3 faceN, vec3 viewDir, float viewDist, float pixel, float falling) {
    FlowSurface fs;
    fs.normal = faceN;
    fs.flow = 0.0;
    fs.steep = 0.0;
    fs.foam = 0.0;
    fs.rough = 0.0;
    float t = frameTimeCounter * WATER_WAVE_SPEED;
    // Size of a pixel on this face (blocks).
    float footprint = viewDist * pixel / max(abs(dot(viewDir, faceN)), 0.15);
    const float e = 0.03;  // finite difference step (blocks)

    if (abs(faceN.y) < 0.5) {
        // Falling sheet (or water hanging over an edge): streaks run straight down.
        vec3 across = normalize(vec3(-faceN.z, 0.0, faceN.x));
        float u = dot(wp, across);
        float detail = 1.0 - smoothstep(0.04, 0.12, footprint);
        float fade = 1.0 - smoothstep(0.12, 0.35, footprint);
        // Two layers falling at different speeds: the sheet never repeats.
        vec2 q1 = vec2(u * 3.2, (wp.y + t * 2.6) * 0.42);
        vec2 q2 = vec2(u * 1.3 + 5.3, (wp.y + t * 2.1) * 0.22);
        float s = flowStreaks(q1, detail);
        float su = flowStreaks(q1 + vec2(e * 3.2, 0.0), detail);
        float sy = flowStreaks(q1 + vec2(0.0, e * 0.42), detail);
        float clump = valueNoise2(q2);
        float streak = mix(0.5, s, fade);
        // Ripples across the sheet bend what is seen through it and break the reflection.
        float du = (su - s) / e * fade;
        float dy = (sy - s) / e * fade;
        // Only falling water is aerated. The side of water running over an edge, of a
        // pool or of an aquarium wall is a clear, glassy surface.
        float fall = falling;
        fs.normal = normalize(faceN - across * du * mix(0.03, 0.05, fall) - vec3(0.0, dy * 0.08, 0.0));
        fs.flow = 1.0;
        fs.steep = fall;
        // Falling water is aerated: a whitened veil, denser in the streaks and the passing
        // clumps. Over an edge it is still a glassy lip with a few white threads.
        float aer = smoothstep(0.4, 0.85, streak * 0.7 + clump * 0.3);
        aer = mix(0.02 + 0.14 * aer, 0.22 + 0.5 * aer, fall);
        fs.foam = saturate(aer * WATER_FLOW_FOAM);
        fs.rough = mix(0.1, 0.25, fall);
        return fs;
    }

    // Sloped top (seen from below too: work with the upward face normal), downhill
    // direction and slope of the face.
    float up = faceN.y < 0.0 ? -1.0 : 1.0;
    vec3 g = faceN * up;
    vec2 sl = g.xz / max(g.y, 0.05);
    float slope = length(sl);
    // Vanilla flowing water drops at least ~1/36 of a block over a block; still water is
    // flat (sources next to flowing water lean by about 0.01).
    fs.flow = smoothstep(0.025, 0.07, slope);
    if (fs.flow <= 0.0) return fs;
    vec2 down = sl / slope;
    vec2 side = vec2(-down.y, down.x);
    fs.steep = smoothstep(0.15, 0.9, slope);
    float speed = 1.3 + 1.7 * min(slope, 1.0);
    float along = dot(wp.xz, down) - t * speed;
    float acr = dot(wp.xz, side);
    float detail = 1.0 - smoothstep(0.05, 0.15, footprint);
    float fade = 1.0 - smoothstep(0.15, 0.45, footprint);
    vec2 q = vec2(acr * 2.2, along * 0.75);
    float s = flowStreaks(q, detail);
    float sa = flowStreaks(q + vec2(e * 2.2, 0.0), detail);
    float sd = flowStreaks(q + vec2(0.0, e * 0.75), detail);
    // Height field of the ripples: gentle where the water slides, rougher down the steeper
    // runs. Its gradient, in world xz, tilts an upright normal.
    float amp = (0.035 + 0.05 * fs.steep) * fade;
    vec2 grad = (side * (sa - s) + down * (sd - s)) / e * amp;
    fs.normal = normalize(vec3(-grad.x, 1.0, -grad.y)) * up;
    // Foam: patches carried by the current where it churns, and a rim around the foot of
    // a falling column (corners raised to the full block height next to falling water).
    float local = wp.y - floor(wp.y - 0.001);
    float impact = smoothstep(0.9, 1.0, local);
    vec2 qf = vec2(acr * 1.6 + 11.0, (dot(wp.xz, down) - t * speed * 0.8) * 1.1);
    float blot = flowStreaks(qf, detail);
    float churn = 0.05 + 0.35 * fs.steep + 0.5 * impact;
    fs.foam = saturate(churn * smoothstep(0.3, 0.85, blot) * WATER_FLOW_FOAM) * fs.flow;
    fs.rough = 0.05 + 0.12 * fs.steep;
    return fs;
}

#endif
