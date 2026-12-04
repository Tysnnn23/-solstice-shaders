// Small math helpers.
#ifndef SOLSTICE_MATH
#define SOLSTICE_MATH

#define PI      3.14159265359
#define TAU     6.28318530718
#define HALF_PI 1.57079632679
#define RCP_PI  0.31830988618

#define saturate(x) clamp(x, 0.0, 1.0)

float sqr(float x) { return x * x; }
vec2  sqr(vec2 x)  { return x * x; }
vec3  sqr(vec3 x)  { return x * x; }
float pow4(float x) { x *= x; return x * x; }
float pow5(float x) { float x2 = x * x; return x2 * x2 * x; }

float maxOf(vec2 v) { return max(v.x, v.y); }
float maxOf(vec3 v) { return max(v.x, max(v.y, v.z)); }
float minOf(vec2 v) { return min(v.x, v.y); }
float minOf(vec3 v) { return min(v.x, min(v.y, v.z)); }

float linearStep(float a, float b, float x) { return saturate((x - a) / (b - a)); }
vec3  linearStep(float a, float b, vec3 x)  { return saturate((x - a) / (b - a)); }

// Division that never produces NaN/Inf.
float safeDiv(float a, float b) { return a / (abs(b) < 1e-6 ? (b < 0.0 ? -1e-6 : 1e-6) : b); }
vec3 safeNormalize(vec3 v) { float l = dot(v, v); return l > 1e-12 ? v * inversesqrt(l) : vec3(0.0, 1.0, 0.0); }

vec3 transformPoint(mat4 m, vec3 p) { return mat3(m) * p + m[3].xyz; }
vec3 projectAndDivide(mat4 m, vec3 p) { vec4 h = m * vec4(p, 1.0); return h.xyz / h.w; }
// Orthographic projection (no perspective divide), e.g. the shadow projection.
vec3 projectOrtho(mat4 m, vec3 p) { return vec3(m[0].x, m[1].y, m[2].z) * p + m[3].xyz; }

// Ray / sphere intersection. Returns (near, far) distances, far < 0 when missed.
vec2 raySphere(vec3 ro, vec3 rd, float radius) {
    float b = dot(ro, rd);
    float c = dot(ro, ro) - radius * radius;
    float d = b * b - c;
    if (d < 0.0) return vec2(-1.0, -1.0);
    d = sqrt(d);
    return vec2(-b - d, -b + d);
}

// Rotation helpers.
mat2 rotate2D(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

#endif
