// Camera under water, UNDERWATER_STYLE 1: the light field of the water body around the
// eye. Daylight fades with depth, each wavelength at its own rate (red is gone after a
// few blocks, blue goes far), so the view turns blue and dark towards the depths and
// bright towards the surface. The sun comes down along its refracted direction, in
// shafts that drift with the waves.
// Requires: settings, uniforms, math, noise, water_optics (and shadows.glsl with
// USE_SHADOWS for the depth of the eye).
#ifndef SOLSTICE_UNDERWATER
#define SOLSTICE_UNDERWATER

const float WATER_IOR = 1.333;
// Diffuse daylight fades with depth at this share of the extinction of the water (the
// same rate as for the lake bed seen from above, WATER_DOWNWELLING in composite_main).
const float UNDERWATER_KD = 0.8;

// Direction towards the sun (or moon) seen from under a flat surface: refracted, steeper.
// l: direction towards the light above the water.
vec3 underwaterLightDir(vec3 l) {
    vec3 a = normalize(vec3(l.x, max(l.y, 0.02), l.z));
    return -refract(-a, vec3(0.0, 1.0, 0.0), 1.0 / WATER_IOR);
}

// Medium seen from inside: the water of WATER_TYPE / WATER_CLARITY, made denser or
// clearer by UNDERWATER_FOG.
WaterMedium underwaterMedium() {
    return WaterMedium(waterAbsorption() * UNDERWATER_FOG, waterScattering() * UNDERWATER_FOG);
}

#ifdef USE_SHADOWS
// Blocks of water above a point (player space), from the shadow map: the first caster
// towards the light is a water surface (tagged in shadowcolor0, see the shadow pass); its
// distance along the light, made vertical. Whatever lies between that surface and the
// point (a submerged rock) does not matter. 0 when it is not known: dry, a caster above
// the water (cliff, tree), light too low, outside the map.
float submergedDepth(vec3 playerPos, vec3 l) {
    if (l.y < 0.05) return 0.0;
    vec3 clip = projectOrtho(shadowProjection, transformPoint(shadowModelView, playerPos));
    if (max(abs(clip.x), abs(clip.y)) >= 1.0) return 0.0;
    vec3 c = distortShadowClip(clip) * 0.5 + 0.5;
    float along = shadowDepthToBlocks(c.z - textureLod(shadowtex0, c.xy, 0.0).r);
    if (along < 0.15 || textureLod(shadowcolor0, c.xy, 0.0).a >= 0.5) return 0.0;
    return along * l.y;
}
#endif

// Blocks of water above the eye, and whether that water is open to the sky (1) or under
// cover (0: cave, overhang). Open water is found in the shadow map: the water surface
// (shadowtex0, tagged in shadowcolor0) above the eye along the light, no opaque caster
// in between. Otherwise vanilla sky light loses one level per block of water.
vec2 underwaterEye(vec3 l) {
    float sky = eyeSkyLight();
    vec2 eye = vec2(15.0 * (1.0 - sky), 0.0);
#ifdef USE_SHADOWS
    vec3 clip = projectOrtho(shadowProjection, transformPoint(shadowModelView, vec3(0.0)));
    if (max(abs(clip.x), abs(clip.y)) < 1.0 && l.y > 0.05) {
        vec3 c = distortShadowClip(clip) * 0.5 + 0.5;
        float z = c.z - 1e-4;
        float surface = textureLod(shadowtex0, c.xy, 0.0).r;
        if (surface < z && textureLod(shadowcolor0, c.xy, 0.0).a < 0.5) {
            float clear = compareOpaque(vec3(c.xy, z));
            eye = vec2(mix(eye.x, shadowDepthToBlocks(z - surface) * l.y, clear), clear);
        }
    }
#endif
    return eye;
}

// (1 - exp(-k x)) / k per channel, for any sign of k (k -> 0: x).
vec3 uwSegment(vec3 k, float x) {
    vec3 e = exp(-clamp(k * x, -30.0, 60.0));
    return mix((1.0 - e) / (k + 1e-12), vec3(x), lessThan(abs(k), vec3(1e-4)));
}

// Integral over [0, dist] of exp(-sigmaT t) * (light at depth z(t)) / (light at the eye),
// along a ray of vertical component dy from an eye eyeDepth blocks under the surface;
// the light grows as exp(k (eyeDepth - z)) on the way up, until the surface.
vec3 uwPath(vec3 sigmaT, vec3 k, float dist, float dy, float eyeDepth) {
    float toSurface = dy > 1e-3 ? max(eyeDepth, 0.0) / dy : 1e9;
    float d1 = min(dist, toSurface);
    vec3 a = sigmaT - k * dy;
    vec3 i = uwSegment(a, d1);
    if (dist > d1) i += exp(-clamp(a * d1, -30.0, 60.0)) * uwSegment(sigmaT, dist - d1);
    return i;
}

// Phase of the water for the sunlight: particles scatter mostly forward (a bright glow
// around the sun), a wider lobe keeps the shafts readable from the side.
float underwaterSunPhase(float mu) {
    return 0.5 * hgPhase(mu, 0.9) + 0.5 * hgPhase(mu, 0.35);
}

