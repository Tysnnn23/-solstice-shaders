// Lightning. A discharge is not one flash: it is a burst of return strokes a few
// hundredths of a second apart, each a sharp peak that dies off at once, with a faint
// glow running between them. The bolt, the light it throws on the scene, the clouds and
// the rain all follow the same strokes.
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_LIGHTNING
#define SOLSTICE_LIGHTNING

const vec3 LIGHTNING_COLOR = vec3(0.65, 0.75, 1.0);

// 0..1 at this instant: 22 possible strokes per second, a little more than half happen.
float lightningStrokes() {
    float t = frameTimeCounter * 22.0;
    uint i = uint(floor(t)) & 65535u;
    float f = fract(t);
    float a = hash12(uvec2(i, 7u));
    float b = hash12(uvec2((i + 65535u) & 65535u, 7u));
    float now = step(0.45, a) * (0.4 + 0.6 * a) * exp(-f * 3.5);
    float before = step(0.45, b) * (0.4 + 0.6 * b) * exp(-(f + 1.0) * 3.5);
    return max(now, before) + 0.06;
}

// Light of the bolt reaching a point (playerPos: relative to the camera). 0 when no bolt.
float lightningFlash(vec3 playerPos) {
#ifdef LIGHTNING_FLASH
    if (lightningBoltPosition.w < 0.5) return 0.0;
    float d = length(lightningBoltPosition.xz - playerPos.xz);
    return lightningStrokes() * 42.0 / (1.0 + d * d / 40000.0);
#else
    return 0.0;
#endif
}

#ifdef STORM_LIGHTNING
// Lightning inside the clouds, far from the player: during a thunderstorm, every few
// seconds a discharge lights a part of the cloud deck from within, somewhere around.
// Returns xyz = world position of the discharge, w = its intensity now (0 most of the time).
vec4 stormDischarge() {
    if (thunderStrength < 0.01) return vec4(0.0);
    const float period = 4.0;
    float t = frameTimeCounter / period;
    uint i = uint(floor(t)) & 65535u;
    vec3 h = hash33(uvec3(i, 91u, 17u));
    if (h.z > 0.7 * thunderStrength) return vec4(0.0);
    // Starts somewhere in the first 3 seconds of its period, lasts 0.6 s.
    float age = fract(t) * period - h.x * 3.0;
    if (age < 0.0 || age > 0.6) return vec4(0.0);
    float s = age * 14.0;
    float amp = hash13(uvec3(i, uint(floor(s)), 5u));
    float stroke = step(0.35, amp) * amp * exp(-fract(s) * 3.0) * (1.0 - age / 0.6);
    float angle = h.y * TAU;
    float radius = 120.0 + 480.0 * fract(h.x * 17.3);
    vec3 pos = vec3(cameraPosition.x + cos(angle) * radius,
                    float(CLOUD_ALTITUDE) + float(CLOUD_THICKNESS) * 0.4,
                    cameraPosition.z + sin(angle) * radius);
    return vec4(pos, stroke);
}
#endif

#endif
