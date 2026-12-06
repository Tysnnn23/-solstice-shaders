// What makes each hour of the sky its own: sun glare, twilight colors, the Milky Way,
// shooting stars, auroras and the rainbow after rain.
// Requires: settings, uniforms, math, noise, color, atmosphere.glsl, celestial.glsl.
#ifndef SOLSTICE_SKY_EXTRAS
#define SOLSTICE_SKY_EXTRAS

// Aureole around the sun: forward scattering by haze, much wider than the disk.
vec3 sunGlare(vec3 dir, vec3 sunDir, vec3 transmittance) {
    float mu = dot(dir, sunDir);
    if (mu < 0.9) return vec3(0.0);
    float glare = 0.5 * exp((mu - 1.0) * 2600.0) + 0.02 * exp((mu - 1.0) * 260.0);
#ifdef SUN_HALO
    // Scattering in the eye and in the haze: a bright bloom a few degrees wide around
    // the disk, then a faint glow that fades over twenty degrees.
    glare += 0.08 * exp((mu - 1.0) * 900.0) + 0.015 * exp((mu - 1.0) * 60.0);
#endif
    return transmittance * sunIlluminance * glare * SUN_GLARE;
}

// Twilight: the physical sky turns pale near sunrise and sunset; real ones owe their
// colors to dust and high clouds the model does not have. Warm glow above the sun,
// pink "Belt of Venus" on the opposite horizon. Returns a tint to multiply the sky by.
vec3 twilightTint(vec3 dir, vec3 sunDir) {
    float tw = smoothstep(0.34, 0.03, sunDir.y) * smoothstep(-0.24, -0.05, sunDir.y);
    if (tw <= 0.0 || TWILIGHT_COLORS <= 0.0) return vec3(1.0);
    float toward = dot(normalize(dir.xz + vec2(1e-5)), normalize(sunDir.xz + vec2(1e-5)));
    float low = exp(-max(dir.y, 0.0) * 4.5);
    vec3 warm = mix(vec3(1.0), vec3(1.75, 0.92, 0.5), low * smoothstep(-0.3, 1.0, toward));
    float beltBand = exp(-abs(dir.y - 0.13) * 12.0) * smoothstep(0.1, -0.9, toward);
    vec3 belt = mix(vec3(1.0), vec3(1.35, 0.88, 1.2), beltBand);
    return mix(vec3(1.0), warm * belt, saturate(tw * TWILIGHT_COLORS));
}

#ifdef NIGHT_SKY
// Milky Way: a band of unresolved stars and dust lanes fixed in the celestial frame.
// c = direction in the celestial frame (toCelestialFrame).
vec3 milkyWay(vec3 c) {
    const vec3 bandNormal = vec3(0.4472, 0.5963, 0.6667);
    float b = dot(c, bandNormal);
    float band = exp(-b * b * 14.0);
    if (band < 0.02) return vec3(0.0);
    vec3 q = c * 3.5;
    vec3 w = vec3(valueNoise3(q + 2.3), valueNoise3(q + 7.9), valueNoise3(q + 13.1)) - 0.5;
    float clouds = valueNoise3(q * 1.6 + w * 1.5) * 0.6 + valueNoise3(q * 4.3 + w * 2.0) * 0.4;
    float dust = smoothstep(0.42, 0.7, valueNoise3(q * 2.7 + w * 2.5 + 4.0)) * exp(-b * b * 60.0);
    // Brighter and warmer towards the galactic center.
    float core = saturate(dot(c, normalize(vec3(0.6, -0.75, 0.3))) * 0.5 + 0.5);
    vec3 hue = mix(vec3(0.55, 0.68, 1.0), vec3(1.0, 0.82, 0.62), core * core);
    float glow = band * (0.35 + smoothstep(0.3, 0.8, clouds)) * (0.5 + core);
    return hue * glow * (1.0 - 0.75 * dust) * 0.0009 * sunIlluminance;
}

// Planets: three steady points on the path of the sun (they do not twinkle, unlike the
// stars). The brightest never strays far from the sun: it is the evening or the morning
// star, depending on the day. The other two wander along the ecliptic over the weeks.
vec3 planets(vec3 c) {
    float day = float(worldDay);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 3; ++i) {
        float angle = i == 0 ? 0.72 * sin(day * 0.39 + 1.0)
                    : (i == 1 ? day * 0.21 + 2.0 : day * 0.6 + 4.4);
        float tilt = i == 0 ? 0.02 : (i == 1 ? -0.035 : 0.05);
        vec3 pos = normalize(vec3(tilt, cos(angle), sin(angle)));
        float d = 1.0 - dot(c, pos);
        if (d > 2e-3) continue;
        vec3 hue = i == 0 ? vec3(1.0, 0.98, 0.94) : (i == 1 ? vec3(1.0, 0.97, 0.92) : vec3(1.0, 0.75, 0.6));
        float power = i == 0 ? 0.07 : (i == 1 ? 0.04 : 0.02);
        sum += hue * power * (exp(-d * 6.0e5) + 0.01 * exp(-d * 1.5e4));
    }
    return sum * sunIlluminance;
}

