#!/usr/bin/env python3
"""Solstice validator.

Checks, for every dimension folder and every profile (+ the defaults):
  * #include resolution (missing files, include cycles)
  * GLSL compilation of every .vsh/.fsh/.gsh/.csh with glslangValidator
  * every option of lib/settings.glsl is in a menu screen of shaders.properties
    and translated in both lang files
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
    e = re.sub(r"defined\s*\(?\s*([A-Za-z_]\w*)\s*\)?", lambda m: " 1 " if m.group(1) in values else " 0 ", expr)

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


def check_menu_and_lang(opts):
    props = read_properties(SHADERS / "shaders.properties")
    in_screens = set()
    for k, v in props.items():
        if k == "screen" or k.startswith("screen.") and not k.endswith(".columns"):
            for tok in v.split():
                in_screens.add(tok)
    for name in opts:
        if name not in in_screens:
            err(f"shaders.properties: option {name} is not in any screen")
    for tok in in_screens:
        if tok.startswith("[") or tok.startswith("<") or tok == "*":
            continue
        if tok not in opts:
            err(f"shaders.properties: screen references unknown option {tok}")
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
            neg = tok.startswith("!")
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
    # languages
    for lang in ["en_US.lang", "fr_FR.lang"]:
        lp = read_properties(SHADERS / "lang" / lang)
        if not lp:
            err(f"missing lang file {lang}")
            continue
        for name in opts:
            if f"option.{name}" not in lp:
                err(f"lang/{lang}: missing option.{name}")
        for k in props:
            if k.startswith("screen.") and not k.endswith(".columns"):
                if k not in lp:
                    err(f"lang/{lang}: missing {k}")
            if k.startswith("profile."):
                if k not in lp:
                    err(f"lang/{lang}: missing {k}")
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
    args = ap.parse_args()

    if not shutil.which("glslangValidator"):
        print("glslangValidator missing: install glslang-tools (apt-get install glslang-tools)")
        return 2

    opts = parse_settings()
    props = check_menu_and_lang(opts)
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
            for macros, mlabel in [(IRIS_MACROS, ""), (no_features, "/no-iris-features")]:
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
