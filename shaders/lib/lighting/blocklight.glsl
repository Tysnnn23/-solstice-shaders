// Block light shared by deferred and forward shading.
//  - Intensity: vanilla light level. It handles distance and solid walls, but vanilla
//    light also goes through doors, glass, fences and slab or stair gaps and then wraps
//    around corners, so a lamp inside a house lights the outer side of its walls. With
//    BLOCKLIGHT_OCCLUSION the level is limited by the directional flood
//    (occludedBlockLight in flood.glsl), which holds that light back.
//  - Color: floodfill volume when COLORED_LIGHTS is on (see shadowcomp_flood.glsl;
//    rgb = hue * light level / 15, a = the same for flames only),
//    otherwise one blackbody color.
//  - Direction: gradient of the floodfill, so normal maps and faces turned away from a
//    source darken a little (DIRECTIONAL_BLOCKLIGHT).
//  - Flames flicker; the light held in hand lights the surroundings (HAND_LIGHT).
// Requires: settings, uniforms, math, color, materials, lighting.glsl.
#ifndef SOLSTICE_BLOCKLIGHT
#define SOLSTICE_BLOCKLIGHT

#include "/lib/lighting/emitters.glsl"

#include "/lib/lighting/flood.glsl"

// DIRECTIONAL_BLOCKLIGHT: light on a face = mix(1, dot(normal, light dir) * scale + bias).
#define DIRBL_WRAP_SCALE 0.5
#define DIRBL_WRAP_BIAS 1.0

struct BlockLight {
    vec3 color;   // tint with luminance ~1
    float dir;    // directional factor in [0, 1]
    float flame;  // share of the light coming from flames (for the flicker)
    float dist;   // straight-line / Manhattan distance to the light (BLOCKLIGHT_STYLE 1)
};

#if BLOCKLIGHT_STYLE >= 1
// Realistic style: where the light of a lamp comes from, and how far it is.
// Vanilla light (and the floodfill, which follows its rule) drops one level per block
// of Manhattan distance from the lamp: L(p) = 15 - |dx| - |dy| - |dz|. Its gradient only
// gives the octant of the lamp, and 15 - L the sum of the three offsets. One probe per
// axis, PROBE blocks towards the lamp, measures each offset: along the axis the level
// rises one per block up to the lamp's plane and falls after it, so a rise of r over
// PROBE blocks puts that plane (r + PROBE) / 2 blocks away. The offsets give the
// straight-line distance (round pools instead of the diamonds of vanilla light) and the
// true direction of the lamp (Lambert). Axes where the probe is lost (a wall, beyond the
// probe) share what is left of the Manhattan distance.
#if defined USE_FLOOD && BLOCKLIGHT_PROBES > 0
#define BL_PROBE 5.0
// lvl = flood level (0-15) at vp, grad = its gradient (towards the light).
// Returns the offset to the light in blocks (towards it), vec3(0) right at the light.
// trust: 1 when the offsets add up to the Manhattan distance the level gives; less when
// they do not (the probes reached the field of another light: several lights meet
// here, the light comes from more than one side).
vec3 floodLightOffset(vec3 vp, float lvl, vec3 grad, out float trust) {
    float manhattan = max(15.0 - lvl, 0.0);
    vec3 c = vec3(0.0);
    vec3 lost = vec3(0.0);  // probe in a wall (or a dark cell): offset unknown
    vec3 far = vec3(0.0);   // still rising at the probe: offset beyond it
    for (int a = 0; a < 3; ++a) {
        if (grad[a] == 0.0) continue;  // in the plane of the lamp along this axis
        vec3 e = vec3(0.0);
        e[a] = grad[a] > 0.0 ? BL_PROBE : -BL_PROBE;
        float lp = maxOf(sampleFlood(vp + e).rgb) * 15.0;
        float rise = lp - lvl;
        if (lp < 0.5) lost[a] = 1.0;
        else if (rise > BL_PROBE - 0.5) far[a] = 1.0;
        else c[a] = clamp((rise + BL_PROBE) * 0.5, 0.0, BL_PROBE);
    }
    // The unknown offsets share the rest of the Manhattan distance.
    float n = dot(lost + far, vec3(1.0));
    float measured = dot(c, vec3(1.0));
    trust = n > 0.0 ? (measured > manhattan + 1.5 ? 0.0 : 0.3)
                    : 1.0 - smoothstep(1.0, 3.0, abs(measured - manhattan));
    if (n > 0.0) {
        float rest = max(manhattan - dot(c, vec3(1.0)), 0.0) / n;
        c += lost * rest + far * max(rest, BL_PROBE);
    }
    return c * sign(grad);
}
#endif

// Share of the direct light a face gets: cosine of the angle to the light, wrapped a
// little for the size of the source (DIRECTIONAL_BLOCKLIGHT 1 = plain cosine).
float blockLightLambert(float NoL) {
    float wrap = 0.6 * (1.0 - float(DIRECTIONAL_BLOCKLIGHT));
    return saturate((NoL + wrap) / (1.0 + wrap));
}

