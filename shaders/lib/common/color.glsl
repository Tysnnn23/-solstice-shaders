// Color helpers. All lighting is done in linear Rec.709 / sRGB primaries.
#ifndef SOLSTICE_COLOR
#define SOLSTICE_COLOR

const vec3 lumaCoeff = vec3(0.2126, 0.7152, 0.0722);
float luminance(vec3 c) { return dot(c, lumaCoeff); }

vec3 srgbToLinear(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// Planckian locus -> linear sRGB with luminance 1 (Kang et al. 2002 cubic fit).
vec3 blackbody(float t) {
    t = clamp(t, 1667.0, 25000.0);
    float it = 1.0 / t, it2 = it * it, it3 = it2 * it;
    float x = t <= 4000.0
        ? -0.2661239e9 * it3 - 0.2343589e6 * it2 + 0.8776956e3 * it + 0.179910
        : -3.0258469e9 * it3 + 2.1070379e6 * it2 + 0.2226347e3 * it + 0.240390;
    float x2 = x * x, x3 = x2 * x;
    float y = t <= 2222.0 ? -1.1063814 * x3 - 1.34811020 * x2 + 2.18555832 * x - 0.20219683
            : t <= 4000.0 ? -0.9549476 * x3 - 1.37418593 * x2 + 2.09137015 * x - 0.16748867
            :                3.0817580 * x3 - 5.87338670 * x2 + 3.75112997 * x - 0.37001483;
    vec3 xyz = vec3(x / y, 1.0, (1.0 - x - y) / y);
    const mat3 xyzToRgb = mat3(3.2404542, -0.9692660, 0.0556434,
                              -1.5371385,  1.8760108, -0.2040259,
                              -0.4985314,  0.0415560,  1.0572252);
    vec3 rgb = max(xyzToRgb * xyz, 0.0);
    return rgb / max(luminance(rgb), 1e-4);
}

vec3 saturateColor(vec3 c, float s) { float l = luminance(c); return max(l + (c - l) * s, 0.0); }

#endif
