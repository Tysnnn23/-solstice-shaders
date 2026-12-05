// Procedural water surface: waves, rain ripples and caustics.
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_WAVES
#define SOLSTICE_WAVES

// World-space wave amplitude (blocks) at WATER_WAVE_HEIGHT = 1.
const float WAVE_AMPLITUDE = 0.22;
// Typical height of a crest above the next trough (blocks) at WATER_WAVE_HEIGHT = 1,
// calm weather (1st to 99th percentile of the height field).
#if WATER_WAVE_STYLE == 1
const float WAVE_CREST_HEIGHT = 0.05;
#else
const float WAVE_CREST_HEIGHT = 0.15;
#endif

float waveTime() { return frameTimeCounter * WATER_WAVE_SPEED; }

// Wind raises the sea: higher waves under rain, much higher in a thunderstorm.
float waveWeather() {
#ifdef WATER_STORM_WAVES
    return 1.0 + 0.5 * rainStrength + 0.9 * thunderStrength;
#else
    return 1.0;
#endif
}

// Variance of the slope of one octave of unit amplitude and unit frequency (profile below).
const float WAVE_SLOPE_VAR = 0.108;

// Wave directions: a fan of +-77 degrees around the wind, in a low-discrepancy order
// (never a regular rosette, which would draw a lattice on the water).
const vec2 WAVE_DIRS[8] = vec2[8](
    vec2(0.7527, 0.6584), vec2(0.9515, -0.3075), vec2(0.2131, 0.9770), vec2(0.9477, 0.3191),
    vec2(0.7606, -0.6492), vec2(0.5718, 0.8204), vec2(0.9976, -0.0691), vec2(-0.0287, 0.9996));

// Slow noise fields that shift the phase of every octave, so crests bend and never line
// up into parallel stripes. xy = large scale (long waves), zw = small scale (ripples).
vec4 waveWarp(vec2 p) {
    return vec4(valueNoise2(p * 0.043 + 3.1), valueNoise2(p * 0.043 + 19.7),
                valueNoise2(p * 0.19 + 7.3), valueNoise2(p * 0.19 + 41.1)) - 0.5;
}

// Wind-driven waves. Each octave is a plane wave with a peaked crest, exp(sin x - 1):
// smooth everywhere, so a mirror-like glint never breaks into flat facets. Every sample
// point is pushed along the previous slope (choppy look) and speeds follow deep-water
// dispersion (~ sqrt(frequency)).
// Octaves shorter than `minWavelength` (blocks) are filtered out and their slope variance
// is returned in `lostVar`, to be turned into roughness: far water gets a wide soft glint
// instead of aliasing.
// Returns vec3(height in [0, 1], d height / dx, d height / dz) per block.
vec3 waterWaves(vec2 p, float t, int octaves, float minWavelength, vec4 warp, out float lostVar) {
    float amp = 1.0, freq = 0.42, speed = 1.1;
    vec3 sum = vec3(0.0);
    float total = 0.0;
    lostVar = 0.0;
    for (int i = 0; i < octaves; ++i) {
        vec2 d = WAVE_DIRS[i];
        float octaveVar = amp * amp * freq * freq * WAVE_SLOPE_VAR;
        float vis = smoothstep(minWavelength, 2.0 * minWavelength, TAU / freq);
        if (vis > 0.0) {
            float shift = i < 3 ? dot(warp.xy, d.yx) * (5.0 + 2.0 * float(i)) : dot(warp.zw, d.yx) * (4.0 + float(i));
            float x = dot(d, p) * freq + t * speed + shift;
            float w = exp(sin(x) - 1.0);
            float dw = w * cos(x);
            sum += amp * vis * vec3(w, d * (dw * freq));
            p += d * (dw * amp * vis * 0.14 / freq);
        }
        lostVar += (1.0 - vis * vis) * octaveVar;
        total += amp;
        amp *= 0.68;
        freq *= 1.38;
        speed *= 1.175;
    }
    lostVar /= total * total;
    return sum / total;
}

