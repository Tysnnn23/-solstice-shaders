// Surface material properties: LabPBR 1.3 decoding, with believable per-block
// defaults when no PBR resource pack is installed.
#ifndef SOLSTICE_MATERIAL
#define SOLSTICE_MATERIAL

struct Material {
    float smoothness; // perceptual smoothness (LabPBR red)
    float f0;         // LabPBR green: < 230/255 dielectric F0, >= 230/255 metal
    float emission;   // 0..1
    float sss;        // subsurface scattering amount 0..1
    float porosity;   // 0..1, how much the surface darkens/absorbs water when wet
};

// Emissive mask for vanilla textures: only the bright part of the texture glows
// (torch flame, lantern core), not the stick or the metal frame. Dim sources (glow
// lichen, sculk, amethyst...) glow in proportion to the little light they give, or eye
// adaptation in a dark cave would burn them to white.
float emitterMask(int id, vec3 albedo) {
    float l = maxOf(albedo);
    float lum = luminance(albedo);
    // Lava: the hot veins glow, the cooler crust much less, so it keeps its texture and
    // its orange instead of burning to a white sheet.
    if (id == MAT_LAVA_LIGHT) return (0.2 + 0.55 * smoothstep(0.3, 0.85, lum)) * 0.75;
    if (id == MAT_SEA_LANTERN || id == MAT_GLOWSTONE || id == MAT_SHROOMLIGHT
     || id == MAT_FROG_OCHRE || id == MAT_FROG_VERDANT || id == MAT_FROG_PEARL || id == MAT_REDSTONE_LAMP
     || id == MAT_BEACON || id == MAT_END_PORTAL || id == MAT_NETHER_PORTAL_LIGHT)
        return 0.6 + 0.4 * smoothstep(0.2, 0.8, lum);
    if (id == MAT_MAGMA)            return smoothstep(0.35, 0.75, l) * 0.3;
    if (id == MAT_CRYING_OBSIDIAN)  return smoothstep(0.35, 0.8, albedo.b) * 0.4;
    if (id == MAT_AMETHYST)         return smoothstep(0.5, 0.9, l) * 0.12;
    if (id == MAT_SCULK)            return smoothstep(0.35, 0.7, albedo.g + albedo.b - albedo.r) * 0.15;
    if (id == MAT_GLOW_LICHEN)      return smoothstep(0.45, 0.8, l) * 0.1;
    if (id == MAT_REDSTONE_TORCH)   return smoothstep(0.5, 0.8, albedo.r - albedo.g * 0.5) * 0.4;
    if (id == MAT_SOUL_FIRE)        return smoothstep(0.45, 0.8, albedo.b + albedo.g * 0.3 - albedo.r * 0.3);
    if (id == MAT_COPPER_FIRE)      return smoothstep(0.5, 0.85, albedo.g);
    if (id == MAT_FIREFLY_BUSH || id == MAT_EYEBLOSSOM || id == MAT_CREAKING_HEART)
        return smoothstep(0.55, 0.85, l) * 0.2;
    if (id == MAT_GLOW_BERRIES)     return smoothstep(0.6, 0.9, albedo.r) * smoothstep(0.3, 0.6, albedo.g);
    if (id == MAT_SEA_PICKLE)       return smoothstep(0.5, 0.8, l) * 0.3;
    if (id == MAT_FURNACE_LIT || id == MAT_RESPAWN_ANCHOR || id == MAT_COPPER_BULB || id == MAT_TRIAL_SPAWNER || id == MAT_VAULT)
        return smoothstep(0.6, 0.9, l) * smoothstep(0.1, 0.4, albedo.r - albedo.b);
    if (id == MAT_BREWING_STAND || id == MAT_ENCHANTING || id == MAT_DRAGON_EGG)
        return smoothstep(0.7, 0.95, l) * 0.2;
    // Flames (torch, lantern, fire, campfire, candle, jack o'lantern): bright warm pixels.
    return smoothstep(0.55, 0.85, l) * smoothstep(0.05, 0.3, albedo.r - albedo.b + 0.15);
}

