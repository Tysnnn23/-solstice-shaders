// Participating media of the Nether and the End (extinction per block), shared by the
// volumetric pass (composite_vl.glsl) and the analytic fallback (fog.glsl).
// Requires: settings, uniforms, math, noise, color.
#ifndef SOLSTICE_DIMENSION_FOG
#define SOLSTICE_DIMENSION_FOG

// ------------------------------------------------------------------ Nether
#ifdef WORLD_NETHER
const float NETHER_LAVA_LEVEL = 31.0;  // vanilla lava ocean surface

// Hue of the haze: vanilla fogColor already follows the Nether biome (red wastes,
// crimson forest, teal warped forest, blue soul sand valley, grey basalt deltas) and is
// smoothed between biomes. Max channel normalized to 1.
vec3 netherFogTint() {
    vec3 c = srgbToLinear(fogColor);
    return c / max(maxOf(c), 1e-3);
}

// Thin haze everywhere, a thick layer hugging the lava ocean, drifting smoke.
float netherFogDensity(vec3 worldPos) {
    float h = worldPos.y - NETHER_LAVA_LEVEL;
    float d = 0.0022 + 0.022 * exp(-max(h, 0.0) / 5.0);
  #ifdef NETHER_SMOKE
    // Hot air rises: the noise scrolls upwards and drifts slowly.
    vec3 p = worldPos * vec3(0.03, 0.045, 0.03) + vec3(frameTimeCounter * 0.012, -frameTimeCounter * 0.035, 0.0);
    float n = valueNoise3(p) * 0.65 + valueNoise3(p * 2.7 + 5.1) * 0.35;
    d *= 0.25 + 1.5 * smoothstep(0.25, 0.75, n);
  #endif
    return d * NETHER_FOG_DENSITY;
}

// Light of the lava ocean scattered back by the haze above it (radiance, isotropic).
// Blackbody ~1700 K (the coolest the approximation allows), pushed towards red.
// Artistic choice: the glow fades where the haze is cold (soul sand valley, warped
// forest), so those biomes keep their own color instead of turning brown.
vec3 netherLavaGlow(float worldY) {
    vec3 lava = blackbody(1700.0) * vec3(1.0, 0.75, 0.55);
    float warmth = mix(0.3, 1.0, saturate(netherFogTint().r * 1.4 - 0.2));
    return lava * (NETHER_LAVA_GLOW * 0.022 * warmth) * exp(-max(worldY - NETHER_LAVA_LEVEL, 0.0) / 12.0);
}

  #if NETHER_STYLE == 1
// ---------------------------------------------------------------- Deep Nether
// NETHER_STYLE 1. The cavern is filled with a haze that is thin around the eye and piles
// up with distance in large drifting banks, so near rocks stay crisp and far pillars
// fade in layers. The lava ocean is the main light: a hot mist glows over it, and its
// light, dimmed by the haze it crosses, reaches the walls and the ceilings from below.

// Molten lava seen as a light source (luminance 1): deep orange.
vec3 netherLavaColor() {
    return blackbody(1700.0) * vec3(1.0, 0.72, 0.5);
}

// How much the lava light shows in the biome: full in the red biomes (wastes, crimson
// forest), dimmer where the haze is cold (soul sand valley, warped forest) or grey
// (basalt deltas), so their own colour keeps the upper hand.
float netherWarmth() {
    vec3 c = netherFogTint();
    return mix(0.45, 1.0, saturate((c.r - max(c.g, c.b)) * 1.5 + 0.3));
}

// Scattering colour of the haze: halfway to the biome tint, and dark (ash and soot
// absorb about half of the light they meet), so the far haze reads deep red, not as a
// bright wall, and the lit rocks keep their contrast against it.
vec3 netherHazeAlbedo() {
    return mix(vec3(1.0), netherFogTint(), 0.5) * 0.55;
}

// Mean extinction of the haze banks per block (before NETHER_FOG_DENSITY).
const float NETHER_HAZE_SIGMA = 0.011;

