// Procedural water surface: waves, rain ripples and caustics.
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_WAVES
#define SOLSTICE_WAVES

// World-space wave amplitude (blocks) at WATER_WAVE_HEIGHT = 1.
const float WAVE_AMPLITUDE = 0.22;

float waveTime() { return frameTimeCounter * WATER_WAVE_SPEED; }

// Sum of directional waves with sharp crests: exp(k (sin x - 1)) gives narrow crests and
// wide troughs like real gravity waves. Each octave turns by the golden angle, gets
// shorter and faster (deep-water dispersion: speed ~ sqrt(frequency)), and its sample
// point is pushed along the previous slope, which makes the pattern choppy instead of a
// regular interference grid.
// Returns vec3(height in [0, 1], d height / dx, d height / dz) per block.
vec3 waterWaves(vec2 p, float t, int octaves) {
    float amp = 1.0, freq = 0.55, speed = 1.25, angle = 0.4;
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < octaves; ++i) {
        vec2 d = vec2(cos(angle), sin(angle));
        float x = dot(d, p) * freq + t * speed;
        float w = exp(1.6 * (sin(x) - 1.0));
        float dw = 1.6 * w * cos(x);
        sum += amp * vec3(w, d * (dw * freq));
        total += amp;
        p += d * (dw * amp * 0.16 / freq);
        angle += 2.39996;
        amp *= 0.62;
        freq *= 1.45;
        speed *= 1.2;
    }
    return sum / total;
}

int waveOctaves(float dist) {
    // Fewer octaves far away: they would only alias.
    return dist > 64.0 ? max(WATER_OCTAVES - 3, 2) : (dist > 24.0 ? max(WATER_OCTAVES - 1, 2) : WATER_OCTAVES);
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

// Normal of the water top surface at a world position.
vec3 waterNormal(vec3 worldPos, float dist, float exposedToRain) {
    vec2 slope = vec2(0.0);
#ifdef WATER_WAVES
    vec3 w = waterWaves(worldPos.xz, waveTime(), waveOctaves(dist));
    float amp = WAVE_AMPLITUDE * WATER_WAVE_HEIGHT;
    slope = w.yz * amp;
#endif
#ifdef RAIN_RIPPLES
    float rain = rainStrength * exposedToRain;
    if (rain > 0.01) slope += rainRipples(worldPos.xz, frameTimeCounter) * rain;
#endif
    // Fade the detail with distance (keeps far water from shimmering).
    slope /= 1.0 + dist * 0.012;
    return normalize(vec3(-slope.x, 1.0, -slope.y));
}

#ifdef WATER_CAUSTICS
// Caustics on a receiver lying `depth` blocks below the surface along the light ray.
// The surface acts as a lens: a refracted ray is deviated by ~(1 - 1/1.33) of the slope,
// so the light landing at depth d comes from p - d * k * grad(h). The brightness is the
// inverse of the area change of that mapping, i.e. 1 / det(I - d k Hessian(h)).
float waterCaustics(vec3 surfacePos, float depth) {
    if (depth < 0.05) return 1.0;
    float t = waveTime();
    const float e = 0.06;
    int oct = WATER_OCTAVES;
    vec2 p = surfacePos.xz;
    vec2 g0 = waterWaves(p, t, oct).yz;
    vec2 gx = waterWaves(p + vec2(e, 0.0), t, oct).yz;
    vec2 gz = waterWaves(p + vec2(0.0, e), t, oct).yz;
    // Hessian of the height field (blocks^-1), symmetrized.
    float hxx = (gx.x - g0.x) / e;
    float hzz = (gz.y - g0.y) / e;
    float hxz = 0.5 * ((gx.y - g0.y) + (gz.x - g0.x)) / e;
    float k = depth * 0.35 * WATER_WAVE_HEIGHT;
    float det = (1.0 - k * hxx) * (1.0 - k * hzz) - k * k * hxz * hxz;
    float c = 1.0 / max(abs(det), 0.12);
    c = min(c, 6.0);
    // Deep receivers see a blurred, averaged pattern.
    float fade = exp(-depth * 0.09);
    return mix(1.0, c, fade * CAUSTICS_STRENGTH * 0.8);
}
#endif

#endif
