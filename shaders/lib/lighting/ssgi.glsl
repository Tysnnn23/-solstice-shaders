// Screen-space global illumination (SSGI): the light that the surfaces in view send to
// each other. A sunlit red wall tints the floor in front of it, a lamp-lit wall warms the
// room, without path tracing.
//
// Gathering (deferred1, half resolution, with the sun bounce; SSGI_GATHER defined):
// horizon slices around the view vector, as in the AO (lib/programs/deferred_ao.glsl),
// with a visibility bitmask (after Therrien, Levesque & Gilet 2023, "Screen Space Indirect
// Lighting with Visibility Bitmask"): each slice's half circle above the surface is cut
// into 32 sectors of equal cosine weight. A depth sample is a slab SSGI_THICKNESS blocks
// deep; the sectors it covers that no closer sample took yet are its share of the
// hemisphere, lit by what that surface sent last frame (TAA history colortex3,
// reprojected). Back faces and light sources only block (the block light of a lamp
// already comes from the floodfill). Samples off screen or beyond SSGI_RADIUS blocks are
// unknown: those directions keep the lights of the lighting pass. The result is a
// cosine-weighted average radiance, i.e. irradiance divided by pi, like the sky ambient.
// Since last frame's picture already holds the indirect light, every frame adds one
// more bounce (multiple bounces converge, the loop gain being the albedo times the
// covered share). Accumulated over frames with the sun bounce history (deferred_pt.glsl).
//
// Energy (lighting pass, sampleSsgi): the SSGI light only stands for the directions it
// found a surface in. Per pixel it also gives the share of the hemisphere taken by those
// surfaces beyond the reach of the AO (cFar):
//  - the sky ambient: the AO already took out the close occluders; the far ones hide
//    sky too, unless the sky term already assumes less sky than what is left (indoor
//    falloff of a room, canopy shade, vanilla sky light): sky *= min(1, open / assumed).
//  - the room light (INDOOR_BOUNCE) estimates the light of the surroundings in every
//    direction: it keeps only the share SSGI did not see (open / ao). Where SSGI sees
//    the whole room, its own light replaces it.
//  - the sun bounce (SUN_BOUNCE) keeps the first bounce of the sunlight in every
//    direction (it finds it off screen too, and checks the walls in between): SSGI takes
//    that first bounce out of the surfaces under cover it sees (SSGI_SUN_SPLIT below).
//    Its later bounces (SUN_BOUNCE_MULTI) are kept only for the share SSGI did not see.
// Requires: settings, uniforms, math, color, encoding, space.
// Gather: materials; depthtex0, colortex1 and colortex2 declared by the program.
// Lighting: lib/lighting/path_traced.glsl included first.
#ifndef SOLSTICE_SSGI
#define SOLSTICE_SSGI

// Overworld only (deferred1 runs there without path tracing), never with path tracing,
// which finds this light (and the off-screen one) itself.
#if defined SSGI && defined WORLD_OVERWORLD && !(defined PATH_TRACING && defined COLORED_LIGHTS && defined IRIS_FEATURE_CUSTOM_IMAGES)
#define USE_SSGI

// Depth of a depth-buffer sample (blocks): what lies behind a surface seen on screen.
const float SSGI_THICKNESS = 0.75;
// Largest step (blocks) between two samples of the same surface that still closes the gap.
const float SSGI_GAP = 2.5;
// Frames of history: shorter than the sun bounce (its input, last frame's picture,
// already lags one frame per bounce).
const float SSGI_HISTORY = 16.0;

// SSGI fades out with the distance (blocks): far away its radius covers a few pixels.
float ssgiFade(float dist) {
    return 1.0 - smoothstep(64.0, 96.0, dist);
}

#ifdef SSGI_GATHER
#ifndef SOLSTICE_COLORTEX3 // also declared by lib/atmosphere/lightning.glsl
#define SOLSTICE_COLORTEX3
uniform sampler2D colortex3;
#endif

// Sectors [ua, ub] (0-1, equal cosine weight) of a slice as 32 bits. A sector is taken
// when at least a quarter of it is covered: a sample in the surface's own plane (ua = ub
// = 0 or 1, up to rounding) takes none.
uint ssgiSectors(float ua, float ub) {
    int start = clamp(int(floor(ua * 32.0 + 0.25)), 0, 32);
    int end = clamp(int(ceil(ub * 32.0 - 0.25)), start, 32);
    int count = end - start;
    if (count <= 0) return 0u;
    uint m = count >= 32 ? 0xffffffffu : (1u << uint(count)) - 1u;
    return m << uint(start);
}

// Position (0-1, equal cosine weight) in the slice's half circle above the surface of the
// unit direction w seen from the receiver: 0.5 + 0.5 sin(angle from the normal), the
// directions below the surface clamped to its edge on the side sgn (on that side the
// angle from v runs from 0 to sgn * pi, so it can only leave the half circle there; the
// sign of the sine would wrap past pi and span the whole hemisphere). v: towards the eye,
// sgn: side of the slice, cosN/sinN: angle of the projected normal from v.
float ssgiSectorPos(vec3 w, vec3 v, float sgn, float cosN, float sinN) {
    float c = dot(w, v);
    float sw = sgn * sqrt(max(1.0 - c * c, 0.0));
    float sinRel = sw * cosN - c * sinN;
    float cosRel = c * cosN + sw * sinN;
    return 0.5 + 0.5 * (cosRel < 0.0 ? sgn : sinRel);
}