// Clearer air around the eye: the haze thins to 40 % within a couple of blocks and is
// whole from 18 blocks on (a linear ramp), so the rocks nearby keep their colours and the
// layers of haze pile up only with distance. t: distance along the view ray.
float netherNearClear(float t) {
    return 0.4 + 0.6 * saturate((t - 2.0) / 16.0);
}
// Integral of netherNearClear from 0 to t (analytic fog).
float netherNearClearIntegral(float t) {
    if (t <= 2.0) return 0.4 * t;
    if (t <= 18.0) return 0.8 + 0.4 * (t - 2.0) + 0.6 * sqr(t - 2.0) / 32.0;
    return 12.0 + (t - 18.0);
}
// Hot mist over the lava ocean: a thin dense sheet and a taller, thinner glow.
const float NETHER_MIST_LOW = 0.016;
const float NETHER_MIST_LOW_H = 3.5;
const float NETHER_MIST_HIGH = 0.006;
const float NETHER_MIST_HIGH_H = 16.0;

// Extinction per block at a world position.
float netherHazeDensity(vec3 worldPos) {
    float h = max(worldPos.y - NETHER_LAVA_LEVEL, 0.0);
    float mist = NETHER_MIST_LOW * exp(-h / NETHER_MIST_LOW_H) + NETHER_MIST_HIGH * exp(-h / NETHER_MIST_HIGH_H);
    // Banks of haze some forty blocks across, drifting slowly: the depth layers.
    vec3 q = worldPos * vec3(0.018, 0.03, 0.018) + vec3(frameTimeCounter * 0.006, -frameTimeCounter * 0.004, frameTimeCounter * 0.004);
    float banks = 0.3 + 1.4 * smoothstep(0.2, 0.8, valueNoise3(q));
    float d = NETHER_HAZE_SIGMA * NETHER_HAZE_DEPTH * banks + mist;
    #ifdef NETHER_SMOKE
    // Wisps of smoke rising in the hot air.
    vec3 p = worldPos * vec3(0.05, 0.07, 0.05) + vec3(frameTimeCounter * 0.015, -frameTimeCounter * 0.05, 0.0);
    float n = valueNoise3(p) * 0.65 + valueNoise3(p * 2.7 + 5.1) * 0.35;
    d *= 0.45 + 1.1 * smoothstep(0.3, 0.75, n);
    #endif
    return d * NETHER_FOG_DENSITY;
}

// Light of the lava ocean in the haze at height worldY (radiance, isotropic): strong in
// the mist right over the lava, a faint glow high up. Same option as the classic glow.
vec3 netherLavaLight(float worldY) {
    float h = max(worldY - NETHER_LAVA_LEVEL, 0.0);
    return netherLavaColor() * (NETHER_LAVA_GLOW * netherWarmth() * (0.06 * exp(-h / 6.0) + 0.008 * exp(-h / 30.0)));
}

// Light scattered by the haze at height worldY, block lights aside. ambient: the
// dimension ambient (sky constants).
vec3 netherHazeRadiance(vec3 ambient, float worldY) {
    return (ambient * 0.6 + netherLavaLight(worldY)) * netherHazeAlbedo();
}

// The haze seen to the end of the view (sky background and border fog): mostly the
// haze within a few dozen blocks along the ray, so its height follows the direction.
// Looking down: the glowing mist of the lava ocean; looking up: the dim upper haze.
vec3 netherHazeFar(vec3 ambient, vec3 dir) {
    return netherHazeRadiance(ambient, cameraPosition.y + dir.y * 48.0);
}

// Irradiance (divided by pi) the lava ocean sends to a surface of normal n at height
// worldY: a glowing plane below, seen through the haze. E/pi = L (1 - n.y) / 2 for a
// uniform lower hemisphere: ceilings get it all, walls half, floors none.
vec3 netherLavaBounce(vec3 n, float worldY) {
    float h = max(worldY - NETHER_LAVA_LEVEL, 0.0);
    float below = saturate(0.5 - 0.5 * n.y);
    return netherLavaColor() * (NETHER_LAVA_LIGHT * netherWarmth() * below * (0.03 * exp(-h / 8.0) + 0.025 * exp(-h / 80.0)));
}
  #endif
