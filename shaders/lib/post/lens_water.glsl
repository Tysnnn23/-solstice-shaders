// Water on the eyes/lens after leaving the water (LENS_WATER).
// Driven by the custom uniform `lensWater` (shaders.properties): 1 under water, then it
// halves every 2.5 s, which gives the time since the player came out.
//  0.0 - 0.8 s : a film of water streams down the whole view, wavy and blurred;
//  0.3 s on    : the film breaks into drops of every size. Each drop is a small lens: it
//                shows the scene upside down and out of focus, with a dark rim and a
//                glint of light on its upper side. Some big drops slide down and leave a
//                trail of droplets; the others shrink and evaporate one by one.
// Everything is gone after about 9 seconds. Own technique, procedural.
// Requires: uniforms, math, noise.
#ifndef SOLSTICE_LENS_WATER
#define SOLSTICE_LENS_WATER

uniform float lensWater;

struct LensWater {
    vec2 offset;     // uv offset of the refracted sample
    float blur;      // blur radius in uv (0 = sharp)
    float rim;       // darkening at the edge of the drops
    float glint;     // highlight
    float coverage;  // anything at all on this pixel
};

float lensTime() {
    return -log2(max(lensWater, 1e-4)) * 2.5;
}

// One drop: p and c in screen units (y = 1 is the screen height). r = radius.
void addDrop(inout LensWater w, vec2 p, vec2 c, float r) {
    if (r <= 0.0005) return;
    vec2 d = (p - c) / r;
    // Gravity flattens the top and rounds out the bottom of the drop.
    d.y *= d.y > 0.0 ? 1.18 : 0.92;
    float d2 = dot(d, d);
    if (d2 >= 1.0) return;
    float h = sqrt(1.0 - d2);
    // A drop of water is a thick lens: the image is flipped around its center.
    w.offset = (c - p) * 1.7 + d * r * 0.25 * h;
    w.blur = max(w.blur, r * 0.18);
    w.rim = max(w.rim, smoothstep(0.78, 1.0, sqrt(d2)) * 0.3);
    vec2 g = d - vec2(-0.3, 0.42);
    w.glint = max(w.glint, exp(-dot(g, g) * 60.0) * 0.7 + 0.08 * smoothstep(0.88, 1.0, sqrt(d2)) * step(0.0, d.y));
    w.coverage = 1.0;
}

LensWater lensWaterAt(vec2 uv) {
    LensWater w = LensWater(vec2(0.0), 0.0, 0.0, 0.0, 0.0);
    if (isEyeInWater != 0 || lensWater < 0.025) return w;
    float t = lensTime();
    vec2 p = vec2(uv.x * aspectRatio, uv.y);

    // --- the film of water streaming down ---
    float film = 1.0 - smoothstep(0.3, 1.2, t);
    if (film > 0.0) {
        vec2 q = p * vec2(7.0, 3.0) + vec2(0.0, t * 2.6);
        vec2 n = vec2(valueNoise2(q), valueNoise2(q + 19.7)) - 0.5;
        n += 0.5 * (vec2(valueNoise2(q * 2.7 + 3.1), valueNoise2(q * 2.7 + 8.3)) - 0.5);
        w.offset = n * 0.035 * film;
        w.blur = 0.006 * film;
        w.coverage = film;
    }

    // --- drops, two sizes; they appear as the film breaks up ---
    float appear = smoothstep(0.5, 1.1, t);
    if (appear <= 0.0) return w;
    for (int layer = 0; layer < 3; ++layer) {
        float cell = layer == 0 ? 0.09 : (layer == 1 ? 0.038 : 0.016);
        vec2 g = p / cell;
        vec2 base = floor(g - 0.5);
        for (int i = 0; i < 4; ++i) {
            vec2 c = base + vec2(i & 1, i >> 1);
            ivec2 ci = ivec2(c) & 4095;
            vec3 h = hash33(uvec3(ci, 311 + layer));
            if (h.z > (layer == 0 ? 0.2 : (layer == 1 ? 0.28 : 0.4))) continue;
            // Each drop evaporates at its own time, shrinking first; few big ones, many small.
            float life = (layer == 0 ? 3.5 : (layer == 1 ? 2.2 : 1.4)) + 5.0 * fract(h.x * 7.3 + h.y);
            float r = cell * (0.12 + 0.3 * h.x * h.x) * appear * saturate((life - t) / 1.5);
            vec2 center = (c + 0.25 + 0.5 * h.xy) * cell;
            addDrop(w, p, center, r);
        }
    }
    // --- big drops that slide down, with their trail ---
    {
        const float colW = 0.11;
        float col = floor(p.x / colW);
        vec3 h = hash33(uvec3(ivec2(col, 77) & 4095, 523));
        if (h.z < 0.3) {
            float start = 0.4 + 1.5 * h.x;
            float s = max(t - start, 0.0);
            // Stick, then accelerate as the drop gathers water.
            float y0 = 0.35 + 0.6 * h.y;
            float y = y0 - 0.12 * s * s - 0.05 * s;
            float r = colW * 0.16 * saturate((7.5 - t) / 1.5);
            float x = (col + 0.5 + 0.25 * (h.x - 0.5)) * colW + 0.006 * sin(y * 40.0 + h.y * 10.0);
            addDrop(w, p, vec2(x, y), r);
            // Trail: a thin wet line and tiny droplets left behind.
            if (s > 0.0 && p.y > y && p.y < y0 && abs(p.x - x) < r * 0.45) {
                float k = (p.y - y) / max(y0 - y, 1e-3);
                float beads = step(0.55, fract(p.y * 55.0 + h.x * 9.0)) * (1.0 - k);
                float trail = (1.0 - abs(p.x - x) / (r * 0.45)) * saturate((5.0 - s) / 3.0);
                if (trail > 0.0) {
                    w.offset += vec2(sign(p.x - x) * 0.004, 0.006) * trail;
                    w.rim = max(w.rim, 0.15 * trail * beads);
                    w.coverage = max(w.coverage, trail);
                }
            }
        }
    }
    float fade = saturate(lensWater * 8.0);
    w.offset *= fade;
    w.blur *= fade;
    w.rim *= fade;
    w.glint *= fade;
    w.coverage *= fade;
    return w;
}

#endif
