// Procedural water surface: waves, rain ripples and caustics.
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_WAVES
#define SOLSTICE_WAVES

// World-space wave amplitude (blocks) at WATER_WAVE_HEIGHT = 1.
const float WAVE_AMPLITUDE = 0.22;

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

// Expanding rings of rain drops. p in blocks; returns the slope (d/dx, d/dz).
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

// Normal of the water top surface at a world position. `footprint` is the size of a
// pixel on the surface (blocks); `alpha` returns the GGX roughness that stands for the
// ripples too small to be resolved at that size.
vec3 waterNormal(vec3 worldPos, float footprint, float exposedToRain, out float alpha) {
    vec2 slope = vec2(0.0);
    // Capillary ripples are never resolved: a little roughness everywhere, more once a
    // pixel covers a patch of them.
    float variance = mix(0.0010, 0.0050, saturate(footprint * 6.0));
#ifdef WATER_WAVES
    float lostVar;
    vec3 w = waterWaves(worldPos.xz, waveTime(), WATER_OCTAVES, 2.0 * footprint, waveWarp(worldPos.xz), lostVar);
    float amp = WAVE_AMPLITUDE * WATER_WAVE_HEIGHT * waveWeather();
    slope = w.yz * amp;
    variance += lostVar * amp * amp;
#endif
#ifdef RAIN_RIPPLES
    float rain = rainStrength * exposedToRain;
    if (rain > 0.01) {
        slope += rainRipples(worldPos.xz, frameTimeCounter) * rain * (1.0 - smoothstep(0.15, 0.45, footprint));
        variance += 0.004 * rain;
    }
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