#if BLOCKLIGHT_STYLE >= 1
// Realistic and soft styles: emission of a texel of a light source (albedo in sRGB). Lamp blocks
// glow on their whole face but their darker texels (frames, joints, the crust between
// the glowstone crystals) much less than the bright ones, so the texture still reads;
// flames glow on their bright texels only (not the stick, not the lantern frame), the
// whitest ones most (the core of the flame).
float emitterMaskRealistic(int id, vec3 albedo) {
    float l = maxOf(albedo);
    float lum = luminance(albedo);
    if (id == MAT_SEA_LANTERN || id == MAT_GLOWSTONE || id == MAT_SHROOMLIGHT
     || id == MAT_FROG_OCHRE || id == MAT_FROG_VERDANT || id == MAT_FROG_PEARL || id == MAT_REDSTONE_LAMP
     || id == MAT_BEACON) {
        float t = smoothstep(0.25, 0.95, lum);
        return 0.45 + 0.55 * t;
    }
    if (id == MAT_END_ROD)          return 0.35 + 0.65 * smoothstep(0.6, 0.95, lum);
    float core = 0.55 + 0.45 * smoothstep(0.75, 0.98, lum);
    if (id == MAT_SOUL_FIRE)        return smoothstep(0.45, 0.8, albedo.b + albedo.g * 0.3 - albedo.r * 0.3) * core;
    if (id == MAT_COPPER_FIRE)      return smoothstep(0.5, 0.85, albedo.g) * core;
    if (id == MAT_TORCH || id == MAT_LANTERN || id == MAT_FIRE || id == MAT_CANDLE || id == MAT_JACK_O_LANTERN)
        return smoothstep(0.5, 0.8, l) * smoothstep(0.05, 0.3, albedo.r - albedo.b + 0.15) * core;
    return emitterMask(id, albedo);
}
#endif

Material defaultMaterial(int id, vec3 albedo) {
    Material m = Material(0.12, 0.04, 0.0, 0.0, 0.3);
    if (id == MAT_LEAVES)                        { m.smoothness = 0.38; m.sss = 1.0;  m.porosity = 0.0; }
    else if (isPlant(id))                        { m.smoothness = 0.25; m.sss = id == MAT_PLANT_SOLID ? 0.35 : 0.85; m.porosity = 0.0; }
    else if (isMetalMat(id))                     { m.smoothness = 0.62; m.f0 = 1.0; m.porosity = 0.0; }
    else if (id == MAT_POLISHED)                 { m.smoothness = 0.55; m.porosity = 0.05; }
    else if (id == MAT_GEM)                      { m.smoothness = 0.82; m.f0 = 0.1; m.porosity = 0.0; }
    else if (id == MAT_OBSIDIAN || id == MAT_CRYING_OBSIDIAN) { m.smoothness = 0.75; m.porosity = 0.0; }
    else if (id == MAT_SNOW)                     { m.smoothness = 0.2; m.sss = 0.45; m.porosity = 0.0; }
    else if (id == MAT_SAND)                     { m.smoothness = 0.05; m.porosity = 0.9; }
    else if (id == MAT_ICE)                      { m.smoothness = 0.92; m.f0 = 0.02; m.porosity = 0.0; }
    else if (id == MAT_GLASS || id == MAT_STAINED_GLASS || id == MAT_TINTED_GLASS) { m.smoothness = 0.95; m.porosity = 0.0; }
    else if (id == MAT_SLIME || id == MAT_HONEY) { m.smoothness = 0.85; m.sss = 0.6; m.porosity = 0.0; }
    else if (id == MAT_LAVA)                     { m.smoothness = 0.3; m.porosity = 0.0; }
    else if (id == MAT_ENTITY)                   { m.smoothness = 0.2; m.sss = 0.15; }

    if (isEmitter(id)) {
#if BLOCKLIGHT_STYLE >= 1
        m.emission = emitterMaskRealistic(id, albedo);
#else
        m.emission = emitterMask(id, albedo);
#endif
        m.porosity = 0.0;
        if (id == MAT_AMETHYST) { m.smoothness = 0.8; m.f0 = 0.08; }
    }
    return m;
}

// True when the resource pack gives LabPBR data for this texel.
bool hasLabPbr(vec4 specTex) {
#ifdef LABPBR
    return specTex.r + specTex.g + specTex.b > 1e-3 || (specTex.a > 1e-3 && specTex.a < 0.999);
#else
    return false;
#endif
}

Material readMaterial(vec4 specTex, int id, vec3 albedo) {
    Material m = defaultMaterial(id, albedo);
#ifdef LABPBR
    if (hasLabPbr(specTex)) {
        m.smoothness = specTex.r;
        m.f0 = specTex.g;
        float b = specTex.b * 255.0;
        m.porosity = b < 64.5 ? b / 64.0 : 0.0;
        m.sss = b > 64.5 ? (b - 65.0) / 190.0 : m.sss;
        float e = specTex.a * 255.0;
        if (e < 254.5) m.emission = max(m.emission, e / 254.0);
    }
#endif
    return m;
}

#endif
