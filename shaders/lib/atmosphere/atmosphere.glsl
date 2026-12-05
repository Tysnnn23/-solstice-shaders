// Physically based atmosphere: Rayleigh + Mie + ozone single scattering with an
// isotropic multiple-scattering approximation. Evaluated once per frame into a small
// sky-view LUT (prepare pass), never per pixel.
// References: Bruneton & Neyret 2008, Hillaire 2020 ("A Scalable and Production Ready
// Sky and Atmosphere Rendering Technique").
#ifndef SOLSTICE_ATMOSPHERE
#define SOLSTICE_ATMOSPHERE

// Distances in kilometers.
const float planetRadius     = 6360.0;
const float atmosphereRadius = 6460.0;

const vec3  rayleighScatter = vec3(5.802e-3, 13.558e-3, 33.100e-3);
const float rayleighHeight  = 8.0;
const float mieScatterBase  = 3.996e-3;
const float mieExtinctBase  = 4.440e-3;
const float mieHeight       = 1.2;
const float mieG            = 0.78;
const vec3  ozoneAbsorb     = vec3(0.650e-3, 1.881e-3, 0.085e-3);
const vec3  groundAlbedo    = vec3(0.30, 0.28, 0.25);

// Illuminance scale of the sun at the top of the atmosphere (arbitrary HDR units).
const float sunIlluminance  = 3.2;
// The moon is ~400000x dimmer in reality; games need far less contrast than that.
const float moonIlluminance = sunIlluminance * 0.0028;

// ---------------------------------------------------------------------------
// Night (NIGHT_STYLE 1). Shared by the sky LUT, the lighting, the eye adaptation and the
// display transform.

// 0 while the sun is above -1 degree (day, sunset: exactly 0, so the day is untouched),
// 1 once it is 9 degrees under the horizon (end of the nautical twilight).
float nightAmount(float sunY) {
    return smoothstep(-0.02, -0.16, sunY);
}

// Share of the full-moon light for the current phase (moonPhase: 0 = full, 4 = new).
// Lunar phase law of Allen (Astrophysical Quantities): the magnitude grows by
// 0.026 |a| + 4e-9 a^4 with the phase angle a in degrees. The opposition surge makes the
// full moon far brighter than "twice a quarter": first quarter ~1/11, crescent ~1/90.
float moonPhaseLight() {
    float a = float(moonPhase) * 45.0;
    float dm = 0.026 * a + 4.0e-9 * a * a * a * a;
    return exp2(-1.328771 * dm) * MOON_BRIGHTNESS;
}

// Light of the moonless night sky: airglow (the upper air glows faintly at ~90 km, so a
// line of sight crosses more of the layer near the horizon: van Rhijn function) plus the
// integrated starlight and the zodiacal light, nearly uniform. Jensen et al. 2001, "A
// Physically-Based Night Sky Model". Radiance in the pack's HDR units, the colour as it is
// before the eye's night vision (lib/post/night_vision.glsl) turns it blue-grey.
vec3 nightSkyGlow(vec3 dir) {
    float y = max(dir.y, 0.0);
    // van Rhijn: 1 / sqrt(1 - (R / (R + h))^2 sin^2 z), R = 6371 km, h = 90 km.
    float vanRhijn = inversesqrt(max(1.0 - 0.9723 * (1.0 - y * y), 0.02));
    // Extinction of the glow on its way down (air mass, Rozenberg 1966).
    float airMass = 1.0 / (y + 0.025 * exp(-11.0 * y));
    float glow = vanRhijn * exp(-0.03 * airMass) + 0.6;
    return vec3(0.78, 0.88, 1.0) * glow * 1.6e-5;
}

// Celestial rotation axis (matches Iris' sky rotation: Ry(-90) Rz(sunPathRotation) Rx(angle)).
vec3 celestialAxis() {
    float r = radians(sunPathRotation);
    return vec3(0.0, sin(r), cos(r));
}

