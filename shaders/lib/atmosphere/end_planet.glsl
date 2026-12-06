// The ringed gas giant of the End sky (END_PLANET), drawn analytically in the sky shader:
// a sphere and the plane of its rings, both at infinity (the sky is a set of directions:
// the planet sits at distance 1 along END_PLANET_DIR, its radius is the sine of its
// angular radius). One distant star lights it from a fixed direction.
//  - Sphere: Minnaert limb darkening, a soft twilight terminator reddened by the long
//    path through the haze, a thin lit haze at the limb, zonal bands torn by turbulence,
//    a blue-grey polar hood, the shadow of the rings and the faint ringshine on the night
//    side.
//  - Rings: radial optical depth profile in the spirit of Saturn's (faint D and C rings,
//    dense B ring, Cassini division, A ring with the Encke gap, narrow F ring), fine
//    ringlets, single-scattering photometry of a particle layer (lit face, or light
//    diffusing through the unlit face), forward scattering of the dusty rings when the
//    star is behind them, and the shadow of the planet across them.
//  - Anti-aliasing: every edge and every fine band is filtered over the analytic pixel
//    footprint (no derivatives: the sky is shaded in non-uniform control flow), so the
//    rings neither shimmer nor alias under the TAA jitter.
// Requires: settings, uniforms, math, noise, dimension_fog.glsl (End flash).
#ifndef SOLSTICE_END_PLANET
#define SOLSTICE_END_PLANET

#if defined WORLD_END && defined END_PLANET
// Fixed sky geometry (world space, unit vectors). The planet hangs 30 degrees above the
// horizon over the main island as seen from the exit portal platform (towards -x); its
// spin axis is tilted towards the viewer so the rings open by 24 degrees; the star lights
// it from the right at a 60 degree phase angle (gibbous), 12 degrees above the ring plane
// (lit face seen): the shadow of the rings falls on the disk just above the near arc.
const vec3 END_PLANET_DIR  = vec3(-0.8138, 0.5000, 0.2962);
const vec3 END_RING_NORMAL = vec3(0.8358, 0.5491, -0.0038);
const vec3 END_STAR_DIR    = vec3(0.2509, -0.0182, -0.9678);
// Screen frame around the planet (right, up) for placing the moon.
const vec3 END_PLANET_RIGHT = vec3(-0.3420, 0.0, -0.9397);
const vec3 END_PLANET_UP    = vec3(0.4698, 0.8660, -0.1710);

const float END_PLANET_RADIUS = 0.13 * END_PLANET_SIZE;   // sine of the angular radius
const float END_RING_INNER = 1.11;                        // ring radii in planet radii
const float END_RING_OUTER = 2.34;
// Irradiance of the star at the planet (divided by pi, like every light in Solstice).
// Dimmer than the light of the island: the planet is a backdrop, not a second sun.
const vec3 END_STAR_LIGHT = vec3(1.0, 0.96, 0.90) * 0.22;

// Palette (linear albedos): pale zone, dark belt, warm belt, polar hood, rings (bright,
// grey inner rings).
#if END_PLANET_COLOR == 1
const vec3 END_PLANET_ZONE = vec3(0.80, 0.74, 0.90);
const vec3 END_PLANET_BELT = vec3(0.46, 0.36, 0.62);
const vec3 END_PLANET_WARM = vec3(0.66, 0.50, 0.74);
const vec3 END_PLANET_POLE = vec3(0.38, 0.42, 0.62);
const vec3 END_RING_COLOR  = vec3(0.80, 0.76, 0.86);
const vec3 END_RING_GREY   = vec3(0.52, 0.50, 0.58);
#elif END_PLANET_COLOR == 2
const vec3 END_PLANET_ZONE = vec3(0.70, 0.84, 0.84);
const vec3 END_PLANET_BELT = vec3(0.36, 0.56, 0.62);
const vec3 END_PLANET_WARM = vec3(0.52, 0.70, 0.70);
const vec3 END_PLANET_POLE = vec3(0.34, 0.46, 0.64);
const vec3 END_RING_COLOR  = vec3(0.76, 0.79, 0.80);
const vec3 END_RING_GREY   = vec3(0.50, 0.53, 0.55);
#else
const vec3 END_PLANET_ZONE = vec3(0.84, 0.74, 0.56);
const vec3 END_PLANET_BELT = vec3(0.56, 0.42, 0.27);
const vec3 END_PLANET_WARM = vec3(0.74, 0.56, 0.34);
const vec3 END_PLANET_POLE = vec3(0.44, 0.47, 0.52);
const vec3 END_RING_COLOR  = vec3(0.84, 0.76, 0.63);
const vec3 END_RING_GREY   = vec3(0.54, 0.51, 0.47);
#endif