#if WATER_WAVE_STYLE == 1
// ---------------------------------------------------------------- Natural sea state
// A few long swells (4.5 to 1.3 blocks) running with the wind, carrying a dense field of
// short choppy ripples (1 to 0.11 block) that run in all directions. The ripples are
// stronger in drifting patches (gusts, "cat's paws") and calmer in between, so the
// water never shows one regular pattern.
// Every wave vector lies on the lattice of a 240-block tile: the surface repeats exactly
// every 240 blocks, which lets the position be wrapped into the tile (precise sines far
// from the world origin, no seam). 240 divides 30000, the step by which Iris shifts the
// camera position, so such a shift never makes the waves jump.
const float WAVE_TILE = 240.0;
const int NATURAL_WAVES = 16;
const ivec2 NATURAL_K[NATURAL_WAVES] = ivec2[NATURAL_WAVES](
    ivec2(53, 3), ivec2(47, 50), ivec2(82, 30), ivec2(111, -13), ivec2(115, 85), ivec2(181, 31),
    ivec2(-17, -235), ivec2(202, 224), ivec2(297, -247), ivec2(-106, 483), ivec2(613, 158),
    ivec2(232, -777), ivec2(376, 968), ivec2(1257, -435), ivec2(-930, 1428), ivec2(1782, 1258));
const float NATURAL_PHASE[NATURAL_WAVES] = float[NATURAL_WAVES](
    0.808, 3.137, 3.779, 0.180, 0.929, 5.832, 0.442, 0.815, 5.959, 3.907, 2.318, 3.213, 4.165, 1.730, 0.867, 4.951);
// Slope of each wave (amplitude x wave number) before normalization: a little less for
// the longest swell and the finest ripples, most in the 0.2-0.6 block chop.
const float NATURAL_SLOPE[NATURAL_WAVES] = float[NATURAL_WAVES](
    0.8, 0.9, 1.0, 1.0, 1.0, 1.0, 1.0, 1.05, 1.1, 1.15, 1.15, 1.1, 1.0, 0.9, 0.75, 0.6);
// RMS slope of the whole surface at WATER_WAVE_HEIGHT = 1.
const float NATURAL_RMS_SLOPE = 0.045;

// Value noise that tiles over `cells` cells (q in cells).
float tiledNoise(vec2 q, int cells) {
    vec2 i = floor(q);
    vec2 f = q - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    ivec2 c0 = ivec2(mod(i, float(cells)));
    ivec2 c1 = (c0 + 1) % cells;
    float a = hash12(uvec2(c0));
    float b = hash12(uvec2(c1.x, c0.y));
    float d = hash12(uvec2(c0.x, c1.y));
    float e = hash12(uvec2(c1));
    return mix(mix(a, b, u.x), mix(d, e, u.x), u.y);
}

// Returns vec3(height, d height / dx, d height / dz) (blocks, slopes). Waves shorter
// than `minWavelength` are filtered out and their slope variance returned in `lostVar`.
// `count` waves are used out of the 16 (fewer on small presets: spread over the whole
// spectrum, denser among the long swells so that the few waves left at a distance never
// line up, each one stronger so the surface keeps its roughness).
vec3 waterWavesNatural(vec2 worldXZ, float t, int count, float minWavelength, out float lostVar) {
    vec2 p = mod(worldXZ, WAVE_TILE);
    vec2 q = p / WAVE_TILE;
    // Gusts drift with the wind; the phase warp bends the crests.
    vec2 drift = vec2(0.012, 0.004) * t;
    float gust = 0.6 * tiledNoise(q * 12.0 + drift * 12.0, 12) + 0.4 * tiledNoise(q * 40.0 + drift * 40.0 + 7.3, 40);
    gust = 0.25 + 1.5 * smoothstep(0.3, 0.8, gust);
    vec2 warp = vec2(tiledNoise(q * 16.0 + 3.1, 16), tiledNoise(q * 48.0 + 11.7, 48)) - 0.5;

    float norm = NATURAL_RMS_SLOPE * sqrt(float(NATURAL_WAVES) / float(count)) / sqrt(WAVE_SLOPE_VAR * 15.35);
    vec3 sum = vec3(0.0);
    lostVar = 0.0;
    int i = -1;
    for (int j = 0; j < count; ++j) {
        float f = float(j) / float(max(count - 1, 1));
        i = max(int(pow(f, 1.25) * float(NATURAL_WAVES - 1) + 0.5), i + 1);
        vec2 kv = vec2(NATURAL_K[i]) * (TAU / WAVE_TILE);
        float k = length(kv);
        vec2 d = kv / k;
        float wavelength = TAU / k;
        bool ripple = wavelength < 1.2;
        float slope = NATURAL_SLOPE[i] * norm * (ripple ? gust : 1.0);
        float amp = slope / k;
        float vis = smoothstep(minWavelength, 2.0 * minWavelength, wavelength);
        if (vis > 0.0) {
            // Deep-water dispersion, slowed down a little (a lake, not a stormy sea).
            float omega = sqrt(9.8 * k) * 0.55;
            float x = dot(kv, p) + omega * t + NATURAL_PHASE[i] + (ripple ? warp.y * 4.0 : warp.x * 2.5);
            float w = exp(sin(x) - 1.0);
            float dw = w * cos(x);
            sum += vis * vec3(amp * w, d * (dw * slope));
            // Choppy: the next waves are sampled pushed along this one's slope.
            p += d * (dw * amp * vis * 0.6);
        }
        lostVar += (1.0 - vis * vis) * slope * slope * WAVE_SLOPE_VAR;
    }
    return sum;
}
#endif

