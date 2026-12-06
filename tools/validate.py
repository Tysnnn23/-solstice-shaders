#!/usr/bin/env python3
"""Solstice validator.

Checks, for every dimension folder and every profile (+ the defaults):
  * #include resolution (missing files, include cycles)
  * GLSL compilation of every .vsh/.fsh/.gsh/.csh with glslangValidator
  * every option of lib/settings.glsl is in exactly one menu screen of shaders.properties
    (the QUICK shortcuts aside), every screen is reachable and linked once
  * en_US.lang and fr_FR.lang have the same keys: a name and a comment for every option
    and screen, value names for enumerated options, short labels, no stale key; the
    other French locales are copies of fr_FR.lang (tools/sync_lang.py)
  * profiles only reference existing options and allowed values
  * every colortex referenced by a shader is documented in lib/common/buffers.glsl
Optional: --gl also compiles AND links each program on a real OpenGL driver
(headless Mesa via xvfb-run), which catches vertex/fragment interface mismatches.

Exit code != 0 on any error. Usage: python3 tools/validate.py [--gl] [--quick]
"""
import argparse
import concurrent.futures as cf
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHADERS = ROOT / "shaders"
WORLDS = ["world0", "world-1", "world1"]
STAGE_EXT = {".vsh": "vert", ".fsh": "frag", ".gsh": "geom", ".csh": "comp"}

# Macros the loader (Iris) provides. Values are representative.
IRIS_MACROS = {
    "MC_VERSION": "260200", "MC_GL_VERSION": "460", "MC_GLSL_VERSION": "460",
    "IS_IRIS": "", "IRIS_VERSION": "11100", "MC_OS_LINUX": "", "MC_GL_VENDOR_NVIDIA": "",
    "MC_GL_RENDERER_GEFORCE": "", "MC_NORMAL_MAP": "", "MC_SPECULAR_MAP": "",
    "MC_RENDER_QUALITY": "1.0", "MC_SHADOW_QUALITY": "1.0", "MC_HAND_DEPTH": "0.125",
    "MC_TEXTURE_FORMAT_LAB_PBR": "", "MC_TEXTURE_FORMAT_LAB_PBR_1_3": "",
    "IRIS_FEATURE_CUSTOM_IMAGES": "", "IRIS_FEATURE_COMPUTE_SHADERS": "", "IRIS_FEATURE_SSBO": "",
    "IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS": "", "IRIS_FEATURE_PER_BUFFER_BLENDING": "",
}
# Block families Distant Horizons tells apart (always defined by Iris).
for _i, _n in enumerate(["UNKNOWN", "LEAVES", "STONE", "WOOD", "METAL", "DIRT", "LAVA", "DEEPSLATE", "SNOW", "SAND",
                         "TERRACOTTA", "NETHER_STONE", "WATER", "GRASS", "AIR", "ILLUMINATED"]):
    IRIS_MACROS["DH_BLOCK_" + _n] = str(_i)
# What Iris injects in the dh_* programs (DHTerrainTransformer): stand-ins so that they
# compile outside the game. The bench feeds the block family through mc_Entity.
DH_PREAMBLE = {
    ".vsh": ["in vec4 mc_Entity;", "#define dhMaterialId int(mc_Entity.x + 0.5)"],
    ".fsh": ["bool dh_hasTexture() { return false; }", "vec4 dh_sampleTexture() { return vec4(1.0); }"],
}
RENDER_STAGES = ["NONE", "SKY", "SUNSET", "CUSTOM_SKY", "SUN", "MOON", "STARS", "VOID", "TERRAIN_SOLID",
                 "TERRAIN_CUTOUT_MIPPED", "TERRAIN_CUTOUT", "ENTITIES", "BLOCK_ENTITIES", "DESTROY", "OUTLINE",
                 "DEBUG", "HAND_SOLID", "TERRAIN_TRANSLUCENT", "TRIPWIRE", "PARTICLES", "CLOUDS", "RAIN_SNOW",
                 "WORLD_BORDER", "HAND_TRANSLUCENT"]
for i, s in enumerate(RENDER_STAGES):
    IRIS_MACROS["MC_RENDER_STAGE_" + s] = str(i)

errors = []


def err(msg):
    errors.append(msg)


# --------------------------------------------------------------------------- options
OPT_DEFINE = re.compile(r"^\s*(//)?\s*#define\s+([A-Za-z_][A-Za-z0-9_]*)\s*(\S+)?\s*(//.*)?$")
OPT_CONST = re.compile(r"^\s*const\s+(int|float|bool)\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([^;]+);\s*(//.*)?$")
INTERNAL_DEFINES = {"SOLSTICE_SETTINGS", "SOLSTICE_VERSION"}