// Mean radiance of the disk (gibbous, banded) and its solid angle: the planet as a light
// source for the island (planetshine) and the haze around it.
const vec3 END_PLANET_MEAN = END_STAR_LIGHT * (END_PLANET_ZONE + END_PLANET_BELT) * 0.5 * 0.55;
const float END_PLANET_SOLID_ANGLE = 3.14159265 * END_PLANET_RADIUS * END_PLANET_RADIUS;

// ---------------------------------------------------------------- helpers
// Henyey-Greenstein phase normalized to a mean of 1 over the sphere.
float endHG(float c, float g) {
    float d = 1.0 + g * g - 2.0 * g * c;
    return (1.0 - g * g) / (d * sqrt(d));
}

float endNoise1(float x) {
    float i = floor(x);
    float f = x - i;
    f = f * f * (3.0 - 2.0 * f);
    uint c = uint(int(i) + 65536);
    return mix(hash11(c), hash11(c + 1u), f);
}

// A band [a, b] with edges smoothed over e.
float endBand(float r, float a, float b, float e) {
    return smoothstep(a - e, a + e, r) - smoothstep(b - e, b + e, r);
}

// Weight of a detail of the given frequency (cycles per unit) over a footprint w: fades
// out before the Nyquist limit instead of aliasing.
float endDetail(float freq, float w) {
    return 1.0 - smoothstep(0.12, 0.45, freq * w);
}

// Normal optical depth of the rings at radius r (planet radii), averaged over a radial
// footprint w. dust: share of fine dust (forward scattering) in the ring there.
float endRingDepth(float r, float w, out float dust) {
    float e = max(w, 0.003);
    float d = endBand(r, 1.11, 1.235, e);   // D ring
    float c = endBand(r, 1.235, 1.525, e);  // C ring
    float bi = endBand(r, 1.525, 1.64, e);  // inner B ring
    float b = endBand(r, 1.64, 1.95, e);    // B ring core
    float cd = endBand(r, 1.95, 2.025, e);  // Cassini division
    float a = endBand(r, 2.025, 2.27, e);   // A ring
    float f = endBand(r, 2.322, 2.330, e);  // F ring (narrow: its mean is kept when blurred)

    // Ringlets: irregular radial structure at several scales, filtered by the footprint.
    float n1 = endNoise1(r * 38.0) - 0.5;
    float n2 = endNoise1(r * 110.0 + 7.0) - 0.5;
    float n3 = endNoise1(r * 330.0 + 3.0) - 0.5;
    float n4 = endNoise1(r * 900.0 + 11.0) - 0.5;
    float rough = n1 * endDetail(38.0, w) + 0.8 * n2 * endDetail(110.0, w)
                + 0.6 * n3 * endDetail(330.0, w) + 0.45 * n4 * endDetail(900.0, w);
    // Plateaus of the outer C ring, a dense ringlet in the outer Cassini division.
    float plateaus = smoothstep(0.55, 0.7, endNoise1(r * 60.0 + 1.0)) * endDetail(60.0, w) * 0.12;
    float cRinglet = endBand(r, 2.005, 2.015, e);

    float tau = 0.012 * d
              + c * (0.08 + plateaus) * (1.0 + 0.9 * rough)
              + bi * 0.95 * (1.0 + 0.6 * rough)
              + b * 2.1 * (1.0 + 0.55 * rough)
              + cd * (0.09 + 0.6 * cRinglet) * (1.0 + 0.8 * rough)
              + a * 0.5 * (1.0 + 0.5 * rough)
              + 0.4 * f;
    // Gaps of the A ring: Encke (2.214) and Keeler (2.265), averaged when unresolved.
    // (A blurred band keeps its integral: an unresolved gap only dims its neighbourhood.)
    float encke = endBand(r, 2.211, 2.217, e);
    float keeler = endBand(r, 2.2635, 2.2665, e);
    tau *= 1.0 - 0.9 * saturate(encke + keeler);
    dust = saturate(d + f + 0.35 * cd + 0.15 * c + 0.08);
    return max(tau, 0.0);
}