#if RAIN_STYLE == 1
#include "/lib/water/rain_impacts.glsl"
#endif

// Expanding rings of rain drops (RAIN_STYLE 0). p in blocks; returns the slope (d/dx, d/dz).
vec2 rainRipples(vec2 p, float t) {
    p *= 2.2;
    vec2 cell = floor(p);
    vec2 slope = vec2(0.0);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 c = cell + vec2(x, y);
            vec3 h = hash33(uvec3(ivec3(int(c.x), int(c.y), 17)));
            float phase = fract(t * (0.9 + 0.3 * h.z) + h.z);
            vec2 dv = p - (c + h.xy);
            float r = length(dv);
            float ring = r - phase * 0.9;
            float env = exp(-ring * ring * 60.0) * (1.0 - phase) * (1.0 - phase);
            slope += dv / max(r, 1e-3) * cos(ring * 40.0) * env;
        }
    }
    return slope * 2.2 * 0.06;
}

#if defined RAIN_SPLASHES && RAIN_STYLE == 0
// Rain drops hitting the ground or the water (RAIN_STYLE 0). Every cell of a 0.4-block
// grid gets a drop from time to time, at a new place each time. An impact lasts a fifth of a second: a crown of
// water that opens, and the droplet thrown back up in its center.
// Returns x = white water of the splash (0..1), yz = slope of the small wave it pushes.
// `pixel` is the size of a pixel on the surface (blocks): the crown never gets thinner
// than that, it fades instead of flickering.
vec3 rainImpacts(vec2 p, float t, float pixel) {
    const float cellSize = 0.4;
    vec2 q = p / cellSize - 0.5;
    vec2 base = floor(q);
    vec3 result = vec3(0.0);
    for (int i = 0; i < 4; ++i) {
        vec2 c = base + vec2(i & 1, i >> 1);
        ivec2 ci = ivec2(c) & 4095;
        vec3 h = hash33(uvec3(ci, 91));
        // Each cell has its own rhythm; `turn` numbers its successive drops.
        float period = 0.45 + 0.5 * h.z;
        float clock = t / period + h.x * 7.0;
        float turn = floor(clock);
        vec3 k = hash33(uvec3(ci.x + int(turn) * 131, ci.y + int(turn) * 57, 23));
        if (k.z > 0.55 * RAIN_AMOUNT) continue;
        float age = (clock - turn) * period / 0.2;   // 0..1 over the life of the splash
        if (age >= 1.0) continue;
        vec2 dv = (q - (c + 0.25 + 0.5 * k.xy)) * cellSize;  // blocks, from the impact
        float d = length(dv);
        float radius = 0.015 + 0.1 * sqrt(age);
        float thin = 0.008 + 0.012 * age;
        float width = max(thin, 0.6 * pixel);
        float x = (d - radius) / width;
        float fade = (1.0 - age) * (1.0 - age);
        float ring = exp(-x * x) * fade * min(1.0, 2.0 * thin / width);
        // Droplet bouncing back: a dot that swells then goes, in the first half.
        float dot = max(0.018, 0.5 * pixel);
        float bounce = exp(-d * d / (dot * dot)) * sin(saturate(age * 2.2) * PI) * min(1.0, 0.03 / dot);
        result.x += ring * 0.8 + bounce;
        result.yz += dv / max(d, 1e-4) * (-2.0 * x) * ring * 0.9;
    }
    return result;
}
#endif

