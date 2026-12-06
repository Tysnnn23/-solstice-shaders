// prepare: computes the sky-view LUT and the per-frame light constants into colortex4.
// Runs before the g-buffer passes so every later program can read them.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/buffers.glsl"
#include "/lib/common/color.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/atmosphere/atmosphere.glsl"
#include "/lib/atmosphere/dimension_fog.glsl"
#include "/lib/atmosphere/end_planet.glsl"

#ifdef VSH
flat out vec3 sunDir;
flat out vec3 moonDir;
flat out vec3 lightDir;

void main() {
    gl_Position = ftransform();
    sunDir   = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    moonDir  = normalize(mat3(gbufferModelViewInverse) * moonPosition);
    lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
}
#endif

#ifdef FSH
flat in vec3 sunDir;
flat in vec3 moonDir;
flat in vec3 lightDir;

/* RENDERTARGETS: 4 */
layout(location = 0) out vec4 outData;

// Overcast skies: rain greys out and dims the sky and the direct light.
float weatherDim() { return 1.0 - 0.55 * rainStrength - 0.25 * thunderStrength; }

float moonPhaseBrightness() {
    // 0 = full moon, 4 = new moon.
#if NIGHT_STYLE == 1
    // Lunar phase law (lib/atmosphere/atmosphere.glsl): a new moon gives no light at all.
    return moonPhaseLight();
#else
    float phase = float(moonPhase);
    return mix(1.0, 0.08, 0.5 - 0.5 * cos(phase * PI / 4.0));
#endif
}

#if NIGHT_STYLE == 1
// Night amount of this frame (0 by day, lib/atmosphere/atmosphere.glsl).
float nightNow() { return nightAmount(sunDir.y); }
#endif

vec3 skyRadianceWeather(vec3 ro, vec3 dir, vec3 sunI, vec3 moonI, float mieMul) {
    vec3 L = computeSkyRadiance(ro, dir, sunDir, moonDir, sunI, moonI, mieMul);
    // Faint night airglow so that moonless nights are not pure black.
    vec3 glow = vec3(0.0010, 0.0014, 0.0024) * 0.012 * (1.0 + max(dir.y, 0.0));
#if NIGHT_STYLE == 1
    // Airglow and starlight of the moonless sky, brighter towards the horizon.
    float night = nightNow();
    if (night > 0.0) glow = mix(glow, nightSkyGlow(dir), night);
#endif
    L += glow;
    float grey = luminance(L);
    L = mix(L, vec3(grey) * vec3(0.92, 0.96, 1.0), 0.75 * rainStrength);
    return L * weatherDim();
}

// Sky as the eye sees it, for the LUT texels only (sky background, fog colour,
// reflections). The display transform (AgX) desaturates saturated blues on purpose; a
// clear day sky then reads grey-blue instead of the deep blue it is. The irradiance
// constants (ambient light of the terrain) keep the physical colour.
vec3 skyViewLook(vec3 L) {
    float day = smoothstep(-0.02, 0.2, sunDir.y) * (1.0 - rainStrength);
    float l = luminance(L);
    return max(l + (L - l) * mix(1.0, SKY_SATURATION, day), 0.0);
}

#if defined WORLD_NETHER || defined WORLD_END
// Nether / End: no physical atmosphere. The "sky" is a uniform ambient colour and the
// constants row carries the dimension's light.
vec3 dimensionAmbient() {
  #ifdef WORLD_NETHER
    // Vanilla fog colour follows the Nether biome (crimson, warped, soul sand...).
    return srgbToLinear(fogColor) * 0.35 + vec3(0.004, 0.002, 0.001);
  #else
    // Cold violet ambient; End flashes light the whole island for a moment.
    return vec3(0.010, 0.007, 0.016) + END_FLASH_COLOR * endFlash() * 0.03;
  #endif
}
vec3 dimensionSky(vec3 dir) {
  #if defined WORLD_NETHER && NETHER_STYLE == 1
    // Deep Nether: the haze beyond the view distance, glowing over the lava below the
    // horizon, dim towards the ceiling (lib/atmosphere/dimension_fog.glsl).
    return netherHazeFar(dimensionAmbient(), dir);
  #elif defined WORLD_NETHER
    return dimensionAmbient() * (0.6 + 0.4 * saturate(-dir.y * 0.5 + 0.5));
  #elif END_STYLE == 1
    return endSpaceGradient(dir);
  #else
    float h = dir.y * 0.5 + 0.5;
    return mix(vec3(0.004, 0.002, 0.006), vec3(0.012, 0.007, 0.02), h);
  #endif
}

