// Clouds: one cumulus layer (volumetric or flat) + high cirrus, cloud shadows, lightning.
//  - cloudMap(): 2D weather map (procedural, usable in every pass) that decides where
//    clouds are; the volumetric pass carves it with the 3D noise in textures/cloud_noise.dat.
//  - Light: energy-conserving integration (Hillaire 2015), multiple scattering by
//    octaves (Wrenninge 2013), "powder" darkening of the edges facing the sun
//    (Schneider 2015), ambient from the sky, aerial perspective with distance.
// Requires: settings, uniforms, math, noise, atmosphere.glsl.
#ifndef SOLSTICE_CLOUDS
#define SOLSTICE_CLOUDS

#if CLOUD_STYLE == 2
// Realistic style: the sharpened density (see cloudDensity) reaches 1 in the bulk of a
// cloud, a mean free path of 5 blocks: opaque within a few blocks of the surface, so the
// lumps read as crisp shapes and shade each other.
const float CLOUD_EXTINCTION = 0.2;
#elif CLOUD_STYLE == 1 && CLOUD_QUALITY == 1
// Quarter resolution and 14 steps: a softer cloud, or the undersampling shows as grain.
const float CLOUD_EXTINCTION = 0.12;
#elif CLOUD_STYLE == 1
// Dense enough for crisp cauliflower shapes and real self-shadowing: a mean free path
// of 4.5 blocks at density 1, ~15 in the bulk of a cloud (a real cumulus: 10-30 m).
const float CLOUD_EXTINCTION = 0.225;
#else
const float CLOUD_EXTINCTION = 0.05;   // per block at density 1 (mean free path 20 blocks)
#endif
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
#if CLOUD_STYLE >= 1
    // Rain closes the gaps, but the deck keeps thicker and thinner parts.
    return saturate((n - t) / mix(0.14, 0.45, rainStrength) + rainStrength * 0.45);
#else
    // Rain closes the gaps: a continuous deck.
    return saturate((n - t) / 0.14 + rainStrength * 0.6);
#endif
}

#if CLOUD_STYLE == 2
// Kind of cloud at a point of the map, in [0, 1]: 0 = flat stratocumulus a few dozen
// blocks thick, 1 = towering cumulus congestus that fill the whole layer. Varies slowly
// over the sky, so neighbouring clouds share a family resemblance but far fields differ.
float cloudKind(vec2 xz) {
    vec2 p = (xz + cloudWind()) * 0.00062;
    return smoothstep(0.22, 0.78, valueNoise2(p + 23.7) * 0.7 + valueNoise2(p * 2.9 + 4.1) * 0.3);
}
// Local top of the cloud (fraction of the layer) for a map value and a kind.
float cloudTopHeight(float map, float kind) {
    float top = mix(0.3, 1.0, map) * mix(0.65, 1.25, kind);
    return min(mix(top, 1.0, rainStrength), 1.0);
}
#endif