// Light sent last frame by the surface at playerPos. False when it was off screen.
bool ssgiPreviousRadiance(vec3 playerPos, out vec3 radiance) {
    vec3 prevView = transformPoint(gbufferPreviousModelView, playerPos + cameraPosition - previousCameraPosition);
    vec4 prevClip = gbufferPreviousProjection * vec4(prevView, 1.0);
    radiance = vec3(0.0);
    if (prevClip.w <= 0.0) return false;
    vec2 uv = prevClip.xy / prevClip.w * 0.5 + 0.5;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) return false;
    radiance = texelFetch(colortex3, ivec2(uv * viewSize), 0).rgb;
    return true;
}

// viewPos, nView: receiver (view space) and its flat normal; px: its full-resolution
// texel; noise: two values in [0,1); maxLum: brightest plausible diffuse radiance (the
// history also holds glints of the sun).
// SSGI_SUN_SPLIT (with the sun bounce): the sunlight that surfaces under cover reflect
// first is the sun bounce's (it also finds it off screen and checks the walls in
// between): taken out of their light here. sunLight: illuminance of the sun or moon
// (clouds included), lightDir: towards it (world space). The open-sky surfaces (a sunlit
// wall outside) are no part of the sun bounce and keep their whole light.
// Returns rgb = indirect irradiance / pi, a = cosine share of the hemisphere taken by
// surfaces beyond the reach of the AO.
vec4 ssgiGather(vec3 viewPos, vec3 nView, ivec2 px, vec2 noise, float maxLum, vec3 sunLight, vec3 lightDir) {
    float dist = -viewPos.z;
    float radiusPx = min(SSGI_RADIUS * gbufferProjection[1][1] / dist * 0.5 * viewHeight, viewHeight);
    if (radiusPx < 2.0) return vec4(0.0);
    vec3 v = normalize(-viewPos);
    ivec2 fullSize = ivec2(viewSize);
#if AO_MODE > 0
    const float aoReach2 = AO_RADIUS * AO_RADIUS;
#else
    const float aoReach2 = 0.0;
#endif

    vec3 light = vec3(0.0);
    float far = 0.0, slicesWeight = 0.0;
    for (int s = 0; s < SSGI_SLICES; ++s) {
        float phi = (float(s) + noise.x) * (PI / float(SSGI_SLICES));
        vec2 dir = vec2(cos(phi), sin(phi));
        // Slice frame (same conventions as the GTAO of deferred_ao.glsl).
        vec3 dirV = vec3(dir, 0.0);
        vec3 orthoDir = dirV - dot(dirV, v) * v;
        vec3 axis = normalize(cross(dirV, v));
        vec3 projN = nView - axis * dot(nView, axis);
        float projLen = length(projN) + 1e-5;
        float cosN = saturate(dot(projN, v) / projLen);
        float sinN = sign(dot(orthoDir, projN)) * sqrt(1.0 - cosN * cosN);

        uint taken = 0u;
        vec3 sliceLight = vec3(0.0);
        float sliceFar = 0.0;
        for (int side = 0; side < 2; ++side) {
            float sgn = side == 0 ? -1.0 : 1.0;
            // Last sample of this side: a sample close to it (the same surface, or one
            // joining it) closes the gap between the two slabs, so sparse samples along a
            // wall or a ceiling still cover it whole.
            vec3 prevPos = vec3(0.0);
            float prevU = 0.0;
            bool prevValid = false;
            for (int i = 0; i < SSGI_STEPS; ++i) {
                float t = (float(i) + noise.y) / float(SSGI_STEPS);
                ivec2 spx = px + ivec2(dir * sgn * max(t * t * radiusPx, 1.0 + float(i)));
                if (any(lessThan(spx, ivec2(0))) || any(greaterThanEqual(spx, fullSize))) break;
                float d = texelFetch(depthtex0, spx, 0).r;
                if (d >= 1.0 || isHand(d)) { prevValid = false; continue; }
                vec3 sp = screenToView((vec2(spx) + 0.5) / viewSize, d);
                vec3 delta = sp - viewPos;
                float len2 = dot(delta, delta);
                if (len2 > SSGI_RADIUS * SSGI_RADIUS || len2 < 1e-6) { prevValid = false; continue; }
                // Sectors of the front and of the back of the slab.
                float uf = ssgiSectorPos(delta * inversesqrt(len2), v, sgn, cosN, sinN);
                float ub = ssgiSectorPos(normalize(sp + normalize(sp) * SSGI_THICKNESS - viewPos), v, sgn, cosN, sinN);
                float lo = min(uf, ub), hi = max(uf, ub);
                vec3 step = sp - prevPos;
                if (prevValid && dot(step, step) < SSGI_GAP * SSGI_GAP) {
                    lo = min(lo, prevU);
                    hi = max(hi, prevU);
                }
                prevPos = sp; prevU = uf; prevValid = true;
                uint bits = ssgiSectors(lo, hi);
                uint fresh = bits & ~taken;
                if (fresh == 0u) continue;
                // Plants and leaves are left out: thin and full of holes, they would hide
                // far more than they do as slabs (a lawn would light itself).
                vec4 a = texelFetch(colortex1, spx, 0);
                vec2 a1 = unpack2x8(a.y);
                if (isPlant(int(round(a1.y * 255.0))) && int(round(a1.y * 255.0)) != MAT_PLANT_SOLID) { prevValid = false; continue; }
                taken |= bits;
                float share = float(bitCount(fresh)) * (1.0 / 32.0);
                // The AO darkens the sky behind the close occluders (same falloff).
                sliceFar += share * (aoReach2 > 0.0 ? 1.0 - saturate(1.0 - len2 / aoReach2) : 1.0);
                // Light: front faces turned to the receiver, light sources excepted.
                vec4 b = texelFetch(colortex2, spx, 0);
                if (dot(mat3(gbufferModelView) * decodeNormal(b.xy), delta) >= 0.0 || unpack2x8(b.w).x > 0.01) continue;
                vec3 samplePlayer = viewToPlayer(sp);
                vec3 radiance;
                if (!ssgiPreviousRadiance(samplePlayer, radiance)) continue;
                float lum = luminance(radiance);
                if (lum > maxLum) radiance *= maxLum / lum;
#ifdef SSGI_SUN_SPLIT
                if (maxOf(sunLight) > 1e-5) {
                    vec3 fn = decodeNormalByte(unpack2x8(a.w).y);
                    float nl = dot(fn, lightDir);
                    // Same cover weight as the shadow pass (lib/programs/shadow.glsl).
                    float cover = 1.0 - smoothstep(13.0, 14.8, unpack2x8(a.z).y * 15.0);
                    if (nl > 0.0 && cover > 0.0) {
                        vec3 albedo = srgbToLinear(vec3(unpack2x8(a.x), a1.x));
                        radiance = max(radiance - albedo * sunLight * (nl * cover * shadowSimple(samplePlayer + fn * 0.1)), 0.0);
                    }
                }
#endif
                sliceLight += radiance * share;
            }
        }
        light += sliceLight * projLen;
        far += sliceFar * projLen;
        slicesWeight += projLen;
    }
    return vec4(light, far) / max(slicesWeight, 1e-4);
}
#else

