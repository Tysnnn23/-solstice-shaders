// Depth of field (DOF only, before the TAA which resolves the remaining sampling noise).
// What is nearer or farther than the focus goes out of focus like through a real lens
// (thin lens CoC, see lib/post/dof.glsl). Three passes:
//  - composite3, PROG_DOF_PREFILTER, half resolution: colour and signed CoC of each
//    2x2 block. colortex5 = colour * w, w (w = how blurred: sharp content barely counts
//    once mip-mapped, so it never smears into the blur around it); colortex9 = signed
//    CoC in half-resolution pixels, plus the near-field radius and mask (their mips give
//    the near-field dilation).
//  - composite4, PROG_DOF_GATHER, half resolution: scatter-as-gather on a golden-angle
//    spiral scaled to each pixel's own radius (enlarged where a blurred foreground can
//    reach it), with the mip level matching the tap spacing: wide and smooth blur, round
//    soft bokeh, no stippling. Two layers: the near field (in front of the focus plane,
//    with its coverage) and the pixel's own layer, where what lies behind cannot spread
//    farther than the pixel itself is blurred (no halo around a sharp subject).
//    colortex5 = own layer, colortex7 = near field (premultiplied).
//  - composite5, PROG_DOF_RESOLVE, full resolution: the sharp picture where in focus, a
//    small full-resolution disk for blurs of a few pixels (no pop between sharp and
//    blurred), the half-resolution own layer (depth-aware upsampling) beyond, then the
//    near field over it. The hand is never blurred.
#include "/lib/settings.glsl"
#include "/lib/common/uniforms.glsl"
#include "/lib/common/math.glsl"
#include "/lib/common/noise.glsl"
#include "/lib/common/space.glsl"

uniform sampler2D colortex3;
#ifndef PROG_DOF_GATHER
uniform sampler2D colortex0;
uniform sampler2D colortex6;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
#define DOF_PIXEL_COC
#endif
#include "/lib/post/dof.glsl"

// Weight of sharp content in the mip-mapped colour (prefilter).
#define DOF_SHARP_WEIGHT 0.02
// Taps where the CoC is negative by more than this (half-resolution pixels) belong to
// the near field.
#define DOF_NEAR 0.5
// Full-resolution blur radius (pixels) where the half-resolution layer takes over from
// the small full-resolution disk.
#define DOF_SMALL_MAX 3.0

// Focus of this frame (optical power), computed once per vertex.
#if defined DOF && !defined PROG_DOF_GATHER
  #ifdef VSH
flat out float focusD;
  #else
flat in float focusD;
  #endif
#endif

#ifdef VSH
void main() {
    gl_Position = ftransform();
#if defined DOF && !defined PROG_DOF_GATHER
    focusD = dofFocus();
#endif
}
#endif

#ifdef FSH
#ifdef PROG_DOF_GATHER
const bool colortex5MipmapEnabled = true;
const bool colortex9MipmapEnabled = true;
uniform sampler2D colortex5;
uniform sampler2D colortex9;
/* RENDERTARGETS: 5,7 */
layout(location = 0) out vec4 outOwn;
layout(location = 1) out vec4 outNear;
#else
#ifdef PROG_DOF_PREFILTER
/* RENDERTARGETS: 5,9 */
layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outCoc;
#else
uniform sampler2D colortex5;
uniform sampler2D colortex7;
uniform sampler2D colortex9;
/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outColor;
#endif
#endif

#ifdef DOF
// Size of the half-resolution passes (Iris truncates the scaled viewport).
vec2 halfSize() { return floor(viewSize * 0.5); }

#ifdef PROG_DOF_GATHER
// Texture coordinates of a half-resolution position read at mip `lod`, kept inside the
// written quarter of the buffer (the rest holds unrelated data).
vec2 halfUv(vec2 pos, float lod) {
    float cell = exp2(ceil(lod));
    vec2 hi = (floor(halfSize() / cell) - 0.5) * cell;
    return clamp(pos, vec2(0.5 * cell), max(hi, vec2(0.5 * cell))) / viewSize;
}
#endif
#endif

