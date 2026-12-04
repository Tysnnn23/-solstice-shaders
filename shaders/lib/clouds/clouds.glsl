// Clouds: one cumulus layer (volumetric or flat) + high cirrus, cloud shadows, lightning.
//  - cloudMap(): 2D weather map (procedural, usable in every pass) that decides where
//    clouds are; the volumetric pass carves it with the 3D noise in textures/cloud_noise.dat.
//  - Light: energy-conserving integration (Hillaire 2015), multiple scattering by
//    octaves (Wrenninge 2013), "powder" darkening of the edges facing the sun
//    (Schneider 2015), ambient from the sky, aerial perspective with distance.
// Requires: settings, uniforms, math, noise, atmosphere.glsl.
#ifndef SOLSTICE_CLOUDS
#define SOLSTICE_CLOUDS

const float CLOUD_EXTINCTION = 0.05;   // per block at density 1 (mean free path 20 blocks)
const float CIRRUS_ALTITUDE  = 2200.0;
const float CLOUD_FADE_DIST  = 14000.0;

float cloudTop() { return float(CLOUD_ALTITUDE + CLOUD_THICKNESS); }

// Global coverage: user setting, a different sky every day, more clouds with rain.
float cloudCoverage() {
    float daily = hash11(uint(max(worldDay, 0)) * 747796405u + 1u) - 0.5;
    float c = float(CLOUD_COVERAGE) + daily * 0.3 * CLOUD_DAILY_CHANGE;
    c = mix(c, 0.97, rainStrength * 0.9);
    return clamp(c, 0.05, 0.95);
}

// Wind drift in blocks (xz).
vec2 cloudWind() { return vec2(1.0, 0.35) * frameTimeCounter * 6.0 * CLOUD_SPEED; }

// 2D weather map in [0, 1]: 0 = clear sky, 1 = thick cloud column.
float cloudMap(vec2 xz) {
    vec2 p = (xz + cloudWind()) * 0.0017;
    float n = valueNoise2(p) * 0.55 + valueNoise2(p * 2.3 + 7.1) * 0.3 + valueNoise2(p * 5.1 + 3.7) * 0.15;
    float cov = cloudCoverage();
    // Threshold so that about `cov` of the sky is covered (the 3D noise erodes part of it).
    float t = 0.47 + (0.5 - cov) * 0.45;
    // Rain closes the gaps: a continuous deck.
    return saturate((n - t) / 0.14 + rainStrength * 0.6);
}

// Shadow of the cloud layer on a point (1 = lit). Uses the 2D map only.
float cloudShadow(vec3 worldPos, vec3 lightDir) {
#ifdef CLOUD_SHADOWS
    if (lightDir.y < 0.02) return 1.0;
    float mid = float(CLOUD_ALTITUDE) + float(CLOUD_THICKNESS) * 0.35;
    if (worldPos.y > mid) return 1.0;
    vec2 p = worldPos.xz + lightDir.xz * ((mid - worldPos.y) / lightDir.y);
    float m = cloudMap(p);
    float s = mix(1.0, 0.12, smoothstep(0.02, 0.55, m));
    return mix(1.0, s, smoothstep(0.02, 0.15, lightDir.y));
#else
    return 1.0;
#endif
}

// Ray / horizontal slab intersection. Returns (tEnter, tExit), tExit < tEnter if missed.
vec2 slabIntersect(float y0, float dirY, float lo, float hi) {
    if (abs(dirY) < 1e-5) return (y0 > lo && y0 < hi) ? vec2(0.0, 1e6) : vec2(1.0, -1.0);
    float t0 = (lo - y0) / dirY, t1 = (hi - y0) / dirY;
    return vec2(max(min(t0, t1), 0.0), max(t0, t1));
}

// Light reaching a cloud from the sun/moon, with octaves of multiple scattering
// (Wrenninge 2013): octave k sees a thinner medium (b^k), a flatter phase (c^k) and carries
// less energy (a^k). The phases only depend on the view/light angle: computed once per ray.
const int CLOUD_MS_OCTAVES = 6;
void cloudPhases(float mu, out float ph[CLOUD_MS_OCTAVES]) {
    float c = 1.0;
    for (int k = 0; k < CLOUD_MS_OCTAVES; ++k) {
        // Strong forward lobe (silver lining) + a weaker back lobe.
        ph[k] = mix(hgPhase(mu, 0.8 * c), hgPhase(mu, -0.3 * c), 0.3);
        c *= 0.5;
    }
}
float cloudSunScatter(float od, float ph[CLOUD_MS_OCTAVES]) {
    float s = 0.0, a = 1.0, b = 1.0;
    for (int k = 0; k < CLOUD_MS_OCTAVES; ++k) {
        s += a * exp(-b * od) * ph[k];
        a *= 0.75;
        b *= 0.55;
    }
    // Six octaves truncate the series; the rest of the light diffuses out of the cloud.
    return s * 1.5;
}
float cloudSunScatter(float od, float mu) {
    float ph[CLOUD_MS_OCTAVES];
    cloudPhases(mu, ph);
    return cloudSunScatter(od, ph);
}

