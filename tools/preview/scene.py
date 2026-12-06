"""Synthetic voxel world for the Solstice preview harness.

Builds a small Minecraft-like world (terrain, lake, oak forest, a closed stone room
lit by torches/lanterns), computes vanilla-style sky/block light with a flood fill,
and produces an interleaved vertex array laid out like Iris terrain vertices.
"""
import math
from pathlib import Path

import numpy as np

_BLOCK_PROPERTIES = Path(__file__).resolve().parents[2] / "shaders" / "block.properties"
# Vanilla block tags used by block.properties, reduced to the blocks the bench builds.
_BLOCK_TAGS = {"slabs": {"oak_slab"}, "stairs": {"oak_stairs"}, "doors": {"oak_door", "spruce_door"},
               "trapdoors": {"oak_trapdoor", "acacia_trapdoor"}, "fences": {"oak_fence"}}


def _block_id(name, **state):
    """Id Iris gives to a block state from shaders/block.properties: plain names first,
    then tags (%name), each in file order; the first entry whose name matches and whose
    state filters all hold wins. 0 when unlisted, as in the game."""
    text = _BLOCK_PROPERTIES.read_text().replace("\\\n", " ")
    entries = []
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("block.") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        entries += [(int(key.strip()[len("block."):]), e) for e in value.split()]
    for tags in (False, True):
        for block_id, entry in entries:
            if entry.startswith("%") != tags:
                continue
            parts = entry.lstrip("%").split(":")
            if parts[0] == "minecraft":
                parts = parts[1:]
            names = _BLOCK_TAGS.get(parts[0], set()) if tags else {parts[0]}
            if name not in names:
                continue
            filters = dict(p.split("=", 1) for p in parts[1:] if "=" in p)
            if all(state.get(k) == v for k, v in filters.items()):
                return block_id
    return 0


# Block types: name -> (atlas tile (top, side, bottom), mc_Entity id, kind)
# kind: solid | cutout | translucent | emitter_partial
AIR = 0
BLOCKS = [
    ("air", None, 0, "air"),
    ("grass_block", (0, 1, 2), 1, "solid"),
    ("dirt", (2, 2, 2), 1, "solid"),
    ("stone", (3, 3, 3), 1, "solid"),
    ("oak_log", (5, 4, 5), 1, "solid"),
    ("oak_leaves", (6, 6, 6), 13, "cutout"),
    ("sand", (7, 7, 7), 33, "solid"),
    ("water", (8, 8, 8), 20, "translucent"),
    ("glass", (9, 9, 9), 22, "translucent"),
    ("torch", (10, 10, 10), 40, "emitter_partial"),
    ("lantern", (11, 11, 11), 41, "emitter_partial"),
    ("soul_lantern", (12, 12, 12), 42, "emitter_partial"),
    ("glowstone", (13, 13, 13), 44, "solid_emitter"),
    ("planks", (14, 14, 14), 1, "solid"),
    ("red_stained_glass", (15, 15, 15), 23, "translucent"),
    ("short_grass", (16, 16, 16), 10, "cross"),
    ("iron_block", (17, 17, 17), 30, "solid"),
    ("sea_lantern", (18, 18, 18), 45, "solid_emitter"),
    ("netherrack", (19, 19, 19), 1, "solid"),
    ("lava", (20, 20, 20), 49, "solid_emitter"),
    ("end_stone", (21, 21, 21), 1, "solid"),
    ("obsidian", (22, 22, 22), 37, "solid"),
    ("amethyst_cluster", (23, 23, 23), 51, "emitter_partial"),
    ("nether_portal", (24, 24, 24), 26, "translucent"),
    ("end_portal", (22, 22, 22), 65, "solid_emitter"),
    # Partial blocks: their id is looked up in shaders/block.properties (0 when unlisted,
    # as in the game), so the bench follows the pack's own block list.
    ("slab", (14, 14, 14), _block_id("oak_slab", type="bottom"), "partial"),
    ("stairs", (14, 14, 14), _block_id("oak_stairs", half="bottom", facing="north"), "partial"),
    # Closed door without openings (spruce: both halves solid wood).
    ("door", (14, 14, 14), _block_id("spruce_door", open="false", half="lower"), "partial"),
    ("fence", (14, 14, 14), _block_id("oak_fence"), "partial"),
    ("door_open", (14, 14, 14), _block_id("oak_door", open="true", half="lower"), "partial"),
    ("oak_fence", (14, 14, 14), 35, "fence"),
    # Closed doors and trapdoors with see-through openings (cut-out holes in the texture,
    # tiles 25 and 26): an oak door (windows in its upper half only) and an acacia
    # trapdoor in its upper position.
    ("oak_door_lower", (14, 14, 14), _block_id("oak_door", open="false", half="lower"), "partial"),
    ("oak_door_upper", (25, 25, 25), _block_id("oak_door", open="false", half="upper"), "partial"),
    ("acacia_trapdoor", (26, 26, 26), _block_id("acacia_trapdoor", open="false", half="top"), "partial"),
    # Plain glass as the game draws it: cutout layer (gbuffers_terrain, shadow), clear
    # pane (alpha 0) inside an opaque frame, faces between two glass blocks culled.
    ("glass_cutout", (27, 27, 27), 22, "cutout_glass"),
    ("white_concrete", (28, 28, 28), 1, "solid"),
    # Specular test blocks (gallery world). polished_andesite / gold_block: vanilla
    # textures (no PBR data); lab_*: tiles with LabPBR specular data (see make_spec_atlas).
    ("polished_andesite", (29, 29, 29), 31, "solid"),
    ("gold_block", (30, 30, 30), 30, "solid"),
    ("lab_iron", (240, 240, 240), 30, "solid"),
    ("lab_gold", (241, 241, 241), 30, "solid"),
    ("lab_copper", (242, 242, 242), 30, "solid"),
    ("lab_marble", (243, 243, 243), 31, "solid"),
    ("lab_chrome", (244, 244, 244), 30, "solid"),
    # Colour bleeding bench (cornell world).
    ("red_concrete", (136, 136, 136), 1, "solid"),
    ("green_concrete", (138, 138, 138), 1, "solid"),
    # Light sources of the emitter showcase (world "lights"), on tiles of their own that
    # look like the vanilla ones: a lit core and darker texels (frames, joints, crust).
    ("glowstone_tex", (204, 204, 204), _block_id("glowstone"), "solid_emitter"),
    ("sea_lantern_tex", (205, 205, 205), _block_id("sea_lantern"), "solid_emitter"),
    ("shroomlight", (206, 206, 206), _block_id("shroomlight"), "solid_emitter"),
    ("redstone_lamp", (207, 207, 207), _block_id("redstone_lamp", lit="true"), "solid_emitter"),
    ("jack_o_lantern", (220, 221, 220), _block_id("jack_o_lantern"), "solid_emitter"),
    ("ochre_froglight", (222, 222, 222), _block_id("ochre_froglight"), "solid_emitter"),
    ("verdant_froglight", (223, 223, 223), _block_id("verdant_froglight"), "solid_emitter"),
    ("pearlescent_froglight", (236, 236, 236), _block_id("pearlescent_froglight"), "solid_emitter"),
    ("soul_torch", (237, 237, 237), _block_id("soul_torch"), "emitter_partial"),
    ("campfire", (238, 238, 238), _block_id("campfire", lit="true"), "emitter_partial"),
    ("end_rod", (239, 239, 239), _block_id("end_rod"), "emitter_partial"),
    ("candles", (252, 252, 252), _block_id("candle", lit="true"), "emitter_partial"),
    ("torch_tex", (253, 253, 253), _block_id("torch"), "emitter_partial"),
    ("lantern_tex", (254, 254, 254), _block_id("lantern"), "emitter_partial"),
    # Lit furnace (cave bench): stone top and bottom, the glowing front on every side.
    ("furnace_lit", (3, 64, 3), _block_id("furnace", lit="true"), "solid_emitter"),
]
IDX = {b[0]: i for i, b in enumerate(BLOCKS)}
LIGHT_EMIT = {"torch": 14, "lantern": 15, "soul_lantern": 10, "glowstone": 15, "sea_lantern": 15, "lava": 15,
              "amethyst_cluster": 5,
              "glowstone_tex": 15, "sea_lantern_tex": 15, "shroomlight": 15, "redstone_lamp": 15,
              "jack_o_lantern": 15, "ochre_froglight": 15, "verdant_froglight": 15, "pearlescent_froglight": 15,
              "soul_torch": 10, "campfire": 15, "end_rod": 14, "candles": 12, "torch_tex": 14, "lantern_tex": 15,
              "furnace_lit": 13}
# Thin boxes drawn for the small light sources (half width, height); the others: lantern.
EMITTER_BOX = {"torch": (0.125, 0.62), "torch_tex": (0.0625, 0.62), "soul_torch": (0.0625, 0.62),
               "end_rod": (0.0625, 1.0), "candles": (0.19, 0.4), "campfire": (0.45, 0.45),
               "lantern_tex": (0.19, 0.56)}


def rng_noise(seed, shape):
    return np.random.default_rng(seed).random(shape)