// Ring albedo (colour) at radius r: grey inner rings, bright icy B and A rings.
vec3 endRingAlbedo(float r) {
    float icy = smoothstep(1.45, 1.6, r) * (1.0 - 0.25 * smoothstep(1.93, 2.0, r));
    float tone = 0.85 + 0.3 * endNoise1(r * 23.0);
    return mix(END_RING_GREY * 0.55, END_RING_COLOR, icy) * tone;
}

// Fraction of the star seen from p (no planet: 1).
float endPlanetShadow(vec3 p) {
    vec3 c = END_PLANET_DIR - p;
    float b = dot(c, END_STAR_DIR);
    if (b <= 0.0) return 1.0;
    float d = sqrt(max(dot(c, c) - b * b, 0.0));
    // Penumbra: the star has a small angular size, the upper haze softens the edge.
    return smoothstep(END_PLANET_RADIUS * 0.975, END_PLANET_RADIUS * 1.05, d);
}

// Planet (and rings, and moon) over the sky behind them. pixelAngle: angular size of a
// pixel (radians).
vec3 endPlanetOver(vec3 sky, vec3 dir, float pixelAngle) {
    const vec3 C = END_PLANET_DIR;
    const vec3 Nr = END_RING_NORMAL;
    const vec3 L = END_STAR_DIR;
    const float R = END_PLANET_RADIUS;
    float pa = max(pixelAngle, 1e-5);

    float b = dot(dir, C);
    if (b <= 0.0) return sky;
    float d2 = max(1.0 - b * b, 0.0);
    float dist = sqrt(d2);                        // sine of the angle to the planet centre
    // Far from the planet, its rings and its moon: nothing to draw.
    if (dist > R * 3.4) return sky;

    // ---- sphere: coverage of the pixel, hit point (limb point when it misses).
    float cover = saturate((R - dist) / pa + 0.5);
    float disc = R * R - d2;
    float tPlanet = disc > 0.0 ? b - sqrt(disc) : b;
    vec3 N = normalize(dir * tPlanet - C);
    float mu0 = dot(N, L);
    float mu = max(dot(N, -dir), 0.0);

    vec3 planet = vec3(0.0);
    vec3 ringL = vec3(0.0);
    float ringT = 1.0;
    float ringFront = 1.0;
    float muR0 = dot(L, Nr);           // star elevation over the ring plane (sine)

#ifdef END_PLANET_RINGS
    // ---- ring plane hit
    float dn = dot(dir, Nr);
    float tRing = dot(C, Nr) / (abs(dn) > 1e-5 ? dn : 1e-5);
    vec3 q = dir * tRing - C;
    float rr = length(q) / R;
    bool ringHit = tRing > 0.0 && rr > END_RING_INNER - 0.05 && rr < END_RING_OUTER + 0.05;
    if (ringHit) {
        // Radial footprint of the pixel: gradient of the ring radius with the direction.
        vec3 u = q / max(length(q), 1e-6);
        vec3 g = (tRing / R) * (u - Nr * (dot(dir, u) / dn));
        g -= dir * dot(g, dir);
        float w = length(g) * pa;

        float dust;
        float tau = endRingDepth(rr, w, dust);
        float muV = max(abs(dn), 1e-3);
        float muL = max(abs(muR0), 1e-3);
        ringT = exp(-tau / muV);
        if (tau > 1e-5) {
            vec3 albedo = endRingAlbedo(rr);
            float cosScatter = dot(dir, L);
            // Icy particles scatter backwards, the dust strongly forwards.
            float phase = mix(endHG(cosScatter, -0.3), endHG(cosScatter, 0.72), dust);
            float I;
            if (dn * muR0 < 0.0) {
                // Lit face: single scattering, with a gain for the multiple scattering of
                // the dense, bright layers.
                I = muL / (muL + muV) * (1.0 - exp(-tau * (1.0 / muL + 1.0 / muV))) * (0.3 + 0.9 * (1.0 - exp(-tau)));
            } else {
                // Unlit face: light diffusing through the layer (dense rings go dark).
                float dm = muV - muL;
                I = abs(dm) > 1e-3 ? muL / dm * (exp(-tau / muV) - exp(-tau / muL)) : tau / muV * exp(-tau / muV);
                I *= 0.25;
            }
            float lit = endPlanetShadow(dir * tRing);
            ringL = END_STAR_LIGHT * albedo * phase * max(I, 0.0) * lit;
        }
        // Fade the very edges of the ring system smoothly.
        float edge = smoothstep(END_RING_INNER - 0.05, END_RING_INNER, rr) * (1.0 - smoothstep(END_RING_OUTER - 0.01, END_RING_OUTER + 0.05, rr));
        ringL *= edge;
        ringT = mix(1.0, ringT, edge);
        ringFront = tRing < tPlanet ? 1.0 : 0.0;
    }
#endif

    if (cover > 0.0) {
        // ---- bands: latitude on the spin axis, warped by turbulence elongated along the
        // zones (noise in a frame stretched along the latitude).
        float lat = dot(N, Nr);
        vec3 e1 = normalize(cross(Nr, vec3(0.0, 0.0, 1.0)));
        vec3 e2 = cross(Nr, e1);
        vec3 s = vec3(dot(N, e1), dot(N, e2), lat);
        // Footprint of a pixel in latitude (foreshortened at the limb).
        float wl = pa / (R * max(mu, 0.08));
        float turb = (valueNoise3(s * vec3(3.0, 3.0, 22.0)) - 0.5) * endDetail(3.5, wl)
                   + 0.5 * (valueNoise3(s * vec3(9.0, 9.0, 60.0) + 4.0) - 0.5) * endDetail(9.5, wl);
        float latw = lat + turb * 0.035;
        float bands = 0.5
                    + 0.30 * sin(latw * 17.0 + 0.8) * endDetail(17.0 / 6.283, wl)
                    + 0.18 * sin(latw * 41.0 + 2.1) * endDetail(41.0 / 6.283, wl)
                    + 0.10 * sin(latw * 93.0 + 0.4) * endDetail(93.0 / 6.283, wl)
                    + 0.06 * sin(latw * 197.0 + 1.7) * endDetail(197.0 / 6.283, wl);
        bands = saturate(bands + turb * 0.4);
        // Pale equatorial zone, warm mid-latitude belts, blue-grey polar hood.
        float alat = abs(latw);
        vec3 albedo = mix(END_PLANET_BELT, END_PLANET_ZONE, bands);
        albedo = mix(albedo, END_PLANET_WARM * (0.8 + 0.4 * bands), smoothstep(0.25, 0.5, alat) * (1.0 - smoothstep(0.62, 0.8, alat)) * 0.6);
        albedo = mix(albedo, END_PLANET_ZONE * 1.05, (1.0 - smoothstep(0.0, 0.12, alat)) * 0.5);
        albedo = mix(albedo, END_PLANET_POLE * (0.85 + 0.3 * bands), smoothstep(0.72, 0.9, alat));

        // ---- light: soft terminator, Minnaert limb darkening (k = 1.15).
        float lit = smoothstep(-0.06, 0.12, mu0) * max(mu0 + 0.04, 0.0) / 1.04;
        float limb = pow(max(mu, 0.02), 0.15);
        vec3 twilight = mix(vec3(1.0, 0.62, 0.38), vec3(1.0), smoothstep(0.0, 0.3, mu0));
        float ringShadow = 1.0;
#ifdef END_PLANET_RINGS
        // Shadow of the rings on the cloud tops.
        vec3 hp = dir * tPlanet;
        float sd = dot(C - hp, Nr) / (abs(muR0) > 1e-4 ? muR0 : 1e-4);
        if (sd > 0.0) {
            float rs = length(hp + L * sd - C) / R;
            if (rs > END_RING_INNER - 0.02 && rs < END_RING_OUTER + 0.02) {
                float unusedDust;
                // Blurred by the size of the star and by the pixel footprint on the disk.
                float tauS = endRingDepth(rs, max(0.012, 1.5 * pa / (R * max(mu, 0.1))), unusedDust);
                ringShadow = mix(1.0, exp(-tauS / max(abs(muR0), 0.02)), 0.92);
            }
        }
#endif
        planet = albedo * END_STAR_LIGHT * lit * limb * twilight * ringShadow;
#ifdef END_PLANET_RINGS
        // Ringshine on the night side: the lit face of the rings lights the hemisphere on
        // its side of the ring plane.
        float side = dot(N, Nr) * sign(muR0);
        planet += albedo * END_STAR_LIGHT * 0.035 * saturate(side) * (1.0 - smoothstep(-0.1, 0.2, mu0));
#endif
        // Thin haze at the limb, lit by the star (bluish, scatters forwards a little).
        float rim = pow(1.0 - mu, 5.0) * saturate(mu0 + 0.2) / 1.2;
        planet += END_STAR_LIGHT * mix(END_PLANET_ZONE, vec3(0.7, 0.8, 1.0), 0.5) * rim * 0.35 * (0.6 + 0.4 * endHG(dot(dir, L), 0.5));
        // End flashes light the disk for a moment.
        planet += albedo * END_FLASH_COLOR * endFlash() * saturate(dot(N, endFlashDir())) * 0.06;
    }
    // Faint haze glow just outside the lit limb (the disk does not end on a hard line).
    float outside = max(dist - R, 0.0) / R;
    vec3 halo = END_STAR_LIGHT * END_PLANET_ZONE * 0.06 * exp(-outside * 40.0) * saturate(mu0 + 0.15) * (1.0 - cover);

    // ---- moon: a small icy moon off the ring tips, lit by the same star.
    vec3 moonDir = normalize(C + (END_PLANET_RIGHT * 2.75 + END_PLANET_UP * 1.0) * R);
    float mR = R * 0.055;
    float mb = dot(dir, moonDir);
    float md = sqrt(max(1.0 - mb * mb, 0.0));
    float mCover = saturate((mR - md) / pa + 0.5);
    vec3 moon = vec3(0.0);
    if (mCover > 0.0) {
        float mdisc = mR * mR - md * md;
        vec3 mN = normalize(dir * (mdisc > 0.0 ? mb - sqrt(mdisc) : mb) - moonDir);
        moon = vec3(0.78, 0.77, 0.80) * END_STAR_LIGHT * smoothstep(-0.05, 0.1, dot(mN, L)) * max(dot(mN, L), 0.0);
    }

    // ---- composite: sky, then the ring behind the planet or the planet behind the ring.
    vec3 col = mix(sky, moon, mCover) + halo;
    if (ringFront > 0.5) {
        col = mix(col, planet, cover);
        col = col * ringT + ringL;
    } else {
        col = col * ringT + ringL;
        col = mix(col, planet, cover);
    }
    return col;
}
#endif

#endif
