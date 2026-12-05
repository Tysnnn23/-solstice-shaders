// Night vision of the eye (NIGHT_STYLE 1), applied by `final` on the scene-referred HDR
// colour before the exposure, then on the display colour after the tone curve.
//
// In dim light the rods take over from the cones (mesopic, then scotopic vision):
//  - the brightness the eye sees follows the rods' sensitivity (scotopic luminance V),
//    which peaks in the blue-green: reds go dark, blues stay bright (Purkinje shift);
//  - colours fade (cones lose their signal first) and what is left of them leans to a
//    blue-grey: the "blue" of night pictures. Thompson, Shirley & Ferwerda, "A Spatial
//    Post-Processing Algorithm for Images of Night Scenes" (JGT 2002): scotopic luminance
//    from XYZ (Larson et al. 1997) and the blue shift to the chromaticity (0.25, 0.25);
//  - the rod share grows smoothly as the light falls (mesopic blend): bright points of a
//    night scene (lamps, lit windows, the moon itself) keep their colour in cone vision,
//    as in Kirk & O'Brien, "Perceptually based tone mapping for low-light conditions"
//    (SIGGRAPH 2011) where the rod signal only intrudes on the dim parts;
//  - a moonlit landscape is mesopic, not fully scotopic: the rod share of the colour is
//    capped (NV_ROD_MAX) so the hues stay faintly visible.
// The display side: a night picture is low-key. Once the eye adaptation has put the
// moonlit ground in the middle of the tone curve (where it keeps its contrast), what is
// darker than the moonlit ground is pushed further down (more contrast below a pivot, in
// log space): the moon shadows and the dark sky go deep, the moonlit ground stays
// readable, the lamps stay lamps. The deep parts then lean to navy blue (split toning, as
// in "day for night" film grading) so the night reads blue rather than grey.
// Requires: settings, color (luminance).
#ifndef SOLSTICE_NIGHT_VISION
#define SOLSTICE_NIGHT_VISION

// Luminance (scene HDR units) where the rods carry half of the vision. The full moon
// lights the ground with ~0.0005 in these units, an aurora shines with ~0.003, a
// torch-lit wall with 0.005 and more. The transition is steep (cubic) so the moonlit
// world is seen by the rods while the bright emissions keep their colour.
const float NV_MESOPIC_HALF = 0.0018;
// Blue shift of the rod vision: chromaticity (0.25, 0.25) of Thompson et al. in linear
// sRGB (0.706, 0.990, 1.966), luminance 1, taken at 90 %.
const vec3 NV_ROD_TINT = vec3(0.735, 0.991, 1.869);
// Display value of the moonlit ground: the darker parts get the extra contrast.
const float NV_TONE_PIVOT = 0.15;
// Largest share of the rod signal in the colour. The full moon is mesopic, not scotopic:
// the cones still see part of the hues (desaturated green grass, sand still a little warm).
// With the cone desaturation below, about a third of the chroma remains at full-moon levels.
const float NV_ROD_MAX = 0.45;
const float NV_CONE_DESAT = 0.3;
// Night grade of the display (split toning): the shadows of a night picture lean to a deep
// navy blue, the moonlit faces keep their hue, the lamps are untouched. Per channel gain
// at full strength (luminance 0.84: the shadows also deepen).
const vec3 NV_SHADOW_TINT = vec3(0.62, 0.84, 1.5);
// Display luminance above which the split toning stops.
const float NV_SHADOW_KNEE = 0.3;

// Classic Purkinje shift of NIGHT_STYLE 0 (same code as final.glsl), blended with the new
// one at dusk and dawn and when the eye leaves the open sky.
vec3 purkinjeClassic(vec3 color, float photopic) {
    if (PURKINJE > 0.0) {
        float lum = luminance(color);
        float scotopic = dot(color, vec3(0.04, 0.55, 0.41));
        float rods = PURKINJE / (1.0 + pow(lum / 0.006, 1.5)) * (1.0 - photopic);
        const vec3 rodTint = vec3(0.62, 0.78, 1.0) / 0.762;
        color = mix(color, scotopic * rodTint, rods);
    }
    return color;
}

// Scotopic luminance (Larson, Rushmeier & Piatko 1997), scaled so that a neutral colour
// keeps its photopic luminance.
float scotopicLuminance(vec3 c) {
    const mat3 rgbToXyz = mat3(0.4124, 0.2126, 0.0193,
                               0.3576, 0.7152, 0.1192,
                               0.1805, 0.0722, 0.9505);
    vec3 xyz = rgbToXyz * max(c, 0.0);
    float v = xyz.y * (1.33 * (1.0 + (xyz.y + xyz.z) / max(xyz.x, 1e-9)) - 1.68);
    return max(v, 0.0) * (1.0 / 2.573);
}

// Rod share of the vision for a scene luminance (0 = cones only, 1 = rods only).
float rodShare(float lum) {
    float x = max(lum, 0.0) / NV_MESOPIC_HALF;
    return 1.0 / (1.0 + x * x * x);
}

// Colour as the dark-adapted eye sees it. Returns rgb and the rod share in alpha.
vec4 nightVisionColor(vec3 color) {
    float lum = luminance(color);
    float rods = rodShare(lum);
    // Strength of the shift (PURKINJE, default 0.6 = 1).
    float k = PURKINJE / 0.6;
    // The cones lose part of their colour...
    vec3 cone = mix(vec3(lum), color, 1.0 - NV_CONE_DESAT * rods * min(k, 2.0));
    // ...and the rods add a blue-grey world, with their own brightness.
    vec3 rod = scotopicLuminance(color) * NV_ROD_TINT;
    float w = rods * min(NV_ROD_MAX * k, 1.0);
    return vec4(mix(cone, rod, w), rods);
}

// Display side (after the tone curve, display-encoded colour in [0, 1]). `rods` is the
// rod share of the pixel, `amount` the share of the night vision model.
//  - Contrast: more of it below the pivot, none above it (soft knee), on the luminance
//    only. Monotonic: the moon shadows go deep, the moonlit faces stay.
//  - Colour (NIGHT_TINT): the dark parts lean to navy blue (split toning, strongest in the
//    deepest shadows and the night sky), and the dim colours regain a little saturation so
//    the night reads blue rather than grey. Lamps and windows (cone vision, rods = 0) are
//    left as they are.
vec3 nightDisplayTone(vec3 display, float rods, float amount) {
    float l = max(luminance(display), 1e-6);
    float a = log2(l / NV_TONE_PIVOT);
    float below = -log2(1.0 + exp2(-a));     // ~a under the pivot, ~0 above it
    display *= exp2(0.45 * NIGHT_CONTRAST * rods * amount * below);

    float k = rods * amount * NIGHT_TINT;
    float shade = 1.0 - saturate(luminance(display) / NV_SHADOW_KNEE);
    display *= pow(NV_SHADOW_TINT, vec3(k * shade * shade));
    float l2 = luminance(display);
    display = max(l2 + (display - l2) * (1.0 + 0.3 * k), 0.0);
    return display;
}

#endif