// Lightning flash lighting the clouds and the scene (0 when no bolt).
float lightningFlash(vec3 playerPos) {
#ifdef LIGHTNING_FLASH
    if (lightningBoltPosition.w < 0.5) return 0.0;
    float d = length(lightningBoltPosition.xz - playerPos.xz);
    // Fast irregular flicker while the bolt exists.
    float f = 0.55 + 0.45 * sin(frameTimeCounter * 47.0) * sin(frameTimeCounter * 23.0 + 1.3);
    return f * 30.0 / (1.0 + d * d / 40000.0);
#else
    return 0.0;
#endif
}
const vec3 LIGHTNING_COLOR = vec3(0.65, 0.75, 1.0);

// High, thin ice clouds: a stretched 2D layer. rgb = light, a = transmittance.
vec4 cirrusLayer(vec3 dir, vec3 lightDir, vec3 lightColor, vec3 ambient) {
#ifdef CIRRUS
    float y0 = cameraPosition.y;
    if (dir.y <= 0.0 || y0 > CIRRUS_ALTITUDE) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = (CIRRUS_ALTITUDE - y0) / dir.y;
    vec2 p = (cameraPosition.xz + dir.xz * t + cloudWind() * 2.0) * 0.00022;
    // Patches: cirrus come in bands, not as a uniform veil.
    float bands = smoothstep(0.25, 0.6, valueNoise2(p * 0.6 + 11.0));
    // Fibres stretched along the wind, bent by a low-frequency warp (hooks, curls).
    vec2 warp = vec2(valueNoise2(p * 0.9 + 3.1), valueNoise2(p * 0.9 + 8.4)) - 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    vec2 q = rot * (p + warp * 0.8);
    float n = valueNoise2(q * vec2(1.0, 3.0)) * 0.5 + valueNoise2(q * vec2(2.7, 8.0) + 5.3) * 0.3
            + valueNoise2(q * vec2(7.0, 20.0) + 1.7) * 0.2;
    float a = saturate((n - 0.45) * 4.0) * bands * CIRRUS_AMOUNT * 0.6;
    a *= smoothstep(0.0, 0.12, dir.y) * exp(-t / (CLOUD_FADE_DIST * 3.0)) * (1.0 - 0.7 * rainStrength);
    float mu = dot(dir, lightDir);
    vec3 lit = lightColor * PI * (0.6 * hgPhase(mu, 0.75) + 0.4 * hgPhase(mu, 0.0)) + ambient;
    return vec4(lit * a, 1.0 - a);
#else
    return vec4(0.0, 0.0, 0.0, 1.0);
#endif
}