#endif

// ------------------------------------------------------------------ End
#ifdef WORLD_END
// Scattering albedo of the End haze: violet.
const vec3 END_FOG_TINT = vec3(0.62, 0.46, 1.0);
const vec3 END_FLASH_COLOR = vec3(0.72, 0.42, 1.0);

// Layers of violet haze: a thick one in the void under the islands, thinner ones above,
// their altitude wavering with position.
float endFogDensity(vec3 worldPos) {
    vec2 w = vec2(valueNoise2(worldPos.xz * 0.011), valueNoise2(worldPos.xz * 0.031 + 7.3)) - 0.5;
    float y = worldPos.y + w.x * 16.0 + w.y * 5.0;
    float layers = 0.010 * exp(-sqr((y - 36.0) / 14.0))
                 + 0.004 * exp(-sqr((y - 86.0) / 6.0))
                 + 0.002 * exp(-sqr((y - 130.0) / 10.0));
    // Wisps: the layers are torn by slow 3D noise.
    vec3 q = worldPos * vec3(0.022, 0.06, 0.022) + vec3(frameTimeCounter * 0.004, 0.0, 0.0);
#if END_STYLE == 1
    // Deep sky: the layers are torn deeper, with clear gaps down into the dark void.
    layers *= 0.04 + 1.9 * smoothstep(0.38, 0.8, valueNoise3(q) * 0.7 + valueNoise3(q * 2.9 + 3.3) * 0.3);
#else
    layers *= 0.2 + 1.6 * smoothstep(0.3, 0.75, valueNoise3(q) * 0.7 + valueNoise3(q * 2.9 + 3.3) * 0.3);
#endif
#if END_STYLE == 1
    // Deep sky: the haze is a layer that thins with altitude above the islands (scale
    // height 16 blocks over y = 70, nothing at all above y = 170). A ray looking up from
    // the island leaves it within a few dozen blocks: optical depth ~0.03 at 30 degrees,
    // so the planet and the stars stay crisp, while the void below and the horizon keep
    // their haze. (The upper layers at 86 and 130 are kept, thinned by the same law.)
    float aloft = exp(-max(worldPos.y - 70.0, 0.0) / 16.0) * (1.0 - smoothstep(140.0, 170.0, worldPos.y));
    return (0.0003 + layers) * aloft * END_FOG_DENSITY;
#else
    return (0.0003 + layers) * END_FOG_DENSITY;
#endif
}

#if END_STYLE == 1
// Share of the light of the sky and of the End light that reaches the haze at height y
// (END_STYLE 1): the layers above shade the void below them, so the haze darkens with
// depth and the void looks bottomless.
float endHazeLight(float y) {
    return mix(0.04, 1.0, smoothstep(8.0, 70.0, y));
}
#endif

#if END_STYLE == 1
// Background of the End sky (END_STYLE 1): violet-black space, a faint glow of the haze
// layers towards the horizon, a darker abyss below. Also the far sky of the sky LUT.
vec3 endSpaceGradient(vec3 dir) {
    vec3 sky = vec3(0.0010, 0.00065, 0.0017) * (1.0 - 0.6 * smoothstep(0.0, -0.9, dir.y));
    return sky + vec3(0.0016, 0.0009, 0.0024) * exp(-abs(dir.y - 0.02) * 7.0);
}
#endif

// Current End flash (vanilla 1.21.9+, exposed by Iris): intensity 0-1 and world direction.
float endFlash() {
  #ifdef END_FLASH
    return dot(endFlashPosition, endFlashPosition) > 1.0 ? saturate(endFlashIntensity) : 0.0;
  #else
    return 0.0;
  #endif
}
vec3 endFlashDir() {
    return normalize(mat3(gbufferModelViewInverse) * endFlashPosition + vec3(0.0, 1e-4, 0.0));
}
#endif

#endif