void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    if (px.x < SKY_LUT_W && px.y < SKY_LUT_H) {
        vec2 uv = vec2(px) / vec2(SKY_LUT_W - 1, SKY_LUT_H - 1);
        outData = vec4(dimensionSky(skyLutDir(uv)), 1.0);
        return;
    }
    if (px.y != SKY_CONST_ROW || px.x >= SKYC_COUNT) discard;
    vec3 amb = dimensionAmbient();
    vec3 result = vec3(0.0);
  #ifdef WORLD_END
    vec3 endLight = vec3(0.80, 0.78, 1.0) * 0.55;
    if (px.x == SKYC_SUN || px.x == SKYC_LIGHT) result = endLight;
  #endif
  #if defined WORLD_END && END_STYLE == 1
    // Deep sky: the light comes from the sky above, the void below is dark. Upward faces
    // of the island get much more ambient light than the undersides, and shaded stone
    // keeps its relief.
    vec3 sh0 = amb * 1.3;
    vec3 shY = amb * 1.0;
    #ifdef END_PLANET
    // Planetshine: the disk of the planet as a small, faint light source (L1 projection of
    // a clamped cosine: 1/4 + n.l / 2).
    vec3 shine = END_PLANET_MEAN * END_PLANET_SOLID_ANGLE * RCP_PI * 1.5;
    sh0 += shine * 0.25;
    #endif
    if (px.x == SKYC_SH0) result = sh0;
    if (px.x == SKYC_SH2) result = shY;
    #ifdef END_PLANET
    if (px.x == SKYC_SH1) result = shine * 0.5 * END_PLANET_DIR.x;
    if (px.x == SKYC_SH2) result = shY + shine * 0.5 * END_PLANET_DIR.y;
    if (px.x == SKYC_SH3) result = shine * 0.5 * END_PLANET_DIR.z;
    #endif
  #else
    if (px.x == SKYC_SH0) result = amb;
    #if defined WORLD_NETHER && NETHER_STYLE == 1
    // Deep Nether: more light from below (the glowing haze over the lava) than above.
    if (px.x == SKYC_SH2) result = amb * -0.15;
    #else
    if (px.x == SKYC_SH2) result = amb * 0.25;
    #endif
  #endif
    if (px.x == SKYC_FOG || px.x == SKYC_ZENITH) result = amb;
    outData = vec4(result, 1.0);
}
#else
void main() {
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 ro = atmosphereViewer();
    float mieMul = atmosphereMieMul();
    vec3 sunI  = vec3(sunIlluminance);
    vec3 moonI = vec3(moonIlluminance * moonPhaseBrightness());
#ifdef COOL_MOONLIGHT
    // Moonlight as the dark-adapted eye sees it: rod vision shifts it towards blue-grey,
    // so even a low, reddened moon does not paint the night brown. (Same luminance.)
    vec3 moonTint = vec3(0.93, 1.0, 1.14);
#else
    vec3 moonTint = vec3(1.0);
#endif
#if NIGHT_STYLE == 1
    // At night the eye model of the display transform (lib/post/night_vision.glsl) makes
    // the blue shift: the light itself stays physical, sunlight reflected by the slightly
    // red lunar soil (~4100 K, same luminance).
    moonTint = mix(moonTint, vec3(1.06, 1.0, 0.9), nightNow());
#endif
    moonI *= moonTint;

    // The moonlit sky as it is seen (sky background, distance fog, reflections). The
    // irradiance constants (ambient light, clouds) and the moonlight keep the physical
    // values. NIGHT_STYLE 1: the dark-adapted eye sees the moonlit sky as a deep blue,
    // darker than the moonlit ground, as in a good night photograph ("day for night").
    vec3 moonView = moonI;
#if NIGHT_STYLE == 1
    moonView *= mix(1.0, 0.45, nightNow());
#endif

    if (px.x < SKY_LUT_W && px.y < SKY_LUT_H) {
        vec2 uv = vec2(px) / vec2(SKY_LUT_W - 1, SKY_LUT_H - 1);
        vec3 dir = skyLutDir(uv);
        outData = vec4(skyViewLook(skyRadianceWeather(ro, dir, sunI, moonView, mieMul)), 1.0);
        return;
    }

    if (px.y != SKY_CONST_ROW || px.x >= SKYC_COUNT) discard;

    vec3 result = vec3(0.0);
    vec3 tSun  = transmittanceToSpace(ro, sunDir, mieMul, 16);
    vec3 tMoon = transmittanceToSpace(ro, moonDir, mieMul, 16);
    // Stored divided by pi, like every irradiance in Solstice (Lambert = albedo * E).
    vec3 sunAtPlayer  = sunI * tSun * weatherDim() * (1.0 - 0.7 * rainStrength) * RCP_PI;
    vec3 moonAtPlayer = moonI * tMoon * weatherDim() * (1.0 - 0.7 * rainStrength) * RCP_PI;

    if (px.x == SKYC_SUN) {
        result = sunAtPlayer;
    } else if (px.x == SKYC_MOON) {
        result = moonAtPlayer;
    } else if (px.x == SKYC_LIGHT) {
        bool isSun = dot(lightDir, sunDir) > 0.0;
        // Fade near the horizon so the sun/moon switch of the shadow map is invisible.
        float horizonFade = smoothstep(0.0, 0.06, lightDir.y);
        result = (isSun ? sunAtPlayer : moonAtPlayer) * horizonFade;
    } else if (px.x <= SKYC_SH3) {
        // Project the sky onto L1 spherical harmonics (Fibonacci sphere), then apply the
        // cosine lobe convolution and divide by pi: E(n)/pi = c0 + c1.n
        const int count = 32;
        vec3 sh0 = vec3(0.0), shx = vec3(0.0), shy = vec3(0.0), shz = vec3(0.0);
        for (int i = 0; i < count; ++i) {
            float y = 1.0 - (float(i) + 0.5) / float(count) * 2.0;
            float r = sqrt(max(1.0 - y * y, 0.0));
            float phi = float(i) * 2.39996323;
            vec3 dir = vec3(cos(phi) * r, y, sin(phi) * r);
            vec3 L = skyRadianceWeather(ro, dir, sunI, moonI, mieMul);
            sh0 += L * 0.282095;
            shx += L * 0.488603 * dir.x;
            shy += L * 0.488603 * dir.y;
            shz += L * 0.488603 * dir.z;
        }
        float w = 4.0 * PI / float(count);
        // A0/pi = 1, A1/pi = 2/3
        if (px.x == SKYC_SH0) result = sh0 * w * 0.282095;
        if (px.x == SKYC_SH1) result = shx * w * 0.488603 * (2.0 / 3.0);
        if (px.x == SKYC_SH2) result = shy * w * 0.488603 * (2.0 / 3.0);
        if (px.x == SKYC_SH3) result = shz * w * 0.488603 * (2.0 / 3.0);
    } else if (px.x == SKYC_FOG) {
        for (int i = 0; i < 8; ++i) {
            float a = float(i) * (TAU / 8.0);
            result += skyRadianceWeather(ro, normalize(vec3(cos(a), 0.06, sin(a))), sunI, moonView, mieMul);
        }
        result = skyViewLook(result / 8.0);
    } else if (px.x == SKYC_ZENITH) {
        result = skyViewLook(skyRadianceWeather(ro, vec3(0.0, 1.0, 0.0), sunI, moonView, mieMul));
    }
    outData = vec4(result, 1.0);
}
#endif
#endif