// Same from the gradient of the flood (lg = its direction). Off the axes of the lamp it
// is an octant diagonal that only tells roughly where the lamp is, and it can flip from
// one block to the next where two lights meet or around obstacles: it only modulates
// the light, between the face turned to the lamp (1) and the face turned away (0.7 with
// DIRECTIONAL_BLOCKLIGHT 0.5), never a dark patch. Right above or below the lamp it is
// vertical and exact (a post under a lantern): there the full cosine, softly wrapped.
float blockLightLambertRough(vec3 normal, vec3 lg) {
    float NoL = dot(normal, lg);
    float away = saturate(1.0 - 0.6 * float(DIRECTIONAL_BLOCKLIGHT));
    float rough = mix(away, 1.0, saturate(NoL * 0.5 + 0.5));
    float vertical = saturate((abs(lg.y) - 0.85) / 0.12);
    return mix(rough, max(blockLightLambert(NoL), 0.35), vertical);
}
#endif

BlockLight blockLightAt(vec3 playerPos, vec3 flatNormal, vec3 normal) {
    BlockLight b;
    b.color = blockLightDefaultColor();
    b.dir = 1.0;
    b.flame = 1.0;
    b.dist = 1.0;
#ifdef USE_FLOOD
    vec3 vp = playerToVoxel(playerPos + flatNormal * 0.5);
    vec3 size = vec3(VOXEL_SIZE);
    if (all(greaterThan(vp, vec3(1.5))) && all(lessThan(vp, size - 1.5))) {
        vec4 f = sampleFlood(vp);
        float lum = luminance(f.rgb);
        float top = maxOf(f.rgb);
        // Below half a light level the volume holds no usable hue.
        if (top > 0.03) {
            // Fade to the default color near the border of the volume.
            vec3 edgeDist = min(vp, size - vp);
            float edge = saturate(minOf(edgeDist) / 8.0 - 0.2);
            b.color = mix(b.color, f.rgb / lum, edge);
            b.flame = mix(1.0, saturate(f.a / top), edge);
            // Constant-folded away when the option is 0 (float macros cannot go in #if).
            if (DIRECTIONAL_BLOCKLIGHT > 0.0) {
            // Gradient of the light level. Opaque blocks hold no light (0), and one sits
            // right behind every face: a plain central difference would always point
            // out of the face. One-sided differences where a neighbour is dark.
            vec3 grad;
            for (int a = 0; a < 3; ++a) {
                vec3 e = vec3(0.0);
                e[a] = 1.0;
                float lp = luminance(sampleFlood(vp + e).rgb);
                float ln = luminance(sampleFlood(vp - e).rgb);
                bool hp = lp > 1e-4, hn = ln > 1e-4;
                grad[a] = (hp && hn) ? lp - ln : (hp ? 2.0 * (lp - lum) : (hn ? 2.0 * (lum - ln) : 0.0));
#if BLOCKLIGHT_STYLE >= 1
                // A one-sided difference pointing into the dark (solid) neighbour: the
                // light cannot come from inside it, the face lies level with the light
                // (vanilla light drops by one block either way there, the kink of the
                // Manhattan distance): no component along this axis.
                if (hp != hn && (hp ? grad[a] < 0.0 : grad[a] > 0.0)) grad[a] = 0.0;
#endif
            }
            float g = length(grad);
            if (g > 1e-9) {
                vec3 l = grad / g;
#if BLOCKLIGHT_STYLE >= 1
                // Strong gradients = a nearby dominant source. Far from the lamps (light
                // come around obstacles, several lights about as strong) the gradient no
                // longer points to a light: omnidirectional, Manhattan distance.
                float w = saturate(g * top / lum * 7.5) * edge * smoothstep(0.3, 0.55, top);
                float facing = blockLightLambertRough(normal, l);
#if BLOCKLIGHT_PROBES > 0
                float trust;
                vec3 offset = floodLightOffset(vp, top * 15.0, grad, trust);
                float len = length(offset);
                if (len > 0.5) {
                    b.dist = mix(1.0, len / max(dot(abs(offset), vec3(1.0)), 1e-3), w * trust);
  #if BLOCKLIGHT_PROBES == 2
                    facing = mix(facing, blockLightLambert(dot(normal, offset / len)), trust);
  #endif
                }
#endif
                // DIRECTIONAL_BLOCKLIGHT 0.5 (default) and up: full direction; 0 = omni.
                b.dir = mix(1.0, facing, w * saturate(float(DIRECTIONAL_BLOCKLIGHT) * 2.0));
#else
                // Strong gradients = a nearby dominant source; flat fields stay omni.
                // One light level per block (2/15 over the two-block difference) counts
                // as fully directional.
                float w = float(DIRECTIONAL_BLOCKLIGHT) * saturate(g * top / lum * 7.5) * edge;
                b.dir = mix(1.0, saturate(dot(normal, l) * DIRBL_WRAP_SCALE + DIRBL_WRAP_BIAS), w);
#endif
            }
            }
        }
    }
#endif
    return b;
}

