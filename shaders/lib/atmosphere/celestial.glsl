// Sun disk, moon with phases, procedural star field. All in HDR radiance units
// consistent with atmosphere.glsl.
#ifndef SOLSTICE_CELESTIAL
#define SOLSTICE_CELESTIAL

const float sunAngularRadius  = 0.0085; // rad, ~2x the real sun so it reads at 1080p
const float moonAngularRadius = 0.0110;

// Sun disk radiance with limb darkening. `transmittance` = view-ray transmittance.
vec3 sunDisk(vec3 dir, vec3 sunDir, vec3 transmittance) {
    float r = sunAngularRadius * SUN_SIZE;
    float cosR = cos(r);
    float mu = dot(dir, sunDir);
    if (mu < cos(r * 1.15)) return vec3(0.0);
    float dist = acos(clamp(mu, -1.0, 1.0)) / r;          // 0 at center, 1 at the edge
    float edge = 1.0 - smoothstep(0.92, 1.08, dist);       // anti-aliased edge
    float limbMu = sqrt(max(1.0 - dist * dist, 0.0));
    vec3 limb = pow(vec3(limbMu), vec3(0.397, 0.503, 0.652)); // per-channel limb darkening
    float solidAngle = TAU * (1.0 - cosR);
    vec3 radiance = vec3(sunIlluminance) / solidAngle * limb * edge;
    return min(radiance * transmittance, vec3(30000.0));
}

