// Sparks and ash of the deep Nether (NETHER_STYLE 1, NETHER_EMBERS). Both live in lattices
// fixed in the world that only drift (one particle at most per cell); the view ray walks
// the cells it crosses, so they stay put when the player walks, turns or jumps.
//  - Sparks rise from the lava: many over the lava ocean, few high up. They are short
//    streaks along their motion, flicker as they cool, and take the colour of the
//    biome's fire: orange, or cyan soul fire in the soul sand valley.
//  - Ash drifts down slowly, swaying: pale grey flakes in the basalt deltas only.
// Requires: uniforms, math, noise, color, dimension_fog (netherFogTint).
// The spark and flake lattices follow the embers of the classic style (composite_main).
#ifndef SOLSTICE_NETHER_PARTICLES
#define SOLSTICE_NETHER_PARTICLES

// Walk through a lattice of cells (cell units): next cell along the ray. Returns false
// once the ray leaves maxT.
bool latticeStep(inout vec3 cell, inout vec3 tMax, vec3 tDelta, vec3 stepSign, float maxT) {
    float tNext = min(tMax.x, min(tMax.y, tMax.z));
    if (tNext > maxT) return false;
    vec3 mask = vec3(tMax.x <= tNext ? 1.0 : 0.0, tMax.y <= tNext && tMax.x > tNext ? 1.0 : 0.0,
                     tMax.z <= tNext && tMax.x > tNext && tMax.y > tNext ? 1.0 : 0.0);
    cell += stepSign * mask;
    tMax += tDelta * mask;
    return true;
}

// color: scene radiance behind (before the haze); dist: distance to the scene; ambient:
// light the ash flakes get (dimension ambient). Returns the new radiance.
vec3 netherParticles(vec3 color, vec3 dir, float dist, vec3 ambient) {
    float t = frameTimeCounter;
    vec3 tint = netherFogTint();
    // Soul sand valley: blue-green haze. Basalt deltas: grey haze (low saturation).
    float soul = saturate((min(tint.g, tint.b) - tint.r) * 2.0);
    float grey = 1.0 - saturate((maxOf(tint) - minOf(tint)) * 2.5);
    vec3 sparkHot = mix(blackbody(2300.0), vec3(0.45, 1.1, 1.3), soul);
    vec3 sparkCool = mix(blackbody(1667.0) * vec3(1.0, 0.7, 0.5), vec3(0.15, 0.7, 1.0), soul);
    vec3 stepSign = vec3(dir.x < 0.0 ? -1.0 : 1.0, dir.y < 0.0 ? -1.0 : 1.0, dir.z < 0.0 ? -1.0 : 1.0);
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-5));

    // ---- Sparks: cells of 1.5 blocks rising at 0.6 block/s, within 20 blocks.
    vec3 sparks = vec3(0.0);
    {
        const float cs = 1.5;
        float rise = t * 0.6;
        vec3 o = (cameraPosition - vec3(0.0, rise, 0.0)) / cs;
        float maxT = min(dist, 20.0) / cs;
        vec3 cell = floor(o);
        vec3 tMax = (cell + max(stepSign, 0.0) - o) * stepSign * tDelta;
        for (int i = 0; i < 20; ++i) {
            vec3 h = hash33(uvec3(ivec3(cell) & 2047));
            // More sparks over the lava ocean (height of the cell above it).
            float y = (cell.y + 0.5) * cs + rise - 31.0;
            float density = mix(0.05, 0.22, exp(-max(y, 0.0) / 14.0));
            if (h.z < density) {
                vec3 sway = 0.12 * vec3(sin(t * 0.9 + h.x * 40.0), 0.0, cos(t * 0.7 + h.y * 40.0));
                vec3 toSpark = cell + 0.2 + 0.6 * vec3(h.y, h.x, fract(h.x * 13.7)) + sway - o;
                float along = dot(toSpark, dir);
                if (along > 0.4 / cs && along < maxT) {
                    // Distance to the ray, stretched vertically: a short streak along the
                    // rise (motion blur over a frame or two).
                    vec3 off = toSpark - dir * along;
                    off.y *= 0.3;
                    float r = max(0.01 / cs, 0.0022 * along);
                    float glow = exp(-dot(off, off) / (r * r));
                    // Each spark lives a few seconds: born hot, it reddens and fades.
                    float life = fract(t * (0.25 + 0.2 * h.x) + h.y);
                    float heat = (1.0 - life) * (0.6 + 0.4 * sin(t * (5.0 + 6.0 * h.x) + h.y * TAU));
                    float fade = smoothstep(0.3, 1.0, along) * (1.0 - smoothstep(13.0 / cs, 20.0 / cs, along));
                    sparks += mix(sparkCool, sparkHot, heat) * (glow * heat * fade);
                }
            }
            if (!latticeStep(cell, tMax, tDelta, stepSign, maxT)) break;
        }
    }
    color += sparks * 0.5;

    // ---- Ash: cells of 1 block falling at 0.25 block/s, within 12 blocks.
    // Only where the haze is grey (basalt deltas): elsewhere the loop is skipped (the
    // test is uniform, it costs nothing).
    float share = 0.3 * smoothstep(0.1, 0.25, grey);
    float cover = 0.0;
    if (share > 0.01) {
        vec3 o = cameraPosition - vec3(t * 0.1, -t * 0.25, t * 0.06);
        float maxT = min(dist, 12.0);
        vec3 cell = floor(o);
        vec3 tMax = (cell + max(stepSign, 0.0) - o) * stepSign * tDelta;
        for (int i = 0; i < 14; ++i) {
            vec3 h = hash33(uvec3(ivec3(cell) & 2047) + 4096u);
            if (h.z < share) {
                vec3 sway = 0.25 * vec3(sin(t * 0.8 + h.x * 30.0), 0.0, cos(t * 0.65 + h.y * 30.0));
                vec3 toFlake = cell + 0.2 + 0.6 * vec3(h.x, fract(h.y * 7.1), h.y) + sway - o;
                float along = dot(toFlake, dir);
                if (along > 0.5 && along < maxT) {
                    float d2 = max(dot(toFlake, toFlake) - along * along, 0.0);
                    // Flakes about 7 cm across, never under a pixel and a half.
                    float r = max(0.035, 0.0018 * along);
                    float a = exp(-d2 / (r * r)) * smoothstep(0.5, 1.5, along) * (1.0 - smoothstep(8.0, 12.0, along));
                    // A pixel-sized far flake covers less of it.
                    cover = max(cover, a * min(1.0, 0.035 / r));
                }
            }
            if (!latticeStep(cell, tMax, tDelta, stepSign, maxT)) break;
        }
    }
    // Pale grey ash lit by the ambient light of the dimension.
    return mix(color, ambient * 1.4, cover * 0.85);
}

#endif
