// G-buffer packing helpers. RGBA16 unorm stores round(x * 65535) exactly, so
// two 8-bit values per channel survive the round trip losslessly.
#ifndef SOLSTICE_ENCODING
#define SOLSTICE_ENCODING

float pack2x8(vec2 v) {
    uvec2 u = uvec2(round(clamp(v, 0.0, 1.0) * 255.0));
    return float(u.x | (u.y << 8u)) / 65535.0;
}
float pack2x8(float a, float b) { return pack2x8(vec2(a, b)); }

vec2 unpack2x8(float p) {
    uint u = uint(round(p * 65535.0));
    return vec2(float(u & 255u), float(u >> 8u)) / 255.0;
}

vec2 octSignNotZero(vec2 v) { return vec2(v.x >= 0.0 ? 1.0 : -1.0, v.y >= 0.0 ? 1.0 : -1.0); }

// Octahedral normal encoding (unit vector -> [0,1]^2).
vec2 encodeNormal(vec3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    vec2 e = n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * octSignNotZero(n.xy);
    return e * 0.5 + 0.5;
}
vec3 decodeNormal(vec2 e) {
    e = e * 2.0 - 1.0;
    vec3 n = vec3(e, 1.0 - abs(e.x) - abs(e.y));
    float t = max(-n.z, 0.0);
    n.x += n.x >= 0.0 ? -t : t;
    n.y += n.y >= 0.0 ? -t : t;
    return normalize(n);
}

// Coarse 4+4 bit octahedral normal stored in one byte. 15 levels per axis so that
// axis-aligned block normals are represented exactly.
float encodeNormalByte(vec3 n) {
    uvec2 q = uvec2(round(encodeNormal(n) * 14.0));
    return float(q.x | (q.y << 4u)) / 255.0;
}
vec3 decodeNormalByte(float b) {
    uint u = uint(round(b * 255.0));
    return decodeNormal(vec2(float(u & 15u), float(u >> 4u)) / 14.0);
}

// Two 4-bit values in one byte.
float pack2x4(vec2 v) {
    uvec2 u = uvec2(round(clamp(v, 0.0, 1.0) * 15.0));
    return float(u.x | (u.y << 4u)) / 255.0;
}
vec2 unpack2x4(float b) {
    uint u = uint(round(b * 255.0));
    return vec2(float(u & 15u), float(u >> 4u)) / 15.0;
}

#endif
