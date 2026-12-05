// Lightning. A discharge is not one flash: it is a burst of return strokes a few
// hundredths of a second apart, each a sharp peak that dies off at once, with a faint
// glow running between them. The bolt, the light it throws on the scene, the clouds and
// the rain all follow the same strokes.
// Requires: settings, uniforms, math, noise.
#ifndef SOLSTICE_LIGHTNING
#define SOLSTICE_LIGHTNING

#if LIGHTNING_STYLE == 1
// ============================================================================ realistic
// The vanilla bolt (a column of nested quads, gbuffers_lightning) is not drawn: the
// channel is built here from the strike point (lightningBoltPosition) and drawn in
// composite. Same functions as the classic style for the shared call sites
// (lightningFlash, lightningStrokes, stormDischarge), plus the bolt itself
// (lightningBoltLight) and the light it throws on a surface (lightningSurfaceLight).

// Cold white light thrown on the landscape; the channel is white-hot, its glow violet
// (the nitrogen lines of the spectrum of the discharge).
const vec3 LIGHTNING_COLOR = vec3(0.76, 0.8, 1.0);
const vec3 LIGHTNING_CORE_COLOR = vec3(0.86, 0.84, 1.0);
const vec3 LIGHTNING_GLOW_COLOR = vec3(0.64, 0.56, 1.0);

// Custom uniform (shaders.properties): smooth(lightningBoltPosition.w, 10, 0), i.e.
// 1 - 2^-age with the age of the bolt in seconds, back to 0 at once when it is gone.
uniform float lightningAgeSmooth;

float lightningAge() {
    return -log2(max(1.0 - lightningAgeSmooth, 1e-6));
}

// One seed per bolt and per flash: the strike point is the centre of a block, so its
// cell does not change while the player moves.
uint lightningSeed(uint flash) {
    ivec2 cell = ivec2(floor(lightningBoltPosition.xz + cameraPosition.xz));
    return hashU(uint(cell.x) * 73856093u ^ hashU(uint(cell.y) * 19349663u ^ flash * 83492791u));
}

// Mean of exp(-t / tau) (0 before t = 0) over the last frame: each stroke lights the
// frame it falls in, whatever the frame rate, and is never skipped between two frames.
float strokeDecay(float t, float tau, float dt) {
    if (t <= 0.0) return 0.0;
    return tau / dt * (exp(-max(t - dt, 0.0) / tau) - exp(-t / tau));
}

// The flash is brief: the eye stays adapted to the scene around it (at night, to the
// dark). Its light is rolled off against that adaptation, so the most lit surfaces,
// clouds and rain end a little above white (about 1.5 EV) instead of washing the whole
// frame out; the channel itself is not limited and stays the brightest thing in view.
const float LIGHTNING_WHITE = 3.0; // highest display value of what the flash lights
#ifndef SOLSTICE_COLORTEX3 // also declared by lib/lighting/ssgi.glsl
#define SOLSTICE_COLORTEX3
uniform sampler2D colortex3;
#endif
// Eye adaptation of the last frame (composite_taa keeps it in texel (0,0).a of
// colortex3; final applies EXPOSURE_BIAS on top).
float lightningExposure() {
    float x = texelFetch(colortex3, ivec2(0), 0).a * exp2(EXPOSURE_BIAS);
    return (x > 1e-3 && x < 1e4) ? x : 4.0;
}
// Soft highlight rolloff: linear while faint, never above cap.
float lightningRolloff(float x, float cap) {
    float r = x / cap;
    return x * inversesqrt(1.0 + r * r);
}

