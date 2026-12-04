// Sub-pixel jitter applied to every g-buffer projection when TAA is enabled.
#ifndef SOLSTICE_TAA_JITTER
#define SOLSTICE_TAA_JITTER

// Halton(2,3) sequence, 8 samples, centered on 0, in pixels.
vec2 taaOffset(int frame) {
    const vec2 seq[8] = vec2[8](
        vec2( 0.000000, -0.166667), vec2(-0.250000,  0.166667),
        vec2( 0.250000, -0.388889), vec2(-0.375000, -0.055556),
        vec2( 0.125000,  0.277778), vec2(-0.125000, -0.277778),
        vec2( 0.375000,  0.055556), vec2(-0.437500,  0.388889));
    return seq[frame & 7];
}

// Offset to add to clip-space xy (multiply by w).
vec2 taaClipOffset(int frame, vec2 resolution) {
#ifdef TAA
    return taaOffset(frame) * 2.0 / resolution;
#else
    return vec2(0.0);
#endif
}

#endif