uniform sampler2D colortex14;
#if !defined USE_PATH_TRACING && !defined USE_SUN_BOUNCE
uniform sampler2D colortex10;
uniform sampler2D colortex11;
#endif

// Full-resolution SSGI: the depth- and normal-aware filter of samplePathTraced()
// (lib/lighting/path_traced.glsl) over colortex14, with the same weights. Returns
// rgb = indirect irradiance / pi, a = share of the hemisphere taken beyond the AO
// (cFar). sunBounce: what samplePathTraced() returns, read in the same pass (0 without
// SUN_BOUNCE).
vec4 sampleSsgi(vec2 fragCoord, float dist, vec3 flatNormal, out vec4 sunBounce) {
    sunBounce = vec4(0.0);
    ivec2 base = ivec2(fragCoord * 0.5);
    ivec2 maxPx = ivec2(viewSize * 0.5) - 1;
    float centerCount = texelFetch(colortex10, clamp(base, ivec2(0), maxPx), 0).a;
    int stride = centerCount < 6.0 ? 2 : 1;
#ifdef PT_MOTION_FILTER
    int radius = centerCount < 3.0 ? 2 : 1;
#else
    const int radius = 1;
#endif
    vec3 sum = vec3(0.0);
    vec4 ssgi = vec4(0.0);
    float weight = 0.0, wsum = 0.0;
    for (int y = -radius; y <= radius; ++y) {
        for (int x = -radius; x <= radius; ++x) {
            ivec2 q = clamp(base + ivec2(x, y) * stride, ivec2(0), maxPx);
            vec4 gi = texelFetch(colortex10, q, 0);
            vec4 d = texelFetch(colortex11, q, 0);
            if (gi.a < 1.0) continue;
            float wd = exp(-abs(d.r - dist) / (0.03 * dist + 0.05) * 2.0);
            float wn = pow(saturate(dot(decodeNormal(d.gb), flatNormal)), 8.0);
            float wk = (x == 0 && y == 0) ? 1.0 : (radius > 1 ? exp(-0.2 * float(x * x + y * y)) : 0.65);
            float w = wd * wn * wk * (0.25 + min(gi.a, 12.0) / 12.0);
            sum += gi.rgb * w;
            weight += d.a * w;
            ssgi += texelFetch(colortex14, q, 0) * w;
            wsum += w;
        }
    }
    if (wsum < 1e-4) return vec4(0.0);
#ifdef USE_SUN_BOUNCE
    sunBounce = vec4(sum / wsum, weight / wsum);
#endif
    return max(ssgi / wsum, 0.0);
}
#endif

#endif
#endif