def parse_settings():
    """Return dict name -> {kind: bool|value|const, default, values}"""
    opts = {}
    text = (SHADERS / "lib/settings.glsl").read_text()
    for line in text.splitlines():
        m = OPT_CONST.match(line)
        if m:
            name, default, comment = m.group(2), m.group(3).strip(), m.group(4) or ""
            vals = re.findall(r"\[([^\]]*)\]", comment)
            opts[name] = {"kind": "const", "default": default, "values": vals[0].split() if vals else []}
            continue
        m = OPT_DEFINE.match(line)
        if not m:
            continue
        commented, name, value, comment = m.group(1), m.group(2), m.group(3), m.group(4) or ""
        if name in INTERNAL_DEFINES or name.startswith("SOLSTICE_"):
            continue
        if value is None or value.startswith("//"):
            opts[name] = {"kind": "bool", "default": commented is None, "values": []}
        else:
            vals = re.findall(r"\[([^\]]*)\]", comment)
            opts[name] = {"kind": "value", "default": value, "values": vals[0].split() if vals else []}
            if commented:
                err(f"settings.glsl: valued option {name} must not be commented out")
    return opts


def eval_pp_expr(expr, values):
    """Evaluate a C-preprocessor style condition against option values (dict name -> str/True)."""
    # "defined X" or "defined(X)": a closing parenthesis belongs to the operand only when
    # it opened one ("!(defined A && defined B)" keeps its own).
    e = re.sub(r"defined\s*(?:\(\s*([A-Za-z_]\w*)\s*\)|([A-Za-z_]\w*))",
               lambda m: " 1 " if (m.group(1) or m.group(2)) in values else " 0 ", expr)

    def ident(m):
        name = m.group(0)
        if name in ("and", "or", "not"):
            return name
        v = values.get(name)
        if v is None or v is False:
            return "0"
        if v is True:
            return "1"
        return str(v)
    e = e.replace("&&", " and ").replace("||", " or ")
    e = re.sub(r"!(?!=)", " not ", e)
    e = re.sub(r"[A-Za-z_]\w*", ident, e)
    try:
        return bool(eval(e, {"__builtins__": {}}))
    except Exception:
        err(f"shaders.properties: cannot evaluate '#if {expr}'")
        return False


def preprocess_properties(text, values):
    """Apply #if/#ifdef/#ifndef/#elif/#else/#endif of shaders.properties for given option values."""
    out, stack = [], []  # stack of (active, branch_taken)
    for line in text.splitlines():
        st = line.strip()
        parent = all(a for a, _ in stack)
        if st.startswith(("#ifdef ", "#ifndef ", "#if ")):
            kw, _, rest = st.partition(" ")
            rest = rest.strip()
            if kw == "#ifdef":
                c = rest in values and values[rest] is not False
            elif kw == "#ifndef":
                c = not (rest in values and values[rest] is not False)
            else:
                c = eval_pp_expr(rest, values)
            stack.append((c, c))
            continue
        if st.startswith("#elif "):
            a, taken = stack[-1]
            c = (not taken) and eval_pp_expr(st[6:], values)
            stack[-1] = (c, taken or c)
            continue
        if st.startswith("#else"):
            a, taken = stack[-1]
            stack[-1] = (not taken, True)
            continue
        if st.startswith("#endif"):
            stack.pop()
            continue
        if parent:
            out.append(line)
    if stack:
        err("shaders.properties: unterminated #if")
    return "\n".join(out)


def read_properties(path):
    """Very small .properties reader with line continuations; keeps #ifdef lines out."""
    props = {}
    if not path.exists():
        return props
    lines = path.read_text(encoding="utf-8").splitlines()
    buf = ""
    for raw in lines:
        line = raw.rstrip()
        if not buf and (line.strip().startswith("#") or not line.strip()):
            continue
        if line.endswith("\\"):
            buf += line[:-1] + " "
            continue
        buf += line
        if "=" in buf:
            k, v = buf.split("=", 1)
            props[k.strip()] = " ".join(v.split())
        buf = ""
    return props


