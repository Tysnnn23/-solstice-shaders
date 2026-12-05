// Light of rain drops and splash droplets (RAIN_STYLE 1), and the droplets thrown back
// up where the drops land (composite).
// Requires: settings, uniforms, math, noise, atmosphere (with SKY_LUT_SAMPLER),
// lighting/lighting.glsl; for rainDroplets also water/rain_impacts.glsl.
#ifndef SOLSTICE_RAIN
#define SOLSTICE_RAIN

// Radiance of a drop of water seen along `viewDir`. A drop is a tiny fisheye lens: it
// shows, upside down, nearly the whole half of the world behind it, sky and ground about
// equally, plus a few percent of mirror reflection and a glint towards the sun or the moon.
// So it is a little darker than a bright sky and brighter than dark ground, and it takes
// the colour of the lamps nearby; it is white only in the flash of a lightning bolt
// (added by the caller). skyVis: skylight falloff at the drop; block: block light there.
vec3 rainDropLight(vec3 viewDir, vec3 lightDir, vec3 lightColor, float skyVis, vec3 block) {
    vec3 skyMean = skyIrradiance(vec3(0.0, 1.0, 0.0));
    vec3 groundL = 0.2 * (skyMean + lightColor * max(lightDir.y, 0.0));
    vec3 refracted = (0.5 * skyMean + 0.5 * groundL) * skyVis + block * 0.35 + minimumLight();
    vec3 mirrored = 0.05 * sampleSkyView(normalize(vec3(viewDir.x, abs(viewDir.y) * 0.3 + 0.05, viewDir.z))) * skyVis;
    vec3 glint = lightColor * (0.6 * pow(saturate(dot(viewDir, lightDir)), 8.0)) * skyVis;
    return 0.92 * refracted + mirrored + glint;
}

#if defined RAIN_WANT_DROPLETS && defined SOLSTICE_RAIN_IMPACTS
// Droplets thrown up by the drops landing in front of a surface (water, wet ground).
// They fly in a layer a few centimetres thick above the surface. The view ray crosses
// that layer on its way to the surface; the cells of the impact field below the part of
// the ray inside the layer are searched for impacts younger than a quarter of a second.
// Each impact throws a crown of six droplets outwards (2 to 7 cm high), and a big drop
// also sends one droplet straight up from the centre, which falls back into its rings.
// A droplet is a millimetre or two across: thinner than a pixel, it keeps a minimum width
// and fades in proportion, like the falling streaks.
// surfacePos: player-space position of the surface; strength: rain on that surface (0..1).
// Returns the coverage of the pixel (0..1).
float rainDroplets(vec3 surfacePos, vec3 dir, float strength) {
    const float layerTop = 0.08;   // blocks above the surface
    const int samples = 3;
    float dist = length(surfacePos);
    float descent = max(-dir.y, 0.03);
    float s0 = max(dist - layerTop / descent, 0.3);
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    float t = frameTimeCounter;
    float rate = rainImpactRate(surfacePos.xz + cameraPosition.xz);
    float cover = 0.0;
    ivec2 last0 = ivec2(-1 << 30), last1 = ivec2(-1 << 30);
    for (int j = 0; j < samples; ++j) {
        float s = mix(s0, dist, (float(j) + 0.5) / float(samples));
        vec2 xz = dir.xz * s + cameraPosition.xz;
        for (int layer = 0; layer < RAIN_IMPACT_LAYERS; ++layer) {
            // The cell under the ray. The droplets never leave the cell of their impact
            // by more than a few centimetres, so the neighbours can be skipped.
            ivec2 c = ivec2(floor(xz / RAIN_CELL - float(layer) * vec2(0.37, 0.61)));
            if (layer == 0) { if (c == last0) continue; last0 = c; }
            else            { if (c == last1) continue; last1 = c; }
            vec2 pos;
            float age, size;
            if (!rainImpact(c, layer, 0, t, rate, pos, age, size)) continue;
            if (age > 0.3) continue;
            vec3 seed = hash33(uvec3(floatBitsToUint(pos.x), floatBitsToUint(pos.y), 233u + uint(layer)));
            vec3 origin = vec3(pos.x - cameraPosition.x, surfacePos.y, pos.y - cameraPosition.z);
            for (int i = 0; i < 7; ++i) {
                vec3 k = hash33(uvec3(floatBitsToUint(seed.x) + uint(i) * 7919u, floatBitsToUint(seed.y), 41u));
                vec3 vel;
                float start;
                if (i < 6) {
                    float theta = TAU * (float(i) + 0.6 * k.x) / 6.0 + seed.z * TAU;
                    float vh = 0.3 + 0.3 * k.y;
                    vel = vec3(cos(theta) * vh, 0.6 + 0.6 * k.z, sin(theta) * vh);
                    start = 0.008;
                } else {
                    if (size < 3.0) break;
                    vel = vec3(0.0, 0.75 + 0.15 * k.x, 0.0);
                    start = 0.04;
                }
                float tau = age - start;
                float h = vel.y * tau - 4.9 * tau * tau;
                if (tau <= 0.0 || h < 0.0) continue;
                vec3 p = origin + vec3(vel.xz * tau, h).xzy;
                vec3 v = vec3(vel.x, vel.y - 9.8 * tau, vel.z);
                // The way it moves in a sixtieth of a second: a fast droplet reads as a tiny dash.
                vec3 a = p - v * (0.5 / 60.0);
                vec3 seg = v * (1.0 / 60.0);
                // Point of the dash closest to the view ray.
                float b = dot(dir, seg), cc = dot(seg, seg), d = dot(dir, a), e = dot(seg, a);
                float den = cc - b * b;
                float u = den > 1e-9 ? saturate((b * d - e) / den) : 0.0;
                vec3 q = a + seg * u;
                float along = dot(q, dir);
                if (along < 0.3 || along > dist) continue;
                float miss = length(q - dir * along);
                float radius = 0.0015 + 0.001 * k.y;
                float w = max(radius, 0.6 * along * pixelAngle);
                cover += (1.0 - smoothstep(0.45 * w, w, miss)) * saturate(2.5 * radius / w);
            }
        }
    }
    return min(cover * strength, 0.85);
}
#endif

#endif
