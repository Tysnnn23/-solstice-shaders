// Light emitters: real color temperature (Kelvin) for every vanilla light source,
// converted to linear RGB, plus a relative brightness. Colored (non-thermal) sources
// such as soul fire or amethyst use measured-looking hues instead.
// Requires: color.glsl, materials.glsl.
#ifndef SOLSTICE_EMITTERS
#define SOLSTICE_EMITTERS

// Color of the block light when the light volume gives none (COLORED_LIGHTS off, edge of
// the volume, unknown emitters): BLOCKLIGHT_TEMP; the soft style (BLOCKLIGHT_STYLE 2)
// shifts it 100 K whiter, like the soft torch (the default 2300 K becomes 2400 K).
vec3 blockLightDefaultColor() {
#if BLOCKLIGHT_STYLE == 2
    return blackbody(float(BLOCKLIGHT_TEMP) + 100.0);
#else
    return blackbody(float(BLOCKLIGHT_TEMP));
#endif
}

// rgb = color with luminance 1, a = relative intensity.
vec4 emitterLight(int id) {
#if BLOCKLIGHT_STYLE == 2
    // Soft style: warm yellow-orange flames, as a warm-white camera balance shows them (the eye
    // and the camera adapt in part to a lamp's color). Torches and campfires about
    // 2250-2350 K instead of 1850-1900 K, lanterns behind glass a little whiter, the
    // furnace glow deeper. Cool and colored sources as realistic.
    if (id == MAT_TORCH)            return vec4(blackbody(2350.0), 1.0);
    if (id == MAT_LANTERN)          return vec4(blackbody(2550.0), 1.0);
    if (id == MAT_FIRE)             return vec4(blackbody(2250.0), 1.1);
    if (id == MAT_CANDLE)           return vec4(blackbody(2250.0), 0.6);
    if (id == MAT_JACK_O_LANTERN)   return vec4(blackbody(2300.0), 0.9);
    if (id == MAT_FURNACE_LIT)      return vec4(blackbody(1950.0), 0.7);
    if (id == MAT_GLOWSTONE)        return vec4(blackbody(2950.0), 1.0);
    if (id == MAT_REDSTONE_LAMP)    return vec4(blackbody(2650.0), 0.95);
    if (id == MAT_SHROOMLIGHT)      return vec4(blackbody(2350.0), 0.9);
    if (id == MAT_SEA_LANTERN)      return vec4(0.81, 1.03, 1.26, 1.0);
    if (id == MAT_END_ROD)          return vec4(1.01, 0.98, 1.14, 0.9);
    if (id == MAT_FROG_OCHRE)       return vec4(vec3(1.2, 0.98, 0.62), 0.9);
    if (id == MAT_FROG_VERDANT)     return vec4(vec3(0.82, 1.1, 0.72), 0.9);
    if (id == MAT_FROG_PEARL)       return vec4(vec3(1.12, 0.9, 1.1), 0.9);
    if (id == MAT_SOUL_FIRE)        return vec4(0.24, 1.18, 1.45, 0.8);
#elif BLOCKLIGHT_STYLE == 1
    // Realistic style: color temperatures of the real counterparts (Planckian locus).
    // Open flames 1850-1950 K, a flame behind glass (lantern) a little whiter, warm
    // lamp blocks 2400-3000 K; the sea lantern and the end rod are cool white with a
    // touch of cyan (an underwater prismarine glow); froglights are pale tints.
    if (id == MAT_TORCH)            return vec4(blackbody(1900.0), 1.0);
    if (id == MAT_LANTERN)          return vec4(blackbody(2200.0), 1.0);
    if (id == MAT_FIRE)             return vec4(blackbody(1850.0), 1.1);
    if (id == MAT_CANDLE)           return vec4(blackbody(1850.0), 0.6);
    if (id == MAT_JACK_O_LANTERN)   return vec4(blackbody(1950.0), 0.9);
    if (id == MAT_GLOWSTONE)        return vec4(blackbody(2900.0), 1.0);
    if (id == MAT_REDSTONE_LAMP)    return vec4(blackbody(2500.0), 0.95);
    if (id == MAT_SHROOMLIGHT)      return vec4(blackbody(2400.0), 0.9);
    if (id == MAT_SEA_LANTERN)      return vec4(0.81, 1.03, 1.26, 1.0);   // ~8000 K, a touch of cyan
    if (id == MAT_END_ROD)          return vec4(1.01, 0.98, 1.14, 0.9);   // ~7000 K
    if (id == MAT_FROG_OCHRE)       return vec4(vec3(1.2, 0.98, 0.62), 0.9);
    if (id == MAT_FROG_VERDANT)     return vec4(vec3(0.82, 1.1, 0.72), 0.9);
    if (id == MAT_FROG_PEARL)       return vec4(vec3(1.12, 0.9, 1.1), 0.9);
    if (id == MAT_SOUL_FIRE)        return vec4(0.24, 1.18, 1.45, 0.8);
#endif
    // Flames and incandescent sources (blackbody).
    if (id == MAT_TORCH)            return vec4(blackbody(1900.0), 1.0);
    if (id == MAT_LANTERN)          return vec4(blackbody(2000.0), 1.0);
    if (id == MAT_FIRE)             return vec4(blackbody(1750.0), 1.1);
    if (id == MAT_CANDLE)           return vec4(blackbody(1800.0), 0.6);
    if (id == MAT_JACK_O_LANTERN)   return vec4(blackbody(1850.0), 0.9);
    if (id == MAT_FURNACE_LIT)      return vec4(blackbody(1700.0), 0.7);
    if (id == MAT_LAVA_LIGHT)       return vec4(blackbody(1400.0) * vec3(1.0, 0.85, 0.7), 1.2);
    if (id == MAT_MAGMA)            return vec4(blackbody(1450.0) * vec3(1.0, 0.8, 0.6), 0.6);
    if (id == MAT_GLOWSTONE)        return vec4(blackbody(3000.0), 1.0);
    if (id == MAT_REDSTONE_LAMP)    return vec4(blackbody(2600.0), 0.95);
    if (id == MAT_SHROOMLIGHT)      return vec4(blackbody(2200.0), 0.9);
    if (id == MAT_GLOW_BERRIES)     return vec4(blackbody(2300.0), 0.7);
    if (id == MAT_COPPER_BULB)      return vec4(blackbody(3500.0), 0.95);
    if (id == MAT_SEA_LANTERN)      return vec4(blackbody(7500.0), 1.0);
    if (id == MAT_END_ROD)          return vec4(blackbody(6800.0) * vec3(1.0, 0.95, 1.0), 0.9);
    if (id == MAT_BEACON)           return vec4(blackbody(9000.0), 1.2);
    if (id == MAT_FROG_OCHRE)       return vec4(vec3(1.25, 0.95, 0.45), 0.9);
    if (id == MAT_FROG_VERDANT)     return vec4(vec3(0.65, 1.15, 0.55), 0.9);
    if (id == MAT_FROG_PEARL)       return vec4(vec3(1.15, 0.85, 1.05), 0.9);
    // Chemical / magical sources.
    if (id == MAT_SOUL_FIRE)        return vec4(vec3(0.25, 0.95, 1.25), 0.8);
    if (id == MAT_COPPER_FIRE)      return vec4(vec3(0.45, 1.2, 0.65), 0.8);
    if (id == MAT_REDSTONE_TORCH)   return vec4(vec3(3.2, 0.25, 0.08), 0.5);
    if (id == MAT_AMETHYST)         return vec4(vec3(1.1, 0.6, 1.9), 0.45);
    if (id == MAT_CRYING_OBSIDIAN)  return vec4(vec3(0.95, 0.4, 2.4), 0.5);
    if (id == MAT_RESPAWN_ANCHOR)   return vec4(vec3(1.3, 0.55, 1.6), 0.7);
    if (id == MAT_ENCHANTING || id == MAT_DRAGON_EGG || id == MAT_NETHER_PORTAL_LIGHT || id == MAT_NETHER_PORTAL)
                                    return vec4(vec3(1.0, 0.5, 2.2), 0.6);
    if (id == MAT_END_PORTAL)       return vec4(vec3(0.5, 1.05, 1.15), 0.6);
    if (id == MAT_SCULK)            return vec4(vec3(0.2, 0.95, 1.15), 0.35);
    if (id == MAT_GLOW_LICHEN)      return vec4(vec3(0.75, 1.1, 0.85), 0.35);
    if (id == MAT_SEA_PICKLE)       return vec4(vec3(0.55, 1.1, 0.8), 0.5);
    if (id == MAT_FIREFLY_BUSH)     return vec4(vec3(1.05, 1.05, 0.55), 0.35);
    if (id == MAT_EYEBLOSSOM)       return vec4(vec3(1.3, 0.85, 0.45), 0.3);
    if (id == MAT_CREAKING_HEART)   return vec4(blackbody(1700.0), 0.4);
    if (id == MAT_BREWING_STAND)    return vec4(blackbody(2600.0), 0.4);
    if (id == MAT_TRIAL_SPAWNER || id == MAT_VAULT) return vec4(blackbody(1900.0), 0.7);
    // Unknown (modded) emitter: neutral warm light.
    return vec4(blockLightDefaultColor(), 0.9);
}

// Flames flicker; other sources are steady.
bool emitterFlickers(int id) {
    return id == MAT_TORCH || id == MAT_LANTERN || id == MAT_FIRE || id == MAT_CANDLE
        || id == MAT_JACK_O_LANTERN || id == MAT_SOUL_FIRE || id == MAT_COPPER_FIRE || id == MAT_FURNACE_LIT;
}

// Slow, organic flicker in [1 - amount, 1 + amount/2]. seed varies it across space.
float flameFlicker(float seed) {
    float t = frameTimeCounter;
    float n = sin(t * 7.3 + seed * 1.7) * 0.45 + sin(t * 13.1 + seed * 3.1) * 0.3 + sin(t * 23.7 + seed * 5.3) * 0.25;
    return 1.0 - BLOCKLIGHT_FLICKER * (0.5 - 0.5 * n) + BLOCKLIGHT_FLICKER * 0.25;
}

#endif
