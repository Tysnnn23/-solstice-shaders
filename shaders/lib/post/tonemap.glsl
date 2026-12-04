// Display transforms. Input: exposed linear HDR. Output: display-encoded sRGB.
#ifndef SOLSTICE_TONEMAP
#define SOLSTICE_TONEMAP

// AgX (Troy Sobotka), polynomial approximation by Benjamin Wrensch (iolite engine).
vec3 agxContrastApprox(vec3 x) {
    vec3 x2 = x * x;
    vec3 x4 = x2 * x2;
    return 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + 0.4298 * x2 + 0.1191 * x - 0.00232;
}

vec3 tonemapAgx(vec3 color) {
    const mat3 agxIn = mat3(
        0.842479062253094,  0.0423282422610123, 0.0423756549057051,
        0.0784335999999992, 0.878468636469772,  0.0784336,
        0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 agxOut = mat3(
         1.19687900512017,  -0.0528968517574562, -0.0529716355144438,
        -0.0980208811401368, 1.15190312990417,   -0.0980434501171241,
        -0.0990297440797205,-0.0989611768448433,  1.15107367264116);
    const float minEv = -12.47393;
    const float maxEv = 4.026069;

    color = agxIn * max(color, 1e-10);
    color = clamp(log2(color), minEv, maxEv);
    color = (color - minEv) / (maxEv - minEv);
    color = agxContrastApprox(color);

    // Looks (applied in AgX log space output).
    vec3 slope = vec3(1.0), power = vec3(1.0);
    float sat = 1.0;
#if AGX_LOOK == 1
    // "Solstice": a touch of punch and warmth.
    slope = vec3(1.0, 0.99, 0.97); power = vec3(1.12); sat = 1.18;
#elif AGX_LOOK == 2
    // Punchy.
    power = vec3(1.35); sat = 1.4;
#endif
    float l = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = pow(max(color * slope, 0.0), power);
    color = l + sat * (color - l);

    color = agxOut * color;
    // The AgX curve output is already display-encoded (~2.2 gamma).
    return saturate(color);
}

// ACES fitted (Stephen Hill), output linear then sRGB encoded.
vec3 tonemapAces(vec3 color) {
    const mat3 acesIn = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
    const mat3 acesOut = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
    color = acesIn * color;
    vec3 a = color * (color + 0.0245786) - 0.000090537;
    vec3 b = color * (0.983729 * color + 0.4329510) + 0.238081;
    color = acesOut * (a / b);
    return linearToSrgb(saturate(color));
}

vec3 tonemap(vec3 color) {
#if TONEMAP == 1
    return tonemapAces(color);
#else
    return tonemapAgx(color);
#endif
}

#endif