# ----------------------------------------------------------------------------- atlas
def make_atlas():
    """256x256 RGBA atlas of 16x16 tiles (sRGB)."""
    T = 16
    atlas = np.zeros((256, 256, 4), np.float32)
    rng = np.random.default_rng(7)

    def tile(i, rgb, var=0.08, alpha=None):
        n = rng.random((T, T, 1)) * 2 - 1
        c = np.clip(np.array(rgb, np.float32)[None, None, :] * (1 + n * var), 0, 1)
        a = np.ones((T, T, 1), np.float32) if alpha is None else alpha[..., None]
        x, y = (i % 16) * T, (i // 16) * T
        atlas[y:y + T, x:x + T, :3] = c
        atlas[y:y + T, x:x + T, 3:] = a

    tile(0, (0.62, 0.62, 0.62), 0.12)            # grass top (gray, tinted by vertex color)
    side = np.zeros((T, T, 3)); side[:] = (0.53, 0.38, 0.26)
    tile(1, (0.53, 0.38, 0.26), 0.12)
    x, y = 16, 0
    atlas[y:y + 4, x:x + T, :3] = np.array((0.36, 0.55, 0.22)) * (1 + (rng.random((4, T, 1)) - .5) * .2)
    tile(2, (0.53, 0.38, 0.26), 0.15)            # dirt
    tile(3, (0.50, 0.50, 0.50), 0.18)            # stone
    tile(4, (0.40, 0.31, 0.19), 0.20)            # log side
    tile(5, (0.60, 0.48, 0.30), 0.10)            # log top
    holes = (rng.random((T, T)) > 0.28).astype(np.float32)
    tile(6, (0.55, 0.55, 0.55), 0.25, holes)     # leaves (tinted)
    tile(7, (0.86, 0.80, 0.60), 0.06)            # sand
    tile(8, (0.70, 0.70, 0.75), 0.05, np.full((T, T), 0.72, np.float32))  # water (tinted)
    ga = np.full((T, T), 0.06, np.float32); ga[0, :] = ga[-1, :] = ga[:, 0] = ga[:, -1] = 0.8
    tile(9, (0.85, 0.92, 0.95), 0.02, ga)        # glass
    tile(10, (0.42, 0.30, 0.16), 0.1)            # torch stick
    atlas[0:5, 160:176, :3] = (1.0, 0.86, 0.45)   # torch flame (top rows of tile 10)
    tile(11, (0.25, 0.22, 0.2), 0.1)             # lantern frame
    atlas[4:12, 180:188, :3] = (1.0, 0.80, 0.42)
    tile(12, (0.2, 0.22, 0.25), 0.1)             # soul lantern
    atlas[4:12, 196:204, :3] = (0.45, 0.85, 0.95)
    tile(13, (0.95, 0.78, 0.45), 0.2)            # glowstone
    tile(14, (0.66, 0.52, 0.32), 0.10)           # planks
    sa = np.full((T, T), 0.45, np.float32); sa[0, :] = sa[-1, :] = sa[:, 0] = sa[:, -1] = 0.9
    tile(15, (0.68, 0.18, 0.18), 0.03, sa)       # red stained glass
    ga2 = np.zeros((T, T), np.float32)
    for k in range(5):
        cx = rng.integers(2, 14)
        h = rng.integers(8, 16)
        ga2[T - h:, cx] = 1
    tile(16, (0.55, 0.55, 0.55), 0.2, ga2)       # short grass (tinted)
    tile(17, (0.85, 0.85, 0.87), 0.04)           # iron block
    tile(18, (0.80, 0.92, 0.90), 0.08)           # sea lantern
    tile(19, (0.45, 0.16, 0.15), 0.2)            # netherrack
    tile(20, (0.95, 0.45, 0.10), 0.25)           # lava
    tile(21, (0.86, 0.86, 0.62), 0.1)            # end stone
    tile(22, (0.08, 0.05, 0.12), 0.2)            # obsidian
    tile(23, (0.70, 0.50, 0.90), 0.2, (rng.random((T, T)) > 0.5).astype(np.float32))
    tile(24, (0.45, 0.15, 0.85), 0.3, np.full((T, T), 0.8, np.float32))  # nether portal
    # Door and trapdoor with openings (bench patterns; about the open share of the
    # vanilla oak door top and acacia trapdoor textures).
    win = np.ones((T, T), np.float32)
    for r0 in (3, 8):
        for c0 in (3, 9):
            win[r0:r0 + 3, c0:c0 + 4] = 0.0           # 4 windows of 4x3 texels: 18.75 %
    tile(25, (0.62, 0.48, 0.30), 0.10, win)      # oak door, upper half
    slots = np.ones((T, T), np.float32)
    for c0 in (3, 7, 11):
        slots[2:14, c0:c0 + 2] = 0.0             # 3 slots of 2x12 texels: 28 %
    tile(26, (0.66, 0.36, 0.20), 0.10, slots)    # acacia trapdoor
    # Vanilla-like plain glass: opaque light frame, clear inside, two short white streaks.
    gc = np.zeros((T, T), np.float32); gc[0, :] = gc[-1, :] = gc[:, 0] = gc[:, -1] = 1.0
    for k in range(3):
        gc[3 + k, 4 - k] = gc[9 + k, 12 - k] = 1.0
    tile(27, (0.80, 0.88, 0.90), 0.03, gc)       # glass (cutout)
    tile(28, (0.81, 0.82, 0.80), 0.03)           # white concrete
    tile(29, (0.56, 0.57, 0.58), 0.07)           # polished andesite
    tile(30, (0.98, 0.84, 0.30), 0.08)           # gold block
    # LabPBR tiles (far from the others in the atlas: no mip bleeding into them).
    tile(240, (0.92, 0.92, 0.92), 0.03)          # lab iron (tint)
    tile(241, (1.00, 0.97, 0.90), 0.03)          # lab gold (tint)
    tile(242, (1.00, 0.95, 0.92), 0.03)          # lab copper (tint)
    tile(243, (0.90, 0.89, 0.87), 0.05)          # lab marble (dielectric)
    tile(244, (0.95, 0.95, 0.96), 0.02)          # lab chrome (tint)
    # Colour bleeding bench: drawn last (the random noise of the tiles above is unchanged)
    # and alone in their quarter of the atlas (the mips of the other tiles are unchanged
    # down to the last level).
    tile(136, (0.56, 0.13, 0.13), 0.03)          # red concrete
    tile(138, (0.29, 0.43, 0.14), 0.03)          # green concrete
    _emitter_tiles(atlas, rng)
    _furnace_tile(atlas)
    return atlas


def _furnace_tile(atlas):
    """Lit furnace front (tile 64, alone in its row of the atlas), drawn last with its own
    random generator so the other tiles are unchanged: grey cobble frame, a dark opening
    with orange embers and a yellow flame core (vanilla-like, sRGB)."""
    T = 16
    rng = np.random.default_rng(64)
    y, x = np.mgrid[0:T, 0:T]
    c = np.array((0.47, 0.46, 0.45), np.float32)[None, None, :] * (1 + (rng.random((T, T, 1)) * 2 - 1) * 0.15)
    opening = (x >= 3) & (x <= 12) & (y >= 8) & (y <= 13)
    ember = opening & (rng.random((T, T)) > 0.45)
    core = opening & (y >= 10) & (y <= 12) & (x >= 5) & (x <= 10)
    c = np.where(opening[..., None], np.array((0.12, 0.09, 0.08))[None, None, :], c)
    c = np.where(ember[..., None], np.array((0.98, 0.55, 0.16))[None, None, :], c)
    c = np.where(core[..., None], np.array((1.0, 0.86, 0.46))[None, None, :], c)
    atlas[64:64 + T, 0:T, :3] = np.clip(c, 0, 1)
    atlas[64:64 + T, 0:T, 3] = 1.0


def _emitter_tiles(atlas, rng):
    """Light sources of the emitter showcase (world "lights"), drawn after every other
    tile (their random noise is unchanged) in the empty 4x4-tile corner of the atlas at
    tiles 204-207, 220-223, 236-239, 252-255 (mips of the other tiles unchanged up to that
    size). Patterns modelled on the vanilla textures (sRGB)."""
    T = 16
    y, x = np.mgrid[0:T, 0:T]

    def put(i, rgb, alpha=None):
        tx, ty = (i % 16) * T, (i // 16) * T
        atlas[ty:ty + T, tx:tx + T, :3] = np.clip(rgb, 0, 1)
        atlas[ty:ty + T, tx:tx + T, 3] = 1.0 if alpha is None else alpha

    def noise(var):
        return 1 + (rng.random((T, T, 1)) * 2 - 1) * var

    def col(c):
        return np.array(c, np.float32)[None, None, :]

    # Glowstone: bright yellow-white crystals in a darker amber-brown crust.
    blobs = rng.random((T, T))
    k = np.where(blobs > 0.55, 1.0, np.where(blobs > 0.3, 0.55, 0.25))[..., None]
    put(204, (col((0.42, 0.28, 0.14)) * (1 - k) + col((1.0, 0.86, 0.52)) * k) * noise(0.08))
    # Sea lantern: pale cyan-white, four lighter squares with brighter cores, bluish grooves.
    groove = (x % 8 == 0) | (y % 8 == 0) | (x % 8 == 7) | (y % 8 == 7)
    core = ((x % 8) >= 3) & ((x % 8) <= 4) & ((y % 8) >= 3) & ((y % 8) <= 4)
    base = np.where(groove, 0.62, np.where(core, 1.0, 0.86))[..., None]
    put(205, base * col((0.80, 0.93, 0.92)) * noise(0.04))
    # Shroomlight: orange with yellow spots.
    sp = rng.random((T, T)) > 0.72
    put(206, np.where(sp[..., None], col((1.0, 0.84, 0.48)), col((0.93, 0.52, 0.24))) * noise(0.08))
    # Lit redstone lamp: warm yellow-orange panes in a dark brown frame and grid.
    frame = (x == 0) | (y == 0) | (x == 15) | (y == 15) | (x == 5) | (x == 10) | (y == 5) | (y == 10)
    put(207, np.where(frame[..., None], col((0.36, 0.22, 0.12)), col((0.98, 0.78, 0.46))) * noise(0.06))
    # Jack o'lantern: pumpkin top (dark orange ribs) and a carved face glowing yellow.
    ribs = np.where(x % 4 == 0, 0.75, 1.0)[..., None]
    put(220, col((0.80, 0.45, 0.10)) * ribs * noise(0.06))
    face = ((y >= 3) & (y <= 5) & (((x >= 3) & (x <= 5)) | ((x >= 10) & (x <= 12)))) | ((y >= 9) & (y <= 11) & (x >= 3) & (x <= 12))
    put(221, np.where(face[..., None], col((1.0, 0.86, 0.36)), col((0.80, 0.45, 0.10)) * ribs) * noise(0.05))
    # Froglights: pale tints, a slightly darker rim.
    rim = ((x == 0) | (y == 0) | (x == 15) | (y == 15))[..., None]
    for i, c in ((222, (0.98, 0.92, 0.62)), (223, (0.84, 0.96, 0.72)), (236, (0.96, 0.84, 0.92))):
        put(i, np.where(rim, 0.78, 1.0) * col(c) * noise(0.05))
    # Soul torch: stick, cyan flame on the top rows.
    stick = col((0.42, 0.30, 0.16)) * noise(0.1)
    flame = (y <= 4)[..., None]
    put(237, np.where(flame, col((0.50, 0.92, 1.0)) * np.where(y <= 1, 1.0, 0.85)[..., None], stick))
    # Campfire: dark logs at the bottom, orange flame above with a whiter core.
    logs = (y >= 11)[..., None]
    fl = np.where(((x >= 5) & (x <= 10) & (y >= 3) & (y <= 8))[..., None], col((1.0, 0.92, 0.66)), col((1.0, 0.62, 0.22)))
    put(238, np.where(logs, col((0.30, 0.22, 0.14)) * noise(0.1), fl * noise(0.05)))
    # End rod: white rod, a little warmer base.
    put(239, np.where((y >= 14)[..., None], col((0.70, 0.62, 0.55)), col((0.97, 0.95, 0.93))) * noise(0.03))
    # Candles: cream wax, flame on the top rows.
    put(252, np.where((y <= 3)[..., None], col((1.0, 0.86, 0.50)), col((0.88, 0.84, 0.72)) * noise(0.04)))
    # Torch: brown stick, yellow flame with a whiter core on the top rows (vanilla-like).
    tf = np.where(y <= 1, 1.0, np.where(y <= 3, 0.92, 0.80))[..., None] * col((1.0, 0.86, 0.48))
    put(253, np.where((y <= 5)[..., None], tf, stick))
    # Lantern: dark iron frame, warm glass with the flame in the middle.
    glass = (x >= 3) & (x <= 12) & (y >= 4) & (y <= 13)
    flm = (x >= 6) & (x <= 9) & (y >= 7) & (y <= 11)
    put(254, np.where(flm[..., None], col((1.0, 0.92, 0.62)),
                      np.where(glass[..., None], col((0.95, 0.66, 0.32)), col((0.22, 0.21, 0.22)) * noise(0.1))))


def make_spec_atlas():
    """256x256 LabPBR specular atlas: zero (no PBR data) except the lab_* tiles.
    r = smoothness, g = F0 (230-237 predefined metals), b = porosity/SSS, a = emission (255 = none)."""
    T = 16
    spec = np.zeros((256, 256, 4), np.uint8)
    for i, (smooth, f0) in {240: (0.86, 230), 241: (0.88, 231), 242: (0.84, 234),
                            243: (0.93, 10), 244: (0.95, 233)}.items():
        x, y = (i % 16) * T, (i // 16) * T
        spec[y:y + T, x:x + T] = (int(smooth * 255), f0, 0, 255)
    return spec


TINTS = {"grass_block": (0.48, 0.74, 0.32), "oak_leaves": (0.36, 0.62, 0.22), "short_grass": (0.48, 0.74, 0.32),
         "water": (0.25, 0.42, 0.85)}

# Vanilla biome water colors (sRGB vertex tint of the water), for the biome water scenes.
WATER_TINTS = {
    "plains": (0.247, 0.463, 0.894),       # #3F76E4, most biomes
    "swamp": (0.380, 0.482, 0.392),        # #617B64
    "mangrove": (0.227, 0.478, 0.416),     # #3A7A6A
    "warm_ocean": (0.263, 0.835, 0.933),   # #43D5EE
    "lukewarm_ocean": (0.271, 0.678, 0.949),  # #45ADF2
    "cold_ocean": (0.239, 0.341, 0.839),   # #3D57D6
    "frozen": (0.224, 0.220, 0.788),       # #3938C9
    "savanna_be": (0.173, 0.545, 0.612),   # #2C8B9C (Bedrock-style teal, resource packs)
}


# ----------------------------------------------------------------------------- worlds
class World:
    def __init__(self, sx=96, sy=64, sz=96, y0=40):
        self.sx, self.sy, self.sz, self.y0 = sx, sy, sz, y0
        self.b = np.zeros((sx, sy, sz), np.uint8)
        self.has_sky = True  # vanilla: the Nether and the End have no skylight
        # world coordinate of voxel (0,0,0)
        self.origin = np.array([-sx // 2, y0, -sz // 2])

    def set(self, x, y, z, name):
        i, j, k = x - self.origin[0], y - self.origin[1], z - self.origin[2]
        if 0 <= i < self.sx and 0 <= j < self.sy and 0 <= k < self.sz:
            self.b[i, j, k] = IDX[name]

    def get(self, x, y, z):
        i, j, k = x - self.origin[0], y - self.origin[1], z - self.origin[2]
        if 0 <= i < self.sx and 0 <= j < self.sy and 0 <= k < self.sz:
            return self.b[i, j, k]
        return 0


def overworld():
    w = World()
    rng = np.random.default_rng(3)
    xs = np.arange(w.sx) + w.origin[0]
    zs = np.arange(w.sz) + w.origin[2]
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    h = 66 + 2.5 * np.sin(X * 0.08) * np.cos(Z * 0.07) + 1.5 * np.sin(X * 0.21 + 1) + 6 * np.exp(-((X - 30) ** 2 + (Z + 25) ** 2) / 300)
    # lake depression
    lake = np.exp(-((X + 2) ** 2 + (Z - 22) ** 2) / 120.0)
    h = h - 9 * lake
    h = np.round(h).astype(int)
    for i in range(w.sx):
        for k in range(w.sz):
            x, z = xs[i], zs[k]
            top = h[i, k]
            for y in range(w.origin[1], top + 1):
                if y < top - 3:
                    n = "stone"
                elif y < top:
                    n = "dirt"
                else:
                    n = "grass_block" if top >= 63 else "sand"
                w.set(x, y, z, n)
            for y in range(top + 1, 63):
                w.set(x, y, z, "water")
            if top >= 64 and rng.random() < 0.18 and lake[i, k] < 0.2:
                w.set(x, top + 1, z, "short_grass")
    # forest (negative x)
    for t in range(22):
        tx = int(rng.integers(-44, -14))
        tz = int(rng.integers(-40, 10))
        i, k = tx - w.origin[0], tz - w.origin[2]
        base = h[i, k] + 1
        th = int(rng.integers(5, 8))
        for y in range(base, base + th):
            w.set(tx, y, tz, "oak_log")
        for dx in range(-3, 4):
            for dz in range(-3, 4):
                for dy in range(-2, 3):
                    d = dx * dx + dz * dz + (dy * 1.6) ** 2
                    if d < 9.5 + rng.random() * 3 and w.get(tx + dx, base + th + dy - 1, tz + dz) == 0:
                        w.set(tx + dx, base + th + dy - 1, tz + dz, "oak_leaves")
    # closed stone room (cave test) at +x
    cx, cy, cz = 28, 58, -6
    for x in range(cx - 6, cx + 7):
        for y in range(cy - 1, cy + 7):
            for z in range(cz - 6, cz + 7):
                edge = x in (cx - 6, cx + 6) or y in (cy - 1, cy + 6) or z in (cz - 6, cz + 6)
                w.set(x, y, z, "stone" if edge else "air")
    w.set(cx - 5, cy, cz - 3, "torch")
    w.set(cx - 5, cy, cz + 3, "torch")
    w.set(cx + 5, cy + 2, cz - 5, "lantern")
    w.set(cx + 5, cy, cz + 5, "soul_lantern")
    w.set(cx, cy + 5, cz + 5, "glowstone")
    w.set(cx + 2, cy, cz - 5, "iron_block")
    w.set(cx - 2, cy, cz + 5, "amethyst_cluster")
    # a pillar between the lights: block-light shadows (RT_BLOCKLIGHT test)
    for y in range(cy, cy + 3):
        w.set(cx + 2, y, cz - 2, "stone")
    # second, unlit room with a pool (cave water test), only a dim amethyst cluster in a corner
    px0, py0, pz0 = 28, 50, -6
    for x in range(px0 - 6, px0 + 7):
        for y in range(py0 - 3, py0 + 5):
            for z in range(pz0 - 6, pz0 + 7):
                edge = x in (px0 - 6, px0 + 6) or y in (py0 - 3, py0 + 4) or z in (pz0 - 6, pz0 + 6)
                w.set(x, y, z, "stone" if edge or y < py0 else "air")
    for x in range(px0 - 3, px0 + 4):
        for z in range(pz0 - 4, pz0 + 2):
            for y in (py0 - 2, py0 - 1):
                w.set(x, y, z, "water")
    w.set(px0 + 5, py0, pz0 + 5, "amethyst_cluster")
    # small glass house by the lake
    hx, hz = 14, 22
    hy = int(h[hx - w.origin[0], hz - w.origin[2]]) + 1
    for x in range(hx - 3, hx + 4):
        for z in range(hz - 3, hz + 4):
            for y in range(hy, hy + 5):
                wall = x in (hx - 3, hx + 3) or z in (hz - 3, hz + 3)
                roof = y == hy + 4
                if roof:
                    w.set(x, y, z, "planks")
                elif wall:
                    win = y in (hy + 1, hy + 2) and (abs(x - hx) == 1 or abs(z - hz) == 1)
                    w.set(x, y, z, ("red_stained_glass" if x == hx + 3 else "glass") if win else "planks")
                else:
                    w.set(x, y, z, "air")
    w.set(hx, hy + 3, hz, "lantern")
    w.set(hx + 1, hy, hz + 1, "sea_lantern")
    # free-standing sheet of water (waterfall test: side faces) and a nether portal
    for y in range(64, 70):
        for x in (7, 8, 9):
            w.set(x, y, 27, "water")
    for y in range(64, 69):
        for x in range(11, 15):
            frame = y in (64, 68) or x in (11, 14)
            w.set(x, y, 28, "obsidian" if frame else "nether_portal")
    for x in (7, 8, 9):
        for z in (30, 31, 32):
            w.set(x, 65, z, "end_portal")
    return w


# boxes (lo, hi) of partial blocks, block-local
PARTIAL_BOXES = {
    "slab": [((0, 0, 0), (1, 0.5, 1))],
    "stairs": [((0, 0, 0), (1, 0.5, 1)), ((0, 0.5, 0), (1, 1, 0.5))],   # back half towards -z
    "door": [((0, 0, 0), (1, 1, 3 / 16))],                              # closed, against -z
    "door_open": [((0, 0, 0), (3 / 16, 1, 1))],                         # open, against -x
    "fence": [((6 / 16, 0, 6 / 16), (10 / 16, 1, 10 / 16))],
    "oak_door_lower": [((0, 0, 0), (1, 1, 3 / 16))],                    # closed, against -z
    "oak_door_upper": [((0, 0, 0), (1, 1, 3 / 16))],
    "acacia_trapdoor": [((0, 13 / 16, 0), (1, 1, 1))],                  # closed, upper half of the block
}
# Partial blocks with cut-out openings: texture coordinates follow the position on the
# face (as the block models do), so the holes of the two sides line up.
HOLED = {"oak_door_upper", "acacia_trapdoor"}


def leakhouse(lights=True):
    """Flat ground with small closed houses, light blocks in an inside corner (wall leak test).
    Houses (interior 5x5, walls y 64..67, roof 68), x0 = 32 * index:
      0 stone, 1 planks, 2 glass walls, 3 planks with a closed door without openings,
      4 stairs wall row at y=64 (front wall), 5 slab row, 6 planks with an open door,
      7 planks with a closed oak door (windows in its upper half),
      8 closed planks house over a dark cellar (y 60..62), a closed acacia trapdoor in the
        floor between them.
    Beside house 8, in the open (sun test): a closed oak door and a 3x3 roof of closed
    acacia trapdoors."""
    w = World(sx=336, sy=32, sz=64, y0=50)
    w.origin = np.array([-24, 50, -32])
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(50, 63):
                w.set(x, y, z, "stone")
            w.set(x, y, z, "dirt")
            w.set(x, 63, z, "grass_block")
    mats = ["stone", "planks", "glass", "planks", "planks", "planks", "planks", "planks", "planks"]
    for hi, wall in enumerate(mats):
        x0, z0 = hi * 32, 0
        for x in range(x0, x0 + 7):
            for z in range(z0, z0 + 7):
                for y in range(64, 69):
                    edge = x in (x0, x0 + 6) or z in (z0, z0 + 6)
                    if y == 68:
                        w.set(x, y, z, "planks" if wall == "glass" else wall)
                    elif edge:
                        w.set(x, y, z, wall)
                    else:
                        w.set(x, y, z, "air")
        if hi == 3:
            w.set(x0 + 3, 64, z0, "door"); w.set(x0 + 3, 65, z0, "door")
        if hi == 4:
            for x in range(x0 + 1, x0 + 6):
                w.set(x, 64, z0, "stairs")
        if hi == 5:
            for x in range(x0 + 1, x0 + 6):
                w.set(x, 65, z0, "slab")
        if hi == 6:
            w.set(x0 + 3, 64, z0, "door_open"); w.set(x0 + 3, 65, z0, "door_open")
        if hi == 7:
            w.set(x0 + 3, 64, z0, "oak_door_lower"); w.set(x0 + 3, 65, z0, "oak_door_upper")
        if hi == 8:
            for x in range(x0 + 1, x0 + 6):
                for z in range(z0 + 1, z0 + 6):
                    for y in range(60, 63):
                        w.set(x, y, z, "air")
            w.set(x0 + 3, 63, z0 + 3, "acacia_trapdoor")
        # lights in the inside corner (x0+1, z0+1)
        if not lights:
            continue
        w.set(x0 + 1, 64, z0 + 1, "glowstone")
        w.set(x0 + 1, 65, z0 + 1, "sea_lantern")
        w.set(x0 + 2, 64, z0 + 1, "lantern")
        w.set(x0 + 1, 64, z0 + 2, "torch")
    # Sun test in the open: a closed oak door (its windows) and a roof of trapdoors.
    w.set(292, 64, -12, "oak_door_lower"); w.set(292, 65, -12, "oak_door_upper")
    for x in range(286, 289):
        for z in range(-13, -10):
            w.set(x, 66, z, "acacia_trapdoor")
    return w


def room():
    """Interior lighting bench: closed houses on flat ground, sunlight through windows.
    House A (x 0..10, z 0..8): white walls, plank floor and ceiling, interior 9 x 7 x 4.
      East wall (x = 10): two 2x2 plain glass windows (morning sun). West wall (x = 0):
      one 2x2 window (evening sun). South wall (z = 8): a closed door. No block light.
    House B (z -20..-12): the same with plank walls and a stone floor (a darker room),
      north of A so neither shades the other's windows."""
    w = World(sx=96, sy=40, sz=64, y0=48)
    w.origin = np.array([-32, 48, -28])
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(48, 62):
                w.set(x, y, z, "stone")
            w.set(x, 62, z, "dirt")
            w.set(x, 63, z, "grass_block")
    for z0, wall, floor in ((0, "white_concrete", "planks"), (-20, "planks", "stone")):
        x0 = 0
        for x in range(x0, x0 + 11):
            for z in range(z0, z0 + 9):
                w.set(x, 63, z, floor if 0 < x - x0 < 10 and 0 < z - z0 < 8 else wall)
                for y in range(64, 69):
                    edge = x in (x0, x0 + 10) or z in (z0, z0 + 8)
                    if y == 68:
                        w.set(x, y, z, "planks")
                    elif edge:
                        w.set(x, y, z, wall)
                    else:
                        w.set(x, y, z, "air")
        for y in (65, 66):
            for z in (2, 3, 5, 6):
                w.set(x0 + 10, y, z0 + z, "glass_cutout")
            for z in (3, 4):
                w.set(x0, y, z0 + z, "glass_cutout")
        w.set(x0 + 5, 64, z0 + 8, "door"); w.set(x0 + 5, 65, z0 + 8, "door")
    return w


def beamroom(floor="lab_marble"):
    """Sunbeam bench: a closed white room (interior x 1..11, z 1..9, y 64..67, plank roof
    at y = 68) on flat ground. West wall: a 3x2 glass window (evening sun); east wall: a
    2x2 window (morning sun); south wall: a closed oak door (windows in its upper half);
    one roof block missing (noon beam). Floor: `floor` (glossy LabPBR marble by default,
    to mirror the patch of sun back into the room)."""
    w = World(sx=80, sy=40, sz=64, y0=48)
    w.origin = np.array([-34, 48, -26])
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(48, 62):
                w.set(x, y, z, "stone")
            w.set(x, 62, z, "dirt")
            w.set(x, 63, z, "grass_block")
    for x in range(0, 13):
        for z in range(0, 11):
            inside = 0 < x < 12 and 0 < z < 10
            w.set(x, 63, z, floor if inside else "white_concrete")
            for y in range(64, 69):
                if y == 68:
                    w.set(x, y, z, "planks")
                elif not inside:
                    w.set(x, y, z, "white_concrete")
                else:
                    w.set(x, y, z, "air")
    for z in (4, 5, 6):
        for y in (65, 66):
            w.set(0, y, z, "glass_cutout")
    for z in (4, 5):
        for y in (65, 66):
            w.set(12, y, z, "glass_cutout")
    w.set(6, 64, 10, "oak_door_lower"); w.set(6, 65, 10, "oak_door_upper")
    w.set(8, 68, 3, "air")
    return w


def lamps():
    """Night lamp bench: flat grass, lamp posts (two fence blocks and a lantern), a torch
    and a sea lantern on a stone wall, a lit window, spread along the view."""
    w = World(sx=96, sy=32, sz=96, y0=50)
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(50, 63):
                w.set(x, y, z, "stone")
            w.set(x, 63, z, "grass_block")
    for x, z in ((0, 0), (6, -10), (-5, -22), (4, -36)):
        w.set(x, 64, z, "oak_fence"); w.set(x, 65, z, "oak_fence"); w.set(x, 66, z, "lantern")
    # A wall with a torch and a sea lantern, and a small house with a lantern behind a window.
    for x in range(-14, -8):
        for y in range(64, 68):
            w.set(x, y, -8, "stone")
    w.set(-12, 66, -7, "torch")
    w.set(-9, 66, -7, "sea_lantern")
    for x in range(10, 16):
        for z in range(-20, -14):
            for y in range(64, 69):
                edge = x in (10, 15) or z in (-20, -15) or y == 68
                w.set(x, y, z, "planks" if edge else "air")
    for y in (65, 66):
        w.set(10, y, -17, "glass_cutout"); w.set(10, y, -18, "glass_cutout")
    w.set(12, 67, -17, "lantern")
    return w


def lights():
    """Emitter showcase at night: every kind of light source side by side.
    Flat ground (white concrete y 63 in the lit area, grass beyond).
    Row A (z = -6), small sources on the ground, 7 blocks apart (pools apart):
      x = -21 torch, -14 lantern, -7 soul torch, 0 campfire, 7 end rod, 14 candles.
    Row B (z = -16), lamp blocks on the ground on a stone base, 5 blocks apart (pools
      overlap: color mixing): x = -18 glowstone, -13 sea lantern, -8 shroomlight,
      -3 redstone lamp, 2 jack o'lantern, 7 ochre, 12 verdant, 17 pearlescent froglight.
    House (x 22..30, z -4..4, y 64..68, planks), open on its west side by a 2-wide door at
      z 0..1: inside a lantern hanging from the ceiling (27, 67, 2), a soul lantern on the
      floor at (28, 64, -2) and a sea lantern in the back wall (30, 65, 0)."""
    w = World(sx=96, sy=32, sz=96, y0=50)
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(50, 63):
                w.set(x, y, z, "stone")
            near = -30 <= x <= 22 and -22 <= z <= 2
            w.set(x, 63, z, "white_concrete" if near else "grass_block")
    for x, name in ((-21, "torch_tex"), (-14, "lantern_tex"), (-7, "soul_torch"), (0, "campfire"),
                    (7, "end_rod"), (14, "candles")):
        w.set(x, 64, -6, name)
    for i, name in enumerate(("glowstone_tex", "sea_lantern_tex", "shroomlight", "redstone_lamp",
                              "jack_o_lantern", "ochre_froglight", "verdant_froglight", "pearlescent_froglight")):
        x = -18 + 5 * i
        w.set(x, 64, -16, name)
    for x in range(22, 31):
        for z in range(-4, 5):
            for y in range(64, 69):
                edge = x in (22, 30) or z in (-4, 4) or y == 68
                w.set(x, y, z, "planks" if edge else "air")
            w.set(x, 63, z, "planks")
    for y in (64, 65):
        for z in (0, 1):
            w.set(22, y, z, "air")
    w.set(27, 67, 2, "lantern_tex")
    w.set(28, 64, -2, "soul_lantern")
    w.set(30, 65, 0, "sea_lantern_tex")
    return w


def cornell(lights=False):
    """Colour bleeding bench (a Cornell box in blocks): a closed room, interior x 0..8,
    z 0..8, y 64..67, white concrete floor, ceiling and end walls, a red west wall and a
    green east wall. A skylight in the ceiling (x 2..5, z 2..6) lets the morning sun onto
    the red wall (time 1000: sun from the east, 28 degrees up). lights=True: a lantern
    on the floor against the red wall (night scenes).
    Outside, south of the room (z 14..21), a red and a green wall stand free on a white
    floor, facing each other across 9 blocks (outdoor colour bleeding)."""
    w = World(sx=96, sy=40, sz=96, y0=44)
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(44, 63):
                w.set(x, y, z, "stone")
            w.set(x, 63, z, "grass_block")
    for x in range(-1, 10):
        for z in range(-1, 10):
            w.set(x, 63, z, "white_concrete")
            w.set(x, 68, z, "white_concrete")
            for y in range(64, 68):
                if x == -1:
                    w.set(x, y, z, "red_concrete")
                elif x == 9:
                    w.set(x, y, z, "green_concrete")
                elif z in (-1, 9):
                    w.set(x, y, z, "white_concrete")
    for x in range(2, 6):
        for z in range(2, 7):
            w.set(x, 68, z, "air")
    if lights:
        w.set(0, 64, 4, "lantern")
    for x in range(-3, 12):
        for z in range(14, 22):
            w.set(x, 63, z, "white_concrete")
    for z in range(14, 22):
        for y in range(64, 68):
            w.set(-1, y, z, "red_concrete")
            w.set(9, y, z, "green_concrete")
    return w


def gallery(lights=False):
    """Specular test house on flat ground: a closed room (interior x 0..8, z 0..8) with a
    polished andesite floor, stone walls and a plank roof, a wide window in the west wall
    and a small one in the south wall, metal blocks (vanilla iron and gold, LabPBR iron,
    gold, copper, chrome) along the east wall, a lantern under the roof (lights=True). Outside, south
    of the house, the same floor and blocks under the open sky (control)."""
    w = World(sx=96, sy=40, sz=96, y0=44)
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(44, 63):
                w.set(x, y, z, "stone")
            w.set(x, 63, z, "grass_block")
    for x in range(-1, 10):
        for z in range(-1, 10):
            w.set(x, 64, z, "polished_andesite")
            for y in range(65, 69):
                edge = x in (-1, 9) or z in (-1, 9)
                w.set(x, y, z, "stone" if edge else "air")
            w.set(x, 69, z, "planks")
    for z in range(2, 7):
        for y in (66, 67):
            w.set(-1, y, z, "glass")
    for x in range(3, 6):
        for y in (66, 67):
            w.set(x, y, 9, "glass")
    for z, name in zip(range(1, 8), ("iron_block", "gold_block", "lab_iron", "lab_gold", "lab_copper", "lab_chrome", "lab_marble")):
        w.set(8, 65, z, name)
    if lights:
        w.set(4, 68, 4, "lantern")
    # outdoor patio (control): open sky above
    for x in range(0, 9):
        for z in range(13, 20):
            w.set(x, 64, z, "polished_andesite")
    for x, name in zip(range(1, 8), ("iron_block", "gold_block", "lab_iron", "lab_gold", "lab_copper", "lab_chrome", "lab_marble")):
        w.set(x, 65, 19, name)
    return w


def lab():
    """Shadow lab: the overworld plus a flat test ground (tall tower, fence, shelter, L wall,
    small blocks, a round tree) and a trench opening into the hill (cave mouth)."""
    w = overworld()
    for x in range(-6, 21):
        for z in range(-26, 3):
            i, k = x - w.origin[0], z - w.origin[2]
            w.b[i, :, k] = 0
            for y in range(w.origin[1], 69):
                w.set(x, y, z, "stone" if y < 65 else ("dirt" if y < 68 else "grass_block"))
    for y in range(69, 93):
        w.set(0, y, -6, "stone")
    for x in range(5, 15):
        w.set(x, 69, -14, "oak_fence")
    for (x, z) in ((12, -6), (15, -6), (12, -3), (15, -3)):
        for y in (69, 70, 71):
            w.set(x, y, z, "oak_log")
    for x in range(11, 17):
        for z in range(-7, -1):
            w.set(x, 72, z, "planks")
    for y in range(69, 73):
        for z in range(-24, -19):
            w.set(-3, y, z, "stone")
        for x in range(-3, 2):
            w.set(x, y, -24, "stone")
    w.set(6, 69, -9, "stone")
    w.set(4, 69, -1, "stone"); w.set(4, 70, -1, "stone")
    # grass tufts on the open ground (small occluders: soft blobs)
    for (x, z) in ((2, -10), (3, -11), (7, -18), (8, -17), (1, -16), (2, -14), (3, -15)):
        w.set(x, 69, z, "short_grass")
    tx, tz, base = 16, -20, 69
    for y in range(base, base + 6):
        w.set(tx, y, tz, "oak_log")
    for dx in range(-3, 4):
        for dz in range(-3, 4):
            for dy in range(-2, 3):
                d = dx * dx + dz * dz + (dy * 1.6) ** 2
                if d < 10.5 and w.get(tx + dx, base + 6 + dy - 1, tz + dz) == 0:
                    w.set(tx + dx, base + 6 + dy - 1, tz + dz, "oak_leaves")
    # cave entrance: a trench/tunnel into the hill, opening to the east (+x)
    for x in range(30, 48):
        for z in range(-26, -23):
            for y in range(66, 69):
                w.set(x, y, z, "air")
            w.set(x, 65, z, "stone")
    return w


def lamplab():
    """Block light shadow bench (BLOCKLIGHT_SHADOWS): rooms dug in solid stone (no sky light).
    Room A: interior x -7..7, z -7..7, y 64..67, white concrete floor (y 63), stone walls.
      A torch on the floor at (-4, 64, -4) with a full-height stone pillar at (-1, *, -1) and
      a short one (1 block) at (-4, 64, -1); a glowstone in the ceiling at (5, 68, -5) with
      a 3-high pillar at (4, *, -3); a 2-high row of red stained glass at z = 3, x -6..-2;
      a lantern at (6, 64, 6) by the doorway.
      East wall: a doorway at (8, 64..65, 5) to an L corridor (z = 5, x 9..13, then x = 13,
      z 4..-3) that only gets the light coming around the corner."""
    w = World(sx=64, sy=32, sz=64, y0=48)
    w.origin = np.array([-32, 48, -32])
    w.has_sky = False
    w.b[:, :, :] = IDX["stone"]
    for x in range(-7, 8):
        for z in range(-7, 8):
            w.set(x, 63, z, "white_concrete")
            for y in range(64, 68):
                w.set(x, y, z, "air")
    for y in range(64, 68):
        w.set(-1, y, -1, "stone")
    w.set(-4, 64, -1, "stone")
    for y in range(64, 67):
        w.set(4, y, -3, "stone")
    for x in range(-6, -1):
        for y in (64, 65):
            w.set(x, y, 3, "red_stained_glass")
    w.set(-4, 64, -4, "torch")
    w.set(5, 68, -5, "glowstone")
    w.set(6, 64, 6, "lantern")
    for y in (64, 65):
        w.set(8, y, 5, "air")
        for x in range(9, 14):
            w.set(x, y, 5, "air")
        for z in range(-3, 5):
            w.set(13, y, z, "air")
    for x in range(9, 14):
        w.set(x, 63, 5, "white_concrete")
    for z in range(-3, 5):
        w.set(13, 63, z, "white_concrete")
    return w


def poolside():
    """Reflected caustics bench (WATER_REFLECTED_CAUSTICS): flat ground (grass top y 62).
    Pool A x -6..6, z -6..6 (water y 60..62, surface 62.89, sand bottom), for the evening
    sun (west, a little south):
      a white concrete wall along its east edge (x = 7, faces west, y 62..67), a plank
      bridge across it from north to south (x = 0, y 64: underside 1.1 above the water), a
      low plank pier (y 63, x -6..-3, z 4..5), an overhang from the east wall (planks y 66,
      x 4..6, z -6..-3) and a plank box floating at (-3..-1, 63, -4) (a hull).
    Pool B x 24..34, z -6..6, for the morning sun: a white wall along its west edge (x = 23).
    Dry control: the same wall as pool A at x = 7, z 14..22, over grass, no water."""
    w = World(sx=96, sy=40, sz=96, y0=44)
    for x in range(w.origin[0], w.origin[0] + w.sx):
        for z in range(w.origin[2], w.origin[2] + w.sz):
            for y in range(44, 61):
                w.set(x, y, z, "stone")
            w.set(x, 61, z, "dirt")
            w.set(x, 62, z, "grass_block")
    for x0, x1 in ((-6, 7), (24, 35)):
        for x in range(x0, x1):
            for z in range(-6, 7):
                w.set(x, 58, z, "sand")
                w.set(x, 59, z, "sand")
                for y in (60, 61, 62):
                    w.set(x, y, z, "water")
    for y in range(62, 68):
        for z in range(-7, 8):
            w.set(7, y, z, "white_concrete")
            w.set(23, y, z, "white_concrete")
        for z in range(14, 23):
            w.set(7, y, z, "white_concrete")
    for z in range(-6, 7):
        w.set(0, 64, z, "planks")
    for x in range(-6, -2):
        for z in (4, 5):
            w.set(x, 63, z, "planks")
    for x in range(4, 7):
        for z in range(-6, -2):
            w.set(x, 66, z, "planks")
    for x in range(-3, 0):
        w.set(x, 63, -4, "planks")
    return w


def sea():
    """Open ocean with a sandy bottom and one small island (sun glint and reflection tests)."""
    w = World(sx=192, sy=40, sz=192, y0=44)
    xs = np.arange(w.sx) + w.origin[0]
    zs = np.arange(w.sz) + w.origin[2]
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    h = 52 + 2.0 * np.sin(X * 0.07) * np.cos(Z * 0.06) + 16 * np.exp(-((X - 40) ** 2 + (Z + 30) ** 2) / 260.0)
    h = np.round(h).astype(int)
    for i in range(w.sx):
        for k in range(w.sz):
            top = h[i, k]
            w.b[i, :max(top - 2 - w.y0, 0), k] = IDX["stone"]
            w.b[i, max(top - 2 - w.y0, 0):top + 1 - w.y0, k] = IDX["grass_block"] if top >= 63 else IDX["sand"]
            if top < 62:
                w.b[i, top + 1 - w.y0:63 - w.y0, k] = IDX["water"]
    return w


def reef():
    """Underwater bench: a sea about 15 blocks deep (surface at y 62) over a sand floor with
    low dunes, a sand bank rising to 6 blocks under the surface behind the camera, stone
    boulders and an arch, green kelp-like columns, sea lanterns on the floor (night) and a
    grassy island to the east (window and total reflection tests).
    The camera scenes stand around (0, 55, 0), 8 blocks under the surface."""
    w = World(sx=128, sy=40, sz=128, y0=36)
    w.sky_loss = 1
    rng = np.random.default_rng(11)
    xs = np.arange(w.sx) + w.origin[0]
    zs = np.arange(w.sz) + w.origin[2]
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    h = 47 + 1.6 * np.sin(X * 0.17) * np.cos(Z * 0.13) + 1.2 * np.sin(X * 0.05 + Z * 0.08)
    h += 22 * np.exp(-((X - 34) ** 2 + (Z + 6) ** 2) / 90.0)   # island to the east
    h += 9 * np.exp(-((X + 6) ** 2 + (Z - 8) ** 2) / 120.0)     # sand bank behind the camera
    h = np.round(h).astype(int)
    for i in range(w.sx):
        for k in range(w.sz):
            top = h[i, k]
            w.b[i, :max(top - 3 - w.y0, 0), k] = IDX["stone"]
            w.b[i, max(top - 3 - w.y0, 0):top + 1 - w.y0, k] = IDX["grass_block"] if top >= 63 else IDX["sand"]
            if top < 62:
                w.b[i, top + 1 - w.y0:63 - w.y0, k] = IDX["water"]

    def put(x, y, z, name):
        w.set(x, y, z, name)

    def floor(x, z):
        return int(h[x - w.origin[0], z - w.origin[2]])

    # Boulders: rough stone clusters on the floor.
    for (bx, bz, r) in [(14, -12, 2.6), (-10, -16, 2.0), (22, 8, 3.0), (-18, 6, 2.2), (8, 18, 1.8)]:
        for dx in range(-3, 4):
            for dz in range(-3, 4):
                for dy in range(0, 4):
                    if dx * dx + dz * dz + (dy * 1.4) ** 2 < r * r + rng.random():
                        put(bx + dx, floor(bx + dx, bz + dz) + 1 + dy, bz + dz, "stone")
    # A stone arch ahead of the camera (shafts and shadows under it).
    ax, az = 18, -4
    for y in range(floor(ax, az) + 1, 56):
        put(ax, y, az - 3, "stone"); put(ax, y, az + 3, "stone")
    for z in range(az - 3, az + 4):
        put(ax, 56, z, "stone"); put(ax, 57, z, "stone")
    # Kelp-like columns of green blocks, some reaching close to the surface.
    for _ in range(26):
        kx = int(rng.integers(-30, 26))
        kz = int(rng.integers(-34, 26))
        if abs(kx) < 4 and abs(kz) < 4:
            continue
        base = floor(kx, kz)
        if base >= 58:
            continue
        top = min(base + int(rng.integers(3, 14)), 60)
        for y in range(base + 1, top + 1):
            put(kx, y, kz, "green_concrete")
    # Sea lanterns on the floor (night scene).
    put(6, floor(6, -9) + 1, -9, "sea_lantern")
    put(-6, floor(-6, -14) + 1, -14, "sea_lantern")
    return w


def settle_fluid(w, sources):
    """Water spread in the manner of the game (FlowingFluid, without the preference for
    holes): sources hold amount 8; a cell under water falls (amount 8, full height); a
    cell beside water that may spread sideways (a source, or one standing on a solid
    block) gets that amount minus 1 (a falling neighbour counts as 8). Fixed point.
    Sets w.fluid (amount per cell, 0 = no water), w.fluid_falling and marks the cells as
    water."""
    solid = np.zeros(w.b.shape, bool)
    for i, b in enumerate(BLOCKS):
        if b[3] in ("solid", "solid_emitter"):
            solid |= w.b == i
    amt = np.zeros(w.b.shape, np.int8)
    src = np.zeros(w.b.shape, bool)
    for (x, y, z) in sources:
        i, j, k = x - w.origin[0], y - w.origin[1], z - w.origin[2]
        src[i, j, k] = True
    amt[src] = 8
    sx, sy, sz = w.b.shape
    for _ in range(200):
        water = amt > 0
        above = np.zeros_like(water); above[:, :-1, :] = water[:, 1:, :]
        below_solid = np.zeros_like(water); below_solid[:, 1:, :] = solid[:, :-1, :]
        falling = water & above & ~src
        # Amount a cell hands to its sides (0 when it may not spread sideways).
        give = np.where(falling, 8, amt).astype(np.int16) - 1
        give = np.where(water & (src | below_solid), give, 0)
        new = np.zeros_like(give)
        for ax in (0, 2):
            for s in (1, -1):
                g = np.roll(give, s, axis=ax)
                if ax == 0:
                    g[0 if s == 1 else -1, :, :] = 0
                else:
                    g[:, :, 0 if s == 1 else -1] = 0
                new = np.maximum(new, g)
        new = np.where(above, 8, new)
        new = np.where(src, 8, new)
        new = np.where(solid, 0, np.maximum(new, 0)).astype(np.int8)
        if np.array_equal(new, amt):
            break
        amt = new
    w.fluid = amt
    water = amt > 0
    above = np.zeros_like(water); above[:, :-1, :] = water[:, 1:, :]
    w.fluid_falling = water & above & ~src
    w.b[(amt > 0) & (w.b == 0)] = IDX["water"]
    return w


def fluid_quads(w, i, j, k):
    """Quads of the water block at (i, j, k) as the game's fluid renderer draws them: top
    face at the four corner heights (LiquidBlockRenderer.calculateAverageHeight), side
    faces where the neighbour is air, from the bottom of the block up to those corners.
    Returns [(normal, [4 corner offsets])], each quad with its geometric face normal."""
    sx, sy, sz = w.b.shape

    def cell(a, b, c):
        return (a, b, c) if (0 <= a < sx and 0 <= b < sy and 0 <= c < sz) else None

    def is_water(a, b, c):
        p = cell(a, b, c)
        return p is not None and w.fluid[p] > 0

    def is_solid(a, b, c):
        p = cell(a, b, c)
        return p is not None and BLOCKS[w.b[p]][3] in ("solid", "solid_emitter")

    def height(a, b, c):
        if is_water(a, b, c):
            return 1.0 if is_water(a, b + 1, c) else w.fluid[a, b, c] / 9.0
        return -1.0 if is_solid(a, b, c) else 0.0

    own = height(i, j, k)

    def corner(dx, dz):
        if own >= 1.0:
            return 1.0
        h1, h2 = height(i + dx, j, k), height(i, j, k + dz)
        if h1 >= 1.0 or h2 >= 1.0:
            return 1.0
        s = [0.0, 0.0]

        def add(h):
            if h >= 0.8:
                s[0] += h * 10.0; s[1] += 10.0
            elif h >= 0.0:
                s[0] += h; s[1] += 1.0
        if h1 > 0.0 or h2 > 0.0:
            h3 = height(i + dx, j, k + dz)
            if h3 >= 1.0:
                return 1.0
            add(h3)
        add(own); add(h1); add(h2)
        return s[0] / s[1]

    c = {(0, 0): corner(-1, -1), (1, 0): corner(1, -1), (0, 1): corner(-1, 1), (1, 1): corner(1, 1)}
    quads = []
    if not is_water(i, j + 1, k):
        pts = [(0, c[0, 0], 0), (0, c[0, 1], 1), (1, c[1, 1], 1), (1, c[1, 0], 0)]
        d1 = np.subtract(pts[2], pts[0]); d2 = np.subtract(pts[3], pts[1])
        n = np.cross(d1, d2); n = n / np.linalg.norm(n)
        quads.append((tuple(n), pts))
    for (dx, dz, n, pts) in [
            (1, 0, (1, 0, 0), [(1, 0, 0), (1, c[1, 0], 0), (1, c[1, 1], 1), (1, 0, 1)]),
            (-1, 0, (-1, 0, 0), [(0, 0, 0), (0, 0, 1), (0, c[0, 1], 1), (0, c[0, 0], 0)]),
            (0, 1, (0, 0, 1), [(0, 0, 1), (1, 0, 1), (1, c[1, 1], 1), (0, c[0, 1], 1)]),
            (0, -1, (0, 0, -1), [(0, 0, 0), (0, c[0, 0], 0), (1, c[1, 0], 0), (1, 0, 0)])]:
        if not is_water(i + dx, j, k + dz) and not is_solid(i + dx, j, k + dz):
            quads.append((n, pts))
    if not is_water(i, j - 1, k) and not is_solid(i, j - 1, k):
        quads.append(((0, -1, 0), [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)]))
    return quads


def cascade():
    """Flowing water bench (falls, falls_close, stream): a spring in a notch of a stone
    cliff drops a one-block column of falling water onto a flight of stone steps going
    down towards +z; on each step the water spreads (amount 7, 6...), runs over the edge,
    falls one block and spreads again, then pours into a pool. The water is laid out and
    meshed as the game does it (settle_fluid, fluid_quads): sloped tops of different
    slopes from block to block, side faces where it hangs over a step."""
    w = World(sx=64, sy=48, sz=64, y0=40)
    w.sky_loss = 1
    xs = np.arange(w.sx) + w.origin[0]
    zs = np.arange(w.sz) + w.origin[2]
    for i, x in enumerate(xs):
        for k, z in enumerate(zs):
            if z <= -5:
                top = 74 if abs(x) < 9 else 76  # cliff
            elif z <= -3:
                top = 63
            elif z <= -1:
                top = 62
            elif z <= 1:
                top = 61
            elif z <= 3:
                top = 60
            else:
                top = 57 if (abs(x) <= 9 and z <= 16) else 60  # pool basin
            for y in range(w.origin[1], top + 1):
                w.set(int(x), y, int(z), "stone")
    # Grass on the banks around the pool, a few trees for the reflections.
    for i, x in enumerate(xs):
        for k, z in enumerate(zs):
            if z > 3 and not (abs(x) <= 9 and z <= 16):
                w.set(int(x), 60, int(z), "grass_block")
    # The notch in the cliff face that holds the spring.
    w.set(0, 70, -5, "air")
    sources = [(0, 70, -5)]
    # Pool: source blocks up to y 60 (surface 60.89).
    for x in range(-9, 10):
        for z in range(4, 17):
            for y in range(58, 61):
                sources.append((x, y, z))
    settle_fluid(w, sources)
    return w


def nether():
    w = World(sy=64, y0=20)
    w.has_sky = False
    rng = np.random.default_rng(5)
    for i in range(w.sx):
        for k in range(w.sz):
            x, z = i + w.origin[0], k + w.origin[2]
            floor = 34 + int(4 * np.sin(x * 0.15) * np.cos(z * 0.12) + 3 * rng.random())
            ceil = 70 - int(5 * np.sin(x * 0.09 + 2) * np.cos(z * 0.11))
            for y in range(w.origin[1], floor):
                w.set(x, y, z, "netherrack")
            for y in range(floor, 31):
                w.set(x, y, z, "lava")
            for y in range(ceil, w.origin[1] + w.sy):
                w.set(x, y, z, "netherrack")
            if x > 10 and floor <= 31:
                pass
    for i in range(w.sx):
        for k in range(w.sz):
            x, z = i + w.origin[0], k + w.origin[2]
            if (x - 5) ** 2 + (z - 15) ** 2 < 180:
                for y in range(w.origin[1], 32):
                    w.set(x, y, z, "lava" if y >= 28 else "netherrack")
    w.set(-6, 40, -4, "glowstone")
    return w


def nethercave():
    """A wide Nether cavern for the NETHER_STYLE bench: a lava ocean (surface y = 31)
    with netherrack banks, pillars from floor to ceiling at several distances (depth
    layering of the haze), a ceiling around y = 92 with glowstone clusters, a lava fall
    down a cliff, a raised lava pool, a shroomlight and soul fire on a ledge."""
    w = World(sx=160, sy=84, sz=160, y0=16)
    w.has_sky = False
    rng = np.random.default_rng(11)
    ox, oy, oz = w.origin
    xs = np.arange(w.sx) + ox
    zs = np.arange(w.sz) + oz
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    # Banks rise towards -x/-z (where the cameras stand), the ocean opens towards +x/+z.
    bank = 8.0 * np.clip((-(X + Z) * 0.5 + 10.0) / 30.0, 0.0, 1.0)
    floor = (29 + bank + 5.0 * np.sin(X * 0.11) * np.cos(Z * 0.09)
             + 2.0 * np.sin(X * 0.31 + Z * 0.23) + 1.5 * rng.random(X.shape)).astype(int)
    ceil = (92 - 6.0 * np.sin(X * 0.07 + 1.0) * np.cos(Z * 0.06) - 3.0 * rng.random(X.shape)).astype(int)
    NR, LV = IDX["netherrack"], IDX["lava"]
    b = w.b
    for i in range(w.sx):
        for k in range(w.sz):
            f = floor[i, k] - oy
            b[i, :max(f, 0), k] = NR
            if floor[i, k] < 31:
                b[i, max(f, 0):31 - oy, k] = LV
            b[i, max(ceil[i, k] - oy, 0):, k] = NR
    # Stalactites.
    for _ in range(140):
        x, z = int(rng.integers(ox, ox + w.sx)), int(rng.integers(oz, oz + w.sz))
        c = int(ceil[x - ox, z - oz])
        for y in range(c - int(rng.integers(2, 10)), c):
            w.set(x, y, z, "netherrack")
    # Pillars from the floor to the ceiling: near, middle and far.
    for (px, pz, r) in [(8, -6, 3.5), (26, 30, 5.0), (52, 4, 6.0), (-6, 52, 4.5), (60, 56, 7.0), (36, -40, 5.0)]:
        for x in range(int(px - r - 3), int(px + r + 4)):
            for z in range(int(pz - r - 3), int(pz + r + 4)):
                for y in range(oy, oy + w.sy):
                    # Wider at the foot and at the top, a waist in the middle.
                    t = (y - 30) / 60.0
                    rr = r * (1.0 + 0.6 * (abs(t - 0.5) * 2.0) ** 2) + 0.8 * math.sin(y * 0.4 + px)
                    if (x - px) ** 2 + (z - pz) ** 2 < rr * rr:
                        w.set(x, y, z, "netherrack")
    # Glowstone clusters hanging from the ceiling.
    for (gx, gz) in [(10, 20), (40, 18), (-10, 30), (30, 60), (-30, -10)]:
        c = int(ceil[gx - ox, gz - oz])
        for _ in range(26):
            dx, dz = int(rng.integers(-2, 3)), int(rng.integers(-2, 3))
            dy = int(rng.integers(1, 5))
            w.set(gx + dx, c - dy, gz + dz, "glowstone_tex")
    # A lava fall down the cliff of the far pillar, and a raised lava pool on a bank.
    for y in range(31, 78):
        for x in range(45, 47):
            w.set(x, y, 9, "lava")
    for x in range(-24, -15):
        for z in range(4, 12):
            if (x + 20) ** 2 + (z - 8) ** 2 < 14:
                f = int(floor[x - ox, z - oz])
                for y in range(f - 2, f):
                    w.set(x, y, z, "lava")
    # Shroomlight and soul fire on the bank near the cameras, on the first air block.
    def ground(x, z):
        col = b[x - ox, :, z - oz]
        return int(np.argmax(col == 0)) + oy
    w.set(-17, ground(-17, -12), -12, "shroomlight")
    w.set(-12, ground(-12, -17), -17, "soul_lantern")
    w.set(-11, ground(-11, -19), -19, "soul_torch")
    return w


def end():
    w = World(sy=48, y0=40)
    w.has_sky = False
    for i in range(w.sx):
        for k in range(w.sz):
            x, z = i + w.origin[0], k + w.origin[2]
            r = np.hypot(x, z)
            if r < 40:
                top = 62 + int(2 * np.cos(r * 0.2))
                bottom = int(62 - (40 - r) * 0.5)
                for y in range(bottom, top + 1):
                    w.set(x, y, z, "end_stone")
    for (px, pz, ph) in [(12, 6, 22), (-14, 10, 28), (4, -16, 18)]:
        for y in range(63, 63 + ph):
            for dx in range(-1, 2):
                for dz in range(-1, 2):
                    w.set(px + dx, y, pz + dz, "obsidian")
    return w


def cavern(torches=0, furnace=False):
    """Natural cave bench (CAVE_STYLE, BLOCKLIGHT_STYLE): two rough chambers joined by a
    passage, dug in solid stone (no sky light). Main chamber around (0, 52, 0), about 26
    blocks long (x) and 16 wide (z); the second one around (15, 50, -14).
    torches = 0: unlit; 1-3: torches on the floor at (-6, *, 3), (6, *, -4) and in the
    second chamber at (15, *, -15). furnace: a lit furnace on the floor at (-3, *, -5)."""
    w = World(sx=64, sy=40, sz=64, y0=36)
    w.origin = np.array([-32, 36, -32])
    w.has_sky = False
    sx, sy, sz = w.b.shape
    X, Y, Z = np.meshgrid(np.arange(sx) + w.origin[0], np.arange(sy) + w.origin[1],
                          np.arange(sz) + w.origin[2], indexing="ij")
    f = np.zeros(X.shape)
    for (cx, cy, cz, rx, ry, rz) in ((0, 52, 0, 13, 5.5, 8.5), (15, 50, -14, 7, 4.5, 7), (8, 51, -7, 5, 3.5, 4)):
        f = np.maximum(f, 1 - ((X - cx) / rx) ** 2 - ((Y - cy) / ry) ** 2 - ((Z - cz) / rz) ** 2)
    rough = (np.sin(X * 0.61 + Z * 0.23) * np.cos(Y * 0.83 + X * 0.17) + np.sin(Z * 0.53 - Y * 0.41) * 0.7
             + np.sin(X * 1.37 + Y * 1.11 + Z * 0.91) * 0.35)
    air = (f + 0.09 * rough > 0.12) & (Y >= 47)
    w.b[:, :, :] = IDX["stone"]
    w.b[air] = IDX["air"]

    def floor(x, z):
        i, k = x - w.origin[0], z - w.origin[2]
        for j in range(sy):
            if w.b[i, j, k] == IDX["air"]:
                return j + w.origin[1]
        return 52
    for x, z in ((-6, 3), (6, -4), (15, -15))[:torches]:
        w.set(x, floor(x, z), z, "torch")
    if furnace:
        w.set(-3, floor(-3, -5), -5, "furnace_lit")
    return w


# ----------------------------------------------------------------------------- light
def flood_light(w, sky=True):
    """Vanilla-like light: sky light 15 straight down, block light from emitters,
    both decreasing by one per block through non-opaque cells."""
    opaque = np.zeros(w.b.shape, bool)
    for i, b in enumerate(BLOCKS):
        if b[3] in ("solid", "solid_emitter"):
            opaque |= w.b == i
    filt = (w.b == IDX["water"]) | (w.b == IDX["oak_leaves"])  # water/leaves attenuate skylight
    skyl = np.zeros(w.b.shape, np.int32)
    # Sky light lost per block of water or leaves straight down (vanilla: 1; the older
    # bench worlds keep 2).
    loss = getattr(w, "sky_loss", 2)
    if sky:
        sx, sy, sz = w.b.shape
        for y in range(sy - 1, -1, -1):
            above = skyl[:, y + 1, :] if y + 1 < sy else np.full((sx, sz), 15)
            v = np.where(opaque[:, y, :], 0, np.where(filt[:, y, :], np.maximum(above - loss, 0), above))
            skyl[:, y, :] = v
    blk = np.zeros(w.b.shape, np.int32)
    for name, lv in LIGHT_EMIT.items():
        blk[w.b == IDX[name]] = lv

    def spread(a):
        for _ in range(15):
            n = a.copy()
            for ax in range(3):
                for s in (1, -1):
                    n = np.maximum(n, np.roll(a, s, axis=ax) - 1)
            n[opaque] = a[opaque]
            a = np.maximum(a, np.where(opaque, a, n))
        return a
    skyl = spread(skyl)
    blk = spread(blk)
    return skyl, blk, opaque


def make_pbr_normals():
    """256x256 LabPBR-style normal texture for --pbr: the same brick relief on every tile.
    rg = normal (DirectX convention: green towards +v), b = AO, a = height (1 = top)."""
    T = 16
    y, x = np.mgrid[0:T, 0:T]
    row = y // 4
    xs = (x + (row % 2) * 4) % 8
    mortar = (y % 4 == 0) | (xs == 0)
    h = np.where(mortar, 0.25, 1.0).astype(np.float32)
    h = np.where((~mortar) & ((y % 4 == 1) | (y % 4 == 3) | (xs == 1) | (xs == 7)), 0.8, h)
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    nrm = np.stack([-dx * 2.0, -dy * 2.0, np.ones_like(h)], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    tile = np.concatenate([nrm[..., :2] * 0.5 + 0.5, np.ones((T, T, 1), np.float32), h[..., None]], -1)
    return np.tile(tile, (16, 16, 1))


# ----------------------------------------------------------------------------- mesh
FACES = [  # normal, 4 corner offsets (CCW seen from outside), tangent
    ((0, 1, 0), [(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)], (1, 0, 0)),
    ((0, -1, 0), [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)], (1, 0, 0)),
    ((1, 0, 0), [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)], (0, 0, -1)),
    ((-1, 0, 0), [(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)], (0, 0, 1)),
    ((0, 0, 1), [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)], (1, 0, 0)),
    ((0, 0, -1), [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)], (-1, 0, 0)),
]
STRIDE = 3 + 2 + 2 + 4 + 3 + 4 + 4 + 2 + 4  # pos uv lm color normal entity tangent midtex midblock


def build_mesh(w):
    skyl, blk, opaque = flood_light(w, sky=w.has_sky)
    opaque_v = []
    trans_v = []
    sx, sy, sz = w.b.shape
    nz = np.argwhere(w.b > 0)

    def uvs_for(tile, corner_uv):
        tx, ty = (tile % 16) / 16.0, (tile // 16) / 16.0
        return [(tx + u / 256.0, ty + v / 256.0) for (u, v) in corner_uv]

    def light_at(i, j, k):
        if 0 <= i < sx and 0 <= j < sy and 0 <= k < sz:
            return blk[i, j, k], skyl[i, j, k]
        return 0, 15

    def occ(i, j, k):
        return 1 if (0 <= i < sx and 0 <= j < sy and 0 <= k < sz and opaque[i, j, k]) else 0

    for (i, j, k) in nz:
        bid = w.b[i, j, k]
        name, tiles, ent, kind = BLOCKS[bid]
        wx, wy, wz = i + w.origin[0], j + w.origin[1], k + w.origin[2]
        tint = TINTS.get(name, (1, 1, 1))
        if name == "water" and getattr(w, "water_tint", None) is not None:
            tint = w.water_tint
        emit = LIGHT_EMIT.get(name, 0)  # at_midBlock.w
        out = trans_v if kind == "translucent" else opaque_v
        if name == "water" and getattr(w, "fluid", None) is not None:
            # Flowing water bench: the block as the game's fluid renderer draws it. Iris
            # hands the fluid over as its legacy block state: falling water is level 8.
            tile = tiles[0]
            if w.fluid_falling[i, j, k]:
                ent = _block_id("water", level="8") or ent
            for (n, pts) in fluid_quads(w, i, j, k):
                ni, nj, nk = i + round(n[0]), j + (1 if n[1] > 0.5 else (-1 if n[1] < -0.5 else 0)), k + round(n[2])
                bl, sl = light_at(ni, nj, nk)
                if n[1] > 0.5:
                    sl = max(sl, light_at(i, j, k)[1])
                lm = (bl * 16, sl * 16)
                if abs(n[1]) > 0.5:
                    cuv = [(p[0] * 16, p[2] * 16) for p in pts]
                    tan = (1, 0, 0)
                else:
                    cuv = [((p[2] if n[0] != 0 else p[0]) * 16, (1 - p[1]) * 16) for p in pts]
                    tan = (0, 0, 1) if n[0] != 0 else (1, 0, 0)
                uv = uvs_for(tile, cuv)
                for p, t in zip(pts, uv):
                    out.extend([wx + p[0], wy + p[1], wz + p[2], t[0], t[1], lm[0], lm[1], *tint, 1.0,
                                *n, ent, 0, 0, 0, *tan, 1, (tile % 16 + 0.5) / 16, (tile // 16 + 0.5) / 16,
                                (0.5 - p[0]) * 64, (0.5 - p[1]) * 64, (0.5 - p[2]) * 64, emit])
            continue
        if kind == "partial":
            bl, sl = light_at(i, j, k)
            lm = (bl * 16, sl * 16)
            tile = tiles[1]
            for (lo, hi_) in PARTIAL_BOXES[name]:
                for (n, corners, tan) in FACES:
                    uv = uvs_for(tile, [(0, 16), (0, 0), (16, 0), (16, 16)] if n[1] == 0 else [(0, 0), (0, 16), (16, 16), (16, 0)])
                    if name in HOLED:
                        pos = [[lo[a] + c[a] * (hi_[a] - lo[a]) for a in range(3)] for c in corners]
                        if n[1] != 0:
                            uv = uvs_for(tile, [(p[0] * 16, p[2] * 16) for p in pos])
                        else:
                            uv = uvs_for(tile, [((p[2] if n[0] != 0 else p[0]) * 16, (1 - p[1]) * 16) for p in pos])
                    for c, t in zip(corners, uv):
                        px = lo[0] + c[0] * (hi_[0] - lo[0])
                        py = lo[1] + c[1] * (hi_[1] - lo[1])
                        pz = lo[2] + c[2] * (hi_[2] - lo[2])
                        out.extend([wx + px, wy + py, wz + pz, t[0], t[1], lm[0], lm[1], 1, 1, 1, 1.0,
                                    *n, ent, 0, 0, 0, *tan, 1, (tile % 16 + 0.5) / 16, (tile // 16 + 0.5) / 16,
                                    (0.5 - px) * 64, (0.5 - py) * 64, (0.5 - pz) * 64, 0])
            continue
        if kind == "fence":
            bl, sl = light_at(i, j, k)
            lm = (bl * 16, sl * 16)
            tile = tiles[1]
            boxes = [((0.375, 0.0, 0.375), (0.625, 1.0, 0.625))]
            if BLOCKS[w.b[min(i + 1, sx - 1), j, k]][0] == "oak_fence":
                boxes += [((0.625, 0.375, 0.4375), (1.375, 0.5625, 0.5625)), ((0.625, 0.75, 0.4375), (1.375, 0.9375, 0.5625))]
            for lo, hi in boxes:
                for (n, corners, tan) in FACES:
                    uv = uvs_for(tile, [(0, 16), (0, 0), (16, 0), (16, 16)])
                    for c, t in zip(corners, uv):
                        px, py, pz = [lo[a] + (hi[a] - lo[a]) * c[a] for a in range(3)]
                        out.extend([wx + px, wy + py, wz + pz, t[0], t[1], lm[0], lm[1], 1, 1, 1, 1.0,
                                    *n, ent, 0, 0, 0, *tan, 1, (tile % 16 + 0.5) / 16, (tile // 16 + 0.5) / 16,
                                    (0.5 - px) * 64, (0.5 - py) * 64, (0.5 - pz) * 64, 0])
            continue
        if kind == "cross" or kind == "emitter_partial":
            # Cross / small box rendered as two diagonal quads (cross) or a thin box (torches)
            bl, sl = light_at(i, j, k)
            lm = (bl * 16, sl * 16)
            tile = tiles[1]
            if kind == "cross":
                quads = [[(0, 0, 0), (1, 0, 1), (1, 1, 1), (0, 1, 0)], [(1, 0, 0), (0, 0, 1), (0, 1, 1), (1, 1, 0)]]
                for q in quads:
                    for qq in (q, q[::-1]):
                        cuv = [(0, 16), (16, 16), (16, 0), (0, 0)] if qq is q else [(0, 0), (16, 0), (16, 16), (0, 16)][::-1]
                        uv = uvs_for(tile, [(0, 16), (16, 16), (16, 0), (0, 0)])
                        if qq is not q:
                            uv = uv[::-1]
                        n = np.cross(np.subtract(qq[1], qq[0]), np.subtract(qq[3], qq[0]))
                        n = n / np.linalg.norm(n)
                        for c, t in zip(qq, uv):
                            out.extend([wx + c[0], wy + c[1], wz + c[2], t[0], t[1], lm[0], lm[1], *tint, 1.0,
                                        *n, ent, 0, 0, 0, 1, 0, 0, 1, (tiles[1] % 16 + 0.5) / 16, (tiles[1] // 16 + 0.5) / 16,
                                        (0.5 - c[0]) * 64, (0.5 - c[1]) * 64, (0.5 - c[2]) * 64, emit])
                continue
            # thin box: 4/16 wide, 10/16 tall (torch) or 8/16 (lantern)
            hw, ht = EMITTER_BOX.get(name, (0.22, 0.55))
            for (n, corners, tan) in FACES:
                uv = uvs_for(tile, [(0, 16), (0, 0), (16, 0), (16, 16)] if n[1] == 0 else [(0, 0), (0, 16), (16, 16), (16, 0)])
                for c, t in zip(corners, uv):
                    px = 0.5 + (c[0] - 0.5) * hw * 2
                    py = c[1] * ht
                    pz = 0.5 + (c[2] - 0.5) * hw * 2
                    out.extend([wx + px, wy + py, wz + pz, t[0], t[1], lm[0], lm[1], 1, 1, 1, 1.0,
                                *n, ent, 0, 0, 0, *tan, 1, (tile % 16 + 0.5) / 16, (tile // 16 + 0.5) / 16,
                                (0.5 - px) * 64, (0.5 - py) * 64, (0.5 - pz) * 64, emit])
            continue
        for (n, corners, tan) in FACES:
            ni, nj, nk = i + n[0], j + n[1], k + n[2]
            if 0 <= ni < sx and 0 <= nj < sy and 0 <= nk < sz:
                nb = w.b[ni, nj, nk]
                nkind = BLOCKS[nb][3]
                if nkind in ("solid", "solid_emitter"):
                    continue
                if nb == bid and kind in ("translucent", "cutout", "cutout_glass"):
                    if kind in ("translucent", "cutout_glass"):
                        continue
            if name == "water" and n[1] == 1:
                drop = 0.11
            else:
                drop = 0.0
            tile = tiles[0] if n[1] == 1 else (tiles[2] if n[1] == -1 else tiles[1])
            bl, sl = light_at(ni, nj, nk)
            if kind == "solid_emitter":
                bl = max(bl, LIGHT_EMIT.get(name, 0))
            lm = (bl * 16, sl * 16)
            if n[1] == 0:
                h = 2 if n[0] != 0 else 0
                cuv = [(c[h] * 16, (1 - c[1]) * 16) for c in corners]
            else:
                cuv = [(c[0] * 16, c[2] * 16) for c in corners]
            uv = uvs_for(tile, cuv)
            # Tangent = world direction of +u; w follows the Iris rule (+1 when +v runs
            # along cross(tangent, normal)).
            tan = (0, 0, 1) if n[0] != 0 else (1, 0, 0)
            vdir = (0, -1, 0) if n[1] == 0 else (0, 0, 1)
            tan_w = 1.0 if float(np.dot(np.cross(tan, n), vdir)) > 0 else -1.0
            face_tint = tint if (name != "grass_block" or n[1] == 1) else (1, 1, 1)
            for c, t in zip(corners, uv):
                # vanilla-like corner AO
                if kind in ("solid", "cutout", "solid_emitter"):
                    ax = [a for a in range(3) if n[a] == 0]
                    d = [(c[a] * 2 - 1) for a in range(3)]
                    o = [i + n[0], j + n[1], k + n[2]]
                    s1 = list(o); s1[ax[0]] += d[ax[0]]
                    s2 = list(o); s2[ax[1]] += d[ax[1]]
                    cc = list(o); cc[ax[0]] += d[ax[0]]; cc[ax[1]] += d[ax[1]]
                    a1, a2, a3 = occ(*s1), occ(*s2), occ(*cc)
                    ao = 0 if (a1 and a2) else 3 - (a1 + a2 + a3)
                    ao = [0.2, 0.5, 0.75, 1.0][ao]
                else:
                    ao = 1.0
                py = c[1] - (drop if c[1] == 1 else 0)
                out.extend([wx + c[0], wy + py, wz + c[2], t[0], t[1], lm[0], lm[1], *face_tint, ao,
                            *n, ent, 0, 0, 0, *tan, tan_w, (tile % 16 + 0.5) / 16, (tile // 16 + 0.5) / 16,
                            (0.5 - c[0]) * 64, (0.5 - c[1]) * 64, (0.5 - c[2]) * 64, emit])
    return np.array(opaque_v, np.float32).reshape(-1, STRIDE), np.array(trans_v, np.float32).reshape(-1, STRIDE), (skyl, blk)


# ----------------------------------------------------------------------------- extras
# Draw calls that are not terrain: entities, weather, particles, the rays of the dying
# dragon. Each builder returns a list of dicts:
#   prog     program name (gbuffers_entities, gbuffers_weather...)
#   verts    float32 array (n, STRIDE), quads
#   stage    "opaque" (before the deferred passes) or "forward" (after)
#   uniforms values overriding the frame uniforms for this draw (entityId...)
#   texture  optional (h, w, 4) uint8 array bound as gtexture instead of the atlas
#   depth    False = no depth write
def _vert(pos, uv, lm, color, normal=(0, 1, 0)):
    return [*pos, uv[0], uv[1], lm[0], lm[1], *color, *normal, 0, 0, 0, 0, 1, 0, 0, 1, 0.5, 0.5, 0, 0, 0, 0]


def _box(lo, hi, color, lm=(0, 240), uv_scale=1.0, uv_off=(0.0, 0.0)):
    out = []
    lo, hi = np.array(lo, float), np.array(hi, float)
    for (n, corners, tan) in FACES:
        for c in corners:
            p = lo + (hi - lo) * np.array(c)
            # Any spread of texture coordinates will do: the skin is not what is tested.
            a = [i for i in range(3) if n[i] == 0]
            uv = (uv_off[0] + p[a[0]] * uv_scale / 16.0, uv_off[1] + p[a[1]] * uv_scale / 16.0)
            out.append(_vert(p, uv, lm, color, n))
    return out


def dragon_death(sc):
    """Stand-in for the dying Ender Dragon: a body and two wings drawn as an entity with
    the vanilla death alpha (1 - progress), and the vanilla fan of rays."""
    progress = sc.get("death", 0.5)
    cx, cy, cz = sc.get("dragon", (0.0, 78.0, 0.0))
    color = (1, 1, 1, 1.0 - progress)
    v = []
    v += _box((cx - 2, cy - 2, cz - 6), (cx + 2, cy + 2, cz + 6), color)
    v += _box((cx - 11, cy + 1.2, cz - 3), (cx - 2, cy + 1.6, cz + 4), color)
    v += _box((cx + 2, cy + 1.2, cz - 3), (cx + 11, cy + 1.6, cz + 4), color)
    v += _box((cx - 1, cy - 1, cz + 6), (cx + 1, cy + 1, cz + 10), color)
    body = dict(prog="gbuffers_entities", verts=np.array(v, np.float32), stage="opaque", uniforms=dict(entityId=92))
    # Rays (EnderDragonRenderer.renderRays): white core fading out in the last fifth of
    # the death, magenta tips with zero alpha.
    f1 = min(max((progress - 0.8) / 0.2, 0.0), 1.0)
    core = (1, 1, 1, 1.0 - f1)
    tip = (1, 0, 1, 0)
    rng = np.random.default_rng(432)
    count = int((progress + progress * progress) / 2.0 * 60.0)
    rays = []
    h3 = np.sqrt(3.0) / 2.0
    o = np.array([cx, cy, cz])
    for _ in range(count):
        ang = rng.random(6) * 2 * np.pi
        rot = _rot(0, ang[0]) @ _rot(1, ang[1]) @ _rot(2, ang[2]) @ _rot(0, ang[3]) @ _rot(1, ang[4]) @ _rot(2, ang[5] + progress * np.pi / 2)
        length = rng.random() * 20.0 + 5.0 + f1 * 10.0
        width = rng.random() * 2.0 + 1.0 + f1 * 2.0
        p1 = o + rot @ np.array([-h3 * width, length, -0.5 * width])
        p2 = o + rot @ np.array([h3 * width, length, -0.5 * width])
        p3 = o + rot @ np.array([0.0, length, width])
        for (a, b) in ((p1, p2), (p2, p3), (p3, p1)):
            rays += [_vert(o, (0, 0), (240, 240), core), _vert(a, (0, 0), (240, 240), tip),
                     _vert(b, (0, 0), (240, 240), tip), _vert(b, (0, 0), (240, 240), tip)]
    fan = dict(prog="gbuffers_lightning", verts=np.array(rays, np.float32).reshape(-1, STRIDE), stage="forward", depth=False)
    return [body, fan]


def _rot(axis, a):
    c, s = np.cos(a), np.sin(a)
    m = np.eye(3)
    i, j = [(1, 2), (0, 2), (0, 1)][axis]
    m[i, i], m[i, j], m[j, i], m[j, j] = c, -s, s, c
    return m


def rain_texture():
    """Same statistics as the vanilla rain sheet: 64 x 256, 2 % covered by blue streaks."""
    import os
    real = os.environ.get("SOLSTICE_RAIN_TEX")  # local check against a real texture
    if real:
        from PIL import Image
        return np.asarray(Image.open(real).convert("RGBA")).copy()
    rng = np.random.default_rng(7)
    t = np.zeros((256, 64, 4), np.uint8)
    for _ in range(40):
        x, y, n = rng.integers(0, 64), rng.integers(0, 256), rng.integers(4, 12)
        for k in range(n):
            t[(y + k) % 256, x] = (72, 104, 194, int(255 * (k + 1) / n))
    return t


def splash_texture():
    t = np.zeros((8, 8, 4), np.uint8)
    for (x, y) in ((3, 3), (4, 3), (3, 4), (5, 5)):
        t[y, x] = (30, 76, 204, 255)
    return t


def rain(sc):
    """Vanilla weather columns around the camera, and splash particles on the ground."""
    cam = np.array(sc["cam"], float)
    rng = np.random.default_rng(3)
    radius = sc.get("rainRadius", 10)
    out = []
    t = sc.get("t0", 10.0) * 20.0
    w = sc.get("_world")
    cb = np.floor(cam)
    for dx in range(-radius, radius + 1):
        for dz in range(-radius, radius + 1):
            d = np.hypot(dx, dz)
            if d > radius or d == 0:
                continue
            x, z = cb[0] + dx + 0.5, cb[2] + dz + 0.5
            # A quad one block wide, turned to the block the camera is in (vanilla table).
            sx, sz = -dz / d * 0.5, dx / d * 0.5
            ground = sc.get("ground", 60.0)
            if w is not None:
                i, k = int(cb[0] + dx - w.origin[0]), int(cb[2] + dz - w.origin[2])
                if 0 <= i < w.sx and 0 <= k < w.sz:
                    col = np.nonzero(w.b[i, :, k])[0]
                    ground = (col.max() + 1 + w.origin[1]) if len(col) else ground
            top, bottom = cb[1] + radius, max(cb[1] - radius, ground)
            if top <= bottom:
                continue
            voff = (-(t + rng.integers(0, 256)) / 32.0 * (3.0 + rng.random())) % 32.0
            v0, v1 = bottom * 0.25 + voff, top * 0.25 + voff
            alpha = ((1.0 - (d / radius) ** 2) * 0.5 + 0.5) * sc.get("rain", 1.0)
            col = (1, 1, 1, alpha)
            lm = (0, 240)
            out += [_vert((x - sx, top, z - sz), (0, v0), lm, col), _vert((x + sx, top, z + sz), (1, v0), lm, col),
                    _vert((x + sx, bottom, z + sz), (1, v1), lm, col), _vert((x - sx, bottom, z - sz), (0, v1), lm, col)]
    # No depth write: vanilla only writes the depth of the weather in "Fabulous" graphics,
    # which Iris turns off.
    sheets = dict(prog="gbuffers_weather", verts=np.array(out, np.float32).reshape(-1, STRIDE), stage="forward",
                  texture=sc.get("sheet", "rain"), depth=False)
    # Splash particles: small sprites facing the camera, just above the ground in view.
    fwd = np.array(sc["target"], float) - cam
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, (0, 1, 0)); right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    parts = []
    for _ in range(60):
        p = cam + fwd * rng.uniform(2.5, 9.0) + right * rng.uniform(-4, 4)
        p[1] = sc.get("splashY", 65.0) + rng.uniform(0.05, 0.35)
        s = 0.1
        for (a, b, u, v) in ((-1, -1, 0, 1), (1, -1, 1, 1), (1, 1, 1, 0), (-1, 1, 0, 0)):
            parts.append(_vert(p + right * a * s + up * b * s, (u, v), (0, 240), (1, 1, 1, 1)))
    splashes = dict(prog="gbuffers_textured", verts=np.array(parts, np.float32).reshape(-1, STRIDE), stage="forward",
                    texture="splash")
    return [e for e in (sheets, splashes) if e["prog"] not in sc.get("skip", ())]


def dofprops(sc):
    """DOF tests: entity boxes placed relative to the camera (near subject, foreground
    post) and a first-person hand (drawn with the hand depth range)."""
    cam = np.array(sc["cam"], float)
    fwd = np.array(sc["target"], float) - cam; fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, (0, 1, 0)); right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    out = []
    for (d, rx, uy, hx, hy) in sc.get("boxes", ()):
        c = cam + fwd * d + right * rx + up * uy
        lo = c - np.array([hx, hy, hx]); hi = c + np.array([hx, hy, hx])
        out.append(dict(prog="gbuffers_entities", verts=np.array(_box(lo, hi, (1, 1, 1, 1), lm=(0, 240), uv_scale=4.0), np.float32),
                        stage="opaque", uniforms=dict(entityId=-1), texture="checker"))
    if sc.get("hand"):
        # An arm: a row of small boxes from the bottom right corner towards the centre.
        # Drawn in the "hand" stage: after depthtex2 is copied, before depthtex1 (Iris).
        v = []
        a0 = cam + fwd * 0.35 + right * 0.40 - up * 0.42
        a1 = cam + fwd * 0.70 + right * 0.26 - up * 0.22
        n = 12
        for i in range(n):
            p = a0 + (a1 - a0) * (i / (n - 1))
            v += _box(p - 0.06, p + 0.06, (0.85, 0.65, 0.5, 1), lm=(0, 240), uv_scale=8.0)
        out.append(dict(prog="gbuffers_hand", verts=np.array(v, np.float32), stage="hand", hand=True, texture="skin"))
    return out


class _JavaRandom:
    """java.util.Random / Minecraft's SingleThreadedRandomSource (same LCG and nextInt)."""

    def __init__(self, seed):
        self.s = (seed ^ 0x5DEECE66D) & ((1 << 48) - 1)

    def next(self, bits):
        self.s = (self.s * 0x5DEECE66D + 0xB) & ((1 << 48) - 1)
        v = self.s >> (48 - bits)
        return v - (1 << bits) if v >= 1 << (bits - 1) and bits == 32 else v

    def next_int(self, bound):
        if bound & (bound - 1) == 0:
            return (bound * self.next(31)) >> 31
        while True:
            bits = self.next(31)
            val = bits % bound
            if bits - val + (bound - 1) < (1 << 31):
                return val


def bolt(sc):
    """The vanilla lightning bolt (LightningBoltRenderer of Minecraft 26.2, read from the
    client jar): 4 nested square shells (half-width 0.1 to 0.7, widening upwards) along a
    jagged path of 8 pieces of 16 blocks, plus two short branches, color (0.45, 0.45, 0.5)
    alpha 0.3, drawn with gbuffers_lightning (POSITION_COLOR, additive, writes depth).
    Scene keys: bolt = strike point relative to the camera, boltSeed."""
    if "bolt" not in sc:
        return []
    o = np.array(sc["cam"], float) + np.array(sc["bolt"], float)
    seed = sc.get("boltSeed", 1234567)
    rnd = _JavaRandom(seed)
    xs, zs = [0.0] * 8, [0.0] * 8
    xo = zo = 0.0
    for i in range(7, -1, -1):
        xs[i], zs[i] = xo, zo
        xo += rnd.next_int(11) - 5
        zo += rnd.next_int(11) - 5
    col = (0.45, 0.45, 0.5, 0.3)
    out = []

    def quad(n, o_, p, q, r, w, x, b1, b2, b3, b4):
        pts = [(n + (x if b1 else -x), p * 16, o_ + (x if b2 else -x)),
               (q + (w if b1 else -w), (p + 1) * 16, r + (w if b2 else -w)),
               (q + (w if b3 else -w), (p + 1) * 16, r + (w if b4 else -w)),
               (n + (x if b3 else -x), p * 16, o_ + (x if b4 else -x))]
        for pt in pts:
            out.append(_vert(o + np.array(pt, float), (0, 0), (240, 240), col))

    for j in range(4):
        rnd2 = _JavaRandom(seed)
        for k in range(3):
            l, m = 7, 0
            if k > 0:
                l = 7 - k
                m = l - 2
            n, o_ = xs[l] - xo, zs[l] - zo
            for p in range(l, m - 1, -1):
                q, r = n, o_
                if k == 0:
                    n += rnd2.next_int(11) - 5
                    o_ += rnd2.next_int(11) - 5
                else:
                    n += rnd2.next_int(31) - 15
                    o_ += rnd2.next_int(31) - 15
                w = 0.1 + j * 0.2
                x = 0.1 + j * 0.2
                if k == 0:
                    w *= p * 0.1 + 1.0
                    x *= (p - 1) * 0.1 + 1.0
                quad(n, o_, p, q, r, w, x, False, False, True, False)
                quad(n, o_, p, q, r, w, x, True, False, True, True)
                quad(n, o_, p, q, r, w, x, True, True, False, True)
                quad(n, o_, p, q, r, w, x, False, True, False, False)
    return [dict(prog="gbuffers_lightning", verts=np.array(out, np.float32).reshape(-1, STRIDE), stage="forward")]


EXTRAS = {"dragon_death": dragon_death, "rain": rain, "dofprops": dofprops, "bolt": bolt}
def snow_texture():
    rng = np.random.default_rng(9)
    t = np.zeros((256, 64, 4), np.uint8)
    for _ in range(160):
        t[rng.integers(0, 256), rng.integers(0, 64)] = (255, 255, 255, 255)
    return t


def checker_texture():
    """16x16 opaque checker with fine detail (in-focus sharpness check)."""
    rng = np.random.default_rng(5)
    t = np.zeros((16, 16, 4), np.uint8)
    for y in range(16):
        for x in range(16):
            v = 200 if ((x // 4 + y // 4) % 2) else 60
            v = int(np.clip(v + rng.integers(-25, 25), 0, 255))
            t[y, x] = (v, int(v * 0.8), int(v * 0.6), 255)
    return t


def skin_texture():
    t = np.zeros((4, 4, 4), np.uint8); t[...] = (220, 170, 130, 255)
    return t


TEXTURES = {"rain": rain_texture, "splash": splash_texture, "snow": snow_texture, "checker": checker_texture, "skin": skin_texture}


# ----------------------------------------------------------------------------- far terrain
def lod_terrain(sea_level=62, extent=2400, cell=32):
    """Stand-in for the far terrain of Distant Horizons: a coarse heightfield of colored
    columns around the origin (plains, forests, a sea, mountains with snow in the
    distance). Returns (opaque quads, water quads); the block family goes in mc_Entity.x
    (DH_BLOCK_* ids), the light as Iris hands it over ((level + 0.5) / 16)."""
    n = int(2 * extent / cell)
    xs = (np.arange(n) - n / 2) * cell
    X, Z = np.meshgrid(xs + cell / 2, xs + cell / 2, indexing="ij")
    R = np.hypot(X, Z)
    # Level with the bench worlds near the origin (their ground is around y = 64), a
    # shallow sea here and there, relief growing with the distance.
    h = (61 + 9 * np.sin(X / 310 + 1.3) * np.cos(Z / 270 - 0.4) + 5 * np.sin(X / 97) * np.sin(Z / 113)
         + 60 * np.maximum(0, np.sin(X / 900 + 0.5) * np.sin(Z / 1100 + 2.0))
         + 0.1 * np.clip(R - 300, 0, 1700) * (0.5 + 0.5 * np.sin(X / 180) * np.cos(Z / 210)))
    h = np.floor(h)
    forest = (np.sin(X / 140 + 2.0) * np.sin(Z / 160 - 1.0) > 0.25) & (h > sea_level + 3) & (h < 120)
    h = np.where(forest, h + 6, h)
    lm = (0.5 / 16, 15.5 / 16)
    opaque, water = [], []

    def quad(out, pts, normal, color, family):
        for p in pts:
            out.extend([*p, 0, 0, *lm, *color, *normal, family, 0, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0])

    for i in range(n):
        for j in range(n):
            x0, z0, y = xs[i], xs[j], h[i, j]
            x1, z1 = x0 + cell, z0 + cell
            if forest[i, j]:
                color, fam = (0.20, 0.40, 0.15, 1), 1
            elif y > 165:
                color, fam = (0.95, 0.96, 0.98, 1), 8
            elif y > 125:
                color, fam = (0.50, 0.50, 0.51, 1), 2
            elif y < sea_level:
                color, fam = (0.47, 0.40, 0.31, 1), 5
            elif y < sea_level + 3:
                color, fam = (0.86, 0.80, 0.60, 1), 9
            else:
                color, fam = (0.42, 0.60, 0.26, 1), 13
            quad(opaque, [(x0, y, z0), (x0, y, z1), (x1, y, z1), (x1, y, z0)], (0, 1, 0), color, fam)
            side = (color[0] * 0.8, color[1] * 0.75, color[2] * 0.7, 1) if fam in (13, 1) else color
            for di, dj, nrm, pts in [(1, 0, (1, 0, 0), lambda lo: [(x1, lo, z0), (x1, y, z0), (x1, y, z1), (x1, lo, z1)]),
                                     (-1, 0, (-1, 0, 0), lambda lo: [(x0, lo, z1), (x0, y, z1), (x0, y, z0), (x0, lo, z0)]),
                                     (0, 1, (0, 0, 1), lambda lo: [(x1, lo, z1), (x1, y, z1), (x0, y, z1), (x0, lo, z1)]),
                                     (0, -1, (0, 0, -1), lambda lo: [(x0, lo, z0), (x0, y, z0), (x1, y, z0), (x1, lo, z0)])]:
                a, b = i + di, j + dj
                lo = h[a, b] if 0 <= a < n and 0 <= b < n else y - 40
                if lo < y:
                    quad(opaque, pts(lo), nrm, side, 2 if fam in (13, 1, 9) and y - lo > 4 else fam)
            if y < sea_level:
                quad(water, [(x0, sea_level, z0), (x0, sea_level, z1), (x1, sea_level, z1), (x1, sea_level, z0)],
                     (0, 1, 0), (0.25, 0.42, 0.80, 0.6), 12)
    return np.array(opaque, np.float32).reshape(-1, STRIDE), np.array(water, np.float32).reshape(-1, STRIDE)


def lakedusk():
    """Wave bench (waves_dusk): a large deep lake (water y 36..62, surface 62.89) seen from
    the middle, with a wooded shore about 30 blocks away towards +x (east, away from
    the evening sun: grass, oak trees, a plank cabin with lanterns) and two plank boats
    floating near that shore. Laid out in local coordinates: u along the shore (world z),
    v towards it (world x)."""
    w = World(sx=192, sy=60, sz=192, y0=24)
    rng = np.random.default_rng(11)

    def put(u, y, v, name):
        w.set(v, y, u, name)

    def get(u, y, v):
        return w.get(v, y, u)

    xs = np.arange(w.sx) + w.origin[0]
    zs = np.arange(w.sz) + w.origin[2]
    X, Z = np.meshgrid(xs, zs, indexing="ij")
    U, V = Z, X
    shore = 3.0 - 4.0 * np.sin(U * 0.05) - 2.0 * np.sin(U * 0.13 + 1.0)
    land = np.clip((V - shore) * 0.2, 0.0, 1.0)
    h = 36 + (29.5 + 1.5 * np.sin(U * 0.11) * np.cos(V * 0.09)) * land + 1.0 * np.sin(U * 0.07) * np.cos(V * 0.05)
    h = np.round(h).astype(int)
    for i in range(w.sx):
        for k in range(w.sz):
            top = h[i, k]
            w.b[i, :max(top - 2 - w.y0, 0), k] = IDX["stone"]
            w.b[i, max(top - 2 - w.y0, 0):top + 1 - w.y0, k] = IDX["grass_block"] if top >= 63 else IDX["sand"]
            if top < 62:
                w.b[i, top + 1 - w.y0:63 - w.y0, k] = IDX["water"]

    def top_at(u, v):
        return int(h[v - w.origin[0], u - w.origin[2]])

    # Trees along the far shore.
    for t in range(40):
        tu = int(rng.integers(-90, 90))
        tv = int(rng.integers(9, 44))
        top = top_at(tu, tv)
        if top < 63:
            continue
        base = top + 1
        th = int(rng.integers(5, 9))
        for y in range(base, base + th):
            put(tu, y, tv, "oak_log")
        for du in range(-3, 4):
            for dv in range(-3, 4):
                for dy in range(-2, 3):
                    d = du * du + dv * dv + (dy * 1.6) ** 2
                    if d < 9.5 + rng.random() * 3 and get(tu + du, base + th + dy - 1, tv + dv) == 0:
                        put(tu + du, base + th + dy - 1, tv + dv, "oak_leaves")
    # A plank cabin on the shore, lit by two lanterns.
    cu, cv = 30, 12
    cy = top_at(cu, cv) + 1
    for u in range(cu - 3, cu + 4):
        for v in range(cv - 2, cv + 3):
            for y in range(cy, cy + 4):
                wall = u in (cu - 3, cu + 3) or v in (cv - 2, cv + 2)
                put(u, y, v, "planks" if wall or y == cy + 3 else "air")
    put(cu - 4, cy, cv - 3, "lantern")
    put(cu + 4, cy, cv - 3, "lantern")
    # Two boats: plank hulls (slabs with a raised stern) floating on the water.
    for bu, bv in ((-14, -6), (-9, -8)):
        for u in range(bu, bu + 4):
            put(u, 63, bv, "slab")
        put(bu, 63, bv, "planks")
    return w