// Diffuse daylight comes from above: scattered forward, it shows looking up and much
// less looking down (backscatter).
float underwaterAmbientPhase(float dy) {
    float up = 0.5 + 0.5 * dy;
    return 0.4 + 1.1 * up * up;
}

// Radiance scattered towards the eye by `dist` blocks of water along `dir`.
// ambientEye, sunEye: diffuse light (radiance of the environment, /pi convention) and
// sunlight (irradiance / pi) at the eye; sunR: refracted direction towards the sun;
// shafts: share of the sunlight that reaches the view ray (shadows and shaft pattern).
vec3 underwaterInscatter(WaterMedium m, float dist, vec3 dir, float eyeDepth, vec3 ambientEye, vec3 sunEye,
                         vec3 sunR, vec3 shafts) {
    vec3 sigmaT = waterExtinction(m);
    // The light itself fades with depth at the rate of the plain water.
    vec3 kd = waterExtinction() * UNDERWATER_KD;
    vec3 ks = waterExtinction() / max(sunR.y, 0.3);
    vec3 amb = ambientEye * underwaterAmbientPhase(dir.y) * uwPath(sigmaT, kd, dist, dir.y, eyeDepth);
    // Irradiance / pi times the phase function: pi * p.
    float phase = min(underwaterSunPhase(dot(dir, sunR)) * PI, 4.0) * UNDERWATER_RAY_STRENGTH;
    vec3 sun = sunEye * phase * shafts * uwPath(sigmaT, ks, dist, dir.y, eyeDepth);
    return m.scattering * (amb + sun);
}

// Caustics of the sunlight under the surface. The ripples that focus the light are a
// sum of seven plane waves (wavelengths 1.3 to 4.6 blocks, directions spread, phases bent
// by slow noise so they never line up); the surface acts as a lens and the light landing
// `depth` blocks lower is concentrated by 1 / det(I - f Hessian(h)), the inverse of the
// area change of the refraction mapping (optical geometry, as WATER_CAUSTICS). The focal
// factor f saturates after a couple of blocks: the bright network of lines forms near the
// surface and then only blurs (the sun disk and the depth widen it: eps). Evaluated at
// the point of the surface the light came through, so shafts and floor patterns match.
// blur: extra softening (volumetric shafts). Mean ~1 over the receiver.
const vec4 UW_CAUSTIC_WAVES[7] = vec4[7](
    // direction (unit xz), wave number (2 pi / wavelength), phase
    vec4(0.9781, 0.2079, 1.3540, 0.3), vec4(0.2250, 0.9744, 1.7853, 1.7),
    vec4(0.7547, -0.6561, 2.1464, 4.1), vec4(-0.6157, 0.7880, 2.6719, 2.6),
    vec4(-0.1219, -0.9925, 3.2459, 5.3), vec4(0.7547, 0.6561, 4.0490, 0.9),
    vec4(-0.9659, -0.2588, 4.9717, 3.7));

// waves: how many of the waves above to sum (7; fewer, the longest first, for a cheaper
// and softer pattern).
float underwaterCaustics(vec3 worldPos, vec3 sunR, float depth, float blur, int waves) {
    depth = max(depth, 0.0);
    // Point of the surface the light reaching worldPos came through.
    vec2 q = worldPos.xz + sunR.xz * (depth / max(sunR.y, 0.3));
    float t = frameTimeCounter * WATER_WAVE_SPEED;
    vec2 warp = (vec2(valueNoise2(q * 0.17 + t * 0.03), valueNoise2(q * 0.13 + vec2(7.1, 3.3) - t * 0.025)) - 0.5) * 5.0;
    // Hessian of the ripple height field, analytic (each wave: slope amplitude 0.16).
    vec3 h = vec3(0.0); // xx, zz, xz
    for (int i = 0; i < 7; ++i) {
        if (i >= waves) break;
        vec4 w = UW_CAUSTIC_WAVES[i];
        float omega = sqrt(9.8 * w.z) * 0.35 * (1.0 + 0.1 * float(i));
        float phase = dot(w.xy, q) * w.z + omega * t + w.w + ((i & 1) == 0 ? warp.x : warp.y);
        float c = -0.16 * w.z * sin(phase);
        h += c * vec3(w.x * w.x, w.y * w.y, w.x * w.y);
    }
    float f = 2.2 * (1.0 - exp(-depth / 1.5));
    float det = (1.0 - f * h.x) * (1.0 - f * h.y) - f * f * h.z * h.z;
    float eps = 0.12 + 0.025 * depth + blur;
    // Mean of 1 / max(|det|, eps) over the plane (fitted), so the pattern keeps the light.
    float mean = 0.9 + 1.75 * exp(-depth / 5.0);
    return min(1.0 / max(abs(det), eps), 8.0) / mean;
}

// Shafts of sunlight in the water: the caustic network, softened, seen in the volume.
// Its contrast fades with depth (the lines blur, many of them overlap). Mean ~1.
float underwaterShaftPattern(vec3 worldPos, vec3 sunR, float depth, int waves) {
    float c = underwaterCaustics(worldPos, sunR, depth, 0.25, waves);
    return mix(1.0, c, mix(0.35, 1.0, exp(-max(depth, 0.0) / 12.0)));
}

#endif
