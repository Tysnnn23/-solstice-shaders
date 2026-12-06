#!/usr/bin/env python3
"""Build dist/SolsticeTestWorld-datapack.zip: a data pack that builds a shader
test world (Minecraft Java 26.2, data pack format 107.1).

Usage in game: create a Superflat world with cheats on, add the zip in the
"Data Packs" screen, then run /function solstice:construire and
/function solstice:menu.

Every station is placed at fixed coordinates on a raised platform
(x, z in [-96, 95], grass top at y = -51) so the lakes and the cave have
real depth even though a classic superflat world is only 3 blocks thick.
Commands only use vanilla syntax checked against the 26.2 jar
(gamerule ids, /time set <ticks>, /fillbiome, /place feature).
"""
import json
import math
import random
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "dist" / "SolsticeTestWorld-datapack.zip"
NS = "solstice"

AREA = (-96, 95)          # x and z range of the platform
GROUND = -51              # top grass layer
B = GROUND + 1            # first free block above ground
MAX_FILL = 200000         # gamerule max_block_modifications set by the build


class Fn:
    """One .mcfunction file."""

    def __init__(self, name):
        self.name = name
        self.lines = []

    def c(self, line):
        self.lines.append(line)

    def fill(self, x1, y1, z1, x2, y2, z2, block, mode=""):
        x1, x2 = sorted((x1, x2))
        y1, y2 = sorted((y1, y2))
        z1, z2 = sorted((z1, z2))
        vol = (x2 - x1 + 1) * (y2 - y1 + 1) * (z2 - z1 + 1)
        assert vol <= MAX_FILL, (self.name, vol)
        if vol == 1 and not mode:
            self.setb(x1, y1, z1, block)
            return
        self.c(f"fill {x1} {y1} {z1} {x2} {y2} {z2} {block}{(' ' + mode) if mode else ''}")

    def setb(self, x, y, z, block):
        self.c(f"setblock {x} {y} {z} {block}")

    def door(self, x, y, z, block, facing, open_=False, hinge="left"):
        o = "true" if open_ else "false"
        # Upper half first: placing the lower half then validates both.
        self.setb(x, y + 1, z, f"{block}[facing={facing},half=upper,hinge={hinge},open={o}]")
        self.setb(x, y, z, f"{block}[facing={facing},half=lower,hinge={hinge},open={o}]")

    def tall_plant(self, x, y, z, block):
        self.setb(x, y + 1, z, f"{block}[half=upper]")
        self.setb(x, y, z, f"{block}[half=lower]")


def yaw_pitch(frm, to):
    dx, dy, dz = (to[i] - frm[i] for i in range(3))
    yaw = math.degrees(math.atan2(-dx, dz))
    pitch = -math.degrees(math.atan2(dy, math.hypot(dx, dz)))
    return round(yaw, 1), round(pitch, 1)


def tellraw(parts):
    return "tellraw @s " + json.dumps(["", *parts], ensure_ascii=False)


def button(label, cmd, color="aqua", hover=None):
    p = {"text": f"[{label}]", "color": color,
         "click_event": {"action": "run_command", "command": cmd}}
    if hover:
        p["hover_event"] = {"action": "show_text", "value": hover}
    return p


# ---------------------------------------------------------------------------
# Stations
# ---------------------------------------------------------------------------
STATIONS = []   # (id, label, description, pos, look_at)


def station(sid, label, desc, pos, look):
    STATIONS.append((sid, label, desc, pos, look))


def build_terrain(f):
    lo, hi = AREA
    f.c(f"kill @e[type=!minecraft:player,x={lo},y=-64,z={lo},dx={hi - lo},dy=80,dz={hi - lo}]")
    for x0 in range(lo, hi + 1, 64):
        for z0 in range(lo, hi + 1, 64):
            x1, z1 = min(x0 + 63, hi), min(z0 + 63, hi)
            f.fill(x0, B, z0, x1, B + 29, z1, "air")
            f.fill(x0, -63, z0, x1, -55, z1, "stone")
            f.fill(x0, -54, z0, x1, -52, z1, "dirt")
            f.fill(x0, GROUND, z0, x1, GROUND, z1, "grass_block")
    # Spawn plaza (wet-surface and puddle test) with four street lanterns.
    f.fill(-9, GROUND, -9, 8, GROUND, 8, "stone_bricks")
    f.fill(-8, GROUND, -8, 7, GROUND, 7, "polished_andesite")
    for x, z in ((-8, -8), (7, -8), (-8, 7), (7, 7)):
        f.fill(x, B, z, x, B + 1, z, "oak_fence")
        f.setb(x, B + 2, z, "lantern[hanging=false]")
    station("spawn", "Place (spawn)", "Sol en pierre pour les flaques et la pluie.",
            (0.5, B, 0.5), (0.5, B + 1, -30))