// Shadow of the cloud layer on a point (1 = lit). Uses the 2D map only.
float cloudShadow(vec3 worldPos, vec3 lightDir) {
#ifdef CLOUD_SHADOWS
    if (lightDir.y < 0.02) return 1.0;
    float mid = float(CLOUD_ALTITUDE) + float(CLOUD_THICKNESS) * 0.35;
    if (worldPos.y > mid) return 1.0;
    vec2 p = worldPos.xz + lightDir.xz * ((mid - worldPos.y) / lightDir.y);
    float m = cloudMap(p);
#if CLOUD_STYLE == 2
    // Thin stratocumulus let more light through than towering cumulus.
    float s = mix(1.0, mix(0.3, 0.1, cloudTopHeight(m, cloudKind(p))), smoothstep(0.02, 0.55, m));
#else
    float s = mix(1.0, 0.12, smoothstep(0.02, 0.55, m));
#endif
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
#if CLOUD_STYLE == 2
// a < b as Wrenninge recommends: each octave keeps less energy than it gains in depth, so
// single scattering dominates near the lit surface and the core of a thick cloud, lit only
// by the high octaves, falls into a soft grey instead of glowing through.
const float CLOUD_MS_A = 0.5;
const float CLOUD_MS_B = 0.6;
const float CLOUD_MS_GAIN = 3.4;
#elif CLOUD_STYLE == 1
// Closer to the values of the paper: the first octaves (single scattering) dominate, so
// sunlit tops are bright and the side away from the sun falls into shade.
const float CLOUD_MS_A = 0.7;     // energy kept per octave
const float CLOUD_MS_B = 0.5;     // optical depth seen by the next octave
// The octave series loses most of the light a real cloud scatters many more times
// before it gets out (albedo ~1): without this gain, the side of a cloud facing the sun
// would look grey instead of white when the sun is behind the viewer.
const float CLOUD_MS_GAIN = 2.8;
#else
const float CLOUD_MS_A = 0.75;
const float CLOUD_MS_B = 0.55;
const float CLOUD_MS_GAIN = 1.5;
#endif
void cloudPhases(float mu, out float ph[CLOUD_MS_OCTAVES]) {
    float c = 1.0;
    for (int k = 0; k < CLOUD_MS_OCTAVES; ++k) {
#if CLOUD_STYLE == 2
        // Dual-lobe droplet phase (strong forward lobe, weak back lobe) plus the narrow
        // diffraction peak that makes the thin rims blaze around the sun (silver lining).
        ph[k] = 0.3 * hgPhase(mu, 0.9 * c) + 0.5 * hgPhase(mu, 0.55 * c) + 0.2 * hgPhase(mu, -0.25 * c);
#elif CLOUD_STYLE == 1
        // Sharp diffraction peak (silver lining, bright glow of the clouds around the
        // sun), the broad forward lobe of the droplets, and a weak back lobe.
        ph[k] = 0.25 * hgPhase(mu, 0.92 * c) + 0.55 * hgPhase(mu, 0.6 * c) + 0.2 * hgPhase(mu, -0.3 * c);
#else
        // Strong forward lobe (silver lining) + a weaker back lobe.
        ph[k] = mix(hgPhase(mu, 0.8 * c), hgPhase(mu, -0.3 * c), 0.3);
#endif
        c *= 0.5;
    }
}
float cloudSunScatter(float od, float ph[CLOUD_MS_OCTAVES]) {
    float s = 0.0, a = 1.0, b = 1.0;
    for (int k = 0; k < CLOUD_MS_OCTAVES; ++k) {
        s += a * exp(-b * od) * ph[k];
        a *= CLOUD_MS_A;
        b *= CLOUD_MS_B;
    }
    // Six octaves truncate the series; the rest of the light diffuses out of the cloud.
    return s * CLOUD_MS_GAIN;
}
float cloudSunScatter(float od, float mu) {
    float ph[CLOUD_MS_OCTAVES];
    cloudPhases(mu, ph);
    return cloudSunScatter(od, ph);
}

// Ambient light inside a cumulus. h = height in the layer, hTop = local top of the cloud
// (both 0..1). The sky dome lights it from above, the sunlit ground from below; each
// reaches less deep the more cloud it has to cross. CLOUD_STYLE 0: the sky
// only, fading towards the base.
vec3 cloudAmbient(vec3 skyAmb, vec3 groundAmb, float h, float hTop, float map) {
#if CLOUD_STYLE == 2
    // Sky light comes from above and is occluded by the cloud above the sample: bright
    // tops, dark grey bases. The ground bounce brings a little warm light to the base only.
    float above = max(hTop - h, 0.0) * float(CLOUD_THICKNESS);
    float below = h * float(CLOUD_THICKNESS);
    float k = CLOUD_EXTINCTION * (0.25 + 0.35 * map);
    return skyAmb * mix(0.3, 1.0, exp(-above * k)) + groundAmb * exp(-below * k * 1.5) * 0.15;
#elif CLOUD_STYLE == 1
    float above = max(hTop - h, 0.0) * float(CLOUD_THICKNESS);
    float below = h * float(CLOUD_THICKNESS);
    // Multiple scattering lets the ambient light much deeper than the extinction alone.
    float k = CLOUD_EXTINCTION * map * 0.5;
    // (The ground light is the planet of the sky model, albedo 0.3: brighter and warmer
    // than grass and forests, hence the 0.35.)
    return skyAmb * mix(0.2, 1.0, exp(-above * k)) + groundAmb * exp(-below * k) * 0.35;
#else
    return skyAmb * mix(0.35, 1.0, h);
#endif
}

#include "/lib/atmosphere/lightning.glsl"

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
// matchVolumetric: stand-in for the volumetric clouds (water reflections off screen).
// Those only keep the denser part of the weather map (the 3D noise erodes the rest), and
// seen against the sun their thick cores are shaded grey with bright edges, while the
// plain flat layer is wider and lit through like a thin veil. Here it starts further in
// and, the more the sun is behind it, the deeper it gets and the less sky light reaches
// its core (tuned on the average color of the volumetric clouds, sun ahead, overhead and
// behind the viewer).
vec4 flatClouds(vec3 dir, vec3 lightDir, vec3 lightColor, vec3 ambient, bool matchVolumetric) {
    float mid = float(CLOUD_ALTITUDE) + float(CLOUD_THICKNESS) * 0.4;
    float y0 = cameraPosition.y;
    if ((dir.y <= 0.0) == (y0 < mid) || abs(dir.y) < 1e-4) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = (mid - y0) / dir.y;
    vec2 xz = cameraPosition.xz + dir.xz * t;
    float m = cloudMap(xz);
    if (m <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float a = (matchVolumetric ? smoothstep(0.12, 0.55, m) : smoothstep(0.0, 0.5, m)) * 0.92;
    if (a <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float mu = dot(dir, lightDir);
    float backlit = matchVolumetric ? smoothstep(0.2, 0.95, mu) : 0.0;
    // Thick clouds are dark underneath, bright on the edges.
    float od = m * mix(8.0, 22.0, backlit) * (1.0 + 2.0 * rainStrength);
    vec3 lit = lightColor * PI * cloudSunScatter(od, mu) + ambient * mix(1.1, 0.6, m) * mix(1.0, 0.42, backlit) * (1.0 - 0.45 * rainStrength);
    lit += LIGHTNING_COLOR * lightningFlash(dir * t) * 0.02;
#ifdef STORM_LIGHTNING
    vec4 storm = stormDischarge();
    if (storm.w > 0.0) lit += LIGHTNING_COLOR * storm.w * 1.2 * exp(-distance(xz, storm.xz) / 140.0);
#endif
    float fade = exp(-t / CLOUD_FADE_DIST) * smoothstep(0.0, 0.06, abs(dir.y));
    return vec4(lit * a * fade, 1.0 - a * fade);
}
vec4 flatClouds(vec3 dir, vec3 lightDir, vec3 lightColor, vec3 ambient) {
    return flatClouds(dir, lightDir, lightColor, ambient, false);
}

#ifdef CLOUD_VOLUME_PASS
uniform sampler3D cloudNoise;

#if CLOUD_STYLE == 2
// Realistic cumulus (Schneider & Vos 2015/2017): a height gradient per cloud kind (flat
// base at the condensation level, the cloud narrowing towards its local top so that the
// Perlin-Worley shape leaves rounded domes), then erosion by Worley fbm whose coordinates
// are warped by the base noise (a cheap stand-in for curl noise): torn, wispy bases and
// billowy cauliflower tops. `detail` = false for the coarse samples of the light march.
// `kind` is passed in: it varies over kilometres, so the light march reuses the value of
// the view sample instead of evaluating its noise again.
float cloudDensity(vec3 wp, float map, float kind, bool detail) {
    float h = (wp.y - float(CLOUD_ALTITUDE)) / float(CLOUD_THICKNESS);
    if (h <= 0.0 || h >= 1.0 || map <= 0.0) return 0.0;
    float top = cloudTopHeight(map, kind);
    if (h >= top) return 0.0;
    float hn = h / top;  // 0 at the base, 1 at the local top
    float baseH = 0.0;
    if (detail && rainStrength > 0.001) {
        // Under rain the base of the deck hangs in rolls and lumps.
        vec2 rq = (wp.xz + cloudWind()) * 0.0031;
        baseH += rainStrength * 0.4 * valueNoise2(rq) * valueNoise2(rq * 2.7 + 9.3);
    }
    // Flat base at the condensation level, the cloud narrowing in its upper half so the
    // noise leaves rounded domes.
    float profile = smoothstep(baseH, baseH + 0.04, h) * (1.0 - smoothstep(0.45, 1.0, hn));
    float base = map * profile;
    if (base < 0.005) return 0.0;
    vec3 p = vec3(wp.x + cloudWind().x, wp.y, wp.z + cloudWind().y) / 520.0;
    vec4 n = textureLod(cloudNoise, p, 0.0);
    // Perlin-Worley blob + Worley fbm (130, 65 and 32-block cells): the turrets of a
    // cumulus, not only its overall blob.
    float shape = n.r * 0.55 + n.g * 0.45 + 0.03;
    shape = mix(shape, 0.8, rainStrength * 0.5);
    float d = saturate((shape - (1.0 - base)) / max(base, 0.05));
    if (detail && d > 0.0) {
        vec3 warp = (n.gba - 0.5) * mix(0.14, 0.05, saturate(hn * 2.0));
        // Lumps of 10-40 blocks on the turrets: the clean Worley octaves of the green
        // channel at a higher frequency (the alpha channel is too fine for the texture
        // and shows as grain).
        vec3 q = p * 3.0 + warp + vec3(0.0, frameTimeCounter * 0.002, 0.0);
        float det = textureLod(cloudNoise, q, 0.0).g;
        // Wispy at the base, billowy at the top.
        det = mix(det, 1.0 - det, saturate(hn * 2.0));
        float erosion = mix(0.3, 0.45, saturate(hn * 2.0 - 0.5)) * (1.0 - 0.4 * rainStrength);
        d = saturate((d - det * erosion) / (1.0 - det * erosion));
    }
    // Sharper surfaces than style 1: the density reaches the bulk value within a few
    // blocks of the edge, so the lumps read as crisp shapes instead of fuzz. A rain deck
    // stays diffuse, with thinner and lighter patches.
    return saturate(d * mix(2.0, 1.0, rainStrength));
}
// The view march calls this one: it keeps the kind for the light march of the sample.
float cloudLastKind = 0.0;
float cloudDensity(vec3 wp, float map, bool detail) {
    cloudLastKind = cloudKind(wp.xz);
    return cloudDensity(wp, map, cloudLastKind, detail);
}
#else
float cloudDensity(vec3 wp, float map, bool detail) {
    float h = (wp.y - float(CLOUD_ALTITUDE)) / float(CLOUD_THICKNESS);
    if (h <= 0.0 || h >= 1.0 || map <= 0.0) return 0.0;
    // Cumulus profile: flat base, rounded top that rises with the local coverage.
    float top = mix(0.3, 1.0, map);
#if CLOUD_STYLE == 1
    // Under rain the base of the deck hangs in rolls and lumps instead of a flat floor:
    // it starts higher where the large-scale noise is low. (View samples only: the
    // light march does not need the lumps.)
    float baseH = 0.07;
    if (detail && rainStrength > 0.001) {
        vec2 rq = (wp.xz + cloudWind()) * 0.0031;
        baseH += rainStrength * 0.4 * valueNoise2(rq) * valueNoise2(rq * 2.7 + 9.3);
    }
    float profile = smoothstep(baseH - 0.07, baseH, h) * (1.0 - smoothstep(top * 0.45, top, h));
#else
    float profile = smoothstep(0.0, 0.07, h) * (1.0 - smoothstep(top * 0.45, top, h));
#endif
    float base = map * profile;
    if (base < 0.005) return 0.0;
    vec3 p = vec3(wp.x + cloudWind().x, wp.y, wp.z + cloudWind().y) / 520.0;
    vec4 n = textureLod(cloudNoise, p, 0.0);
    float shape = n.r * 0.6 + n.g * 0.28 + n.b * 0.12;
#if CLOUD_STYLE == 1
    // Rain clouds (nimbostratus): an almost continuous deck that keeps some structure.
    shape = mix(shape, 0.8, rainStrength * 0.5);
#else
    // Rain clouds (nimbostratus) are a uniform grey deck, not separate puffs.
    shape = mix(shape, 0.8, rainStrength * 0.75);
#endif
    float d = saturate((shape - (1.0 - base)) / max(base, 0.05));
    if (detail && d > 0.0) {
        // Erode the edges with small cauliflower detail (rising with height).
#if CLOUD_STYLE == 1
        // Larger cauliflower lumps: with dense clouds the finest detail would only show
        // as fur along the edges.
        // Mostly the 8-cell Worley fbm: the 16-cell channel alone pits the surface with
        // small self-shadowed dimples.
        vec4 dn = textureLod(cloudNoise, p * 2.4 + vec3(0.0, frameTimeCounter * 0.002, 0.0), 0.0);
        float det = dn.b * 0.7 + dn.a * 0.3;
#else
        float det = textureLod(cloudNoise, p * 5.0 + vec3(0.0, frameTimeCounter * 0.002, 0.0), 0.0).a;
#endif
        det = mix(det, 1.0 - det, saturate(h * 2.0));
#if CLOUD_STYLE == 1
        float erosion = 0.22 * (1.0 - 0.4 * rainStrength);
#else
        float erosion = 0.32 * (1.0 - 0.7 * rainStrength);
#endif
        d = saturate((d - det * erosion) / (1.0 - det * erosion));
    }
    return d;
}
#endif

#ifdef ALTOCUMULUS
// Altocumulus: a thin mid-level layer of small rounded cells ("popcorn", mackerel sky),
// between the cumulus and the cirrus. Rendered as a 2.5D slab: the cell thickness at a
// point comes from Worley noise, the light from the cloud the sun ray crosses in it.
const float ALTOCUMULUS_THICKNESS = 50.0;
float altocumulusAltitude() { return cloudTop() + 480.0; }

// Fraction of the slab filled at xz (0 = clear, 1 = a full cell).
float altocumulusColumn(vec2 xz) {
    vec2 w = xz + cloudWind() * 1.7;
    // The layer comes in patches, more of them on some days.
    float daily = hash11(uint(max(worldDay, 0)) * 2891336453u + 7u) - 0.5;
    float amount = ALTOCUMULUS_AMOUNT * (1.0 + daily * CLOUD_DAILY_CHANGE) * (1.0 - rainStrength);
    float patches = valueNoise2(w * 0.0005 + 31.0) * 0.65 + valueNoise2(w * 0.0013 + 5.0) * 0.35;
    patches = smoothstep(0.78 - 0.35 * amount, 0.95 - 0.35 * amount, patches);
    if (patches <= 0.0) return 0.0;
    // Cells: Worley fbm of the cloud noise (bright at the cell centres), sampled on a
    // thin slice. Packed tight inside a patch, they thin out and break up at its edges.
    vec4 n = textureLod(cloudNoise, vec3(w.x, altocumulusAltitude(), w.y) / 520.0, 0.0);
    float cells = n.r * 0.5 + n.g * 0.5;
    float th = mix(0.8, 0.5, patches);
    // A wide ramp: each cell is a dome, thick in the middle and thin at the rim.
    return smoothstep(th - 0.1, th + 0.3, cells) * sqrt(patches);
}

// rgb = light, a = transmittance, for the part of the view ray up to maxDist.
vec4 altocumulusLayer(vec3 dir, float maxDist, vec3 lightDir, vec3 lightColor, vec3 ambient, vec3 groundAmbient,
                      float ph[CLOUD_MS_OCTAVES]) {
    float alt = altocumulusAltitude();
    float y0 = cameraPosition.y;
    if (abs(y0 - alt) < ALTOCUMULUS_THICKNESS || abs(dir.y) < 0.01) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = (alt - y0) / dir.y;
    if (t <= 0.0 || t > maxDist) return vec4(0.0, 0.0, 0.0, 1.0);
    vec2 xz = cameraPosition.xz + dir.xz * t;
    float c = altocumulusColumn(xz);
    if (c <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float sigma = 0.035;  // translucent rims, opaque cores
    // Path through a cell, capped for grazing rays (the cell then hides behind its neighbours).
    float path = min(c * ALTOCUMULUS_THICKNESS / abs(dir.y), ALTOCUMULUS_THICKNESS * 4.0);
    float alpha = 1.0 - exp(-sigma * path);
    // Towards the light: half of this cell, plus the neighbour the sun ray reaches next.
    float ly = max(abs(lightDir.y), 0.08);
    vec2 toLight = lightDir.xz / ly * (ALTOCUMULUS_THICKNESS * 0.5);
    float cl = altocumulusColumn(xz + toLight);
    // (denser inside than at the rims, where the view ray only grazes them)
    float od = sigma * 2.5 * ALTOCUMULUS_THICKNESS * 0.5 * (c + cl) / ly;
    vec3 S = lightColor * PI * cloudSunScatter(od, ph) + ambient * mix(0.6, 1.0, cl) + groundAmbient * 0.25;
    float fade = exp(-t / (CLOUD_FADE_DIST * 1.5)) * smoothstep(0.01, 0.08, abs(dir.y));
    return vec4(S * alpha * fade, 1.0 - alpha * fade);
}
#endif

// Volumetric cumulus + cirrus along a view ray, up to maxDist (terrain).
// rgb = scattered light, a = transmittance.
vec4 renderClouds(vec3 dir, float maxDist, float dither, vec3 lightDir, vec3 lightColor, vec3 ambient, vec3 groundAmbient) {
#if CLOUD_QUALITY == 1
    const int steps = 14; const int lightSteps = 3;
#elif CLOUD_QUALITY == 2
    const int steps = 24; const int lightSteps = 5;
#else
    const int steps = 40; const int lightSteps = 6;
#endif
#if CLOUD_STYLE == 2
    // Light march: a short first step (with the erosion detail) shades each cauliflower
    // lump on its own, the longer ones the bulk of the cloud.
  #if CLOUD_QUALITY == 1
    const int sunSteps = 4; const float sunStep0 = 5.0; const float sunGrowth = 2.6;
  #elif CLOUD_QUALITY == 2
    const int sunSteps = 5; const float sunStep0 = 4.0; const float sunGrowth = 2.4;
  #else
    const int sunSteps = 7; const float sunStep0 = 3.0; const float sunGrowth = 2.1;
  #endif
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
#if CLOUD_STYLE == 2
        // A thick cloud sends most of the light it scatters many times back out of its
        // lit side (albedo ~0.8 seen from the sun), little through its core: weaker
        // multiple-scattering octaves against the sun keep backlit cores dark and cool
        // while the rims, lit by single scattering, still blaze.
        // At night (moonlight) the eye no longer sees the soft multiple-scattered glow of
        // the cloud bodies, only the bright single-scattered rims: the clouds are dark
        // shapes with silver edges near the moon, and dark undersides.
        vec3 sunW = normalize(mat3(gbufferModelViewInverse) * sunPosition);
        float moonlit = smoothstep(0.02, -0.08, sunW.y);
        float msScale = mix(1.0, 0.5, smoothstep(0.0, 0.9, mu)) * mix(1.0, 0.3, moonlit);
        for (int k = 1; k < CLOUD_MS_OCTAVES; ++k) ph[k] *= msScale;
        ph[0] *= mix(1.0, 1.8, moonlit);
#endif
        // Rain clouds are thicker and hold more water: darker, greyer.
#if CLOUD_STYLE >= 1
        float stormDensity = 1.0 + 1.2 * rainStrength;
#else
        float stormDensity = 1.0 + 2.0 * rainStrength;
#endif
#if CLOUD_STYLE == 2
        // The side of a cloud facing the viewer is lit by the sky behind the viewer: the
        // cool anti-solar sky at sunset (warm sunlit rims, blue-grey shade), the bright sky
        // around the sun when the sun is behind the viewer. Half the sky dome above, half
        // the sky on the viewer's side.
        ambient = mix(ambient, skyIrradiance(normalize(vec3(-dir.x, 0.7, -dir.z))), 0.5);
#endif
        ambient *= 1.0 - 0.45 * rainStrength;
        groundAmbient *= 1.0 - 0.45 * rainStrength;
        lightColor *= 1.0 - 0.6 * rainStrength;
        vec3 flashPos = lightningBoltPosition.xyz;
#ifdef STORM_LIGHTNING
        vec4 storm = stormDischarge();
#endif
#if CLOUD_STYLE >= 1
        // Dense clouds are thinner than a long step: coarse steps cross the empty air,
        // and once a sample lands in a cloud the march goes back to the last empty sample
        // and continues with short steps (back to coarse after a few empty ones).
        // Otherwise the surface of the cloud depends on where each pixel's dithered
        // step falls, and shows as streaks.
        float fineLen = min(stepLen, max(stepLen * 0.25, 6.0));
        float fineJitter = r1(frameCounter & 63) - 0.5;
        float t = seg.x + dither * stepLen;
        float tPrev = seg.x;
        float dt = stepLen;
        bool fine = false;
        bool outside = true;
        int empty = 0;
        for (int i = 0; i < steps * 2; ++i) {
            if (t >= seg.y) break;
            vec3 wp = cameraPosition + dir * t;
            float map = cloudMap(wp.xz);
            float d = map > 0.0 ? cloudDensity(wp, map, true) : 0.0;
            if (d <= 0.0) {
                empty += 1;
                outside = true;
                if (fine && empty >= 4) { fine = false; dt = stepLen; }
                tPrev = t;
                t += dt;
                continue;
            }
            if (!fine) {
                fine = true;
                empty = 0;
                dt = fineLen;
                // Back to just after the last empty sample. The short steps sit on a grid
                // along the ray shared by all pixels: a random offset per pixel shows as
                // crinkled noise on the cloud surface that TAA cannot fully average out.
                // The grid moves from frame to frame (same offset for the whole screen)
                // so TAA still smooths the step pattern.
                t = (floor(tPrev / fineLen - fineJitter) + 1.0 + fineJitter) * fineLen;
                continue;
            }
            empty = 0;
            float marchLen = dt;
            if (outside) {
                // Entering the cloud between the last empty sample and this one: find the
                // surface by bisection, so it does not jump from one grid step to the next
                // (contour bands on far clouds, where the short steps are still long).
                outside = false;
                float a = tPrev, b = t;
                for (int k = 0; k < 3; ++k) {
                    float m = 0.5 * (a + b);
                    vec3 mp = cameraPosition + dir * m;
                    float mm = cloudMap(mp.xz);
                    float dm = mm > 0.0 ? cloudDensity(mp, mm, true) : 0.0;
                    if (dm > 0.0) { b = m; d = dm; map = mm; } else { a = m; }
                }
                marchLen = t - 0.5 * (a + b);
                wp = cameraPosition + dir * b;
            }
#else
        for (int i = 0; i < steps; ++i) {
            float t = seg.x + (float(i) + dither) * stepLen;
            vec3 wp = cameraPosition + dir * t;
            float map = cloudMap(wp.xz);
            if (map <= 0.0) continue;
            float d = cloudDensity(wp, map, true);
            if (d <= 0.0) continue;
            float marchLen = stepLen;
#endif
            if (firstHit < 0.0) firstHit = t;
            float sigma = d * CLOUD_EXTINCTION * stormDensity;

#if CLOUD_STYLE == 2
            float kind = cloudLastKind;
            // (No lumps to shade in the diffuse deck of a rain cloud: no erosion detail.)
            bool lightDetail = rainStrength < 0.5;
            float od = 0.0, lt = 0.0, ls = sunStep0;
            for (int j = 0; j < sunSteps; ++j) {
                vec3 lp = wp + lightDir * (lt + ls * 0.5);
                od += cloudDensity(lp, cloudMap(lp.xz), kind, lightDetail && j == 0) * ls;
                lt += ls;
                ls *= sunGrowth;
            }
            od *= CLOUD_EXTINCTION * stormDensity;
            float h = saturate((wp.y - float(CLOUD_ALTITUDE)) / float(CLOUD_THICKNESS));
            // Powder (Schneider 2015): just inside the lit surface little light has been
            // scattered towards the viewer yet, so rims and the outer shell of each lump
            // are darker than the creases between them when the sun is behind the viewer.
            // Faded out towards the sun, where the thin rims must blaze (silver lining).
            float powder = mix(1.0, 1.0 - exp(-2.0 * od), 0.5 * (1.0 - smoothstep(-0.3, 0.7, mu)));
            // A rain deck is far too thick for the octaves, yet transmits a few percent of
            // the sunlight by diffusion (two-stream: 1 / (1 + 0.75 tau (1 - g)), g ~ 0.85):
            // its thinner patches are lighter.
            float diffusion = rainStrength * 0.5 / (1.0 + 0.11 * od);
            vec3 S = lightColor * (PI * cloudSunScatter(od, ph) * powder + diffusion)
                   + cloudAmbient(ambient, groundAmbient, h, cloudTopHeight(map, kind), map);
#else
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
                   + cloudAmbient(ambient, groundAmbient, h, mix(0.3, 1.0, map), map);
#endif
#ifdef LIGHTNING_FLASH
            S += LIGHTNING_COLOR * lightningFlash(wp - cameraPosition) * exp(-distance(wp.xz - cameraPosition.xz, flashPos.xz) / 250.0) * 0.05;
#endif
#ifdef STORM_LIGHTNING
            // A discharge inside the deck: the cloud glows from within around it.
            if (storm.w > 0.0) S += stormDischargeLight(storm, wp, od); // lib/atmosphere/lightning.glsl
#endif
            float stepT = exp(-sigma * marchLen);
            scatter += T * S * (1.0 - stepT);  // albedo ~ 1: (S * sigma) * (1 - e) / sigma
            T *= stepT;
            if (T < 0.01) break;
#if CLOUD_STYLE >= 1
            tPrev = t;
            t += dt;
#endif
        }
        // Aerial perspective: far clouds melt into the sky.
        if (firstHit > 0.0) {
            float fade = exp(-firstHit / CLOUD_FADE_DIST);
            scatter *= fade;
            T = mix(1.0, T, fade);
        }
    }
#ifdef ALTOCUMULUS
    // Mid-level layer: above the cumulus (seen through them from the ground).
    {
        float ph[CLOUD_MS_OCTAVES];
        cloudPhases(dot(dir, lightDir), ph);
        vec4 ac = altocumulusLayer(dir, maxDist, lightDir, lightColor, ambient, groundAmbient, ph);
        if (cameraPosition.y > altocumulusAltitude()) {
            // Seen from above: it hides the cumulus below.
            scatter = ac.rgb + ac.a * scatter;
        } else {
            scatter += T * ac.rgb;
        }
        T *= ac.a;
    }
#endif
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