// Moon: a lit sphere. Minecraft always places the moon opposite the sun, so the
// phase comes from the moonPhase uniform (0 = full, 4 = new).
vec3 moonDisk(vec3 dir, vec3 moonDir, vec3 transmittance) {
    float r = moonAngularRadius * SUN_SIZE;
    float mu = dot(dir, moonDir);
    if (mu < cos(r * 1.1)) return vec3(0.0);

    // Local frame on the moon disk.
    vec3 up = abs(moonDir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 tx = normalize(cross(up, moonDir));
    vec3 ty = cross(moonDir, tx);
    vec2 p = vec2(dot(dir, tx), dot(dir, ty)) / sin(r);
    float d2 = dot(p, p);
    float edge = 1.0 - smoothstep(0.90, 1.0, sqrt(d2));
    if (edge <= 0.0) return vec3(0.0);
    vec3 n = vec3(p, sqrt(max(1.0 - d2, 0.0)));

    float phaseAngle = float(moonPhase) * (PI / 4.0);
    vec3 lightDir = vec3(sin(phaseAngle), 0.0, cos(phaseAngle));
    float lit = smoothstep(-0.05, 0.12, dot(n, lightDir));

    // Maria and craters: cheap layered value noise on the disk.
    float maria = valueNoise2(p * 2.2 + 7.0) * 0.6 + valueNoise2(p * 5.0 + 3.0) * 0.4;
    float albedo = mix(0.55, 1.0, smoothstep(0.35, 0.65, maria));
    albedo *= 0.85 + 0.15 * valueNoise2(p * 18.0);

    float solidAngle = TAU * (1.0 - cos(r));
    vec3 radiance = vec3(moonIlluminance * 2.5 / solidAngle) * albedo * lit * edge;
    // A faint earthshine keeps the dark side barely visible.
    radiance += vec3(moonIlluminance * 0.015 / solidAngle) * albedo * edge;
    return radiance * transmittance;
}

// Direction expressed in the rotating celestial frame, so stars follow the sky.
vec3 toCelestialFrame(vec3 dir, vec3 sunDir) {
    vec3 axis = celestialAxis();
    vec3 s = normalize(sunDir - axis * dot(sunDir, axis));
    vec3 t = cross(axis, s);
    return vec3(dot(dir, axis), dot(dir, s), dot(dir, t));
}

vec3 starField(vec3 dir, vec3 sunDir) {
#ifdef STARS
    vec3 p = toCelestialFrame(dir, sunDir) * 260.0;
    vec3 cell = floor(p);
    uvec3 c = uvec3(ivec3(cell) + 4096);
    vec3 h = hash33(c);
    float presence = step(1.0 - 0.06 * STAR_AMOUNT, hash13(c + 17u));
    vec3 starPos = cell + 0.25 + h * 0.5;
    float d = length(p - starPos);
    float magnitude = pow(hash13(c + 31u), 6.0);
    float star = exp(-d * d * 22.0) * presence * (0.15 + magnitude * 2.0);
    // Subtle twinkle.
    star *= 0.8 + 0.2 * sin(frameTimeCounter * (2.0 + h.x * 3.0) + h.y * TAU);
    // Naked-eye stars look mostly white to blue-white; only a few read as orange.
    vec3 color = blackbody(mix(4500.0, 11000.0, h.z));
    return color * star * 0.008 * sunIlluminance;
#else
    return vec3(0.0);
#endif
}

#if NIGHT_STYLE == 1
// Star field of NIGHT_STYLE 1. Each star carries a flux (radiance x solid angle) drawn
// from the counts of the real sky: the number of stars brighter than a flux F grows as
// F^-1.25 (three times more stars per magnitude), so a few bright ones stand among many
// faint ones. Each star is drawn as a Gaussian at least one pixel wide that keeps its flux
// whatever the resolution: fine points that neither shimmer nor vanish between pixels.
// Scintillation grows near the horizon (more air crossed). pixelAngle: angular size of a
// pixel (radians). Stars a brighter sky hides fade by themselves: they are added to it.
vec3 starFieldNight(vec3 dir, vec3 sunDir, float pixelAngle) {
#ifdef STARS
    const float cells = 150.0;                       // grid cells per radian
    vec3 p = toCelestialFrame(dir, sunDir) * cells;
    vec3 cell = floor(p);
    uvec3 c = uvec3(ivec3(cell) + 4096);
    if (hash13(c + 17u) > 0.075 * STAR_AMOUNT) return vec3(0.0);
    vec3 h = hash33(c);
    // Kept in the middle of its cell so its blur is never cut by the cell edge.
    vec3 starPos = cell + 0.3 + h * 0.4;
    float d = length(p - starPos) / cells;           // angular distance (rad)
    float sigma = max(0.55 * pixelAngle, 2.5e-4);
    if (d > 3.5 * sigma) return vec3(0.0);
    // Flux: power law F = Fmin u^-0.8, the brightest clamped.
    float u = max(hash13(c + 31u), 1e-4);
    float flux = min(2.2e-9 * pow(u, -0.8), 1.2e-6);
    float star = flux / (TAU * sigma * sigma) * exp(-0.5 * d * d / (sigma * sigma));
    // Scintillation: irregular, faster and deeper low in the sky.
    float low = 1.0 - saturate(dir.y);
    float amp = 0.12 + 0.45 * low * low * low * low;
    float t = frameTimeCounter;
    float tw = sin(t * (3.0 + h.x * 5.0) + h.y * TAU) * 0.6 + sin(t * (7.0 + h.z * 6.0) + h.x * 17.0) * 0.4;
    star *= max(1.0 + amp * tw, 0.0);
    // Colour: blackbody from cool orange giants to hot blue stars, most of them white.
    vec3 color = blackbody(mix(3400.0, 12000.0, pow(hash13(c + 53u), 0.7)));
    return color / max(luminance(color), 1e-4) * star;
#else
    return vec3(0.0);
#endif
}

// Radiance of the brightest part of the moon disk (moonDisk above).
float moonDiskPeak() {
    float r = moonAngularRadius * SUN_SIZE;
    return moonIlluminance * 2.5 / (TAU * (1.0 - cos(r)));
}

// Glow of the moon as the eye sees it at night. Right around the disk, the light
// scattered in the eye: it follows the disk as the eye sees it (discScale, its local
// adaptation), a third of it at the limb. Then the light scattered by the haze: a soft
// glow of a few degrees and a faint aureole of about ten (forward scattering by the
// aerosols, more of it in humid air), relative to the true moonlight like the sky around.
// All follow the lit share of the moon (phase), dimmed by the air in front of it.
vec3 moonGlowNight(vec3 dir, vec3 moonDir, vec3 transmittance, float phaseLight, float haze, float discScale) {
    float x = 1.0 - dot(dir, moonDir);
    if (x > 0.12) return vec3(0.0);
    float flux = moonIlluminance * 2.5 * phaseLight;  // what the disk sends (moonDisk)
    float eye = moonDiskPeak() * discScale * phaseLight * 0.35 * exp(-9000.0 * x);
    float halo = 0.0012 * (0.5 + 2.0 * haze) * (900.0 / TAU) * exp(-900.0 * x);
    float aureole = 0.0016 * (1.0 + 3.0 * haze) * (70.0 / TAU) * exp(-70.0 * x);
    return transmittance * (eye + flux * (halo + aureole));
}
#endif

#endif