# --- East: houses, Cornell boxes, coloured light tunnel ---------------------
def build_east(f):
    # Leak house: stone walls, closed door, lamps in the north-east corner.
    x1, x2, z1, z2 = 16, 26, -12, -2
    # A hollow fill also closes the floor and the roof of the box.
    f.fill(x1, GROUND, z1, x2, B + 5, z2, "stone_bricks", "hollow")
    f.fill(x1 + 1, GROUND, z1 + 1, x2 - 1, GROUND, z2 - 1, "oak_planks")
    # Spruce door: no openings, the light must stay inside.
    f.door(21, B, z2, "spruce_door", "south")
    f.setb(18, B + 2, z2, "glass")
    f.setb(25, B, -11, "glowstone")
    f.setb(25, B + 1, -11, "glowstone")
    f.setb(24, B, -11, "sea_lantern")
    f.setb(25, B, -10, "lantern[hanging=false]")
    station("maison_fuite", "Maison : dehors", "La nuit, les murs côté lampes doivent rester noirs.",
            (32.5, B, -19.5), (26, B + 1, -12))
    station("maison_fuite_dedans", "Maison : dedans", "Coin avec glowstone, lanterne de mer et lanterne.",
            (18.5, B, -3.5), (25, B + 1, -11))

    # Open house: plank walls, slab roof, open door, a row of stairs in a wall.
    x1, x2, z1, z2 = 16, 26, 4, 14
    f.fill(x1, GROUND, z1, x2, B + 5, z2, "oak_planks", "hollow")
    f.fill(x1, B + 5, z1, x2, B + 5, z2, "oak_slab[type=bottom]")
    f.fill(x1, B + 3, z1 + 1, x1, B + 3, z2 - 1, "oak_stairs[facing=east,half=top]")
    f.door(21, B, z2, "oak_door", "north", open_=True)
    f.setb(21, B, 9, "lantern[hanging=false]")
    f.setb(24, B, 6, "torch")
    station("maison_ouverte", "Maison ouverte", "Porte ouverte, toit en dalles, escaliers : la lumière sort par là.",
            (21.5, B, 21.5), (21, B + 1, 9))

    # Small house with a closed oak door (windows in the door) and an acacia
    # trapdoor in the roof: the lamp light must come out through their holes.
    x1, x2, z1, z2 = 0, 8, 16, 24
    f.fill(x1, GROUND, z1, x2, B + 4, z2, "stone_bricks", "hollow")
    f.fill(x1 + 1, GROUND, z1 + 1, x2 - 1, GROUND, z2 - 1, "oak_planks")
    f.door(4, B, z1, "oak_door", "north")
    f.setb(4, B + 4, 20, "acacia_trapdoor[facing=north,half=top,open=false]")
    f.setb(4, B, 21, "lantern[hanging=false]")
    f.setb(6, B, 22, "torch")
    station("porte_chene", "Porte en chêne (nuit)", "Fenêtres de la porte et trappe en acacia : la lumière doit passer par les trous.",
            (4.5, B, 9.5), (4, B + 1, 16))

    # Cornell box lit by a glowstone panel (path tracing, colour bleeding).
    x1, x2, z1, z2, top = 34, 42, -12, -4, B + 8
    f.fill(x1, GROUND, z1, x2, GROUND, z2, "white_concrete")
    f.fill(x2, B, z1, x2, top, z2, "white_concrete")
    f.fill(x1, B, z1, x2 - 1, top, z1, "red_concrete")
    f.fill(x1, B, z2, x2 - 1, top, z2, "lime_concrete")
    f.fill(x1, top, z1, x2, top, z2, "white_concrete")
    f.fill(37, top, -9, 39, top, -7, "glowstone")
    f.fill(36, B, -10, 37, B + 3, -9, "white_concrete")
    f.fill(39, B, -7, 40, B + 1, -6, "white_concrete")
    station("cornell", "Boîte de Cornell", "Path tracing : rouge et vert doivent déteindre sur le blanc. Mieux la nuit.",
            (28.5, B + 1, -7.5), (40, B + 2, -8))

    # Sun box: closed room lit only by a 2x2 hole in the ceiling (sun bounce).
    x1, x2, z1, z2 = 34, 42, 4, 12
    f.fill(x1, GROUND, z1, x2, top, z2, "white_concrete", "hollow")
    f.fill(x1 + 1, B, z1, x2 - 1, top - 1, z1, "red_concrete")
    f.fill(x1 + 1, B, z2, x2 - 1, top - 1, z2, "lime_concrete")
    f.fill(38, top, 7, 39, top, 8, "air")
    f.fill(x1, B, 8, x1, B + 1, 8, "air")
    f.fill(36, B, 5, 37, B + 2, 6, "white_concrete")
    station("boite_soleil", "Pièce éclairée par le soleil", "Seul un trou de 2x2 laisse entrer le soleil : tout le reste est du rebond.",
            (35.5, B, 11.5), (39, B, 6))

    # Coloured light tunnel.
    x1, x2, z1, z2 = 50, 86, -4, 4
    f.fill(x1, GROUND, z1, x2, B + 5, z2, "smooth_stone", "hollow")
    f.fill(x1 + 1, GROUND, z1 + 1, x2 - 1, GROUND, z2 - 1, "polished_andesite")
    f.fill(x1, B, -1, x1, B + 2, 1, "air")
    lights = [
        "torch", "soul_torch", "copper_torch", "lantern[hanging=false]",
        "soul_lantern[hanging=false]", "copper_lantern[hanging=false]", "glowstone", "sea_lantern",
        "shroomlight", "REDSTONE_LAMP", "end_rod[facing=up]", "magma_block",
        "crying_obsidian", "copper_bulb[lit=true]", "ochre_froglight", "verdant_froglight",
        "pearlescent_froglight", "campfire[lit=true]", "soul_campfire[lit=true]", "jack_o_lantern[facing=west]",
        "respawn_anchor[charges=4]", "LAVA",
    ]
    slots = [(x, z) for x in range(53, 84, 3) for z in (-3, 3)]
    assert len(slots) >= len(lights)
    for (x, z), block in zip(slots, lights):
        if block == "REDSTONE_LAMP":
            f.setb(x, B, z, "redstone_lamp[lit=true]")
            f.setb(x, GROUND, z, "redstone_block")
        elif block == "LAVA":
            f.setb(x, GROUND, z, "lava")
        else:
            f.setb(x, B, z, block)
    station("tunnel", "Tunnel des lumières", "22 sources : chacune garde sa vraie couleur, elles se mélangent sur les murs.",
            (51.5, B, 0.5), (86, B + 1, 0.5))

    # Glass cubes: a glowstone inside each, coloured light leaking through.
    for i, glass in enumerate(("red_stained_glass", "lime_stained_glass", "blue_stained_glass", "tinted_glass")):
        cx = 52 + 6 * i
        f.fill(cx, GROUND, 13, cx + 2, GROUND, 19, "smooth_stone")
        f.fill(cx, B, 15, cx + 2, B + 2, 17, glass, "hollow")
        f.setb(cx + 1, B + 1, 16, "glowstone")
    station("cubes_verre", "Cubes de verre", "Lumière colorée par le verre (la nuit). Le verre teinté doit la bloquer.",
            (61.5, B + 1, 26.5), (61, B, 16))