// Airglow: the upper air itself shines faintly at night, a green band low on the sky.
vec3 airglow(vec3 dir) {
    float band = exp(-pow((dir.y - 0.17) / 0.11, 2.0));
    return vec3(0.25, 1.0, 0.45) * band * 0.00006 * sunIlluminance;
}

// One meteor now and then: a thin streak that lives for less than a second.
vec3 shootingStars(vec3 dir) {
    const float period = 7.0;
    float slot = floor(frameTimeCounter / period);
    float phase = fract(frameTimeCounter / period);
    vec3 h = hash33(uvec3(uint(slot) & 65535u, 7u, 91u));
    const float life = 0.1;
    if (h.z > 0.5 || phase > life) return vec3(0.0);
    float tt = phase / life;
    float az = h.x * TAU, el = mix(0.35, 1.15, h.y);
    vec3 a = vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el));
    vec3 tangent = normalize(cross(a, vec3(sin(h.y * 40.0), 0.25, cos(h.y * 40.0))));
    vec3 head = normalize(a + tangent * 0.3 * tt);
    vec3 tail = normalize(a + tangent * 0.3 * max(tt - 0.3, 0.0));
    vec3 seg = head - tail;
    float along = saturate(dot(dir - tail, seg) / max(dot(seg, seg), 1e-8));
    float d = length(dir - (tail + seg * along));
    float streak = exp(-d * d * 4.0e5) * along * along * sin(PI * tt);
    return vec3(0.85, 0.93, 1.0) * streak * 0.02 * sunIlluminance;
}
#endif

// Custom uniform: 1 in cold biomes, smoothed (shaders.properties). Declared whatever
// AURORA is: the fireflies of AMBIENT_LIFE read it too.
uniform float coldSmooth;

#if AURORA > 0

// How strong the aurora is tonight (0 = none). Mode 1: always above cold biomes, and
// one night out of three elsewhere. Mode 2: every night.
float auroraAmount() {
#if AURORA == 2
    return 1.0;
#else
    float lucky = step(0.67, hash11(uint(worldDay + (worldTime > 6000 ? 1 : 0)) * 2654435u + 77u));
    return max(lucky * 0.8, coldSmooth);
#endif
}

// Aurora: curtains of light hanging far above the clouds. The view ray crosses a few
// horizontal sheets; each one carries thin, slowly drifting folds (ridged noise). Green
// at the base, violet at the top.
vec3 aurora(vec3 dir, float dither) {
    if (dir.y < 0.06) return vec3(0.0);
    const int steps = 9;
    float t = frameTimeCounter * 0.015;
    vec3 sum = vec3(0.0);
    for (int i = 0; i < steps; ++i) {
        float hf = (float(i) + dither) / float(steps);
        vec2 p = dir.xz / dir.y * (1.0 + hf * 0.45) + cameraPosition.xz * 0.0004;
        float region = smoothstep(0.42, 0.75, valueNoise2(p * 0.3 + vec2(11.0 + t, 3.0)));
        if (region <= 0.0) continue;
        vec2 q = p * vec2(1.0, 0.3);
        q += 0.7 * vec2(valueNoise2(p * 0.45 + t), valueNoise2(p * 0.45 + 5.0 - t));
        float n = valueNoise2(q * 2.4 + vec2(t * 2.0, 0.0));
        float fold = 1.0 - abs(2.0 * n - 1.0);
        fold *= fold; fold *= fold; fold *= fold;
        // Fine vertical rays inside each curtain, and slow waves of brightness that run
        // along it.
        float rays = 0.55 + 0.9 * valueNoise2(vec2(q.x * 21.0 + n * 6.0, t * 9.0));
        float pulse = 0.7 + 0.3 * sin(q.x * 3.0 - frameTimeCounter * 0.35 + n * 5.0);
        // Oxygen green at the base, then red, violet nitrogen at the very top.
        vec3 hue = mix(vec3(0.08, 1.0, 0.42), vec3(0.85, 0.12, 0.3), smoothstep(0.35, 0.8, hf));
        hue = mix(hue, vec3(0.45, 0.2, 0.95), smoothstep(0.75, 1.0, hf));
        sum += hue * (fold * rays * pulse * region * (1.0 - 0.55 * hf));
    }
    float horizon = smoothstep(0.06, 0.3, dir.y);
    return sum * (horizon / float(steps)) * 0.009 * sunIlluminance;
}
#endif

#ifdef RAINBOW
// Primary rainbow: a 42 degree circle around the point opposite the sun, in the air
// still full of drops after (or at the edge of) a shower. Returns a spectral tint
// (0 outside the bow) to be scaled by the sunlight.
vec3 rainbowTint(vec3 dir, vec3 sunDir) {
    float angle = degrees(acos(clamp(dot(dir, -sunDir), -1.0, 1.0)));
    float x = (angle - 40.2) / 2.2;   // 0 = violet edge, 1 = red edge
    if (x < -0.4 || x > 1.4) return vec3(0.0);
    vec3 spectrum = saturate(vec3(1.5 - abs(x - 0.95) * 3.0, 1.5 - abs(x - 0.55) * 3.2, 1.5 - abs(x - 0.15) * 3.0));
    float bow = smoothstep(-0.4, 0.1, x) * smoothstep(1.4, 0.9, x);
    return spectrum * bow;
}
#endif

#endif