def check_properties_keys():
    """Java .properties ends a key at the first blank, '=' or ':'. A line such as
    `uniform.float name = ...` is read as key `uniform.float`, and Iris then ignores it
    without failing: the custom uniform stays at 0 in game."""
    path = SHADERS / "shaders.properties"
    continued = False
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        was_continued, continued = continued, raw.rstrip().endswith("\\")
        if was_continued or not line or line[0] in "#!":
            continue
        m = re.match(r"([^\s=:]+)\s+([^\s=:])", line)
        if m:
            err(f"shaders.properties:{n}: the key stops at the blank after '{m.group(1)}' "
                f"(write it without spaces, e.g. uniform.<type>.<name> = ...)")
        m = re.match(r"(uniform|variable)\.(.*?)\s*=", line)
        if m and not re.fullmatch(r"(bool|float|int|vec2|vec3|vec4)\.[A-Za-z_]\w*", m.group(2)):
            err(f"shaders.properties:{n}: custom uniforms are {m.group(1)}.<type>.<name> = <expression>")


# Screen of shortcuts: it repeats options of the tree, every other screen holds each
# option exactly once.
QUICK_SCREEN = "QUICK"
# Labels longer than this are cut in the Iris menu (two columns, ~25 characters).
MAX_LABEL = 25
# Options listing looks rather than amounts: each value needs a name (value.X.N).
ENUM_SUFFIXES = ("_STYLE", "_MODE", "_TYPE", "_QUALITY", "_FILTER", "_LOOK", "_DETAIL", "_PROBES",
                 "_RANGE", "_SCATTER")
ENUM_NAMES = {"TONEMAP", "AURORA"}
LANGS = ["en_US.lang", "fr_FR.lang"]


def check_menu(opts, props):
    """Screen tree: every option exactly once outside QUICK, every screen linked exactly
    once from the main screen down, no link to a missing screen."""
    screens = {k[len("screen."):]: v.split() for k, v in props.items()
               if k.startswith("screen.") and not k.endswith(".columns")}
    main = props.get("screen", "").split()
    if not main:
        err("shaders.properties: no main screen")
    count, links = {}, {}
    for sid, toks in [("<main>", main)] + list(screens.items()):
        for tok in toks:
            if tok.startswith("["):
                target = tok[1:-1]
                links[target] = links.get(target, 0) + 1
                if target not in screens:
                    err(f"shaders.properties: screen {sid} links to undefined screen [{target}]")
            elif tok.startswith("<") or tok == "*":
                continue
            elif tok not in opts:
                err(f"shaders.properties: screen {sid} references unknown option {tok}")
            elif sid != QUICK_SCREEN:
                count[tok] = count.get(tok, 0) + 1
    for name in opts:
        n = count.get(name, 0)
        if n == 0:
            err(f"shaders.properties: option {name} is not in any screen")
        elif n > 1:
            err(f"shaders.properties: option {name} is in {n} screens (one only, QUICK aside)")
    for sid in screens:
        if links.get(sid, 0) != 1:
            err(f"shaders.properties: screen {sid} is linked {links.get(sid, 0)} times (exactly once expected)")
    # Reachable from the main screen (catches screens that only link each other).
    seen, todo = set(), [t[1:-1] for t in main if t.startswith("[")]
    while todo:
        sid = todo.pop()
        if sid in seen or sid not in screens:
            continue
        seen.add(sid)
        todo += [t[1:-1] for t in screens[sid] if t.startswith("[")]
    for sid in screens:
        if sid not in seen:
            err(f"shaders.properties: screen {sid} cannot be reached from the main screen")
    return screens