# --- West: stained-glass hall, glass walls, materials ------------------------
GLASS = ["red", "orange", "yellow", "lime", "green", "cyan", "light_blue", "blue",
         "purple", "magenta", "pink", "white", "brown", "CLEAR", "TINTED", "black"]


def glass_id(c):
    return {"CLEAR": "glass", "TINTED": "tinted_glass"}.get(c, f"{c}_stained_glass")


def build_west(f):
    x1, x2, z1, z2, roof = -42, -20, -10, 8, B + 7
    f.fill(x1, GROUND, z1, x2, roof, z2, "stone_bricks", "hollow")
    f.fill(x1 + 1, GROUND, z1 + 1, x2 - 1, GROUND, z2 - 1, "smooth_stone")
    k = 0
    for wx in (-38, -34, -30, -26):
        for wz in (-7, -3, 1, 5):
            f.fill(wx, roof, wz, wx + 1, roof, wz + 1, glass_id(GLASS[k]))
            k += 1
    for i, wx in enumerate(range(-38, -23, 2)):
        f.fill(wx, B + 2, z2, wx, B + 3, z2, glass_id(GLASS[i]))
    f.fill(x2, B, -1, x2, B + 1, -1, "air")
    station("vitraux", "Salle des vitraux", "Ombres et rayons colorés par 16 verres. Mettre de la brume (pluie, matin) pour voir les rayons.",
            (-22.5, B, -0.5), (-32, B + 3, -1))

    # Glass walls for reflections and refraction.
    z = 16
    f.fill(-42, GROUND, z - 2, -20, GROUND, z + 2, "smooth_stone")
    f.fill(-42, B, z, -36, B + 5, z, "glass")
    f.fill(-35, B, z, -31, B + 5, z, "light_blue_stained_glass")
    f.fill(-30, B, z, -27, B + 5, z, "tinted_glass")
    f.fill(-26, B, z, -21, B + 5, z, "glass_pane[east=true,west=true]")
    f.fill(-20, B, z, -20, B + 5, z, "glass_pane[west=true]")
    f.fill(-26, B, z - 4, -21, B + 1, z - 4, "red_concrete")
    station("murs_verre", "Murs de verre", "Reflets et réfraction : verre, verre bleu, verre teinté, vitres.",
            (-31.5, B, 22.5), (-31, B + 2, 16))

    mats = ["iron_block", "gold_block", "copper_block", "exposed_copper", "oxidized_copper",
            "diamond_block", "emerald_block", "netherite_block", "quartz_block", "polished_blackstone",
            "polished_deepslate", "obsidian", "ice", "packed_ice", "blue_ice",
            "prismarine", "amethyst_block", "white_glazed_terracotta", "mud_bricks", "moss_block"]
    f.fill(-91, GROUND, 22, -30, GROUND, 27, "smooth_stone")
    for i, m in enumerate(mats):
        cx = -90 + 3 * i
        if m == "white_glazed_terracotta":
            f.fill(cx, B, 24, cx + 1, B + 2, 25, f"{m}[facing=north]")
        else:
            f.fill(cx, B, 24, cx + 1, B + 2, 25, m)
    station("materiaux", "Matériaux", "Métal, glace, pierre polie... : brillance et relief générés.",
            (-60.5, B + 1, 31.5), (-60, B + 1, 24))


