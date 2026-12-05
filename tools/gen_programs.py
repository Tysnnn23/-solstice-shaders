#!/usr/bin/env python3
"""Generate the thin per-dimension program files (shaders/world*/...).

Each file only sets #version, the dimension/stage/variant macros, and includes the
shared implementation from shaders/lib/programs/. Edit the PROGRAMS table, then run:
    python3 tools/gen_programs.py
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "shaders"

WORLDS = {
    "world0": "WORLD_OVERWORLD",
    "world-1": "WORLD_NETHER",
    "world1": "WORLD_END",
}

# name -> (shared source, variant macros, stages, glsl version, worlds or None = all)
PROGRAMS = {
    # --- shadow (Overworld + End; Nether only voxelizes for the colored lights)
    # The terrain variants write the voxel volume with imageStore: 4.10 + the image
    # load/store extension keeps them compiling on GL 4.1 drivers (feature then off).
    "shadow":                 ("shadow.glsl", [], "vf", "410+img", None),
    "shadow_water":           ("shadow.glsl", ["PROG_SHADOW_WATER"], "vf", "410+img", None),
    "shadow_entities":        ("shadow.glsl", ["PROG_SHADOW_ENTITY", "PROG_SHADOW_ENTITIES"], "vf", "410+img", None),
    "shadow_block":           ("shadow.glsl", ["PROG_SHADOW_ENTITY"], "vf", "410", None),
    # Lightning bolt and dragon rays (Iris falls back to shadow_entities without it).
    "shadow_lightning":       ("shadow.glsl", ["PROG_SHADOW_ENTITY", "PROG_SHADOW_ENTITIES", "PROG_SHADOW_LIGHTNING"], "vf", "410+img", None),
    # --- colored light propagation (compute, after the shadow pass)
    "shadowcomp":             ("shadowcomp_flood.glsl", [], "c", "430", None),
    # --- sky LUT and per-frame constants
    "prepare":                ("prepare_sky.glsl", [], "vf", "410", None),
    # --- opaque g-buffers
    "gbuffers_terrain":       ("gbuffers_solid.glsl", ["PROG_TERRAIN"], "vf", "410", None),
    "gbuffers_block":         ("gbuffers_solid.glsl", ["PROG_BLOCK"], "vf", "410", None),
    "gbuffers_entities":      ("gbuffers_solid.glsl", ["PROG_ENTITIES"], "vf", "410", None),
    "gbuffers_hand":          ("gbuffers_solid.glsl", ["PROG_HAND"], "vf", "410", None),
    "gbuffers_basic":         ("gbuffers_solid.glsl", ["PROG_BASIC"], "vf", "410", None),
    # --- forward / translucent
    "gbuffers_water":         ("gbuffers_forward.glsl", ["PROG_TRANSLUCENT", "TERRAIN_VERTEX"], "vf", "410", None),
    "gbuffers_hand_water":    ("gbuffers_forward.glsl", ["PROG_ENTITY_FORWARD", "PROG_HAND_FORWARD"], "vf", "410", None),
    "gbuffers_entities_translucent": ("gbuffers_forward.glsl", ["PROG_ENTITY_FORWARD"], "vf", "410", None),
    "gbuffers_block_translucent":    ("gbuffers_forward.glsl", ["PROG_ENTITY_FORWARD"], "vf", "410", None),
    "gbuffers_textured":      ("gbuffers_forward.glsl", ["PROG_PARTICLES"], "vf", "410", None),
    "gbuffers_textured_lit":  ("gbuffers_forward.glsl", ["PROG_PARTICLES"], "vf", "410", None),
    "gbuffers_weather":       ("gbuffers_forward.glsl", ["PROG_WEATHER"], "vgf", "410", None),
    "gbuffers_spidereyes":    ("gbuffers_forward.glsl", ["PROG_EMISSIVE", "PROG_EYES"], "vf", "410", None),
    "gbuffers_beaconbeam":    ("gbuffers_forward.glsl", ["PROG_EMISSIVE"], "vf", "410", None),
    "gbuffers_lightning":     ("gbuffers_forward.glsl", ["PROG_LIGHTNING"], "vf", "410", None),
    "gbuffers_armor_glint":   ("gbuffers_forward.glsl", ["PROG_GLINT"], "vf", "410", None),
    "gbuffers_damagedblock":  ("gbuffers_forward.glsl", ["PROG_DAMAGE"], "vf", "410", None),
    "gbuffers_clouds":        ("gbuffers_forward.glsl", ["PROG_CLOUDS"], "vf", "410", None),
    "gbuffers_skybasic":      ("gbuffers_forward.glsl", ["PROG_SKY"], "vf", "410", None),
    "gbuffers_skytextured":   ("gbuffers_forward.glsl", ["PROG_SKY"], "vf", "410", None),
    # --- far terrain of Distant Horizons (only loaded by Iris when the mod is installed)
    "dh_terrain":             ("dh_terrain.glsl", [], "vf", "410", None),
    "dh_water":               ("dh_terrain.glsl", ["PROG_DH_WATER"], "vf", "410", None),
    "dh_generic":             ("dh_terrain.glsl", ["PROG_DH_GENERIC"], "vf", "410", None),
    # --- deferred
    "deferred":               ("deferred_ao.glsl", [], "vf", "410", None),
    "deferred1":              ("deferred_pt.glsl", [], "vf", "410", None),
    "deferred2":              ("deferred_lighting.glsl", [], "vf", "410", None),
    # --- composite
    "composite":              ("composite_vl.glsl", [], "vf", "410", None),
    "composite1":             ("composite_clouds.glsl", [], "vf", "410", ["world0"]),
    "composite2":             ("composite_main.glsl", [], "vf", "410", None),
    # Depth of field (DOF only): prefilter and gather at half resolution, then resolve.
    "composite3":             ("composite_dof.glsl", ["PROG_DOF_PREFILTER"], "vf", "410", None),
    "composite4":             ("composite_dof.glsl", ["PROG_DOF_GATHER"], "vf", "410", None),
    "composite5":             ("composite_dof.glsl", ["PROG_DOF_RESOLVE"], "vf", "410", None),
    "composite6":             ("composite_taa.glsl", [], "vf", "410", None),
    "composite7":             ("composite_motion.glsl", [], "vf", "410", None),
    "composite8":             ("composite_bloom.glsl", [], "vf", "410", None),
    # Bloom, second step: the coarse levels summed at 1/4 resolution.
    "composite9":             ("composite_bloom_combine.glsl", [], "vf", "410", None),
    # Local exposure (LOCAL_EXPOSURE): statistics at 1/8 resolution, then a separable blur
    # that ends with the guided-filter coefficients read by final (colortex13).
    "composite10":            ("composite_local_exposure.glsl", ["PROG_LE_DOWN"], "vf", "410", None),
    "composite11":            ("composite_local_exposure.glsl", ["PROG_LE_BLUR_H"], "vf", "410", None),
    "composite12":            ("composite_local_exposure.glsl", ["PROG_LE_BLUR_V"], "vf", "410", None),
    "final":                  ("final.glsl", [], "vf", "410", None),
}

STAGES = {"v": ("vsh", "VSH"), "f": ("fsh", "FSH"), "g": ("gsh", "GSH"), "c": ("csh", "CSH")}

HEADER = "// Generated by tools/gen_programs.py - edit the shared source in lib/programs/ instead.\n"


# --- Voxy (far terrain): one voxy.json and two fragment patches per dimension folder.
# Voxy appends a patch to its own fragment shader: no #version, no stage macro.
VOXY_PATCHES = {
    "voxy_opaque.glsl": [],
    "voxy_translucent.glsl": ["VOXY_TRANSLUCENT"],
}


def voxy_json():
    """voxy.json, read by Voxy next to the programs of a dimension. Plain JSON on purpose:
    no comment (Voxy escapes the quotes of any line holding two slashes) and no
    preprocessor line. The sub-pixel jitter repeats the table of lib/common/taa_jitter.glsl
    (Voxy applies it as pos.xy += offset * pos.w); taaJitter is the custom uniform of
    shaders.properties that follows the TAA option."""
    import json
    import re
    src = (ROOT / "lib/common/taa_jitter.glsl").read_text()
    table = re.search(r"vec2\[8\]\((.*?)\);", src, re.S)
    if not table:
        raise SystemExit("gen_programs: jitter table not found in lib/common/taa_jitter.glsl")
    seq = " ".join(table.group(1).split())
    taa = ("{ const vec2 seq[8] = vec2[8](" + seq + "); "
           "return seq[frameCounter & 7] * (2.0 * taaJitter) / vec2(viewWidth, viewHeight); }")
    data = {
        "version": 1,
        # Same g-buffer as the game's terrain: colortex1/2, plus colortex6 (forward color)
        # for the translucents, blended like gbuffers_water.
        "opaqueDrawBuffers": [1, 2],
        "translucentDrawBuffers": [6, 1, 2],
        "blending": {
            "0": "SRC_ALPHA ONE_MINUS_SRC_ALPHA ONE ONE_MINUS_SRC_ALPHA",
            "1": "off",
            "2": "off",
        },
        "uniforms": ["frameCounter", "viewWidth", "viewHeight", "taaJitter"],
        "taaOffset": taa,
        # The LODs keep their own depth buffers (vxDepthTexOpaque / vxDepthTexTrans, read
        # in lib/common/lod.glsl): the game's depth stays the game's.
        "excludeLodsFromVanillaDepth": True,
    }
    return json.dumps(data, indent=2) + "\n"


def write_voxy(expected):
    text_json = voxy_json()
    for world, world_macro in WORLDS.items():
        files = {"voxy.json": text_json}
        for name, variants in VOXY_PATCHES.items():
            lines = ["// Generated by tools/gen_programs.py - edit lib/voxy/surface.glsl instead.",
                     f"#define {world_macro}"]
            lines += [f"#define {v}" for v in variants]
            lines.append('#include "/lib/voxy/surface.glsl"')
            files[name] = "\n".join(lines) + "\n"
        for name, text in files.items():
            path = ROOT / world / name
            expected.add(path)
            if not path.exists() or path.read_text() != text:
                path.write_text(text)


def main():
    expected = set()
    for name, (src, variants, stages, version, worlds) in PROGRAMS.items():
        for world, world_macro in WORLDS.items():
            if worlds is not None and world not in worlds:
                continue
            for s in stages:
                ext, stage_macro = STAGES[s]
                path = ROOT / world / f"{name}.{ext}"
                expected.add(path)
                ver, _, ext = version.partition("+")
                lines = [f"#version {ver} compatibility"]
                if ext == "img":
                    lines.append("#extension GL_ARB_shader_image_load_store : enable")
                lines += [HEADER.rstrip(), f"#define {world_macro}", f"#define {stage_macro}"]
                lines += [f"#define {v}" for v in variants]
                lines.append(f'#include "/lib/programs/{src}"')
                text = "\n".join(lines) + "\n"
                path.parent.mkdir(parents=True, exist_ok=True)
                if not path.exists() or path.read_text() != text:
                    path.write_text(text)
    programs = len(expected)
    write_voxy(expected)
    # Remove stale generated files.
    for world in WORLDS:
        for f in (ROOT / world).glob("*.*sh"):
            if f not in expected and HEADER.strip() in f.read_text():
                f.unlink()
                print("removed", f.relative_to(ROOT))
    print(f"{programs} program files and {len(expected) - programs} Voxy files up to date")


if __name__ == "__main__":
    main()