// Normal of the water top surface at a world position. `footprint` is the size of a
// pixel on the surface (blocks) used to filter the waves; `ringFootprint` the (isotropic)
// one used for the rain rings, which must not fade as early at grazing angles. `alpha`
// returns the GGX roughness that stands for the ripples too small to be resolved.
vec3 waterNormal(vec3 worldPos, float footprint, float ringFootprint, float exposedToRain, out float alpha) {
    vec2 slope = vec2(0.0);
    // Capillary ripples are never resolved: a little roughness everywhere, more once a
    // pixel covers a patch of them.
    float variance = mix(0.0010, 0.0050, saturate(footprint * 6.0));
#ifdef WATER_WAVES
    float lostVar;
  #if WATER_WAVE_STYLE == 1
    vec3 w = waterWavesNatural(worldPos.xz, waveTime(), min(2 * WATER_OCTAVES + 2, NATURAL_WAVES), 2.0 * footprint, lostVar);
    float amp = WATER_WAVE_HEIGHT * waveWeather();
  #else
    vec3 w = waterWaves(worldPos.xz, waveTime(), WATER_OCTAVES, 2.0 * footprint, waveWarp(worldPos.xz), lostVar);
    float amp = WAVE_AMPLITUDE * WATER_WAVE_HEIGHT * waveWeather();
  #endif
    slope = w.yz * amp;
    variance += lostVar * amp * amp;
#endif
#ifdef RAIN_RIPPLES
    float rain = rainStrength * exposedToRain;
  #if RAIN_STYLE == 1
    // Only where it rains (not in snowy biomes).
    rain *= biome_precipitation == 1 ? 1.0 : 0.0;
    if (rain > 0.01) {
    #ifdef RAIN_SPLASHES
        vec3 rings = rainRingWaves(worldPos.xz, frameTimeCounter, ringFootprint, rain, true);
    #else
        vec3 rings = rainRingWaves(worldPos.xz, frameTimeCounter, ringFootprint, rain, false);
    #endif
        slope += rings.xy;
        variance += rings.z;
    }
  #else
    if (rain > 0.01) {
        slope += rainRipples(worldPos.xz, frameTimeCounter) * rain * (1.0 - smoothstep(0.15, 0.45, ringFootprint));
        variance += 0.004 * rain;
    }
  #endif
#endif
    // GGX alpha of a surface whose slopes have this variance (Beckmann equivalence).
    alpha = sqrt(2.0 * variance);
    return normalize(vec3(-slope.x, 1.0, -slope.y));
}

#ifdef WATER_CAUSTICS
// Caustics on a receiver lying `depth` blocks below the surface along the light ray.
// The surface acts as a lens: a refracted ray is deviated by ~(1 - 1/1.33) of the slope,
// so the light landing at depth d comes from p - d * k * grad(h). The brightness is the
// inverse of the area change of that mapping, i.e. 1 / det(I - d k Hessian(h)).
float waterCaustics(vec3 surfacePos, float depth) {
    if (depth < 0.05) return 1.0;
    // The light network on the bottom comes from ripples far shorter than the swell the
    // surface shows: the wave field is evaluated at a finer scale for it.
    const float scale = 3.4;
    const float e = 0.12;
    float t = waveTime() * 1.6;
    // The pattern blurs with depth: ripples much shorter than the depth average out, so
    // they are filtered instead of computed (and the finest octaves are never needed).
    int oct = min(WATER_OCTAVES, 6);
    float blur = (0.2 + depth * 0.12) * scale;
    float unused;
    vec2 p = surfacePos.xz * scale;
    vec4 warp = waveWarp(p);
    vec2 g0 = waterWaves(p, t, oct, blur, warp, unused).yz;
    vec2 gx = waterWaves(p + vec2(e, 0.0), t, oct, blur, warp, unused).yz;
    vec2 gz = waterWaves(p + vec2(0.0, e), t, oct, blur, warp, unused).yz;
    // Hessian of the height field, symmetrized.
    float hxx = (gx.x - g0.x) / e;
    float hzz = (gz.y - g0.y) / e;
    float hxz = 0.5 * ((gx.y - g0.y) + (gz.x - g0.x)) / e;
    // Focal strength: grows with depth, then saturates (deeper, the pattern only blurs).
    float k = 5.5 * depth / (1.0 + depth) * WATER_WAVE_HEIGHT * waveWeather();
    float det = (1.0 - k * hxx) * (1.0 - k * hzz) - k * k * hxz * hxz;
    float c = min(0.8 / max(abs(det), 0.14), 5.0);
    // Deep receivers see a blurred, averaged pattern.
    float fade = exp(-depth * 0.07);
    return mix(1.0, c, fade * CAUSTICS_STRENGTH);
}
#endif

#endif
