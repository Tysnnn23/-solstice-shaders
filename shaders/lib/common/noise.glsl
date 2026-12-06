// Noise and dithering. Everything is procedural: no texture dependency.
#ifndef SOLSTICE_NOISE
#define SOLSTICE_NOISE

// Interleaved gradient noise (Jimenez 2014).
float ign(vec2 p) { return fract(52.9829189 * fract(0.06711056 * p.x + 0.00583715 * p.y)); }
// Temporal variant: different pattern every frame, decorrelated by TAA.
float ignTemporal(vec2 p, int frame) { return ign(p + 5.588238 * float(frame & 63)); }

// R2 quasi-random sequence (Roberts 2018).
vec2 r2(int n) { return fract(vec2(0.7548776662, 0.5698402910) * float(n) + 0.5); }
float r1(int n) { return fract(0.6180339887 * float(n) + 0.5); }

// Integer hashes (lowbias32).
uint hashU(uint x) {
    x ^= x >> 16u; x *= 0x7feb352du;
    x ^= x >> 15u; x *= 0x846ca68bu;
    x ^= x >> 16u;
    return x;
}
float hash11(uint x) { return float(hashU(x)) * (1.0 / 4294967295.0); }
float hash12(uvec2 p) { return hash11(p.x + hashU(p.y)); }
float hash13(uvec3 p) { return hash11(p.x + hashU(p.y + hashU(p.z))); }
vec2  hash22(uvec2 p) { uint h = hashU(p.x + hashU(p.y)); return vec2(float(h & 65535u), float(h >> 16u)) / 65535.0; }
vec3  hash33(uvec3 p) {
    uint h = hashU(p.x + hashU(p.y + hashU(p.z)));
    uint g = hashU(h);
    return vec3(float(h & 65535u) / 65535.0, float(h >> 16u) / 65535.0, float(g & 65535u) / 65535.0);
}

// 2D/3D value noise with quintic interpolation. Output in [0,1].
float valueNoise2(vec2 p) {
    vec2 i = floor(p); vec2 f = p - i;
    vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    uvec2 c = uvec2(ivec2(i) + 32768);
    float a = hash12(c);
    float b = hash12(c + uvec2(1, 0));
    float d = hash12(c + uvec2(0, 1));
    float e = hash12(c + uvec2(1, 1));
    return mix(mix(a, b, u.x), mix(d, e, u.x), u.y);
}

float valueNoise3(vec3 p) {
    vec3 i = floor(p); vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    uvec3 c = uvec3(ivec3(i) + 32768);
    float n000 = hash13(c);
    float n100 = hash13(c + uvec3(1, 0, 0));
    float n010 = hash13(c + uvec3(0, 1, 0));
    float n110 = hash13(c + uvec3(1, 1, 0));
    float n001 = hash13(c + uvec3(0, 0, 1));
    float n101 = hash13(c + uvec3(1, 0, 1));
    float n011 = hash13(c + uvec3(0, 1, 1));
    float n111 = hash13(c + uvec3(1, 1, 1));
    return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
               mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

#endif