void main() {
#ifndef DOF
  #ifdef PROG_DOF_GATHER
    outOwn = vec4(0.0);
    outNear = vec4(0.0);
  #elif defined PROG_DOF_PREFILTER
    outColor = vec4(0.0);
    outCoc = vec4(0.0);
  #else
    outColor = vec4(texelFetch(colortex0, ivec2(gl_FragCoord.xy), 0).rgb, 1.0);
  #endif
#else

#if defined PROG_DOF_PREFILTER
    // ----------------------------------------------------------------- prefilter
    ivec2 base = ivec2(gl_FragCoord.xy) * 2;
    ivec2 maxPx = ivec2(viewSize) - 1;
    vec3 c[4];
    float s[4];
    int hands = 0;
    int ref = -1;
    for (int i = 0; i < 4; ++i) {
        ivec2 px = min(base + ivec2(i & 1, i >> 1), maxPx);
        c[i] = texelFetch(colortex0, px, 0).rgb;
        s[i] = dofPixelCoc(px, focusD);
        if (s[i] <= DOF_HAND_COC * 0.5) { ++hands; continue; }
        // Reference: the most blurred sample (the nearer one on a tie), so a block on the
        // edge of a sharp subject joins the blur around it.
        if (ref < 0 || abs(s[i]) > abs(s[ref]) + 0.01 || (abs(s[i]) > abs(s[ref]) - 0.01 && s[i] < s[ref])) ref = i;
    }
    if (hands >= 2 || ref < 0) {
        // The hand: never spread, never part of anything's blur.
        outColor = vec4(0.0);
        outCoc = vec4(DOF_HAND_COC, 0.0, 0.0, 0.0);
        return;
    }
    // Average of the samples in the same layer as the reference.
    vec3 col = vec3(0.0);
    float coc = 0.0, n = 0.0;
    for (int i = 0; i < 4; ++i) {
        if (s[i] <= DOF_HAND_COC * 0.5 || abs(s[i] - s[ref]) > 1.0) continue;
        col += c[i];
        coc += s[i];
        n += 1.0;
    }
    col /= n;
    coc /= n;
    float w = max(smoothstep(0.5, 1.5, abs(coc)), DOF_SHARP_WEIGHT);
    float h = coc * 0.5;    // half-resolution pixels
    float nearMask = h < -DOF_NEAR ? 1.0 : 0.0;
    outColor = vec4(col * w, w);
    outCoc = vec4(h, -h * nearMask, nearMask, 0.0);

#elif defined PROG_DOF_GATHER
    // ----------------------------------------------------------------- gather
    ivec2 hp = ivec2(gl_FragCoord.xy);
    float sP = texelFetch(colortex9, hp, 0).r;
    vec4 cP = texelFetch(colortex5, hp, 0);
    vec3 colP = cP.rgb / max(cP.a, 1e-6);
    outOwn = vec4(colP, 1.0);
    outNear = vec4(0.0);
    if (sP <= DOF_HAND_COC * 0.5) return;

    // Near-field dilation: the mean near-field radius around (coarse mips of the
    // near-field radius and mask). Where a blurred foreground can reach this pixel, the
    // gather widens to its radius.
    float cap = DOF_MAX_BLUR * viewHeight * 0.5;
    float lodN = ceil(log2(max(cap, 1.0)));
    float nearR = 0.0;
    for (int i = 0; i < 5; ++i) {
        vec2 o = i == 0 ? vec2(0.0) : vec2((i & 1) == 0 ? -0.7 : 0.7, i < 3 ? -0.7 : 0.7) * cap;
        vec4 m = textureLod(colortex9, halfUv(gl_FragCoord.xy + o, lodN), lodN);
        if (m.b > 1e-3) nearR = max(nearR, m.g / m.b);
    }
    float aP = abs(sP);
    float R = max(aP, min(nearR, cap));
    if (R < 0.5) return;

    // Sample count follows the disk area; the mip level matches the tap spacing, so each
    // tap stands for its share of the disk (smooth result even with few taps).
    int N = int(clamp(ceil(R * R), 8.0, float(DOF_SAMPLES)));
    float spacing = R * sqrt(PI / float(N));
    float lod = clamp(log2(spacing), 0.0, 5.0);
    float area = R * R / float(N);
    float phi = ignTemporal(gl_FragCoord.xy, frameCounter) * TAU;
    bool nearP = sP < -DOF_NEAR;

    // Own layer: this pixel first (its own texel's share).
    vec3 ownSum = vec3(0.0);
    float ownW = 0.0;
    if (!nearP) {
        float w0 = cP.a / max(aP * aP, 1.0);
        ownSum = colP * w0;
        ownW = w0;
    }
    vec3 nearSum = vec3(0.0);
    float nearW = 0.0;
    vec2 hs = halfSize();
    for (int i = 0; i < DOF_SAMPLES; ++i) {
        if (i >= N) break;
        float r = R * sqrt((float(i) + 0.5) / float(N));
        float a = float(i) * 2.39996323 + phi;
        vec2 pos = clamp(gl_FragCoord.xy + r * vec2(cos(a), sin(a)), vec2(0.5), hs - 0.5);
        float sQ = texelFetch(colortex9, ivec2(pos), 0).r;
        if (sQ <= DOF_HAND_COC * 0.5) continue;
        vec4 cQ = textureLod(colortex5, halfUv(pos, lod), lod);
        if (cQ.a < 1e-5) continue;
        vec3 col = cQ.rgb / cQ.a;
        float aQ = abs(sQ);
        if (sQ < -DOF_NEAR) {
            // Near field: spreads over its whole disk, whatever lies behind.
            float w = saturate(aQ - r + 0.5) * area / max(aQ * aQ, 1.0) * cQ.a;
            nearSum += col * w;
            nearW += w;
        } else if (nearP) {
            // Behind a near-field pixel: what it partly hides, a plain average around.
            float w = area * cQ.a;
            ownSum += col * w;
            ownW += w;
        } else {
            // What lies behind cannot spread farther than this pixel is blurred.
            float w = saturate(min(aQ, aP) - r + 0.5) * area / max(aQ * aQ, 1.0) * cQ.a;
            ownSum += col * w;
            ownW += w;
        }
    }
    float alpha = saturate(nearW);
    outNear = vec4(nearSum / max(nearW, 1e-6) * alpha, alpha);
    outOwn = vec4(ownW > 1e-6 ? ownSum / ownW : colP, 1.0);

#else
    // ----------------------------------------------------------------- resolve
    ivec2 px = ivec2(gl_FragCoord.xy);
    vec3 sharp = texelFetch(colortex0, px, 0).rgb;
    outColor = vec4(sharp, 1.0);
    float sX = dofPixelCoc(px, focusD);
    if (sX <= DOF_HAND_COC * 0.5) return;
    float aX = abs(sX);

    // Half-resolution position of this pixel.
    vec2 hs = halfSize();
    vec2 hpos = clamp(gl_FragCoord.xy * 0.5, vec2(0.5), hs - 0.5);
    vec4 near = textureLod(colortex7, hpos / viewSize, 0.0);
    if (aX < 0.5 && near.a < 1e-3) return;

    vec3 own = sharp;
    if (aX >= 0.5 && aX < DOF_SMALL_MAX) {
        // Small blur: a full-resolution disk of the pixel's own radius. A tap in front
        // reaches this pixel only if its own disk does; one behind spreads no farther
        // than this pixel is blurred.
        vec3 sum = sharp;
        float wsum = 1.0;
        float phi = ignTemporal(gl_FragCoord.xy, frameCounter) * TAU;
        vec2 res = viewSize;
        for (int i = 0; i < 8; ++i) {
            float r = aX * sqrt((float(i) + 0.5) / 8.0);
            float a = float(i) * 2.39996323 + phi;
            vec2 pos = clamp(gl_FragCoord.xy + r * vec2(cos(a), sin(a)), vec2(0.5), res - 0.5);
            float d = texelFetch(depthtex1, ivec2(pos), 0).r;
            if (isHand(d)) continue;
            float sQ = dofCoc(dofDistance(d, pos / res), focusD);
            float reach = sQ < sX ? abs(sQ) : min(abs(sQ), aX);
            float w = saturate(reach - r + 0.5);
            sum += textureLod(colortex0, pos / res, 0.0).rgb * w;
            wsum += w;
        }
        own = sum / wsum;
    }
    float f = smoothstep(DOF_SMALL_MAX - 1.0, DOF_SMALL_MAX, aX);
    if (f > 0.0) {
        // Own layer from half resolution: bilinear weights times CoC similarity, so a
        // blurred background never takes colour from a sharp subject next to it.
        vec2 p = hpos - 0.5;
        ivec2 t0 = ivec2(floor(p));
        vec2 fr = p - vec2(t0);
        ivec2 maxT = ivec2(hs) - 1;
        float sigma = max(0.25 * aX, 0.75);
        vec3 sum = vec3(0.0);
        float wsum = 0.0, best = -1.0;
        vec3 bestCol = sharp;
        for (int i = 0; i < 4; ++i) {
            ivec2 o = ivec2(i & 1, i >> 1);
            ivec2 t = clamp(t0 + o, ivec2(0), maxT);
            float sT = texelFetch(colortex9, t, 0).r * 2.0;
            if (sT <= DOF_HAND_COC) continue;
            vec3 col = texelFetch(colortex5, t, 0).rgb;
            float bw = (o.x == 1 ? fr.x : 1.0 - fr.x) * (o.y == 1 ? fr.y : 1.0 - fr.y);
            float dc = (sT - sX) / sigma;
            float sim = exp(-dc * dc);
            if (sim > best) { best = sim; bestCol = col; }
            sum += col * bw * sim;
            wsum += bw * sim;
        }
        vec3 blurred = wsum > 1e-4 ? sum / wsum : bestCol;
        own = mix(own, blurred, f);
    }
    // The near field over everything else.
    outColor = vec4(own * (1.0 - near.a) + near.rgb, 1.0);
#endif
#endif
}
#endif