# --- North: biome lakes and sea ---------------------------------------------
LAKES = [  # centre x, biome, bottom block, shore block, label
    (-70, "plains", "sand", "sand", "plaine"),
    (-45, "swamp", "mud", "mud", "marais"),
    (-20, "mangrove_swamp", "mud", "mud", "mangrove"),
    (5, "warm_ocean", "sand", "sand", "ocean chaud"),
    (30, "lukewarm_ocean", "sand", "sand", "ocean tiede"),
    (55, "cold_ocean", "gravel", "gravel", "ocean froid"),
]


def runs(cells):
    """Merge {(x, z): value} into (x, z1, z2, value) runs along z."""
    out = []
    for x in sorted({c[0] for c in cells}):
        zs = sorted(z for (cx, z) in cells if cx == x)
        start = prev = zs[0]
        for z in zs[1:] + [None]:
            if z is not None and z == prev + 1 and cells[(x, z)] == cells[(x, start)]:
                prev = z
                continue
            out.append((x, start, prev, cells[(x, start)]))
            if z is not None:
                start = prev = z
    return out


def build_lakes(f):
    lz, rx, rz = -40, 10, 8
    for cx, biome, bottom, shore, label in LAKES:
        lake, ring = {}, {}
        for x in range(cx - rx - 2, cx + rx + 3):
            for z in range(lz - rz - 2, lz + rz + 3):
                # Irregular outline: a slow wobble on the radius.
                a = math.atan2(z - lz, x - cx)
                wob = 1.0 + 0.12 * math.sin(3 * a + cx) + 0.07 * math.sin(5 * a + 1.7 * cx)
                d = ((x - cx) / (rx * wob)) ** 2 + ((z - lz) / (rz * wob)) ** 2
                if d < 1.0:
                    lake[(x, z)] = 1 + int(round(4 * (1 - d) ** 0.8))
                elif d < 1.45:
                    ring[(x, z)] = 1
        for x, z1, z2, _ in runs(ring):
            f.fill(x, GROUND - 1, z1, x, GROUND, z2, shore)
        for x, z1, z2, depth in runs(lake):
            f.fill(x, GROUND - depth, z1, x, GROUND - depth, z2, bottom)
            f.fill(x, GROUND - depth + 1, z1, x, GROUND, z2, "water")
        f.c(f"fillbiome {cx - 12} -64 {lz - 10} {cx + 12} 0 {lz + 10} minecraft:{biome}")
        sid = "lac_" + label.split()[-1].replace("é", "e")
        station(sid, f"Lac : {label}", f"Couleur de l'eau du biome {biome}.",
                (cx + 0.5, B + 1, lz + rz + 6.5), (cx, GROUND, lz))

    # Sea: 80 x 30, gentle beach on the south side, 10 blocks deep.
    x1, x2, z1, z2 = -90, -10, -90, -60
    f.fill(x1 - 1, GROUND - 11, z1 - 1, x2 + 1, GROUND, z2 + 1, "sand")
    for z in range(z1, z2 + 1):
        depth = min(10, max(1, (-59 - z) // 2 + 1))
        f.fill(x1, GROUND - depth + 1, z, x2, GROUND, z, "water")
    f.c(f"fillbiome {x1 - 6} -64 {z1 - 6} {x2 + 6} 0 {z2 + 4} minecraft:ocean")
    # Pier towards the west, for sunsets over the water.
    f.fill(-25, GROUND, -78, -10, GROUND, -76, "oak_planks")
    for x in (-25, -18):
        for z in (-78, -76):
            f.setb(x, B, z, "oak_fence")
    f.setb(-25, B + 1, -78, "lantern[hanging=false]")
    station("mer", "Mer (ponton)", "Coucher de soleil sur l'eau, vagues, reflets. Regarder vers l'ouest.",
            (-23.5, B, -76.5), (-90, B, -77))
    station("plage", "Plage", "Bord de mer en pente douce : écume et bords de l'eau.",
            (-50.5, B + 1, -54.5), (-50, GROUND, -66))


# --- South: shadow lab, forest, cave -----------------------------------------
def build_lab(f, rng):
    f.fill(11, GROUND, 31, 23, GROUND, 41, "smooth_stone")
    for x in range(12, 21):
        e = "true" if x < 20 else "false"
        w = "true" if x > 12 else "false"
        f.setb(x, B, 32, f"oak_fence[east={e},west={w}]")
        f.setb(x, B, 35, f"iron_bars[east={e},west={w}]")
    f.fill(12, B, 40, 20, B + 3, 40, "stone_bricks")
    f.fill(25, B, 33, 25, B + 11, 33, "oak_log")
    for x, z in ((28, 32), (34, 32), (28, 38), (34, 38)):
        f.fill(x, B, z, x, B + 3, z, "oak_log")
    f.fill(28, B + 4, 32, 34, B + 4, 38, "oak_planks")
    f.setb(31, B + 3, 35, "lantern[hanging=true]")
    f.setb(24, B, 42, "white_concrete")
    f.setb(24, B + 4, 46, "white_concrete")
    flowers = ["poppy", "dandelion", "cornflower", "oxeye_daisy", "azure_bluet"]
    for x in range(12, 23):
        for z in range(46, 57):
            r = rng.random()
            if r < 0.45:
                f.setb(x, B, z, "short_grass")
            elif r < 0.55:
                f.tall_plant(x, B, z, "tall_grass")
            elif r < 0.65:
                f.setb(x, B, z, rng.choice(flowers))
            elif r < 0.70:
                f.setb(x, B, z, "fern")
    f.c(f"place feature minecraft:fancy_oak 17 {B} 62")
    station("labo_ombres", "Labo des ombres", "Barrières, barreaux, poteau, pergola, herbe : netteté et pénombre des ombres.",
            (24.5, B + 1, 27.5), (22, B, 38))


def build_forest(f, rng):
    x1, x2, z1, z2 = -60, -10, 30, 80
    for x in range(x1, x2 + 1):
        for z in range(z1, z2 + 1):
            r = rng.random()
            if r < 0.18:
                f.setb(x, B, z, "short_grass")
            elif r < 0.21:
                f.setb(x, B, z, "fern")
    trees = ["oak", "fancy_oak", "birch", "dark_oak", "spruce", "cherry", "jungle_tree_no_vine",
             "acacia", "pine", "fancy_oak", "oak", "birch_tall", "dark_oak", "fancy_oak", "spruce",
             "oak", "cherry", "fancy_oak", "mega_spruce", "birch", "oak", "fancy_oak", "dark_oak",
             "pale_oak", "oak"]
    k = 0
    for gx in range(x1 + 4, x2 - 3, 10):
        for gz in range(z1 + 4, z2 - 3, 10):
            x, z = gx + rng.randint(-2, 2), gz + rng.randint(-2, 2)
            f.c(f"place feature minecraft:{trees[k % len(trees)]} {x} {B} {z}")
            k += 1
    station("foret", "Forêt", "Rayons à travers les feuilles, ombre des feuillages, vent.",
            (-35.5, B, 25.5), (-35, B + 4, 50))


def build_cave(f, rng):
    x1, x2, z1, z2 = 51, 85, 31, 59
    y1, y2 = -62, -57
    f.fill(x1, y1, z1, x2, y2, z2, "air")
    for _ in range(14):  # rough ceiling
        x, z = rng.randint(x1, x2 - 3), rng.randint(z1, z2 - 3)
        f.fill(x, y2 - rng.randint(0, 1), z, x + rng.randint(1, 3), y2, z + rng.randint(1, 3), "stone")
    for _ in range(8):   # floor patches
        x, z = rng.randint(x1, x2 - 4), rng.randint(z1, z2 - 4)
        f.fill(x, y1 - 1, z, x + rng.randint(1, 4), y1 - 1, z + rng.randint(1, 4),
               rng.choice(["andesite", "gravel", "tuff", "cobblestone"]))
    f.fill(66, y1, 44, 67, y2, 45, "stone")
    f.fill(76, y1, 38, 76, y2, 38, "stone")
    for _ in range(18):  # ores in the walls
        ore = rng.choice(["iron_ore", "copper_ore", "gold_ore", "diamond_ore", "redstone_ore", "lapis_ore", "coal_ore"])
        side = rng.randint(0, 2)
        if side == 0:
            f.setb(x2 + 1, rng.randint(y1, y2), rng.randint(z1, z2), ore)
        elif side == 1:
            f.setb(rng.randint(x1, x2), rng.randint(y1, y2), z1 - 1, ore)
        else:
            f.setb(rng.randint(x1, x2), rng.randint(y1, y2), z2 + 1, ore)
    f.fill(60, y1 - 1, 52, 63, y1 - 1, 55, "lava")
    f.fill(72, y1 - 1, 34, 75, y1 - 1, 37, "water")
    f.setb(55, y1, 40, "lantern[hanging=false]")
    f.setb(80, y1, 40, "lantern[hanging=false]")
    f.setb(58, y1, 34, "torch")
    f.setb(70, y2 + 1, 46, "glowstone")
    f.setb(82, y1, 56, "amethyst_cluster[facing=up]")
    f.setb(83, y1, 57, "amethyst_cluster[facing=up]")
    # Skylight shaft.
    f.fill(78, y2 + 1, 52, 80, GROUND, 54, "air")
    # Stair tunnel from the surface (x = 39) down to the cave floor.
    for i in range(12):
        x, sy = 39 + i, -52 - i
        f.fill(x, sy + 1, 44, x, sy + 4, 46, "air")
        f.fill(x, sy, 44, x, sy, 46, "stone_brick_stairs[facing=west]")
    station("grotte", "Grotte", "Sous terre : lave, eau, lanternes, torche. Path tracing et lumière des blocs.",
            (53.5, y1, 45.5), (70, y1 + 1, 45))
    station("grotte_puits", "Grotte : puits de lumière", "Le soleil entre par un trou : rebond de la lumière dans la grotte.",
            (68.5, y1, 48.5), (79, y1, 53))
    station("grotte_entree", "Grotte : entrée", "Escalier vers la grotte.", (36.5, B, 45.5), (45, B - 4, 45))


# ---------------------------------------------------------------------------
TIMES = [("aube", "Aube", 23300), ("lever", "Lever", 0), ("matin", "Matin", 1500),
         ("midi", "Midi", 6000), ("apres_midi", "Après-midi", 9000),
         ("heure_doree", "Heure dorée", 11500), ("coucher", "Coucher", 12300),
         ("crepuscule", "Crépuscule", 13000), ("nuit", "Nuit", 15000), ("minuit", "Minuit", 18000)]
WEATHER = [("clair", "Beau temps", "clear"), ("pluie", "Pluie", "rain"), ("orage", "Orage", "thunder")]


# --- South-east: daylit room and reflection gallery (1.11.0) -----------------
def build_rooms(f):
    # Daylit living room: windows in the east and west walls, closed door, no lamp.
    # Morning sun comes through the east windows, evening sun through the west ones:
    # everything else in the room is bounce light and sky through the glass.
    x1, x2, z1, z2, roof = 4, 16, 66, 76, B + 5
    f.fill(x1, GROUND, z1, x2, roof, z2, "white_concrete", "hollow")
    f.fill(x1 + 1, GROUND, z1 + 1, x2 - 1, GROUND, z2 - 1, "oak_planks")
    f.fill(x1, roof, z1, x2, roof, z2, "spruce_planks")
    f.fill(x2, B + 1, 69, x2, B + 2, 73, "glass")
    f.fill(x1, B + 1, 69, x1, B + 2, 70, "glass_pane[north=true,south=true]")
    f.fill(x1, B + 1, 72, x1, B + 2, 73, "glass_pane[north=true,south=true]")
    f.door(10, B, z2, "spruce_door", "north")
    f.fill(6, B, 67, 7, B, 68, "red_wool")
    f.setb(13, B, 67, "bookshelf")
    f.setb(13, B + 1, 67, "bookshelf")
    station("salon_matin", "Salon (matin)", "Soleil du matin par les vitres est : tache de soleil, rebond, rayons dans la poussière. Mettre le matin.",
            (14.5, B, 74.5), (5, B, 69))
    station("salon_soir", "Salon (soir)", "Soleil du soir par les vitres ouest : la pièce doit rester chaude et lisible. Mettre le soir.",
            (6.5, B, 74.5), (16, B, 69))

    # Reflection gallery: polished floor, metal blocks against the east wall, a wide
    # window in the west wall. The floor must not mirror a blue sky under the roof.
    x1, x2, z1, z2, roof = 24, 38, 66, 76, B + 5
    f.fill(x1, GROUND, z1, x2, roof, z2, "stone_bricks", "hollow")
    f.fill(x1 + 1, GROUND, z1 + 1, x2 - 1, GROUND, z2 - 1, "polished_andesite")
    f.fill(x1, B + 1, 68, x1, B + 3, 74, "glass")
    for i, m in enumerate(("iron_block", "gold_block", "copper_block", "netherite_block", "diamond_block")):
        f.fill(x2 - 1, B, 67 + 2 * i, x2 - 1, B + 1, 67 + 2 * i, m)
    f.setb(31, B, 71, "polished_diorite")
    station("galerie", "Galerie des reflets", "Sol poli et métaux sous un toit : reflets sombres et réalistes, pas de ciel bleu au sol. Midi puis soir.",
            (26.5, B + 1, 71.5), (37, B, 71))


def generate():
    rng = random.Random(26_2)
    files = {}

    def fn(name):
        files[name] = Fn(name)
        return files[name]

    stages = [("terrain", build_terrain), ("est", build_east), ("ouest", build_west),
              ("lacs", build_lakes), ("labo", lambda f: build_lab(f, rng)),
              ("foret", lambda f: build_forest(f, rng)), ("grotte", lambda f: build_cave(f, rng)),
              ("pieces", build_rooms)]

    start = fn("construire")
    start.c(f"tellraw @a {json.dumps({'text': 'Solstice : construction du monde de test (environ 20 s)...', 'color': 'gold'}, ensure_ascii=False)}")
    start.c("function solstice:regles")
    lo, hi = AREA
    start.c(f"forceload add {lo} {lo} {hi} {hi}")
    start.c("effect give @a minecraft:slow_falling 40 0 true")
    start.c(f"tp @a 0.5 {B + 25} 0.5")
    delay = 60
    for name, builder in stages:
        f = fn(f"construire/{name}")
        builder(f)
        start.c(f"schedule function solstice:construire/{name} {delay}t append")
        delay += 20
    end = fn("construire/fin")
    end.c(f"setworldspawn 0 {B} 0")
    end.c(f"tp @a 0.5 {B} 0.5 180 0")
    end.c(f"forceload remove {lo} {lo} {hi} {hi}")
    end.c("weather clear")
    end.c("tellraw @a " + json.dumps({"text": "Solstice : monde prêt. Tape /function solstice:menu", "color": "green"}, ensure_ascii=False))
    end.c("execute as @a run function solstice:menu")
    start.c(f"schedule function solstice:construire/fin {delay}t append")

    rules = fn("regles")
    rules.c(f"gamerule max_block_modifications {MAX_FILL}")
    rules.c("gamerule spawn_monsters false")
    rules.c("gamerule spawn_phantoms false")
    rules.c("gamerule spawn_patrols false")
    rules.c("gamerule spawn_wandering_traders false")

    for sid, label, desc, pos, look in STATIONS:
        yaw, pitch = yaw_pitch(pos, look)
        f = fn(f"aller/{sid}")
        f.c(f"tp @s {pos[0]} {pos[1]} {pos[2]} {yaw} {pitch}")
        f.c(tellraw([{"text": label + " : ", "color": "gold"}, {"text": desc, "color": "gray"}]))

    for sid, label, ticks in TIMES:
        fn(f"heure/{sid}").c(f"time set {ticks}")
    fn("heure/figer").c("gamerule advance_time false")
    fn("heure/reprendre").c("gamerule advance_time true")
    for sid, label, w in WEATHER:
        f = fn(f"meteo/{sid}")
        f.c(f"weather {w}")
    fn("meteo/figer").c("gamerule advance_weather false")
    fn("meteo/reprendre").c("gamerule advance_weather true")

    menu = fn("menu")
    menu.c(tellraw([{"text": "— Solstice : monde de test —", "color": "gold", "bold": True}]))
    row = []
    for i, (sid, label, desc, pos, look) in enumerate(STATIONS):
        row += [button(label, f"/function solstice:aller/{sid}", hover=desc), {"text": " "}]
        if len(row) >= 8 or i == len(STATIONS) - 1:
            menu.c(tellraw(row))
            row = []
    menu.c(tellraw([{"text": "Heure : ", "color": "yellow"}] +
                   [x for sid, label, _ in TIMES for x in (button(label, f"/function solstice:heure/{sid}", "white"), {"text": " "})] +
                   [button("Figer", "/function solstice:heure/figer", "red"), {"text": " "},
                    button("Reprendre", "/function solstice:heure/reprendre", "green")]))
    menu.c(tellraw([{"text": "Météo : ", "color": "yellow"}] +
                   [x for sid, label, _ in WEATHER for x in (button(label, f"/function solstice:meteo/{sid}", "white"), {"text": " "})] +
                   [button("Figer", "/function solstice:meteo/figer", "red"), {"text": " "},
                    button("Reprendre", "/function solstice:meteo/reprendre", "green")]))

    load = fn("charge")
    load.c("tellraw @a " + json.dumps(["", {"text": "Solstice (monde de test) chargé. ", "color": "gold"},
                                         button("Construire", "/function solstice:construire", "green",
                                                "Construit les zones de test autour de 0 0 (monde plat conseillé)"),
                                         {"text": " "}, button("Menu", "/function solstice:menu")], ensure_ascii=False))
    load.c("execute as @a run function solstice:menu")
    return files


def write(files):
    OUT.parent.mkdir(exist_ok=True)
    mcmeta = {"pack": {"description": "Solstice : monde de test pour le shader (26.2)",
                       "min_format": [107, 1], "max_format": 107}}
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("pack.mcmeta", json.dumps(mcmeta, ensure_ascii=False, indent=2))
        z.writestr("data/minecraft/tags/function/load.json", json.dumps({"values": [f"{NS}:charge"]}))
        for name, f in sorted(files.items()):
            z.writestr(f"data/{NS}/function/{name}.mcfunction", "\n".join(f.lines) + "\n")
    n = sum(len(f.lines) for f in files.values())
    print(f"OK: {OUT.relative_to(ROOT)} ({len(files)} functions, {n} commands, {len(STATIONS)} stations)")


if __name__ == "__main__":
    write(generate())