def check_lang(opts, props, screens):
    """Both lang files: same keys, a name and a comment for every option and screen,
    names for the values of enumerated options, no stale key, short labels; French
    locale copies in sync (tools/sync_lang.py)."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import sync_lang
    profiles = [k[len("profile."):] for k in props if k.startswith("profile.")]
    expected = {"profile", "profile.comment"} | {f"profile.{p}" for p in profiles}
    for sid in screens:
        expected |= {f"screen.{sid}", f"screen.{sid}.comment"}
    for name in opts:
        expected |= {f"option.{name}", f"option.{name}.comment"}
    maps = {}
    for lang in LANGS:
        lp = read_properties(SHADERS / "lang" / lang)
        if not lp:
            err(f"missing lang file {lang}")
            continue
        maps[lang] = lp
        for k in sorted(expected - set(lp)):
            err(f"lang/{lang}: missing {k}")
        named = {}
        for k, text in lp.items():
            if "%" in text.replace("%%", ""):
                err(f"lang/{lang}: {k}: a lone '%' breaks Minecraft's text formatting, write %%")
            if k.startswith("value."):
                name, _, val = k[len("value."):].rpartition(".")
                if name not in opts:
                    err(f"lang/{lang}: {k} names a value of unknown option {name}")
                elif val not in opts[name]["values"]:
                    err(f"lang/{lang}: {k}: {val} is not a value of {name} {opts[name]['values']}")
                else:
                    named.setdefault(name, set()).add(val)
                continue
            if k not in expected:
                err(f"lang/{lang}: stale key {k} (no such option, screen or profile)")
                continue
            if k.startswith(("option.", "screen.")) and not k.endswith(".comment"):
                label = re.sub("§.", "", text)
                if len(label) > MAX_LABEL:
                    err(f"lang/{lang}: {k}: '{label}' is {len(label)} characters, the menu cuts it after {MAX_LABEL}")
        for name, o in opts.items():
            enum = name in ENUM_NAMES or name.endswith(ENUM_SUFFIXES)
            if (enum or name in named) and o["values"]:
                for val in o["values"]:
                    if val not in named.get(name, set()):
                        err(f"lang/{lang}: missing value.{name}.{val}")
    if len(maps) == 2:
        en, fr = (set(maps[l]) for l in LANGS)
        for k in sorted(en - fr):
            err(f"lang/fr_FR.lang: missing {k} (present in en_US.lang)")
        for k in sorted(fr - en):
            err(f"lang/en_US.lang: missing {k} (present in fr_FR.lang)")
    for n in sync_lang.out_of_sync():
        err(f"lang/{n} is missing or differs from fr_FR.lang: run python3 tools/sync_lang.py")


def check_menu_and_lang(opts):
    props = read_properties(SHADERS / "shaders.properties")
    screens = check_menu(opts, props)
    for tok in props.get("sliders", "").split():
        if tok not in opts:
            err(f"shaders.properties: slider references unknown option {tok}")
    # profiles
    for k, v in props.items():
        if not k.startswith("profile."):
            continue
        for tok in v.split():
            if tok.startswith("profile."):
                continue
            name, _, val = tok.lstrip("!").partition("=")
            if name not in opts:
                err(f"{k}: unknown option {name}")
                continue
            o = opts[name]
            if val:
                if o["kind"] == "bool":
                    err(f"{k}: boolean option {name} given a value")
                elif o["values"] and val not in o["values"]:
                    err(f"{k}: value {val} not allowed for {name} {o['values']}")
            elif o["kind"] != "bool":
                err(f"{k}: valued option {name} used as a boolean")
    check_lang(opts, props, screens)
    return props


def profile_overrides(props):
    """profile name -> dict option -> value/True/False (resolving profile.X inheritance)."""
    raw = {k[len("profile."):]: v.split() for k, v in props.items() if k.startswith("profile.")}

    def resolve(name, seen=()):
        out = {}
        for tok in raw.get(name, []):
            if tok.startswith("profile."):
                sub = tok[len("profile."):]
                if sub in seen:
                    err(f"profile cycle at {name}")
                    continue
                out.update(resolve(sub, seen + (name,)))
                continue
            if tok.startswith("!"):
                out[tok[1:]] = False
            elif "=" in tok:
                n, v = tok.split("=", 1)
                out[n] = v
            else:
                out[tok] = True
        return out
    return {name: resolve(name) for name in raw}


def apply_profile(settings_text, overrides, opts):
    lines = settings_text.splitlines()
    out = []
    for line in lines:
        m = OPT_DEFINE.match(line)
        c = OPT_CONST.match(line)
        if c and c.group(2) in overrides:
            name = c.group(2)
            line = f"const {c.group(1)} {name} = {overrides[name]};"
        elif m and m.group(2) in overrides:
            name = m.group(2)
            v = overrides[name]
            if opts[name]["kind"] == "bool":
                line = f"#define {name}" if v is True else f"//#define {name}"
            else:
                line = f"#define {name} {v}"
        out.append(line)
    return "\n".join(out) + "\n"


# --------------------------------------------------------------------------- includes
INCLUDE = re.compile(r'^\s*#include\s+"([^"]+)"', re.M)


def expand(path, settings_text, stack=()):
    rel = "/" + str(path.relative_to(SHADERS))
    if rel in stack:
        raise RuntimeError("include cycle: " + " -> ".join(stack + (rel,)))
    if not path.exists():
        raise RuntimeError(f"missing include {rel} (from {stack[-1] if stack else '?'})")
    text = settings_text if rel == "/lib/settings.glsl" and settings_text is not None else path.read_text()
    out = []
    for i, line in enumerate(text.splitlines(), 1):
        m = INCLUDE.match(line)
        if m:
            inc = m.group(1)
            target = (SHADERS / inc.lstrip("/")) if inc.startswith("/") else (path.parent / inc)
            out.append(f"// >>> {inc}")
            out.append(expand(target.resolve(), settings_text, stack + (rel,)))
            out.append(f"// <<< {inc}")
        else:
            out.append(line)
    return "\n".join(out)


def build_source(path, settings_text, extra_macros):
    src = expand(path, settings_text)
    lines = src.splitlines()
    if not lines or not lines[0].startswith("#version"):
        raise RuntimeError(f"{path.relative_to(SHADERS)}: first line must be #version")
    defs = [f"#define {k} {v}".rstrip() for k, v in extra_macros.items()]
    if path.stem.startswith("dh_"):
        defs += DH_PREAMBLE.get(path.suffix, [])
    return "\n".join([lines[0]] + defs + lines[1:]) + "\n"


def glslang(source, stage, label, tmpdir):
    fd, tmp = tempfile.mkstemp(suffix="." + stage, dir=tmpdir)
    with os.fdopen(fd, "w") as f:
        f.write(source)
    r = subprocess.run(["glslangValidator", tmp], capture_output=True, text=True)
    os.unlink(tmp)
    if r.returncode != 0:
        src_lines = source.splitlines()
        msgs = []
        for l in r.stdout.splitlines():
            if "ERROR" not in l:
                continue
            m = re.search(r":(\d+): (.*)", l)
            if m:
                n = int(m.group(1))
                ctx = src_lines[n - 1].strip() if 0 < n <= len(src_lines) else ""
                msgs.append(f"{m.group(2)}  | {ctx[:120]}")
            else:
                msgs.append(l.strip())
        return f"{label}: " + " ;; ".join(msgs[:5])
    return None


# --------------------------------------------------------------------------- Voxy
# What Voxy puts around a patch (its quads.frag, GLSL 4.60 core): the parameters of a
# fragment, the uniform block built from the list of voxy.json, and its own main().
VOXY_STRUCT = """struct VoxyFragmentParameters {
    vec4 sampledColour;
    vec2 tile;
    vec2 uv;
    uint face;
    uint modelId;
    vec2 lightMap;
    vec4 tinting;
    uint customId;
};
void voxy_emitFragment(VoxyFragmentParameters parameters);
"""
VOXY_MAIN = ("void main() { voxy_emitFragment(VoxyFragmentParameters(vec4(1.0), vec2(0.0), vec2(0.0), "
             "1u, 0u, vec2(0.5), vec4(1.0), 0u)); }\n")
VOXY_FILES = ["voxy_opaque.glsl", "voxy_translucent.glsl"]


def voxy_uniform_block(names, world):
    """Declaration of the uniform block Voxy generates. A name must be a uniform of
    Iris the pack already uses (lib/common/uniforms.glsl) or a custom uniform."""
    known = dict((n, t) for t, n in re.findall(r"^uniform\s+(\w+)\s+(\w+)\s*;",
                                               (SHADERS / "lib/common/uniforms.glsl").read_text(), re.M))
    props = (SHADERS / "shaders.properties").read_text()
    known.update((n, t) for t, n in re.findall(r"^uniform\.(\w+)\.(\w+)\s*=", props, re.M))
    decl = []
    for n in names:
        if n not in known:
            err(f"{world}/voxy.json: uniform '{n}' is neither in lib/common/uniforms.glsl nor a custom uniform")
            continue
        if known[n] == "bool":
            err(f"{world}/voxy.json: uniform '{n}' is a bool (not safe in Voxy's uniform block)")
        decl.append(f"    {known[n]} {n};")
    if not decl:
        return ""
    return "layout(binding = 7, std140) uniform ShaderUniformBindings {\n" + "\n".join(decl) + "\n};\n"


def voxy_sources(settings_text, macros, version="460 core"):
    """Fragment (and jitter) sources of every Voxy patch, as Voxy would assemble them.
    Returns [(label, {"frag": src} or {"vert": src})]."""
    import json
    out = []
    defs = "".join(f"#define {k} {v}".rstrip() + "\n" for k, v in macros.items())
    for w in WORLDS:
        jpath = SHADERS / w / "voxy.json"
        if not jpath.exists():
            err(f"{w}/voxy.json is missing (run tools/gen_programs.py)")
            continue
        text = jpath.read_text()
        if "//" in text or "#" in text:
            err(f"{w}/voxy.json: no comment and no preprocessor line (Voxy mangles the quotes of such lines)")
        try:
            data = json.loads(text)
        except ValueError as e:
            err(f"{w}/voxy.json: {e}")
            continue
        if data.get("version") != 1:
            err(f"{w}/voxy.json: version must be 1")
        for key in ("opaqueDrawBuffers", "translucentDrawBuffers", "uniforms"):
            if not isinstance(data.get(key), list):
                err(f"{w}/voxy.json: '{key}' must be a list")
        trans = data.get("translucentDrawBuffers") or []
        for k in (data.get("blending") or {}):
            if k != "-1" and not (k.isdigit() and int(k) < len(trans)):
                err(f"{w}/voxy.json: blending key {k} is not an index of translucentDrawBuffers")
        block = voxy_uniform_block(data.get("uniforms") or [], w)
        head = f"#version {version}\n" + defs
        taa = data.get("taaOffset")
        if taa:
            out.append((f"{w}/voxy.json taaOffset",
                        {"vert": head + block + "vec2 getTAA()\n" + taa
                                 + "\nvoid main() { gl_Position = vec4(getTAA(), 0.0, 1.0); }\n"}))
        for name, count in zip(VOXY_FILES, (len(data.get("opaqueDrawBuffers") or []), len(trans))):
            path = SHADERS / w / name
            if not path.exists():
                err(f"{w}/{name} is missing (run tools/gen_programs.py)")
                continue
            body = expand(path, settings_text)
            code = re.sub(r"//.*", "", body)
            if re.search(r"^\s*#\s*version", code, re.M):
                err(f"{w}/{name}: a Voxy patch has no #version line")
            if re.search(r"^\s*uniform\s", code, re.M):
                err(f"{w}/{name}: a Voxy patch declares no uniform or sampler (list them in voxy.json)")
            if re.search(r"\b(dFdx|dFdy|fwidth)\s*\(", code):
                err(f"{w}/{name}: no screen-space derivative in a Voxy patch")
            locs = sorted(int(x) for x in re.findall(r"layout\s*\(\s*location\s*=\s*(\d+)\s*\)\s*out", code))
            # Both variants live in one file: the highest location must fit the larger list.
            if locs and locs[-1] >= max(len(data.get("opaqueDrawBuffers") or []), len(trans)):
                err(f"{w}/{name}: output location {locs[-1]} has no draw buffer in voxy.json")
            out.append((f"{w}/{name}", {"frag": head + VOXY_STRUCT + block + body + "\n" + VOXY_MAIN}))
    return out


# --------------------------------------------------------------------------- buffers
def check_buffers():
    doc = (SHADERS / "lib/common/buffers.glsl").read_text()
    documented = set(re.findall(r"^\s*(colortex\d+)\s+\S+", doc, re.M))
    used = set()
    for p in SHADERS.rglob("*"):
        if p.suffix in (".glsl", ".vsh", ".fsh", ".gsh", ".csh"):
            used |= set(re.findall(r"\b(colortex\d+)\b", p.read_text()))
    for b in sorted(used - documented):
        err(f"buffers.glsl: {b} is used but not documented in the buffer table")


# --------------------------------------------------------------------------- reserved names
# Identifiers Iris injects into Sodium terrain shaders (SodiumTransformer). Declaring any
# of them ourselves is a redefinition error in game that an offline compile cannot see.
IRIS_INJECTED = {
    "signNotZero", "decodeOct24", "onb_from_normal", "decode_diamond",
    "decode_diamond_tangent_with_sign", "_vert_position", "_vert_tex_diffuse_coord",
    "_vert_tex_diffuse_coord_bias", "_vert_tex_light_coord", "_vert_color", "irs_Normal",
    "irs_Tangent", "_draw_id", "mc_chunkFade", "u_CurrentTime", "u_RegionID",
    "POSITION_BITS", "POSITION_MAX_COORD", "TANGENT_W_BIT", "POSITION_MAX_VALUE",
    "TEXTURE_BITS", "TEXTURE_MAX_COORD", "TEXTURE_MAX_VALUE", "VERTEX_SCALE",
    "VERTEX_OFFSET", "MATERIAL_USE_MIP_OFFSET",
}


def check_reserved_names():
    pat = re.compile(r"\b(" + "|".join(sorted(IRIS_INJECTED)) + r")\b")
    for p in SHADERS.rglob("*"):
        if p.suffix in SHADER_SUFFIXES:
            for i, line in enumerate(p.read_text().splitlines(), 1):
                m = pat.search(line.split("//")[0])
                if m:
                    err(f"{p.relative_to(SHADERS)}:{i}: '{m.group(1)}' is injected by Iris into Sodium shaders, rename it")
                # GLSL keywords and reserved words that Mesa tolerates as identifiers in
                # older #versions but Iris's ANTLR parser (glsl-transformer) rejects.
                m = GLSL_RESERVED_DECL.search(line.split("//")[0])
                if m:
                    err(f"{p.relative_to(SHADERS)}:{i}: '{m.group(1)}' is a GLSL keyword, Iris cannot parse it as a name")


GLSL_RESERVED_DECL = re.compile(
    r"\b(?:float|int|uint|bool|[iu]?vec[234]|mat[234](?:x[234])?)\s+"
    r"(coherent|volatile|restrict|readonly|writeonly|shared|buffer|patch|sample|subroutine|"
    r"precise|common|partition|active|resource|filter|input|output|noperspective|smooth|flat|"
    r"centroid|invariant|attribute|varying|precision|half|fixed|long|short|double|unsigned|"
    r"superp|namespace|using|sizeof|cast|union|enum|typedef|template|class|static|extern|"
    r"external|interface|inline|noinline|public|goto|asm)\b")


# --------------------------------------------------------------------------- Iris option rules
SHADER_SUFFIXES = (".glsl", ".vsh", ".fsh", ".gsh", ".csh")
# Keys Iris reads from the raw (not preprocessed) shaders.properties.
RAW_KEYS = re.compile(r"^(screen(\..*)?|sliders|profile\..*|iris\.features\..*)$")


def check_iris_option_rules(opts):
    """Two Iris behaviours that an offline compile cannot see (shaderpack/option/
    OptionAnnotatedSource.java and shaderpack/preprocessor/PropertiesPreprocessor.java):

    1. A boolean #define is a configurable option only if some shader line is exactly
       "#ifdef NAME" or "#ifndef NAME" ("#if defined NAME" does not count). Otherwise the
       option is missing from the menu and profiles, and is never defined as a macro in
       shaders.properties, so every "#ifdef NAME" there silently takes the wrong branch.
    2. .properties files go through a C preprocessor with every option defined as a macro:
       an option name used as a plain word outside the menu keys is replaced by its value.
    """
    referenced = set()
    ref = re.compile(r"^#(?:ifdef|ifndef)\s+([A-Za-z_]\w*)$")
    for p in SHADERS.rglob("*"):
        if p.suffix in SHADER_SUFFIXES:
            for line in p.read_text().splitlines():
                m = ref.match(line.strip())
                if m:
                    referenced.add(m.group(1))
    for name, o in opts.items():
        if o["kind"] == "bool" and name not in referenced:
            err(f"settings.glsl: boolean option {name} has no plain '#ifdef {name}' line in the shaders, "
                f"Iris will not treat it as an option")

    names = set(opts)
    for p in sorted(SHADERS.glob("*.properties")):
        logical = ""
        for i, raw in enumerate(p.read_text().splitlines(), 1):
            st = raw.strip()
            if st.startswith("#") or not st:
                logical = ""
                continue
            logical += st.rstrip("\\")
            if st.endswith("\\"):
                continue
            line, logical = logical, ""
            key = re.split(r"[=:]", line, maxsplit=1)[0].strip()
            if p.name == "shaders.properties" and RAW_KEYS.match(key):
                continue
            for tok in re.findall(r"[A-Za-z_]\w*", line):
                if tok in names:
                    err(f"{p.name}:{i}: '{tok}' is an option name, Iris would replace it by the option value here")


# --------------------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--gl", action="store_true", help="also compile+link on a real GL driver (xvfb + Mesa)")
    ap.add_argument("--quick", action="store_true", help="defaults only, no per-profile compile")
    ap.add_argument("--stripped", action="store_true",
                    help="tree without comments (release zip): skip the buffer-table documentation check")
    args = ap.parse_args()

    if not shutil.which("glslangValidator"):
        print("glslangValidator missing: install glslang-tools (apt-get install glslang-tools)")
        return 2

    opts = parse_settings()
    check_properties_keys()
    props = check_menu_and_lang(opts)
    if not args.stripped:
        check_buffers()
    check_reserved_names()
    check_iris_option_rules(opts)

    settings_text = (SHADERS / "lib/settings.glsl").read_text()
    variants = {"default": settings_text}
    if not args.quick:
        for name, ov in profile_overrides(props).items():
            variants[name] = apply_profile(settings_text, ov, opts)
    # Also make sure the pack compiles without the optional Iris features.
    no_features = {k: v for k, v in IRIS_MACROS.items() if not k.startswith("IRIS_FEATURE")}

    programs = []
    for w in WORLDS:
        d = SHADERS / w
        if not d.is_dir():
            err(f"missing dimension folder {w}")
            continue
        programs += sorted(p for p in d.iterdir() if p.suffix in STAGE_EXT)

    jobs = []
    with tempfile.TemporaryDirectory() as tmpdir, cf.ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as ex:
        for vname, stext in variants.items():
            for macros, mlabel in [(IRIS_MACROS, ""), (no_features, "/no-iris-features"),
                                   (dict(IRIS_MACROS, DISTANT_HORIZONS="", DISTANT_HORIZONS_TEXTURES=""), "/distant-horizons"),
                                   (dict(IRIS_MACROS, VOXY="2"), "/voxy")]:
                if mlabel and vname != "default":
                    continue
                for p in programs:
                    label = f"{p.relative_to(SHADERS)} [{vname}{mlabel}]"
                    try:
                        src = build_source(p, stext, macros)
                    except RuntimeError as e:
                        err(f"{label}: {e}")
                        continue
                    jobs.append(ex.submit(glslang, src, STAGE_EXT[p.suffix], label, tmpdir))
        # Voxy patches, in every profile.
        voxy_macros = dict(IRIS_MACROS, VOXY="2")
        for vname, stext in variants.items():
            for label, srcs in voxy_sources(stext, voxy_macros):
                for stage, src in srcs.items():
                    jobs.append(ex.submit(glslang, src, stage, f"{label} [{vname}]", tmpdir))
        for j in jobs:
            r = j.result()
            if r:
                err(r)

    if args.gl and not errors:
        gl_errors = gl_link_check(programs, settings_text)
        errors.extend(gl_errors)

    count = len(jobs)
    if errors:
        print(f"FAILED: {len(errors)} error(s) ({count} compilations)")
        for e in errors[:80]:
            print("  -", e)
        return 1
    print(f"OK: {len(opts)} options, {len(programs)} program files, {count} compilations, 0 errors")
    return 0


def gl_link_check(programs, settings_text):
    """Compile and link vertex+fragment pairs and compute shaders with Mesa."""
    import json
    pairs = {}
    for p in programs:
        pairs.setdefault((p.parent.name, p.stem), {})[p.suffix] = p
    work = []
    for (world, stem), files in sorted(pairs.items()):
        entry = {"name": f"{world}/{stem}"}
        for ext, key in [(".vsh", "vert"), (".fsh", "frag"), (".gsh", "geom"), (".csh", "comp")]:
            if ext in files:
                entry[key] = build_source(files[ext], settings_text, IRIS_MACROS)
        work.append(entry)
    # Voxy patches: Mesa's software driver stops at GLSL 4.50, and nothing in them needs
    # 4.60, so they are checked as 4.50 core here.
    errors_before = len(errors)
    for label, srcs in voxy_sources(settings_text, dict(IRIS_MACROS, VOXY="2"), version="450 core"):
        entry = {"name": label}
        entry.update(srcs)
        if "frag" in srcs:
            entry["vert"] = "#version 450 core\nvoid main() { gl_Position = vec4(0.0, 0.0, 0.0, 1.0); }\n"
        else:
            entry["frag"] = "#version 450 core\nout vec4 c;\nvoid main() { c = vec4(1.0); }\n"
        work.append(entry)
    del errors[errors_before:]  # already reported by the glslang pass
    with tempfile.TemporaryDirectory() as tmpdir:
        jpath = Path(tmpdir) / "work.json"
        jpath.write_text(json.dumps(work))
        script = Path(__file__).resolve().parent / "gl_link_check.py"
        r = subprocess.run(["xvfb-run", "-a", sys.executable, str(script), str(jpath)],
                           capture_output=True, text=True, timeout=600)
        out = [l for l in r.stdout.splitlines() if l.startswith("ERR ")]
        if r.returncode != 0 and not out:
            return [f"GL link check failed to run: {r.stderr[-500:]}"]
        return [l[4:] for l in out]


if __name__ == "__main__":
    sys.exit(main())
