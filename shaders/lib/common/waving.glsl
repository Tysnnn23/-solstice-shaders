// Wind animation for plants and leaves. Shared by g-buffer and shadow passes so
// shadows always match the geometry.
#ifndef SOLSTICE_WAVING
#define SOLSTICE_WAVING

// Prevailing wind, horizontal (shared with the slant of the rain).
const vec2 WIND_DIR = vec2(0.8, 0.6);

vec3 windOffset(vec3 worldPos, float strength) {
    float t = frameTimeCounter * WAVING_SPEED;
    float gust = 0.55 + 0.45 * sin(t * 0.35 + worldPos.x * 0.02 + worldPos.z * 0.015);
    float storm = 1.0 + 1.2 * rainStrength + 1.0 * thunderStrength;
    gust *= storm;
    vec3 p = worldPos * vec3(0.55, 0.3, 0.45);
    vec3 off;
    off.x = sin(t * 1.9 + p.x + p.z * 0.6) * 0.6 + sin(t * 3.7 + p.z * 1.7) * 0.25;
    off.z = sin(t * 1.6 + p.z + p.x * 0.4) * 0.5 + sin(t * 4.1 + p.x * 1.9) * 0.2;
    off.y = sin(t * 2.3 + p.x * 0.8 + p.z) * 0.15;
#ifdef WIND_GUSTS
    // Gusts: bands of stronger wind that sweep across the land in the wind direction,
    // like the waves running over a field of wheat. Plants bow downwind as a band passes,
    // then spring back. The bands are bent so they never look like straight stripes.
    float along = dot(worldPos.xz, WIND_DIR);
    float across = dot(worldPos.xz, vec2(-WIND_DIR.y, WIND_DIR.x));
    float front = along * 0.11 - t * 1.25 + 1.6 * sin(across * 0.045 + t * 0.07);
    float band = 0.5 + 0.5 * sin(front);
    band *= 0.6 + 0.4 * sin(front * 0.31 + across * 0.02);
    band = band * band * band;
    gust *= 0.75 + 0.9 * band;
    off.xz += WIND_DIR * ((0.25 + 1.6 * band) * storm);
#endif
    return off * (0.06 * strength * gust);
}

// isTop: 1 for vertices on the upper edge of the texture (texcoord.y < mc_midTexCoord.y).
vec3 wavingOffset(vec3 worldPos, int id, float isTop) {
#ifdef WAVING_PLANTS
    float s = 0.0;
    if (id == MAT_GRASS || id == MAT_CROP) s = isTop;
    else if (id == MAT_TALL_LOWER)         s = isTop * 0.55;
    else if (id == MAT_TALL_UPPER)         s = 0.55 + 0.45 * isTop;
    else if (id == MAT_LEAVES) {
        s = 0.45;
#ifdef WIND_GUSTS
        // Leaves also rustle: a fast, small flutter on top of the sway of the branches.
        float t = frameTimeCounter * WAVING_SPEED;
        float flutter = sin(t * 9.0 + dot(worldPos, vec3(2.3, 1.9, 3.1))) * sin(t * 5.3 + worldPos.y * 4.0);
        return windOffset(worldPos, s) + vec3(flutter, flutter * 0.5, -flutter) * 0.012 * (1.0 + rainStrength);
#endif
    }
    else if (id == MAT_VINE)               s = 0.5;
    else if (id == MAT_LILYPAD)            return vec3(0.0, sin(frameTimeCounter * 1.3 + worldPos.x + worldPos.z * 0.7) * 0.012, 0.0);
    if (s <= 0.0) return vec3(0.0);
    return windOffset(worldPos, s);
#else
    return vec3(0.0);
#endif
}

#endif
