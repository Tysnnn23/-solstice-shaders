// Material ids. Values come from block.properties / item.properties / entity.properties
// (mc_Entity.x, heldItemId, entityId) and are stored as 8 bits in the g-buffer.
#ifndef SOLSTICE_MATERIALS
#define SOLSTICE_MATERIALS

#define MAT_DEFAULT        1
#define MAT_HAND           2
#define MAT_ENTITY         3
#define MAT_UNLIT          4   // lines, selection outline
#define MAT_PARTICLE       5

// Plants (subsurface scattering, waving)
#define MAT_GRASS          10  // short plants anchored at the bottom
#define MAT_TALL_LOWER     11  // lower half of tall plants
#define MAT_TALL_UPPER     12  // upper half of tall plants
#define MAT_LEAVES         13
#define MAT_VINE           14  // vines, hanging roots, cave vines without berries
#define MAT_CROP           15  // crops, saplings, sugar cane, bamboo leaves
#define MAT_LILYPAD        16
#define MAT_PLANT_SOLID    17  // cactus, mushroom blocks: weak SSS, no waving

// Translucents
// Falling water (block.properties gives it its own id with WATER_FLOW_STYLE 1, see
// waterBlockId). Never stored: every program reads it back as MAT_WATER.
#define MAT_WATER_FALLING  19
#define MAT_WATER          20
#define MAT_ICE            21
#define MAT_GLASS          22
#define MAT_STAINED_GLASS  23
#define MAT_SLIME          24
#define MAT_HONEY          25
#define MAT_NETHER_PORTAL  26
#define MAT_TINTED_GLASS   27

// Special surfaces (defaults when no PBR pack is installed)
#define MAT_METAL          30  // iron, gold, copper, netherite blocks
#define MAT_POLISHED       31  // polished stone, quartz, glazed terracotta
#define MAT_SNOW           32
#define MAT_SAND           33
#define MAT_GEM            34  // diamond, emerald, amethyst block
#define MAT_PARTIAL        35  // non-full solid blocks (slabs, stairs, fences, open doors...): let floodfill light through (= VOXEL_PARTIAL_ID in lib/lighting/voxel.glsl)
#define MAT_LAVA           36
#define MAT_OBSIDIAN       37
#define MAT_OPENINGS       38  // closed doors and trapdoors with see-through openings (windows, slots): DOOR_LIGHT lets part of the block light through (= VOXEL_OPENINGS_ID in lib/lighting/voxel.glsl)
#define MAT_METAL_OPENINGS 39  // same, iron: metal look of MAT_METAL

// Light emitters (40-79). Must stay in sync with lib/lighting/emitters.glsl.
#define MAT_EMITTER_FIRST  40
#define MAT_TORCH          40
#define MAT_LANTERN        41
#define MAT_SOUL_FIRE      42  // soul torch, soul lantern, soul fire, soul campfire
#define MAT_FIRE           43  // fire, campfire
#define MAT_GLOWSTONE      44
#define MAT_SEA_LANTERN    45  // sea lantern, conduit
#define MAT_END_ROD        46
#define MAT_REDSTONE_TORCH 47  // redstone torch, lit redstone ore
#define MAT_REDSTONE_LAMP  48
#define MAT_LAVA_LIGHT     49  // lava (emissive)
#define MAT_MAGMA          50
#define MAT_AMETHYST       51  // amethyst clusters and buds
#define MAT_SHROOMLIGHT    52
#define MAT_JACK_O_LANTERN 53
#define MAT_FROG_OCHRE     54
#define MAT_FROG_VERDANT   55
#define MAT_FROG_PEARL     56
#define MAT_CRYING_OBSIDIAN 57
#define MAT_BEACON         58
#define MAT_SCULK          59  // sculk sensor / catalyst / shrieker
#define MAT_GLOW_LICHEN    60
#define MAT_CANDLE         61
#define MAT_COPPER_FIRE    62  // copper torch, copper lantern
#define MAT_RESPAWN_ANCHOR 63
#define MAT_FURNACE_LIT    64
#define MAT_END_PORTAL     65  // end portal / end gateway
#define MAT_FIREFLY_BUSH   66
#define MAT_GLOW_BERRIES   67
#define MAT_SEA_PICKLE     68
#define MAT_COPPER_BULB    69
#define MAT_EYEBLOSSOM     70
#define MAT_CREAKING_HEART 71
#define MAT_BREWING_STAND  72
#define MAT_ENCHANTING     73
#define MAT_DRAGON_EGG     74
#define MAT_NETHER_PORTAL_LIGHT 75
#define MAT_TRIAL_SPAWNER  76
#define MAT_VAULT          77
#define MAT_EMITTER_LAST   79

// Entities (entity.properties)
#define MAT_LIGHTNING      90
#define MAT_GLOWING_ENTITY 91  // glow squid, magma cube, blaze...
#define MAT_DRAGON         92  // ender dragon (death animation)

bool isPlant(int id)     { return id >= MAT_GRASS && id <= MAT_PLANT_SOLID; }
bool isWaving(int id)    { return id >= MAT_GRASS && id <= MAT_LILYPAD; }
bool isEmitter(int id)   { return id >= MAT_EMITTER_FIRST && id <= MAT_EMITTER_LAST; }
// Light sources whose glowing texels the realistic block light style (BLOCKLIGHT_STYLE 1)
// draws at a steady on-screen brightness (see deferred_lighting.glsl).
bool isLampEmitter(int id) {
    return id == MAT_TORCH || id == MAT_LANTERN || id == MAT_SOUL_FIRE || id == MAT_FIRE
        || id == MAT_GLOWSTONE || id == MAT_SEA_LANTERN || id == MAT_END_ROD || id == MAT_REDSTONE_LAMP
        || id == MAT_SHROOMLIGHT || id == MAT_JACK_O_LANTERN || id == MAT_FROG_OCHRE
        || id == MAT_FROG_VERDANT || id == MAT_FROG_PEARL || id == MAT_CANDLE || id == MAT_COPPER_FIRE
        || id == MAT_COPPER_BULB || id == MAT_BEACON;
}
bool isTranslucentMat(int id) { return id >= MAT_WATER && id <= MAT_TINTED_GLASS; }
// Id of block.properties as the programs use it: falling water is water.
int waterBlockId(int id) { return id == MAT_WATER_FALLING ? MAT_WATER : id; }
bool isMetalMat(int id)  { return id == MAT_METAL || id == MAT_METAL_OPENINGS; }

#endif
