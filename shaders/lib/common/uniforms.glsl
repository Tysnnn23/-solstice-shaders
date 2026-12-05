// Standard OptiFine/Iris uniforms shared by most programs.
// Unused declarations are stripped by the driver, so it is safe to include everywhere.
#ifndef SOLSTICE_UNIFORMS
#define SOLSTICE_UNIFORMS

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform mat4 shadowModelView;
uniform mat4 shadowModelViewInverse;
uniform mat4 shadowProjection;
uniform mat4 shadowProjectionInverse;

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowLightPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform vec3 skyColor;

uniform float sunAngle;
uniform float shadowAngle;
uniform float frameTimeCounter;
uniform float frameTime;
uniform float viewWidth;
uniform float viewHeight;
uniform float aspectRatio;
uniform float near;
uniform float far;
uniform float rainStrength;
uniform float wetness;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition; // xyz relative to the camera, w = 1 while a bolt exists
uniform float eyeAltitude;
uniform float blindness;
uniform float darknessFactor;
uniform float nightVision;
uniform float screenBrightness;
uniform float rainfall;
uniform int biome_precipitation; // precipitation of the player biome: 0 none, 1 rain, 2 snow
uniform float temperature;

// End flashes (Iris 1.9+ on 1.21.9+): view-space direction (length 100) and intensity 0-1.
uniform vec3 endFlashPosition;
uniform float endFlashIntensity;

uniform int worldTime;
uniform int worldDay;
uniform int moonPhase;
uniform int frameCounter;
uniform int isEyeInWater;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int renderStage;

uniform ivec2 eyeBrightness;
uniform ivec2 eyeBrightnessSmooth;

// The Nether and the End have no skylight: vanilla gives sky light level 0 everywhere.
// Their ambient light comes from the dimension itself (occluded by AO only), so the
// sky lightmap is read through these two helpers.
float skyLightmap(float lm) {
#if defined WORLD_NETHER || defined WORLD_END
    return 1.0;
#else
    return lm;
#endif
}
float eyeSkyLight() {
#if defined WORLD_NETHER || defined WORLD_END
    return 1.0;
#else
    return clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
#endif
}

#define viewSize vec2(viewWidth, viewHeight)
#define texelSize (1.0 / vec2(viewWidth, viewHeight))

#ifndef MC_HAND_DEPTH
    #define MC_HAND_DEPTH 0.125
#endif

#endif
