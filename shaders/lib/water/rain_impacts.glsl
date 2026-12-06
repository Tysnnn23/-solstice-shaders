// Where and when rain drops land (RAIN_STYLE 1), and the waves they raise.
// One impact field, fixed in the world and in time, shared by every program that shows
// the impacts: the ring waves on the water (gbuffers_water) and in the puddles (deferred,
// composite reflections), and the droplets thrown back up (composite). They therefore
// always agree: the droplets jump out of the centre of the rings.
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_RAIN_IMPACTS
#define SOLSTICE_RAIN_IMPACTS

// The ground is divided into cells; each cell receives one drop at most per "turn", at a
// new place each time. Two layers of cells on offset grids, so impacts never line up.
const float RAIN_CELL = 0.6;          // blocks
const int RAIN_IMPACT_LAYERS = 2;
const float RAIN_RING_LIFE = 1.1;     // seconds a ring stays visible

// How hard it rains on this spot: the amount option, thunderstorms, and the squalls that
// sweep by (the same noise as the falling streaks, so denser curtains land harder).
float rainImpactRate(vec2 worldXZ) {
    float squall = 0.7 + 0.6 * valueNoise2(worldXZ * 0.06 + frameTimeCounter * vec2(0.5, 0.3));
    return RAIN_AMOUNT * (1.0 + 0.45 * thunderStrength) * squall;
}

// Impact `back` turns ago (0 = the latest) in cell `c` of `layer`. Returns false when that
// turn had no drop. pos: world xz of the impact; age: seconds since it; size: diameter of
// the drop in millimetres (1.5 to 4).
bool rainImpact(ivec2 c, int layer, int back, float t, float rate, out vec2 pos, out float age, out float size) {
    ivec2 ci = c & 4095;
    vec3 h = hash33(uvec3(ci, 97 + layer));
    float period = 0.5 + 0.4 * h.z;
    float clock = t / period + h.x * 7.0;
    float turn = floor(clock) - float(back);
    age = (clock - turn) * period;
    vec3 k = hash33(uvec3(ci.x + int(turn) * 131, ci.y + int(turn) * 57, 29 + layer));
    // The drop lands in the central half of its cell: its rings never reach a cell that
    // the 2x2 lookup does not visit (see rainRingWaves).
    pos = (vec2(c) + 0.25 + 0.5 * k.xy + float(layer) * vec2(0.37, 0.61)) * RAIN_CELL;
    size = 1.5 + 2.5 * k.z * k.z;
    return fract(k.z * 13.7 + k.x * 3.1) < min(0.75 * rate, 0.95);
}

// Lower-left cell of the 2x2 block of cells around a point, for one layer.
ivec2 rainImpactBase(vec2 worldXZ, int layer) {
    return ivec2(floor(worldXZ / RAIN_CELL - float(layer) * vec2(0.37, 0.61) - 0.5));
}

// Ring waves of the drops on still water. A drop first punches a small crater (a few
// hundredths of a second), then a packet of two to four concentric ripples runs outwards
// at about a third of a block per second, widening and fading, up to about a block
// across. Overlapping impacts give the busy, glittering surface of a lake in the rain.
// p: world xz (blocks); footprint: size of a pixel on the surface (blocks).
// Returns xy = slope (dh/dx, dh/dz), z = slope variance of the ripples too fine for this
// pixel, to be turned into roughness (distant water gets rain-roughened, never flickers).
vec3 rainRingWaves(vec2 p, float t, float footprint, float strength, bool crater) {
    // Slope variance of the field once no ring can be resolved any more.
    const float farVar = 0.0035;
    if (strength <= 0.0) return vec3(0.0);
    if (footprint > 0.07) return vec3(0.0, 0.0, farVar * strength);
    float rate = rainImpactRate(p);
    vec2 slope = vec2(0.0);
    float lostVar = 0.0;
    for (int layer = 0; layer < RAIN_IMPACT_LAYERS; ++layer) {
        ivec2 base = rainImpactBase(p, layer);
        for (int i = 0; i < 4; ++i) {
            ivec2 c = base + ivec2(i & 1, i >> 1);
            // The previous drop of the cell may still be spreading its rings.
            for (int back = 0; back < 2; ++back) {
                vec2 pos;
                float age, size;
                if (!rainImpact(c, layer, back, t, rate, pos, age, size)) continue;
                if (age > RAIN_RING_LIFE) continue;
                vec2 dv = p - pos;
                float r = length(dv);
                vec2 radial = dv / max(r, 1e-4);
                float s = size / 3.0;
                // Ring packet: radius R, envelope width sigma, wavelength lambda.
                float R = 0.02 + 0.3 * age;
                float sigma = 0.015 + 0.035 * age;
                float lambda = 0.025 + 0.04 * age;
                float x = r - R;
                float env = exp(-x * x / (sigma * sigma));
                if (env > 1e-3) {
                    // Slope amplitude: fades with age, and as the ring spreads (energy over
                    // a longer circumference).
                    float amp = 1.2 * s * exp(-age / 0.5) * inversesqrt(1.0 + r / 0.04);
                    float phase = TAU * x / lambda;
                    // Height a*env*cos(phase) with a = amp*lambda/TAU, derived along r.
                    float dhdr = amp * env * (-(lambda / PI) * (x / (sigma * sigma)) * cos(phase) - sin(phase));
                    // A ring thinner than about two pixels cannot be drawn: it fades into
                    // roughness instead.
                    float vis = 1.0 - smoothstep(0.25 * lambda, 0.6 * lambda, footprint);
                    slope += radial * (dhdr * vis);
                    lostVar += (1.0 - vis * vis) * 0.5 * amp * amp * env;
                }
                if (crater && age < 0.07) {
                    // The crater: a steep dimple with a raised rim, gone in a few frames.
                    float rc = 0.012 + 0.004 * size;
                    float u = r / rc;
                    float life = 1.0 - age / 0.07;
                    float g = exp(-u * u);
                    // h = -a (1 - 1.5 u^2) exp(-u^2): dimple in the middle, rim around it.
                    float dhdr = 0.5 * s * life * u * (5.0 - 3.0 * u * u) * g;
                    float vis = 1.0 - smoothstep(0.5 * rc, 1.5 * rc, footprint);
                    slope += radial * (dhdr * vis);
                    lostVar += (1.0 - vis * vis) * 0.5 * (0.5 * s * life) * (0.5 * s * life) * g;
                }
            }
        }
    }
    // Hand over to the constant far-field roughness as the rings shrink below a pixel.
    float farBlend = smoothstep(0.045, 0.07, footprint);
    return vec3(slope * strength, mix(lostVar, farVar, farBlend) * strength);
}

#endif