float rayleighPhase(float mu) { return 0.0596831 * (1.0 + mu * mu); }

// Cornette-Shanks phase function.
float miePhase(float mu, float g) {
    float g2 = g * g;
    float denom = 1.0 + g2 - 2.0 * g * mu;
    return 0.1193662 * (1.0 - g2) * (1.0 + mu * mu) / ((2.0 + g2) * denom * sqrt(denom));
}

// Henyey-Greenstein phase function.
float hgPhase(float mu, float g) {
    float g2 = g * g;
    float denom = 1.0 + g2 - 2.0 * g * mu;
    return 0.0795775 * (1.0 - g2) / (denom * sqrt(denom));
}

// x = rayleigh, y = mie, z = ozone densities at height h (km).
vec3 atmosphereDensity(float h) {
    h = max(h, 0.0);
    return vec3(exp(-h / rayleighHeight), exp(-h / mieHeight), max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}

vec3 atmosphereExtinction(vec3 d, float mieMul) {
    return rayleighScatter * d.x + vec3(mieExtinctBase * mieMul) * d.y + ozoneAbsorb * d.z;
}

// Transmittance from p (km, planet centered) to the top of the atmosphere along dir.
vec3 transmittanceToSpace(vec3 p, vec3 dir, float mieMul, const int steps) {
    vec2 ground = raySphere(p, dir, planetRadius);
    if (ground.x > 0.0) return vec3(0.0);
    vec2 top = raySphere(p, dir, atmosphereRadius);
    float len = max(top.y, 0.0);
    float dt = len / float(steps);
    vec3 od = vec3(0.0);
    for (int i = 0; i < steps; ++i) {
        vec3 s = p + dir * (dt * (float(i) + 0.5));
        od += atmosphereDensity(length(s) - planetRadius);
    }
    return exp(-atmosphereExtinction(od * dt, mieMul));
}

// Viewer position in the atmosphere frame (km). Minecraft sea level (y=63) is at 0 m.
vec3 atmosphereViewer() {
    float alt = clamp((eyeAltitude - 63.0) * 0.001, 0.0, 20.0) + 0.0005;
    return vec3(0.0, planetRadius + alt, 0.0);
}

// Haze multiplier: rain makes the air milky.
float atmosphereMieMul() {
    return 1.0 + 4.0 * wetness + 2.0 * rainStrength;
}

// Full single-scattering raymarch along a view ray. Used by the LUT pass only.
vec3 computeSkyRadiance(vec3 ro, vec3 rd, vec3 sunDir, vec3 moonDir, vec3 sunI, vec3 moonI, float mieMul) {
    vec2 top = raySphere(ro, rd, atmosphereRadius);
    if (top.y <= 0.0) return vec3(0.0);
    vec2 ground = raySphere(ro, rd, planetRadius);
    bool hitsGround = ground.x > 0.0;
    float tMax = hitsGround ? ground.x : top.y;
    float tMin = max(top.x, 0.0);

    const int steps = 24;
    float muSun  = dot(rd, sunDir);
    float muMoon = dot(rd, moonDir);
    float phRSun = rayleighPhase(muSun),  phMSun = miePhase(muSun, mieG);
    float phRMoon = rayleighPhase(muMoon), phMMoon = miePhase(muMoon, mieG);
    const float msStrength = 0.6;  // isotropic multiple scattering approximation

    vec3 radiance = vec3(0.0);
    vec3 transmittance = vec3(1.0);
    float tPrev = tMin;
    for (int i = 0; i < steps; ++i) {
        // Quadratic distribution: more samples close to the viewer.
        float x = (float(i) + 1.0) / float(steps);
        float t = tMin + (tMax - tMin) * x * x;
        float dt = t - tPrev;
        float tMid = 0.5 * (t + tPrev);
        tPrev = t;

        vec3 p = ro + rd * tMid;
        float h = length(p) - planetRadius;
        vec3 d = atmosphereDensity(h);
        vec3 scatR = rayleighScatter * d.x;
        vec3 scatM = vec3(mieScatterBase * mieMul * d.y);
        vec3 ext = atmosphereExtinction(d, mieMul);

        vec3 tSun  = transmittanceToSpace(p, sunDir, mieMul, 8);
        vec3 tMoon = transmittanceToSpace(p, moonDir, mieMul, 6);

        vec3 inscatter = (scatR * phRSun + scatM * phMSun) * tSun * sunI
                       + (scatR * phRMoon + scatM * phMMoon) * tMoon * moonI
                       + (scatR + scatM) * msStrength * 0.0795775 * (tSun * sunI + tMoon * moonI);

        vec3 stepT = exp(-ext * dt);
        radiance += transmittance * inscatter * (1.0 - stepT) / max(ext, 1e-7);
        transmittance *= stepT;
    }

    if (hitsGround) {
        vec3 p = ro + rd * tMax;
        vec3 n = normalize(p);
        vec3 tSun  = transmittanceToSpace(p, sunDir, mieMul, 8);
        vec3 tMoon = transmittanceToSpace(p, moonDir, mieMul, 6);
        radiance += transmittance * groundAlbedo * RCP_PI
                  * (sunI * tSun * max(dot(n, sunDir), 0.0) + moonI * tMoon * max(dot(n, moonDir), 0.0));
    }
    return radiance;
}

// ---------------------------------------------------------------------------
// Sky-view LUT parameterization (world-space direction <-> [0,1]^2).
// u = azimuth, v = elevation with a square-root mapping that concentrates texels
// near the horizon. u=0 and u=1 are the same azimuth, so bilinear sampling never
// crosses a seam.
vec2 skyLutUv(vec3 dir) {
    float az = atan(dir.z, dir.x);
    float elev = asin(clamp(dir.y, -1.0, 1.0));
    float v = 0.5 + 0.5 * sign(elev) * sqrt(abs(elev) / HALF_PI);
    return vec2(az / TAU + 0.5, v);
}
vec3 skyLutDir(vec2 uv) {
    float az = (uv.x - 0.5) * TAU;
    float t = uv.y * 2.0 - 1.0;
    float elev = sign(t) * t * t * HALF_PI;
    float c = cos(elev);
    return vec3(c * cos(az), sin(elev), c * sin(az));
}

#ifdef SKY_LUT_SAMPLER
// Sky radiance (no sun disk) in a world-space direction, sampled from the LUT.
vec3 sampleSkyLut(vec3 dir) {
    vec2 uv = skyLutUv(dir);
    vec2 texel = uv * vec2(SKY_LUT_W - 1, SKY_LUT_H - 1) + 0.5;
    return textureLod(SKY_LUT_SAMPLER, texel / viewSize, 0.0).rgb;
}
// Sky as seen by the player: below the horizon the physical planet ground would show
// as a brown band past the render distance, so it is replaced by the horizon haze,
// slowly darkening downwards.
vec3 sampleSkyView(vec3 dir) {
    if (dir.y >= 0.0) return sampleSkyLut(dir);
    vec3 horizon = sampleSkyLut(normalize(vec3(dir.x, 0.0, dir.z) + vec3(0.0, 1e-3, 0.0)));
    return horizon * mix(1.0, 0.45, sqrt(saturate(-dir.y * 1.6)));
}
vec3 skyConstant(int index) {
    return texelFetch(SKY_LUT_SAMPLER, ivec2(index, SKY_CONST_ROW), 0).rgb;
}
// Cosine-convolved sky irradiance (divided by pi) for a world-space normal.
vec3 skyIrradiance(vec3 n) {
    vec3 e = skyConstant(SKYC_SH0)
           + skyConstant(SKYC_SH1) * n.x
           + skyConstant(SKYC_SH2) * n.y
           + skyConstant(SKYC_SH3) * n.z;
    return max(e, 0.0);
}
#endif

#endif