// Brightness of the discharge now. x = all strokes, y = first return stroke only (it is
// the only one that lights the branches: later strokes follow the main channel alone).
// About 1 in the frame of the first stroke at 60 fps. seed: shape of the channel.
const float LIGHTNING_FLASH_PERIOD = 0.9;
vec2 lightningEnvelope(out uint seed) {
    float age = lightningAge();
    // A bolt entity can last more than a second: now and then the flash starts again,
    // weaker, on a new channel.
    float flash = floor(age / LIGHTNING_FLASH_PERIOD);
    float t = age - flash * LIGHTNING_FLASH_PERIOD;
    seed = lightningSeed(uint(flash));
    float amp = 1.0;
    if (flash > 0.5) {
        float h = hash11(seed ^ 0x5bd1e995u);
        if (h > 0.45) return vec2(0.0);
        amp = 0.5 + 0.4 * h;
    }
#ifdef LIGHTNING_FLICKER
    // Return strokes (Rakov & Uman 2003): 3 to 4 on average, 40 to 110 ms apart, the
    // first the brightest. Each one is a flash of a few ms with a short afterglow; some
    // carry a continuing current that keeps the channel glowing for a tenth of a second.
    const float keep[5] = float[5](1.0, 0.9, 0.8, 0.65, 0.45);
    float dt = clamp(frameTime, 1.0 / 300.0, 1.0 / 15.0);
    float tk = 0.0;
    vec2 e = vec2(0.0);
    for (int k = 0; k < 5; ++k) {
        vec3 h = hash33(uvec3(seed, uint(k), 29u));
        float a = 1.0;
        if (k > 0) {
            if (h.z > keep[k]) break;
            tk += 0.04 + 0.07 * h.x;
            a = 0.35 + 0.45 * h.y;
        }
        float s = strokeDecay(t - tk, 0.004, dt) + 0.22 * strokeDecay(t - tk, 0.03, dt);
        if (h.y > 0.65) s += 0.08 * strokeDecay(t - tk, 0.12, dt);
        e.x += a * s;
        if (k == 0) e.y = s;
    }
    e *= 2.5;
#else
    // Reduced flashing: a single soft flash, no stroke flicker.
    float f = smoothstep(0.0, 0.06, t) * exp(-max(t - 0.06, 0.0) / 0.22);
    vec2 e = vec2(0.6 * f);
#endif
    return e * amp;
}

// 0..1 at this instant, for the classic call sites (scaled like the classic strokes).
float lightningStrokes() {
    if (lightningBoltPosition.w < 0.5) return 0.0;
    uint seed;
    return lightningEnvelope(seed).x;
}

// Height of the top of the channel relative to the camera: it rises into the cloud deck
// (the in-cloud part of the discharge lights the clouds from within).
float lightningTop(bool visible) {
    float cloudBase = float(CLOUD_ALTITUDE) - cameraPosition.y;
    float top = visible ? cloudBase + 30.0 : cloudBase + float(CLOUD_THICKNESS) * 0.4;
    return max(top, lightningBoltPosition.y + 70.0);
}