// Flat cumulus (Performance profile and reflections). rgb = light, a = transmittance.
vec4 flatClouds(vec3 dir, vec3 lightDir, vec3 lightColor, vec3 ambient) {
    float mid = float(CLOUD_ALTITUDE) + float(CLOUD_THICKNESS) * 0.4;
    float y0 = cameraPosition.y;
    if ((dir.y <= 0.0) == (y0 < mid) || abs(dir.y) < 1e-4) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = (mid - y0) / dir.y;
    vec2 xz = cameraPosition.xz + dir.xz * t;
    float m = cloudMap(xz);
    if (m <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float a = smoothstep(0.0, 0.5, m) * 0.92;
    float mu = dot(dir, lightDir);
    // Thick clouds are dark underneath, bright on the edges.
    float od = m * 8.0 * (1.0 + 2.0 * rainStrength);
    vec3 lit = lightColor * PI * cloudSunScatter(od, mu) + ambient * mix(1.1, 0.6, m) * (1.0 - 0.45 * rainStrength);
    lit += LIGHTNING_COLOR * lightningFlash(dir * t) * 0.02;
    float fade = exp(-t / CLOUD_FADE_DIST) * smoothstep(0.0, 0.06, abs(dir.y));
    return vec4(lit * a * fade, 1.0 - a * fade);
}

#ifdef CLOUD_VOLUME_PASS
uniform sampler3D cloudNoise;

float cloudDensity(vec3 wp, float map, bool detail) {
    float h = (wp.y - float(CLOUD_ALTITUDE)) / float(CLOUD_THICKNESS);
    if (h <= 0.0 || h >= 1.0 || map <= 0.0) return 0.0;
    // Cumulus profile: flat base, rounded top that rises with the local coverage.
    float top = mix(0.3, 1.0, map);
    float profile = smoothstep(0.0, 0.07, h) * (1.0 - smoothstep(top * 0.45, top, h));
    float base = map * profile;
    if (base < 0.005) return 0.0;
    vec3 p = vec3(wp.x + cloudWind().x, wp.y, wp.z + cloudWind().y) / 520.0;
    vec4 n = textureLod(cloudNoise, p, 0.0);
    float shape = n.r * 0.6 + n.g * 0.28 + n.b * 0.12;
    // Rain clouds (nimbostratus) are a uniform grey deck, not separate puffs.
    shape = mix(shape, 0.8, rainStrength * 0.75);
    float d = saturate((shape - (1.0 - base)) / max(base, 0.05));
    if (detail && d > 0.0) {
        // Erode the edges with small cauliflower detail (rising with height).
        float det = textureLod(cloudNoise, p * 5.0 + vec3(0.0, frameTimeCounter * 0.002, 0.0), 0.0).a;
        det = mix(det, 1.0 - det, saturate(h * 2.0));
        float erosion = 0.32 * (1.0 - 0.7 * rainStrength);
        d = saturate((d - det * erosion) / (1.0 - det * erosion));
    }
    return d;
}

// Volumetric cumulus + cirrus along a view ray, up to maxDist (terrain).
// rgb = scattered light, a = transmittance.
vec4 renderClouds(vec3 dir, float maxDist, float dither, vec3 lightDir, vec3 lightColor, vec3 ambient) {
#if CLOUD_QUALITY == 1
    const int steps = 14; const int lightSteps = 3;
#elif CLOUD_QUALITY == 2
    const int steps = 24; const int lightSteps = 5;
#else
    const int steps = 40; const int lightSteps = 6;
#endif
    vec3 scatter = vec3(0.0);
    float T = 1.0;
    float y0 = cameraPosition.y;
    vec2 seg = slabIntersect(y0, dir.y, float(CLOUD_ALTITUDE), cloudTop());
    seg.y = min(seg.y, min(maxDist, 40000.0));
    float firstHit = -1.0;
    if (seg.y > seg.x) {
        float stepLen = (seg.y - seg.x) / float(steps);
        float mu = dot(dir, lightDir);
        float ph[CLOUD_MS_OCTAVES];
        cloudPhases(mu, ph);
        // Rain clouds are thicker and hold more water: darker, greyer.
        float stormDensity = 1.0 + 2.0 * rainStrength;
        ambient *= 1.0 - 0.45 * rainStrength;
        lightColor *= 1.0 - 0.6 * rainStrength;
        vec3 flashPos = lightningBoltPosition.xyz;
        for (int i = 0; i < steps; ++i) {
            float t = seg.x + (float(i) + dither) * stepLen;
            vec3 wp = cameraPosition + dir * t;
            float map = cloudMap(wp.xz);
            if (map <= 0.0) continue;
            float d = cloudDensity(wp, map, true);
            if (d <= 0.0) continue;
            if (firstHit < 0.0) firstHit = t;
            float sigma = d * CLOUD_EXTINCTION * stormDensity;

            // Optical depth towards the light (coarse, growing steps).
            float od = 0.0, lt = 0.0, ls = 12.0;
            for (int j = 0; j < lightSteps; ++j) {
                vec3 lp = wp + lightDir * (lt + ls * 0.5);
                od += cloudDensity(lp, cloudMap(lp.xz), false) * ls;
                lt += ls;
                ls *= 2.0;
            }
            od *= CLOUD_EXTINCTION * stormDensity;
            float h = saturate((wp.y - float(CLOUD_ALTITUDE)) / float(CLOUD_THICKNESS));
            // Powder: the sunlit side of a cloud is darker where it is thin (in-scattering builds up).
            float powder = mix(1.0, 1.0 - exp(-sigma * 40.0), 0.5 * (1.0 - 0.5 * (mu + 1.0)));
            vec3 S = lightColor * PI * cloudSunScatter(od, ph) * powder
                   + ambient * mix(0.35, 1.0, h);
#ifdef LIGHTNING_FLASH
            S += LIGHTNING_COLOR * lightningFlash(wp - cameraPosition) * exp(-distance(wp.xz - cameraPosition.xz, flashPos.xz) / 250.0) * 0.05;
#endif
            float stepT = exp(-sigma * stepLen);
            scatter += T * S * (1.0 - stepT);  // albedo ~ 1: (S * sigma) * (1 - e) / sigma
            T *= stepT;
            if (T < 0.01) break;
        }
        // Aerial perspective: far clouds melt into the sky.
        if (firstHit > 0.0) {
            float fade = exp(-firstHit / CLOUD_FADE_DIST);
            scatter *= fade;
            T = mix(1.0, T, fade);
        }
    }
    // Cirrus above, seen through the cumulus.
    if (maxDist >= 1e5) {
        vec4 ci = cirrusLayer(dir, lightDir, lightColor, ambient);
        scatter += T * ci.rgb;
        T *= ci.a;
    }
    return vec4(scatter, T);
}
#endif

#endif