#if BLOCKLIGHT_STYLE >= 1
// Color of the light a face gets (luminance 1). The eye adapts in part to the color of a
// lamp, so its light reads less saturated than its pure color temperature
// (BLOCKLIGHT_SATURATION), and close to it, where it is bright, it turns white-hot; the
// color shows in full where the light fades out. direct = blockLightDirect() (1 at one
// block from the lamp).
vec3 blockLightTint(vec3 color, float direct) {
#if BLOCKLIGHT_STYLE == 2
    // Soft style: the warm color of the lamp (BLOCKLIGHT_SATURATION), only slightly whiter
    // right at the lamp (no white-hot patch).
    float hot = smoothstep(0.4, 1.0, direct / BL_PEAK);
    return saturateColor(color, BLOCKLIGHT_SATURATION * (1.0 - 0.12 * hot));
#else
    // Whiter only within about a block and a half of the lamp (direct > 0.4).
    float hot = smoothstep(0.4, 1.0, direct);
    return saturateColor(color, BLOCKLIGHT_SATURATION * (1.0 - 0.35 * hot));
#endif
}
#endif

// Irradiance (divided by pi, like every other light) from the vanilla block lightmap.
vec3 blockLighting(float lmBlock, vec3 playerPos, vec3 flatNormal, vec3 normal) {
#ifdef USE_DIR_FLOOD
    lmBlock = occludedBlockLight(lmBlock, playerPos, flatNormal);
#endif
#if BLOCKLIGHT_STYLE >= 1
    float level = saturate(lmBlock) * 15.0;
    if (level <= 0.0) return vec3(0.0);
    BlockLight b = blockLightAt(playerPos, flatNormal, normal);
    float direct = blockLightDirect(max((15.0 - level) * b.dist, 1.0));
    float flicker = mix(1.0, flameFlicker(0.0), b.flame);
    // Only the direct light has a direction; the bounced light comes from all around.
    float intensity = (direct * b.dir + blockLightBounce(level)) * BLOCKLIGHT_INTENSITY * flicker;
    return blockLightTint(b.color, direct) * intensity;
#else
    float intensity = blocklightFalloff(lmBlock) * BLOCKLIGHT_INTENSITY;
    if (intensity <= 0.0) return vec3(0.0);
    BlockLight b = blockLightAt(playerPos, flatNormal, normal);
    float flicker = mix(1.0, flameFlicker(0.0), b.flame);
    return b.color * intensity * b.dir * flicker;
#endif
}

#ifdef HAND_LIGHT
// Where a held light is, in player space: beside and below the eyes, a little forward.
// side = +1 main hand (right), -1 off hand.
vec3 heldLightPosition(float side) {
    vec3 right = gbufferModelViewInverse[0].xyz;
    vec3 forward = -gbufferModelViewInverse[2].xyz;
    return right * (0.34 * side) + vec3(0.0, -0.3, 0.0) + forward * 0.3;
}

// One held light: a point source at the hand, its own color and flicker.
vec3 heldLight(vec3 playerPos, vec3 normal, int level, int id, float side) {
    if (level <= 0) return vec3(0.0);
    vec3 toLight = heldLightPosition(side) - playerPos;
    float dist = length(toLight);
    float lm = saturate((float(level) - dist) / 15.0);
    vec4 e = isEmitter(id) ? emitterLight(id) : vec4(blockLightDefaultColor(), 1.0);
    float flicker = emitterFlickers(id) ? flameFlicker(3.0 + side) : 1.0;
    vec3 l = toLight / max(dist, 1e-3);
#if BLOCKLIGHT_STYLE >= 1
    // The true distance to the hand is known: windowed inverse square from it, the
    // dimmer items (level < 15) as if they were further away.
    if (lm <= 0.0) return vec3(0.0);
    float direct = blockLightDirect(max(dist + 15.0 - float(level), 1.0));
    float intensity = (direct * blockLightLambert(dot(normal, l)) + blockLightBounce(lm * 15.0))
                    * HAND_LIGHT_INTENSITY * BLOCKLIGHT_INTENSITY;
    return blockLightTint(e.rgb, direct) * intensity * flicker;
#else
    float intensity = blocklightFalloff(lm) * HAND_LIGHT_INTENSITY * BLOCKLIGHT_INTENSITY;
    if (intensity <= 0.0) return vec3(0.0);
    float lambert = mix(saturate(dot(normal, l)), 1.0, 0.2);
    return e.rgb * intensity * lambert * flicker;
#endif
}

// Lights held by the player: each hand is its own source (a torch and a soul lantern
// give two colors). No occlusion here; deferred adds screen-space shadows.
vec3 handLighting(vec3 playerPos, vec3 normal) {
    return heldLight(playerPos, normal, heldBlockLightValue, heldItemId, 1.0)
         + heldLight(playerPos, normal, heldBlockLightValue2, heldItemId2, -1.0);
}
#endif

#endif