// 1 where the bolt, its glow and the near part of its halo lie on the screen (uv, 0..1):
// within about 20 blocks of its axis, as projected. For the local exposure
// (lib/programs/composite_local_exposure.glsl), which must not adapt to that light: it
// would darken a band of sky and rain along the channel during the flash.
float lightningScreenCover(vec2 uv) {
    if (lightningBoltPosition.w < 0.5) return 0.0;
    vec3 a = (gbufferModelView * vec4(lightningBoltPosition.xyz, 1.0)).xyz;
    vec3 b = (gbufferModelView * vec4(lightningBoltPosition.x, lightningTop(true), lightningBoltPosition.z, 1.0)).xyz;
    // Only the part of the axis in front of the camera.
    const float zMax = -0.5;
    if (a.z > zMax && b.z > zMax) return 0.0;
    if (a.z > zMax) a = mix(a, b, (zMax - a.z) / (b.z - a.z));
    if (b.z > zMax) b = mix(b, a, (zMax - b.z) / (a.z - b.z));
    vec2 f = vec2(gbufferProjection[0][0], gbufferProjection[1][1]) * 0.5;
    vec2 pa = (a.xy * f / -a.z + 0.5) * viewSize;
    vec2 pb = (b.xy * f / -b.z + 0.5) * viewSize;
    vec2 ab = pb - pa, ap = uv * viewSize - pa;
    float t = clamp(dot(ap, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
    float dist = length(ap - ab * t);
    float halfWidth = 20.0 / mix(-a.z, -b.z, t) * f.y * viewHeight;
    return 1.0 - smoothstep(halfWidth, 1.5 * halfWidth, dist);
}

// Irradiance vector of a uniform vertical line source (strike point up to the cloud
// deck) at p, per unit of emitted power per length: the integral of l / r^2 along the
// line, in closed form. Falls off as 1/d near the channel and as 1/d^2 far from it.
vec3 lightningLineVector(vec3 p) {
    vec3 base = lightningBoltPosition.xyz;
    vec2 h = base.xz - p.xz;
    // The channel wanders a few blocks around the line: no singularity on it.
    float d2 = max(dot(h, h), 16.0);
    float a = base.y - p.y;
    float b = lightningTop(false) - p.y;
    float ra = sqrt(d2 + a * a), rb = sqrt(d2 + b * b);
    float hor = (b / rb - a / ra) / d2;
    return vec3(h.x * hor, 1.0 / ra - 1.0 / rb, h.y * hor);
}

// Light of the bolt reaching a point (playerPos: relative to the camera). 0 when no bolt.
// About 9 at 60 blocks from the channel, 22 at 25 blocks, in the frame of the first
// stroke, before the rolloff. The callers scale it by 0.004 (sky) to 0.12 (rain): the
// cap fits the clouds (x 0.05), the largest lit area.
float lightningFlash(vec3 playerPos) {
#ifdef LIGHTNING_FLASH
    if (lightningBoltPosition.w < 0.5) return 0.0;
    uint seed;
    float e = lightningEnvelope(seed).x;
    if (e <= 0.0) return 0.0;
    float f = e * 1000.0 * length(lightningLineVector(playerPos));
    return LIGHTNING_FLASH_STRENGTH * lightningRolloff(f, LIGHTNING_WHITE / (0.05 * lightningExposure()));
#else
    return 0.0;
#endif
}

// Light of the flash on a surface: direct light from the channel (direction and
// distance from the bolt), plus the light sent back by the cloud deck it lights from
// below, which reaches further and from above. rgb irradiance; l: mean direction of the
// direct light (for shadows and the highlight); direct: its share in the result.
vec3 lightningSurfaceLight(vec3 playerPos, vec3 n, out vec3 l, out vec3 direct) {
    l = vec3(0.0, 1.0, 0.0);
    direct = vec3(0.0);
#ifdef LIGHTNING_FLASH
    if (lightningBoltPosition.w < 0.5) return vec3(0.0);
    uint seed;
    float e = lightningEnvelope(seed).x;
    if (e <= 0.0) return vec3(0.0);
    vec3 E = lightningLineVector(playerPos);
    float len = length(E);
    l = E / max(len, 1e-9);
    // A long source: faces a little past edge-on still see part of it.
    float lit = e * 1000.0 * len * saturate(dot(n, l) * 0.9 + 0.1) * 0.02;
    // Cloud base lit around the top of the channel, a few hundred blocks wide.
    vec2 dh = lightningBoltPosition.xz - playerPos.xz;
    float cloud = 1.0 / (1.0 + dot(dh, dh) / (160.0 * 160.0));
    float fill = e * 0.35 * cloud * (0.55 + 0.45 * n.y);
    // Rolled off together (cap for a mid albedo of 0.5), the direct share kept.
    float total = lit + fill;
    float k = LIGHTNING_FLASH_STRENGTH * lightningRolloff(total, LIGHTNING_WHITE / (0.5 * lightningExposure())) / max(total, 1e-9);
    direct = LIGHTNING_COLOR * (lit * k);
    return LIGHTNING_COLOR * (total * k);
#else
    return vec3(0.0);
#endif
}

// ---------------------------------------------------------------------- the channel
// Distance between the view ray (from the camera, unit dir) and the segment [a, b];
// s = distance along the ray of the closest approach.
float raySegmentDistance(vec3 dir, vec3 a, vec3 b, out float s) {
    vec3 ab = b - a;
    float bb = dot(ab, ab);
    float ad = dot(a, dir), abd = dot(ab, dir), aab = dot(a, ab);
    float den = bb - abd * abd;
    float t = den > 1e-6 ? clamp((ad * abd - aab) / den, 0.0, 1.0) : 0.0;
    vec3 p = a + ab * t;
    s = dot(p, dir);
    return length(p - dir * s);
}

// Adds one straight piece of channel. core: white-hot channel (a few tens of cm, never
// thinner than a pixel: then it fades in proportion, its energy kept); glow: the air
// heated and lit around it. Both keep the brightest piece (no overlap at the joints).
void boltPiece(vec3 dir, vec3 a, vec3 b, float radius, float bright, float sceneDist, float pixelAngle,
               float cloudBase, float glowRadius, inout vec2 light, inout float nearest) {
    float s;
    float d = raySegmentDistance(dir, a, b, s);
    if (s <= 0.0) return;
    // Hidden by what stands in front, and by the cloud deck it rises into.
    float y = dir.y * s;
    float inCloud = 1.0 - smoothstep(cloudBase, cloudBase + 25.0, y);
    float coreVis = 1.0 - smoothstep(sceneDist - 0.3, sceneDist + 0.3, s);
    float glowVis = 1.0 - smoothstep(sceneDist - glowRadius, sceneDist + glowRadius, s);
    float w = max(radius, 0.7 * s * pixelAngle);
    float core = bright * (radius / w) * exp(-(d * d) / (w * w)) * coreVis * inCloud;
    float g = max(glowRadius, 2.0 * s * pixelAngle);
    float glow = bright * (glowRadius / g) * exp(-d / g) * glowVis * mix(0.3, 1.0, inCloud);
    if (core > light.x) {
        light.x = core;
        nearest = s;
    }
    light.y = max(light.y, glow);
}

// Light of the bolt along the view ray (player space, unit dir): the channel with its
// branches, its glow, and the halo the air and the rain scatter around it. sceneDist:
// distance to the first surface on the ray (huge for the sky). Linear HDR, add to the
// color after the fog.
vec3 lightningBoltLight(vec3 dir, float sceneDist) {
    if (lightningBoltPosition.w < 0.5) return vec3(0.0);
    uint seed;
    vec2 env = lightningEnvelope(seed);
    if (env.x <= 1e-4) return vec3(0.0);

    vec3 base = lightningBoltPosition.xyz;
    float cloudBase = float(CLOUD_ALTITUDE) - cameraPosition.y;
    float top = lightningTop(true);
    float pixelAngle = 2.0 / (gbufferProjection[1][1] * viewHeight);
    // The rain and the haze dim the bolt with distance and spread its light into a halo.
    float extinction = 0.00028 * FOG_DENSITY * (1.0 + 3.0 * rainStrength + 2.0 * thunderStrength);
    float haloRadius = mix(8.0, 30.0, rainStrength);

    float sAxis;
    float bAxis = raySegmentDistance(dir, base, vec3(base.x, top, base.z), sAxis);
    vec3 result = vec3(0.0);
#ifdef LIGHTNING_FLASH
    // Halo: light of the channel scattered once by the air and the drops around it
    // (falling off with the distance b from the channel's line, cut off by the extinction).
    {
        // A smooth core as wide as the channel wanders off the axis: no line along the axis.
        float halo = (0.0075 + 0.025 * rainStrength) / (1.0 + (bAxis * bAxis) / 64.0) * exp(-bAxis / haloRadius);
        // Only the air in front of a surface glows.
        float vis = mix(0.12, 1.0, smoothstep(sAxis - 1.5 * haloRadius, sAxis + 0.5 * haloRadius, sceneDist));
        result += LIGHTNING_GLOW_COLOR * (env.x * halo * vis * LIGHTNING_FLASH_STRENGTH * exp(-sAxis * extinction));
    }
#endif

    // The channel stays within this distance of the axis (branches included).
    const float maxOffset = 14.0;
    const float reach = maxOffset + 30.0;
    if (bAxis > reach + 12.0) return result;

#if LIGHTNING_DETAIL == 1
    const int segments = 16;
#elif LIGHTNING_DETAIL == 2
    const int segments = 24;
#else
    const int segments = 32;
#endif
    float segH = (top - base.y) / float(segments);
    // Light (x = core, y = glow) of the main channel and of the branches.
    vec2 mainLight = vec2(0.0), branchLight = vec2(0.0);
    float nearest = sAxis, nearestBranch = sAxis;
    // Radius of the hot channel (a few cm in reality, widened by the glare of the eye)
    // and of the glow of heated air around it, larger in the rain.
    const float coreRadius = 0.12;
    float glowRadius = mix(0.25, 0.5, rainStrength);

    // Built upwards from the strike point: a random walk with a lean that persists and a
    // fresh turn at every node (Reed & Wyvill 1994: about 16 degrees on average between
    // successive pieces, much more now and then), each stretch broken again into three
    // pieces with kinks of a few blocks: the tortuosity of a real channel at two scales.
    vec3 p = base;
    vec2 lean = (hash22(uvec2(seed, 7u)) - 0.5) * 0.7;
    vec2 drift = lean;
    for (int i = 0; i < segments; ++i) {
        vec3 h = hash33(uvec3(seed, uint(i), 101u));
        float dy = segH * (0.6 + 0.8 * h.z);
        drift = mix(drift, lean, 0.4) * 0.6 + (h.xy - 0.5) * 1.5;
        vec3 q = p + vec3(drift.x * dy, dy, drift.y * dy);
        vec2 off = q.xz - base.xz;
        float offLen = length(off);
        if (offLen > maxOffset) {
            q.xz = base.xz + off * (maxOffset / offLen);
            drift = -drift * 0.3;
        }
        if (i == segments - 1) q.y = max(q.y, top);
        // The fine pieces only where the ray passes near this stretch.
        vec3 c = 0.5 * (p + q);
        float tc = dot(c, dir);
        if (length(c - dir * tc) < 0.5 * distance(p, q) + 0.4 * dy + 4.0 + 0.02 * max(tc, 0.0)) {
            vec3 k1 = hash33(uvec3(seed, uint(i), 202u)) - 0.5;
            vec3 k2 = hash33(uvec3(seed, uint(i), 203u)) - 0.5;
            vec3 m1 = mix(p, q, 0.33) + vec3(k1.x, 0.3 * k1.z, k1.y) * (0.55 * dy);
            vec3 m2 = mix(p, q, 0.67) + vec3(k2.x, 0.3 * k2.z, k2.y) * (0.55 * dy);
            // ... and each piece once more, with a small kink (a block or so).
            vec3 nodes[4] = vec3[4](p, m1, m2, q);
            for (int j = 0; j < 3; ++j) {
                vec3 kj = hash33(uvec3(seed, uint(i * 4 + j), 204u)) - 0.5;
                vec3 mid = 0.5 * (nodes[j] + nodes[j + 1]) + kj * (0.2 * dy);
                boltPiece(dir, nodes[j], mid, coreRadius, 1.0, sceneDist, pixelAngle, cloudBase, glowRadius, mainLight, nearest);
                boltPiece(dir, mid, nodes[j + 1], coreRadius, 1.0, sceneDist, pixelAngle, cloudBase, glowRadius, mainLight, nearest);
            }
        }

        // Branches: what is left of the stepped leader, which came down from the cloud
        // forking on its way: they leave the channel downwards and outwards and die out.
        vec3 hb = hash33(uvec3(seed, uint(i), 303u));
        float height = float(i) / float(segments);
        if (i >= segments / 8 && i < segments - 2 && hb.x < 0.2 + 0.25 * height) {
            float angle = hb.y * TAU;
            vec3 bdir = normalize(vec3(cos(angle), -0.7 - 0.8 * hb.z, sin(angle)));
            float len = segH * (1.5 + 2.5 * hb.z) * (0.6 + 0.6 * height);
            // Skip the branch when the ray passes far from it.
            vec3 c = q + bdir * (0.5 * len);
            float tc = dot(c, dir);
            if (length(c - dir * tc) < 0.6 * len + 6.0) {
                vec3 bp = q;
                float bright = 0.6 - 0.25 * height;
                for (int j = 0; j < 4; ++j) {
                    vec3 hj = hash33(uvec3(seed, uint(i * 8 + j), 404u));
                    vec3 bq = bp + normalize(bdir + (hj - 0.5) * 0.9) * (0.25 * len);
                    // Thinner and dimmer towards the tip.
                    float fade = 1.0 - 0.2 * float(j);
                    boltPiece(dir, bp, bq, coreRadius * 0.6, bright * fade, sceneDist, pixelAngle, cloudBase,
                              glowRadius * 0.7, branchLight, nearestBranch);
                    // A twig now and then.
                    if (hj.z < 0.3) {
                        vec3 tw = bp + normalize(bdir * 0.6 + (hj.yzx - 0.5) * 1.6) * (0.15 * len);
                        boltPiece(dir, bp, tw, coreRadius * 0.4, bright * fade * 0.5, sceneDist, pixelAngle, cloudBase,
                                  glowRadius * 0.5, branchLight, nearestBranch);
                    }
                    bp = bq;
                }
            }
        }
        p = q;
    }

    // Branches only light up with the first stroke; later ones follow the main channel.
    float branchEnv = env.y + 0.08 * env.x;
    vec3 channel = LIGHTNING_CORE_COLOR * (mainLight.x * env.x * exp(-nearest * extinction)
                                         + branchLight.x * branchEnv * exp(-nearestBranch * extinction))
                 * (900.0 * LIGHTNING_BOLT_BRIGHTNESS);
    vec3 glow = LIGHTNING_GLOW_COLOR * (mainLight.y * env.x * exp(-nearest * extinction)
                                      + branchLight.y * branchEnv * exp(-nearestBranch * extinction))
              * (2.0 * LIGHTNING_BOLT_BRIGHTNESS);
    return result + channel + glow;
}

#ifdef STORM_LIGHTNING
// Lightning inside the clouds, far from the player: during a thunderstorm, every few
// seconds a discharge lights a part of the cloud deck from within, somewhere around.
// It flickers like a ground flash and wanders inside the deck from stroke to stroke
// (horizontal "spider" channels). xyz = world position of the light now, w = intensity.
vec4 stormDischarge() {
    if (thunderStrength < 0.01) return vec4(0.0);
    const float period = 5.0;
    float t = frameTimeCounter / period;
    uint i = uint(floor(t)) & 65535u;
    vec3 h = hash33(uvec3(i, 91u, 17u));
    if (h.z > 0.75 * thunderStrength) return vec4(0.0);
    // Starts somewhere in the first 3.5 seconds of its period, lasts up to 1 s.
    float age = fract(t) * period - h.x * 3.5;
    if (age < 0.0 || age > 1.0) return vec4(0.0);
    uint seed = hashU(i * 2654435761u + 7u);
#ifdef LIGHTNING_FLICKER
    // 3 to 6 pulses, 60 to 200 ms apart, each lit where the discharge has got to.
    float dt = clamp(frameTime, 1.0 / 300.0, 1.0 / 15.0);
    float tk = 0.0, w = 0.0, pulse = 0.0;
    for (int k = 0; k < 6; ++k) {
        vec3 hk = hash33(uvec3(seed, uint(k), 61u));
        if (k > 0) {
            if (k > 2 && hk.z > 0.6) break;
            tk += 0.06 + 0.14 * hk.x;
        }
        float s = (0.5 + 0.5 * hk.y) * (strokeDecay(age - tk, 0.012, dt) + 0.3 * strokeDecay(age - tk, 0.08, dt));
        w += s;
        if (age >= tk) pulse = float(k);
    }
    w *= 0.8;
#else
    float w = 0.5 * smoothstep(0.0, 0.08, age) * exp(-max(age - 0.08, 0.0) / 0.3);
    float pulse = 0.0;
#endif
    float angle = h.y * TAU;
    float radius = 120.0 + 480.0 * fract(h.x * 17.3);
    // The light moves on along the deck with each pulse.
    float course = hash11(seed) * TAU;
    vec2 along = vec2(cos(course), sin(course)) * (pulse * 45.0);
    vec3 pos = vec3(cameraPosition.x + cos(angle) * radius + along.x,
                    float(CLOUD_ALTITUDE) + float(CLOUD_THICKNESS) * 0.4,
                    cameraPosition.z + sin(angle) * radius + along.y);
    // Same rolloff as the flash, for the brightest cloud near the discharge.
    return vec4(pos, LIGHTNING_FLASH_STRENGTH * lightningRolloff(w, LIGHTNING_WHITE / (2.4 * lightningExposure())));
}

// Clouds hook (lib/clouds/clouds.glsl, volumetric march): light a discharge gives a
// cloud sample at wp. od: optical depth from the sample towards the sun or moon (the
// cloud above it). The light spreads out from inside the deck and falls off fast; it
// gets out where the cloud is thin, so edges and tops glow and dense cores stay darker.
vec3 stormDischargeLight(vec4 storm, vec3 wp, float od) {
    float d = distance(wp, storm.xyz);
    float spread = exp(-d / 60.0) + 0.2 * exp(-d / 160.0);
    float escape = 0.12 + 0.88 * exp(-0.4 * od);
    return LIGHTNING_COLOR * (storm.w * 2.4 * spread * escape);
}
#endif

#else
// ============================================================================ classic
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

// Clouds hook (lib/clouds/clouds.glsl, volumetric march): light a discharge gives a
// cloud sample at wp.
vec3 stormDischargeLight(vec4 storm, vec3 wp, float od) {
    return LIGHTNING_COLOR * storm.w * 2.4 * exp(-distance(wp, storm.xyz) / 110.0);
}
#endif
#endif

#endif
