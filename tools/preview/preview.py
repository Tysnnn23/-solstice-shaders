#!/usr/bin/env python3
"""Solstice headless preview.

Approximates the Iris pipeline on a software OpenGL 4.5 compatibility driver (Mesa
llvmpipe) to render a synthetic voxel scene through the pack's real shaders. It is a
development sanity check (NaNs, black screens, broken passes, gross lighting errors),
NOT a substitute for testing in Minecraft.

Usage (needs xvfb-run, Mesa, PyOpenGL, glfw, numpy, pillow):
    xvfb-run -a python3 tools/preview/preview.py --scene noon --out /tmp/noon.png
    xvfb-run -a python3 tools/preview/preview.py --all --outdir /tmp/solstice
"""
import argparse
import tempfile
import ctypes
import math
import re
import sys
import time
from pathlib import Path

import numpy as np
import glfw
from OpenGL.GL import *  # noqa: F401,F403
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import validate as V  # noqa: E402
import scene as S  # noqa: E402

SHADERS = V.SHADERS
PASS_TIMES = None

# ----------------------------------------------------------------------------- math
def perspective(fovy, aspect, n, f):
    t = 1.0 / math.tan(math.radians(fovy) / 2)
    return np.array([[t / aspect, 0, 0, 0], [0, t, 0, 0],
                     [0, 0, (f + n) / (n - f), 2 * f * n / (n - f)], [0, 0, -1, 0]], np.float64)


def ortho(l, r, b, t, n, f):
    return np.array([[2 / (r - l), 0, 0, -(r + l) / (r - l)], [0, 2 / (t - b), 0, -(t + b) / (t - b)],
                     [0, 0, -2 / (f - n), -(f + n) / (f - n)], [0, 0, 0, 1]], np.float64)


def look_dir(forward, up=(0, 1, 0)):
    f = np.array(forward, float); f /= np.linalg.norm(f)
    r = np.cross(f, up); r /= np.linalg.norm(r)
    u = np.cross(r, f)
    m = np.eye(4)
    m[0, :3], m[1, :3], m[2, :3] = r, u, -f
    return m


def rx(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def sky_angle(world_time):
    d = ((world_time / 24000.0) - 0.25) % 1.0
    e = 0.5 - math.cos(d * math.pi) / 2.0
    return (d * 2.0 + e) / 3.0


# ----------------------------------------------------------------------------- GL helpers
FORMATS = {
    "RGBA16F": (GL_RGBA16F, GL_RGBA, GL_HALF_FLOAT), "RGBA16": (GL_RGBA16, GL_RGBA, GL_UNSIGNED_SHORT),
    "RGBA8": (GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE), "RGBA": (GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE),
    "R11F_G11F_B10F": (GL_R11F_G11F_B10F, GL_RGB, GL_FLOAT), "RGBA32F": (GL_RGBA32F, GL_RGBA, GL_FLOAT),
    "R16F": (GL_R16F, GL_RED, GL_HALF_FLOAT), "RG16F": (GL_RG16F, GL_RG, GL_HALF_FLOAT),
    "RGB16F": (GL_RGB16F, GL_RGB, GL_HALF_FLOAT), "R32F": (GL_R32F, GL_RED, GL_FLOAT),
    "RG16": (GL_RG16, GL_RG, GL_UNSIGNED_SHORT), "RGB16": (GL_RGB16, GL_RGB, GL_UNSIGNED_SHORT),
    "R8": (GL_R8, GL_RED, GL_UNSIGNED_BYTE), "RG8": (GL_RG8, GL_RG, GL_UNSIGNED_BYTE),
}
IMG_FORMATS = {"R8UI": (GL_R8UI, GL_RED_INTEGER, GL_UNSIGNED_BYTE), "R16UI": (GL_R16UI, GL_RED_INTEGER, GL_UNSIGNED_SHORT),
               "R32UI": (GL_R32UI, GL_RED_INTEGER, GL_UNSIGNED_INT), "RGBA16F": (GL_RGBA16F, GL_RGBA, GL_HALF_FLOAT),
               "RGBA8": (GL_RGBA8, GL_RGBA, GL_UNSIGNED_BYTE), "R11F_G11F_B10F": (GL_R11F_G11F_B10F, GL_RGB, GL_FLOAT)}
BLEND = {n: globals()["GL_" + n] for n in ["ZERO", "ONE", "SRC_ALPHA", "ONE_MINUS_SRC_ALPHA", "DST_ALPHA",
                                           "ONE_MINUS_DST_ALPHA", "SRC_COLOR", "ONE_MINUS_SRC_COLOR", "DST_COLOR",
                                           "ONE_MINUS_DST_COLOR"]}


def make_tex(w, h, fmt, filt=GL_LINEAR, data=None):
    internal, f, t = FORMATS[fmt]
    tex = glGenTextures(1)
    glBindTexture(GL_TEXTURE_2D, tex)
    glTexImage2D(GL_TEXTURE_2D, 0, internal, w, h, 0, f, t, data)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filt)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filt)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
    return tex


def make_depth(w, h):
    tex = glGenTextures(1)
    glBindTexture(GL_TEXTURE_2D, tex)
    glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT32F, w, h, 0, GL_DEPTH_COMPONENT, GL_FLOAT, None)
    for p, v in [(GL_TEXTURE_MIN_FILTER, GL_NEAREST), (GL_TEXTURE_MAG_FILTER, GL_NEAREST),
                 (GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)]:
        glTexParameteri(GL_TEXTURE_2D, p, v)
    return tex


def active_source(src):
    """The lines of a shader source the preprocessor keeps (#if / #ifdef / #define are
    followed, nothing is expanded). Iris reads the RENDERTARGETS comments and the const
    directives after preprocessing: a program with variants has one per branch."""
    values, out, stack = {}, [], []
    for line in src.splitlines():
        st = line.strip()
        parent = all(a for a, _ in stack)
        if st.startswith("#"):
            kw, _, rest = st[1:].strip().partition(" ")
            rest = rest.split("//")[0].strip()
            if kw in ("ifdef", "ifndef", "if"):
                if not parent:
                    c = False
                elif kw == "ifdef":
                    c = rest in values
                elif kw == "ifndef":
                    c = rest not in values
                else:
                    c = V.eval_pp_expr(rest, values)
                stack.append((c, c or not parent))
                continue
            if kw == "elif":
                _, taken = stack[-1]
                c = (not taken) and all(a for a, _ in stack[:-1]) and V.eval_pp_expr(rest, values)
                stack[-1] = (c, taken or c)
                continue
            if kw == "else":
                _, taken = stack[-1]
                stack[-1] = (not taken, True)
                continue
            if kw == "endif":
                stack.pop()
                continue
            if parent and kw == "define":
                nm, _, val = rest.partition(" ")
                if "(" not in nm:
                    val = val.strip()
                    values[nm] = val if re.fullmatch(r"-?[\d.]+", val) else True
            elif parent and kw == "undef":
                values.pop(rest, None)
        if parent:
            out.append(line)
    return "\n".join(out)


class Program:
    def __init__(self, name, sources, attribs=True):
        self.name = name
        self.id = glCreateProgram()
        kinds = {"vert": GL_VERTEX_SHADER, "frag": GL_FRAGMENT_SHADER, "geom": GL_GEOMETRY_SHADER, "comp": GL_COMPUTE_SHADER}
        for k, src in sources.items():
            sh = glCreateShader(kinds[k])
            glShaderSource(sh, src)
            glCompileShader(sh)
            if not glGetShaderiv(sh, GL_COMPILE_STATUS):
                raise RuntimeError(f"{name}.{k}: {glGetShaderInfoLog(sh).decode()[:2000]}")
            glAttachShader(self.id, sh)
        if attribs:
            for i, a in enumerate(["mc_Entity", "at_tangent", "mc_midTexCoord", "at_midBlock"]):
                glBindAttribLocation(self.id, 10 + i, a)
        glLinkProgram(self.id)
        if not glGetProgramiv(self.id, GL_LINK_STATUS):
            raise RuntimeError(f"{name} link: {glGetProgramInfoLog(self.id).decode()[:2000]}")
        self.uniforms = {}
        n = glGetProgramiv(self.id, GL_ACTIVE_UNIFORMS)
        for i in range(n):
            nm, size, typ = glGetActiveUniform(self.id, i)
            nm = nm.decode() if isinstance(nm, bytes) else nm
            nm = nm.split("[")[0]
            self.uniforms[nm] = (glGetUniformLocation(self.id, nm), typ)
        frag = active_source(sources.get("frag", ""))
        m = re.search(r"/\*\s*(?:RENDERTARGETS|DRAWBUFFERS):\s*([\d,]+)\s*\*/", frag)
        if m:
            raw = m.group(1)
            self.targets = [int(x) for x in raw.split(",")] if "," in raw or "RENDERTARGETS" in m.group(0) else [int(c) for c in raw]
        else:
            self.targets = [0]
        self.mipmaps = [int(x) for x in re.findall(r"const\s+bool\s+colortex(\d+)MipmapEnabled\s*=\s*true", frag)]
        comp = sources.get("comp", "")
        wg = re.search(r"const\s+ivec3\s+workGroups\s*=\s*ivec3\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)", comp)
        self.work_groups = tuple(int(x) for x in wg.groups()) if wg else None


SAMPLER_TYPES = {GL_SAMPLER_2D, GL_SAMPLER_3D, GL_UNSIGNED_INT_SAMPLER_3D, GL_INT_SAMPLER_3D, GL_SAMPLER_2D_SHADOW,
                 GL_UNSIGNED_INT_SAMPLER_2D}
IMAGE_TYPES = {GL_IMAGE_3D, GL_UNSIGNED_INT_IMAGE_3D, GL_INT_IMAGE_3D, GL_IMAGE_2D}


PBR_TEST = False


# ----------------------------------------------------------------------------- renderer
class Renderer:
    def __init__(self, world_dir, width, height, overrides=None, lod=False):
        self.world_dir = world_dir
        # lod: emulate a far-terrain mod. True or "dh": Distant Horizons (its macro, its
        # programs, its depth buffers). "voxy": Voxy (its macro, the patches of voxy.json
        # in a stand-in of its fragment shader, its depth buffers, and its timing: both
        # LOD passes right after the game's opaque terrain).
        self.lod = "dh" if lod is True else (lod or None)
        if self.lod == "dh":
            self.macros = dict(V.IRIS_MACROS, DISTANT_HORIZONS="", DISTANT_HORIZONS_TEXTURES="")
        elif self.lod == "voxy":
            self.macros = dict(V.IRIS_MACROS, VOXY="2")
        else:
            self.macros = V.IRIS_MACROS
        self.W, self.H = width, height
        opts = V.parse_settings()
        settings = (SHADERS / "lib/settings.glsl").read_text()
        if overrides:
            settings = V.apply_profile(settings, overrides, opts)
        self.settings_text = settings
        self.option_values = {}
        for line in settings.splitlines():
            m = V.OPT_DEFINE.match(line)
            if m and not m.group(1):
                self.option_values[m.group(2)] = m.group(3) if m.group(3) and not m.group(3).startswith("//") else True
            c = V.OPT_CONST.match(line)
            if c:
                self.option_values[c.group(2)] = c.group(3).strip()
        self.props = self.read_props()
        self.load_programs()
        self.create_buffers()

    # --- properties
    def read_props(self):
        text = (SHADERS / "shaders.properties").read_text()
        with tempfile.TemporaryDirectory() as d:
            tmp = Path(d) / "shaders.properties"
            tmp.write_text(V.preprocess_properties(text, self.option_values))
            return V.read_properties(tmp)

    def enabled(self, name):
        key = f"program.{self.world_dir}/{name}.enabled"
        expr = self.props.get(key)
        if expr is None:
            return True
        e = expr.replace("&&", " and ").replace("||", " or ").replace("!", " not ")
        e = re.sub(r"[A-Za-z_][A-Za-z0-9_]*", lambda m: m.group(0) if m.group(0) in ("and", "or", "not", "True", "False")
                   else str(m.group(0) in self.option_values), e)
        return bool(eval(e))

    # --- programs
    def load_programs(self):
        d = SHADERS / self.world_dir
        self.programs = {}
        names = sorted({p.stem for p in d.iterdir() if p.suffix in (".vsh", ".fsh", ".csh")})
        for name in names:
            if not self.enabled(name):
                continue
            src = {}
            for ext, key in [(".vsh", "vert"), (".gsh", "geom"), (".fsh", "frag"), (".csh", "comp")]:
                p = d / (name + ext)
                if p.exists():
                    src[key] = V.build_source(p, self.settings_text, self.macros)
            self.programs[name] = Program(name, src, attribs="comp" not in src)
            self.programs[name].sources = src
        if self.lod == "voxy":
            self.load_voxy_programs()
        # buffer directives from all fragment sources
        alltext = "\n".join(s.get("frag", "") for s in (p.sources for p in self.programs.values()))
        self.formats = {int(n): f for n, f in re.findall(r"const\s+int\s+colortex(\d+)Format\s*=\s*(\w+);", alltext)}
        self.clears = {int(n): v == "true" for n, v in re.findall(r"const\s+bool\s+colortex(\d+)Clear\s*=\s*(true|false);", alltext)}
        self.clear_colors = {int(n): [float(x) for x in v.split(",")] for n, v in
                             re.findall(r"const\s+vec4\s+colortex(\d+)ClearColor\s*=\s*vec4\(([^)]*)\);", alltext)}
        consts = dict(re.findall(r"const\s+(?:int|float)\s+(shadowMapResolution|shadowDistance)\s*=\s*([\d.]+);", alltext))
        self.shadow_res = int(float(consts.get("shadowMapResolution", self.option_values.get("shadowMapResolution", 1024))))
        self.shadow_dist = float(consts.get("shadowDistance", self.option_values.get("shadowDistance", 160)))
        self.spr = float(self.option_values.get("sunPathRotation", 0.0))

    def load_voxy_programs(self):
        """Stand-in for Voxy: its fragment shader reduced to what a patch sees (the
        parameters of a fragment, the uniforms of voxy.json, the discard under the game's
        terrain), around the pack's patches. GLSL 4.50 instead of 4.60 (Mesa)."""
        import json
        data = json.loads((SHADERS / self.world_dir / "voxy.json").read_text())
        block = V.voxy_uniform_block(data["uniforms"], self.world_dir)
        # Plain uniforms instead of Voxy's uniform block: the bench sets them by name.
        plain = "".join(f"uniform {l.strip()}\n" for l in block.splitlines()[1:-1])
        vert = ("#version 450 compatibility\n" + plain + "vec2 getTAA()\n" + data["taaOffset"] + """
in vec4 mc_Entity;
out vec4 vColor;
out vec2 vLight;
flat out uint vFace;
flat out uint vId;
void main() {
    vColor = gl_Color;
    vLight = clamp(gl_MultiTexCoord1.xy, vec2(8.0 / 256.0), vec2(248.0 / 256.0));
    vec3 n = gl_Normal;
    vFace = n.y < -0.5 ? 0u : (n.y > 0.5 ? 1u : (n.z < -0.5 ? 2u : (n.z > 0.5 ? 3u : (n.x < -0.5 ? 4u : 5u))));
    // The stand-in terrain carries Distant Horizons families: to the ids of block.properties.
    int fam = int(mc_Entity.x + 0.5);
    vId = fam == 1 ? 13u : (fam == 12 ? 20u : (fam == 8 ? 32u : (fam == 9 ? 33u : 0u)));
    gl_Position = gl_ProjectionMatrix * gl_ModelViewMatrix * gl_Vertex;
    gl_Position.xy += getTAA() * gl_Position.w;
}
""")
        tail = """
in vec4 vColor;
in vec2 vLight;
flat in uint vFace;
flat in uint vId;
uniform sampler2D depthtex0;
void main() {
    // Voxy drops the fragments the game's terrain covers.
    if (texelFetch(depthtex0, ivec2(gl_FragCoord.xy), 0).r < 1.0) discard;
    voxy_emitFragment(VoxyFragmentParameters(vColor, vec2(0.0), vec2(0.0), vFace, 0u, vLight, vec4(1.0), vId));
}
"""
        defs = "".join(f"#define {k} {v}".rstrip() + "\n" for k, v in self.macros.items())
        targets = {"voxy_opaque": data["opaqueDrawBuffers"], "voxy_translucent": data["translucentDrawBuffers"]}
        for name, tg in targets.items():
            body = V.expand(SHADERS / self.world_dir / (name + ".glsl"), self.settings_text)
            frag = "#version 450 core\n" + defs + V.VOXY_STRUCT + plain + body + tail
            prog = Program(name, {"vert": vert, "frag": frag})
            prog.sources = {"vert": vert, "frag": frag}
            prog.targets = list(tg)
            self.programs[name] = prog
        for k, mode in (data.get("blending") or {}).items():
            if k != "-1":
                self.props[f"blend.voxy_translucent.colortex{data['translucentDrawBuffers'][int(k)]}"] = mode

    def buffer_size(self, i):
        """size.buffer.colortexN = <w> <h>: like Iris (TextureScaleOverride), a value with a
        dot is relative to the screen (truncated), otherwise in pixels."""
        v = self.props.get(f"size.buffer.colortex{i}")
        if not v:
            return self.W, self.H
        x, y = v.split()[:2]
        return (int(self.W * float(x)) if "." in x else int(x), int(self.H * float(y)) if "." in y else int(y))

    def create_buffers(self):
        W, H = self.W, self.H
        self.tex = {}
        self.read = {}
        self.sizes = {}
        for i in range(16):
            fmt = self.formats.get(i, "RGBA8")
            self.sizes[i] = self.buffer_size(i)
            self.tex[i] = [make_tex(*self.sizes[i], fmt), make_tex(*self.sizes[i], fmt)]
            self.read[i] = 0
        self.depth = make_depth(W, H)
        self.depth1 = make_depth(W, H)
        self.depth2 = make_depth(W, H)
        self.dh_depth0 = make_depth(W, H)
        self.dh_depth1 = make_depth(W, H)
        self.fbo = glGenFramebuffers(1)
        R = self.shadow_res
        self.shadowtex0 = make_depth(R, R)
        self.shadowtex1 = make_depth(R, R)
        for t in (self.shadowtex0, self.shadowtex1):
            glBindTexture(GL_TEXTURE_2D, t)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
        self.shadowcolor = [make_tex(R, R, "RGBA8"), make_tex(R, R, "RGBA8")]
        self.out_tex = make_tex(W, H, "RGBA8")
        # custom images
        self.images = {}
        for k, v in self.props.items():
            if not k.startswith("image."):
                continue
            parts = v.split()
            sampler, _pf, internal, _pt, clear, _rel = parts[:6]
            dims = [int(x) for x in parts[6:]]
            gl_int, gl_fmt, gl_type = IMG_FORMATS[internal.upper()]
            t = glGenTextures(1)
            glBindTexture(GL_TEXTURE_3D, t)
            glTexImage3D(GL_TEXTURE_3D, 0, gl_int, *dims, 0, gl_fmt, gl_type, None)
            filt = GL_NEAREST if "UI" in internal.upper() else GL_LINEAR
            glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MIN_FILTER, filt)
            glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MAG_FILTER, filt)
            for p in (GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T, GL_TEXTURE_WRAP_R):
                glTexParameteri(GL_TEXTURE_3D, p, GL_CLAMP_TO_EDGE)
            self.images[k[len("image."):]] = dict(tex=t, sampler=sampler, internal=gl_int, clear=clear == "true",
                                                 dims=dims, fmt=gl_fmt, type=gl_type)
        # raw custom textures (texture.<stage>.<name> = path TEXTURE_3D RGBA8 w h d RGBA UNSIGNED_BYTE)
        self.custom_tex = {}
        for k, v in self.props.items():
            parts = v.split()
            if not k.startswith("texture.") or len(parts) != 8 or parts[1].upper() != "TEXTURE_3D":
                continue
            name = k.split(".", 2)[2]
            w, h, d = (int(x) for x in parts[3:6])
            data = (SHADERS / parts[0]).read_bytes()
            tex = glGenTextures(1)
            glBindTexture(GL_TEXTURE_3D, tex)
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
            glTexImage3D(GL_TEXTURE_3D, 0, GL_RGBA8, w, h, d, 0, GL_RGBA, GL_UNSIGNED_BYTE, data)
            glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
            glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
            for pr in (GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T, GL_TEXTURE_WRAP_R):
                glTexParameteri(GL_TEXTURE_3D, pr, GL_REPEAT)
            self.custom_tex[name] = tex
        # atlas & defaults
        atlas = (S.make_atlas() * 255).astype(np.uint8)
        self.atlas = glGenTextures(1)
        glBindTexture(GL_TEXTURE_2D, self.atlas)
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, atlas.tobytes())
        glGenerateMipmap(GL_TEXTURE_2D)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST_MIPMAP_NEAREST)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST)
        self.default_normal = make_tex(1, 1, "RGBA8", data=bytes([128, 128, 255, 255]))
        if PBR_TEST:
            # --pbr: brick relief on every block, to exercise normal mapping and POM.
            nrm = (S.make_pbr_normals() * 255).astype(np.uint8)
            self.default_normal = make_tex(256, 256, "RGBA8", filt=GL_NEAREST, data=nrm.tobytes())
        # LabPBR specular atlas: no data (zeros) except the lab_* test tiles.
        spec = S.make_spec_atlas()
        self.default_spec = glGenTextures(1)
        glBindTexture(GL_TEXTURE_2D, self.default_spec)
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, spec.tobytes())
        glGenerateMipmap(GL_TEXTURE_2D)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST_MIPMAP_NEAREST)
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST)
        noise = (np.random.default_rng(1).random((256, 256, 4)) * 255).astype(np.uint8)
        self.noisetex = make_tex(256, 256, "RGBA8", data=noise.tobytes())

    # --- scene
    def set_scene(self, world):
        o, t, light = S.build_mesh(world)
        self.world = world
        self.light = light
        self.opaque = o
        self.trans = t
        self.vbo_o = self.upload(o)
        self.vbo_t = glGenBuffers(1)
        if self.lod:
            lo, lw = S.lod_terrain()
            self.lod_opaque, self.lod_water = len(lo), len(lw)
            self.vbo_lod_o, self.vbo_lod_w = self.upload(lo), self.upload(lw)

    def upload(self, arr):
        vbo = glGenBuffers(1)
        glBindBuffer(GL_ARRAY_BUFFER, vbo)
        glBufferData(GL_ARRAY_BUFFER, arr.nbytes, arr, GL_STATIC_DRAW)
        return vbo

    def draw_mesh(self, vbo, count, cam, triangles=False):
        """triangles: draw each quad as two indexed triangles (0,1,2)(2,3,0), as the game
        does; needed by programs with a geometry shader (GL_QUADS is not a valid input)."""
        if count == 0:
            return
        st = S.STRIDE * 4
        glBindBuffer(GL_ARRAY_BUFFER, vbo)
        off = lambda n: ctypes.c_void_p(n * 4)  # noqa: E731
        glEnableClientState(GL_VERTEX_ARRAY)
        glVertexPointer(3, GL_FLOAT, st, off(0))
        glClientActiveTexture(GL_TEXTURE0); glEnableClientState(GL_TEXTURE_COORD_ARRAY)
        glTexCoordPointer(2, GL_FLOAT, st, off(3))
        glClientActiveTexture(GL_TEXTURE1); glEnableClientState(GL_TEXTURE_COORD_ARRAY)
        glTexCoordPointer(2, GL_FLOAT, st, off(5))
        glEnableClientState(GL_COLOR_ARRAY)
        glColorPointer(4, GL_FLOAT, st, off(7))
        glEnableClientState(GL_NORMAL_ARRAY)
        glNormalPointer(GL_FLOAT, st, off(11))
        for i, (n, o) in enumerate([(4, 14), (4, 18), (2, 22), (4, 24)]):
            glEnableVertexAttribArray(10 + i)
            glVertexAttribPointer(10 + i, n, GL_FLOAT, GL_FALSE, st, off(o))
        if triangles:
            q = np.arange(count // 4, dtype=np.uint32)[:, None] * 4
            idx = (q + np.array([0, 1, 2, 2, 3, 0], np.uint32)).ravel()
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0)
            glDrawElements(GL_TRIANGLES, len(idx), GL_UNSIGNED_INT, idx)
        else:
            glDrawArrays(GL_QUADS, 0, count)
        for i in range(4):
            glDisableVertexAttribArray(10 + i)
        glDisableClientState(GL_VERTEX_ARRAY); glDisableClientState(GL_COLOR_ARRAY); glDisableClientState(GL_NORMAL_ARRAY)
        glClientActiveTexture(GL_TEXTURE1); glDisableClientState(GL_TEXTURE_COORD_ARRAY)
        glClientActiveTexture(GL_TEXTURE0); glDisableClientState(GL_TEXTURE_COORD_ARRAY)

    # --- uniforms / samplers
    def bind_program(self, prog, gbuffer_pass=False):
        glUseProgram(prog.id)
        if not hasattr(self, "hw_sampler"):
            self.hw_sampler = glGenSamplers(1)
            for p, v in [(GL_TEXTURE_MIN_FILTER, GL_LINEAR), (GL_TEXTURE_MAG_FILTER, GL_LINEAR),
                         (GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE),
                         (GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE), (GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL)]:
                glSamplerParameteri(self.hw_sampler, p, v)
        for u in range(16):
            glBindSampler(u, 0)
        unit = 0
        for name, (loc, typ) in prog.uniforms.items():
            if typ in SAMPLER_TYPES:
                tex, target = self.sampler_texture(name)
                if tex is None:
                    continue
                glActiveTexture(GL_TEXTURE0 + unit)
                glBindTexture(target, tex)
                if name.endswith("HW"):
                    glBindSampler(unit, self.hw_sampler)
                glUniform1i(loc, unit)
                unit += 1
            elif typ in IMAGE_TYPES:
                img = self.images.get(name)
                if img:
                    u = list(self.images).index(name)
                    glBindImageTexture(u, img["tex"], 0, GL_TRUE, 0, GL_READ_WRITE, img["internal"])
                    glUniform1i(loc, u)
            elif name in self.uvals:
                self.set_uniform(loc, typ, self.uvals[name])
        glActiveTexture(GL_TEXTURE0)

    def sampler_texture(self, name):
        m = re.fullmatch(r"colortex(\d+)", name)
        if m:
            i = int(m.group(1))
            return self.tex[i][self.read[i]], GL_TEXTURE_2D
        table = {"dhDepthTex0": self.dh_depth0, "dhDepthTex": self.dh_depth0, "dhDepthTex1": self.dh_depth1,
                 "vxDepthTexTrans": self.dh_depth0, "vxDepthTexOpaque": self.dh_depth1,
                 "depthtex0": self.depth, "depthtex1": self.depth1, "depthtex2": self.depth2,
                 "shadowtex0": self.shadowtex0, "shadowtex1": self.shadowtex1,
                 "shadowtex0HW": self.shadowtex0, "shadowtex1HW": self.shadowtex1,
                 "shadowcolor0": self.shadowcolor[0], "shadowcolor1": self.shadowcolor[1],
                 "gtexture": self.atlas, "blockAtlas": self.atlas, "normals": self.default_normal, "specular": self.default_spec,
                 "noisetex": self.noisetex}
        if name in table:
            return table[name], GL_TEXTURE_2D
        for img in self.images.values():
            if img["sampler"] == name:
                return img["tex"], GL_TEXTURE_3D
        if name in self.custom_tex:
            return self.custom_tex[name], GL_TEXTURE_3D
        return None, None

    def set_uniform(self, loc, typ, v):
        if typ == GL_FLOAT_MAT4:
            glUniformMatrix4fv(loc, 1, GL_TRUE, np.asarray(v, np.float32))
        elif typ == GL_FLOAT:
            glUniform1f(loc, float(v))
        elif typ == GL_INT or typ == GL_BOOL:
            glUniform1i(loc, int(v))
        elif typ == GL_FLOAT_VEC2:
            glUniform2f(loc, *v)
        elif typ == GL_FLOAT_VEC3:
            glUniform3f(loc, *v)
        elif typ == GL_FLOAT_VEC4:
            glUniform4f(loc, *v)
        elif typ == GL_INT_VEC2:
            glUniform2i(loc, *[int(x) for x in v])

    def compute_uniforms(self, sc, frame):
        W, H = self.W, self.H
        cam = np.array(sc["cam"], float)
        target = np.array(sc["target"], float)
        view = look_dir(target - cam)
        # "moveFrom": (cam, target, n): the first n frames are seen from that pose, then
        # the camera jumps to cam/target (history reprojection, disocclusions).
        prev_cam, prev_view = cam, view
        mv = sc.get("moveFrom")
        if mv:
            cam0, view0 = np.array(mv[0], float), look_dir(np.array(mv[1], float) - np.array(mv[0], float))
            if frame < mv[2]:
                cam, view = cam0, view0
            if frame <= mv[2]:
                prev_cam, prev_view = cam0, view0
        far = sc.get("far", 160.0)
        proj = perspective(sc.get("fov", 70.0), W / H, 0.05, far * 4)
        # Distant Horizons: same field of view, its own clip planes.
        dh_near, dh_far = far * 0.4, (2048 + 512) * math.sqrt(2)
        self.dh_proj = perspective(70.0, W / H, dh_near, dh_far)
        wt = sc["time"]
        sa = sky_angle(wt)
        sun = ry(math.radians(-90)) @ rz(math.radians(self.spr)) @ rx(sa * 2 * math.pi) @ np.array([0, 1, 0])
        sun_angle = sa + 0.25 if sa < 0.75 else sa - 0.75
        light = sun if sun_angle <= 0.5 else -sun
        if sc.get("lookGlint"):
            # Look at the mirror image of the sun on a horizontal surface.
            target = cam + np.array([light[0], -light[1], light[2]]) * 50.0
            view = look_dir(target - cam)
        shadow_angle = sun_angle if sun_angle <= 0.5 else sun_angle - 0.5
        axis = np.array([0, math.sin(math.radians(self.spr)), math.cos(math.radians(self.spr))])
        z = light / np.linalg.norm(light)
        x = axis - z * np.dot(axis, z); x /= np.linalg.norm(x)
        y = np.cross(z, x)
        smv = np.eye(4); smv[0, :3], smv[1, :3], smv[2, :3] = x, y, z
        D = self.shadow_dist
        sproj = ortho(-D, D, -D, D, -100.05, 156.0)
        v3 = view[:3, :3]
        bl, sl = self.light_at_camera(cam)
        # Pretend the player stands far from the world origin (float precision tests).
        coord = np.array(sc.get("coordOffset", (0.0, 0.0, 0.0)), float)
        fog = sc.get("fogColor", (0.6, 0.7, 0.9))
        # Lightning: "boltAge" = age of the bolt (s) at the last frame of the render
        # (--frames), the bolt only exists from its age 0 on (custom uniform
        # lightningAgeSmooth = smooth(lightningBoltPosition.w, 10, 0) = 1 - 2^-age).
        # Without it the bolt exists in every frame, half a second old at the first one.
        bolt_age = None
        if "bolt" in sc:
            last = getattr(self, "frames", 1) - 1
            bolt_age = sc["boltAge"] - (last - frame) / 60.0 if "boltAge" in sc else 0.5 + frame / 60.0
            if bolt_age < 0.0:
                bolt_age = None
        self.bolt_active = bolt_age is not None
        self.uvals = dict(
            gbufferModelView=view, gbufferModelViewInverse=np.linalg.inv(view), gbufferProjection=proj,
            gbufferProjectionInverse=np.linalg.inv(proj), gbufferPreviousModelView=prev_view, gbufferPreviousProjection=proj,
            shadowModelView=smv, shadowModelViewInverse=np.linalg.inv(smv), shadowProjection=sproj,
            shadowProjectionInverse=np.linalg.inv(sproj), cameraPosition=cam + coord, previousCameraPosition=prev_cam + coord - np.array(sc.get("camVel", (0.0, 0.0, 0.0)), float),
            sunPosition=v3 @ sun * 100, moonPosition=v3 @ -sun * 100, shadowLightPosition=v3 @ light * 100,
            upPosition=v3 @ np.array([0, 100, 0]), sunAngle=sun_angle, shadowAngle=shadow_angle,
            frameTimeCounter=frame / 60.0 + sc.get("t0", 10.0), frameTime=1 / 60.0, viewWidth=W, viewHeight=H,
            aspectRatio=W / H, near=0.05, far=far, rainStrength=sc.get("rain", 0.0), wetness=sc.get("wet", sc.get("rain", 0.0)),
            thunderStrength=sc.get("thunder", 0.0), eyeAltitude=cam[1], blindness=0, darknessFactor=0, nightVision=0,
            screenBrightness=1.0, worldTime=wt, worldDay=0, moonPhase=sc.get("moonPhase", 0), frameCounter=frame,
            isEyeInWater=sc.get("eyeInWater", 0), heldItemId=sc.get("heldId", -1), heldItemId2=-1, heldBlockLightValue=sc.get("held", 0),
            heldBlockLightValue2=0, renderStage=0, eyeBrightness=(bl * 16, sl * 16), eyeBrightnessSmooth=(bl * 16, sl * 16),
            fogColor=fog, skyColor=(0.5, 0.7, 1.0), entityColor=(0, 0, 0, 0), entityId=-1, blockEntityId=-1,
            lightningBoltPosition=tuple(sc["bolt"]) + (1,) if bolt_age is not None else (0, 0, 0, 0),
            lightningAgeSmooth=0.0 if bolt_age is None else 1.0 - 2.0 ** -bolt_age, endFlashIntensity=sc.get("endFlash", 0.0),
            endFlashPosition=v3 @ (np.array(sc.get("flashDir", (0.0, 1.0, 0.0))) / np.linalg.norm(sc.get("flashDir", (0.0, 1.0, 0.0)))) * 100,
            temperature=0.8, rainfall=0.4, humiditySmooth=0.4, coldSmooth=sc.get("cold", 0.0), biome_precipitation=1,
            centerDepthSmooth=(self.center_depth if sc.get("autofocus") and getattr(self, "center_depth", None) is not None else
                               0.5 + 0.5 * ((far + 0.05) / (far - 0.05) - 2 * far * 0.05 / ((far - 0.05) * sc.get("focus", 30.0)))),
            dhProjection=self.dh_proj, dhProjectionInverse=np.linalg.inv(self.dh_proj), dhPreviousProjection=self.dh_proj,
            dhNearPlane=dh_near, dhFarPlane=dh_far, dhRenderDistance=2048,
            vxProj=self.dh_proj, vxProjInv=np.linalg.inv(self.dh_proj), vxProjPrev=self.dh_proj,
            vxModelView=view, vxModelViewInv=np.linalg.inv(view), vxModelViewPrev=view, vxRenderDistance=128,
            taaJitter=1.0 if "TAA" in self.option_values else 0.0,
            lensWater=sc.get("lens", 0.0), puddleWetness=sc.get("puddles", sc.get("wet", sc.get("rain", 0.0))))
        self.view, self.proj, self.smv, self.sproj = view, proj, smv, sproj
        # Iris feeds camera-relative vertices: fold the translation into gl_ModelViewMatrix.
        tr = np.eye(4); tr[:3, 3] = -cam
        self.view_mv, self.smv_mv = view @ tr, smv @ tr

    def light_at_camera(self, cam):
        w = self.world
        i, j, k = (np.floor(cam).astype(int) - w.origin)
        skyl, blk = self.light
        if 0 <= i < w.sx and 0 <= j < w.sy and 0 <= k < w.sz:
            return int(blk[i, j, k]), int(skyl[i, j, k])
        return 0, 15 if self.world.has_sky else 0

    # --- passes
    def fbo_bind(self, attachments, depth=None, size=None):
        glBindFramebuffer(GL_FRAMEBUFFER, self.fbo)
        for i in range(8):
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0 + i, GL_TEXTURE_2D, 0, 0)
        for i, t in enumerate(attachments):
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0 + i, GL_TEXTURE_2D, t, 0)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, depth or 0, 0)
        glDrawBuffers(len(attachments), [GL_COLOR_ATTACHMENT0 + i for i in range(len(attachments))]) if attachments else glDrawBuffer(GL_NONE)
        st = glCheckFramebufferStatus(GL_FRAMEBUFFER)
        if st != GL_FRAMEBUFFER_COMPLETE:
            raise RuntimeError(f"FBO incomplete {st}")

    def apply_blend(self, name, n):
        default = self.props.get(f"blend.{name}")
        for i in range(n):
            mode = default
            prog = self.programs[name]
            if i < len(prog.targets):
                mode = self.props.get(f"blend.{name}.colortex{prog.targets[i]}", default)
            if mode is None or mode == "off":
                glDisablei(GL_BLEND, i)
            else:
                f = [BLEND[x] for x in mode.split()]
                glEnablei(GL_BLEND, i)
                glBlendFuncSeparatei(i, *f)

    def set_matrices(self, mv, proj):
        glMatrixMode(GL_PROJECTION); glLoadMatrixf(np.asarray(proj, np.float32).T)
        glMatrixMode(GL_MODELVIEW); glLoadMatrixf(np.asarray(mv, np.float32).T)
        glActiveTexture(GL_TEXTURE1); glMatrixMode(GL_TEXTURE)
        lmm = np.eye(4); lmm[0, 0] = lmm[1, 1] = lmm[2, 2] = 1 / 256.0; lmm[0, 3] = lmm[1, 3] = lmm[2, 3] = 1 / 32.0
        glLoadMatrixf(lmm.astype(np.float32).T)
        glActiveTexture(GL_TEXTURE0); glMatrixMode(GL_TEXTURE); glLoadIdentity()
        glMatrixMode(GL_MODELVIEW)

    def draw_extras(self, sc, stage):
        """Entities, weather, particles... of the scene (see scene.EXTRAS)."""
        if "extras" not in sc:
            return
        if not hasattr(self, "extra_tex"):
            self.extra_tex = {}
        entries = []
        for name in sc["extras"].split("+"):
            entries += S.EXTRAS[name](dict(sc, _world=self.world))
        for e in entries:
            if e["stage"] != stage or len(e["verts"]) == 0:
                continue
            if e["prog"] == "gbuffers_lightning" and "bolt" in sc and not self.bolt_active:
                continue
            saved, saved_atlas = dict(self.uvals), self.atlas
            self.uvals.update(e.get("uniforms", {}))
            tname = e.get("texture")
            if tname:
                if tname not in self.extra_tex:
                    img = S.TEXTURES[tname]()
                    self.extra_tex[tname] = make_tex(img.shape[1], img.shape[0], "RGBA8", filt=GL_NEAREST, data=img.tobytes())
                self.atlas = self.extra_tex[tname]
            vbo = self.upload(e["verts"])
            proj = None
            if e.get("hand"):
                # Iris/vanilla: the hand depth range is squeezed by MC_HAND_DEPTH (0.125).
                proj = np.diag([1.0, 1.0, 0.125, 1.0]) @ self.proj
            self.gbuffer_pass(e["prog"], vbo, len(e["verts"]), depth_write=e.get("depth", True), proj=proj)
            glDeleteBuffers(1, [vbo])
            self.uvals, self.atlas = saved, saved_atlas

    def gbuffer_pass(self, name, vbo, count, depth_write=True, depth=None, proj=None):
        if name not in self.programs:
            return
        prog = self.programs[name]
        atts = [self.tex[i][self.read[i]] for i in prog.targets]
        self.fbo_bind(atts, depth or self.depth)
        glViewport(0, 0, self.W, self.H)
        glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL); glDepthMask(GL_TRUE if depth_write else GL_FALSE)
        self.apply_blend(name, len(atts))
        self.set_matrices(self.view_mv, self.proj if proj is None else proj)
        self.bind_program(prog, True)
        self.draw_mesh(vbo, count, None, triangles="geom" in prog.sources)
        glDisable(GL_DEPTH_TEST); glDepthMask(GL_TRUE)
        for i in range(8):
            glDisablei(GL_BLEND, i)

    def fullscreen_pass(self, name):
        prog = self.programs[name]
        for i in prog.mipmaps:
            glBindTexture(GL_TEXTURE_2D, self.tex[i][self.read[i]])
            glGenerateMipmap(GL_TEXTURE_2D)
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR)
        final = name == "final"
        if final:
            atts = [self.out_tex]
        else:
            atts = [self.tex[i][1 - self.read[i]] for i in prog.targets]
        self.fbo_bind(atts)
        scale = self.props.get(f"scale.{name}")
        s = float(scale.split()[0]) if scale else 1.0
        # Iris: the pass size is the size of its draw buffers (size.buffer), then scaled.
        pw, ph = (self.W, self.H) if final else self.sizes[prog.targets[0]]
        glViewport(0, 0, int(pw * s), int(ph * s))
        blend = self.props.get(f"blend.{name}")
        for i in range(8):
            glDisablei(GL_BLEND, i)
        if blend and blend != "off":
            glEnable(GL_BLEND); glBlendFuncSeparate(*[BLEND[x] for x in blend.split()])
        self.set_matrices(np.eye(4), ortho(0, 1, 0, 1, -1, 1))
        self.bind_program(prog)
        if PASS_TIMES is not None:
            glFinish(); t0 = time.perf_counter()
        glBegin(GL_QUADS)
        for (x, y) in [(0, 0), (1, 0), (1, 1), (0, 1)]:
            glMultiTexCoord2f(GL_TEXTURE0, x, y)
            glVertex3f(x, y, 0)
        glEnd()
        if PASS_TIMES is not None:
            # --pass-times: CPU time of the pass on the software rasterizer (indicative only).
            glFinish(); PASS_TIMES.setdefault(name, []).append(time.perf_counter() - t0)
        glDisable(GL_BLEND)
        for i in prog.mipmaps:
            glBindTexture(GL_TEXTURE_2D, self.tex[i][self.read[i]])
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
        if not final:
            for i in prog.targets:
                self.read[i] = 1 - self.read[i]

    def compute_pass(self, name):
        prog = self.programs[name]
        self.bind_program(prog)
        if prog.work_groups:
            glDispatchCompute(*prog.work_groups)
        glMemoryBarrier(GL_ALL_BARRIER_BITS)

    def copy_depth(self, src, dst, size):
        w, h = size
        glBindFramebuffer(GL_READ_FRAMEBUFFER, self.fbo)
        glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, src, 0)
        glBindTexture(GL_TEXTURE_2D, dst)
        glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, w, h)

    def passes(self, prefix):
        names = []
        for n in [prefix] + [f"{prefix}{i}" for i in range(1, 100)]:
            if n in self.programs:
                names.append(n)
            for suf in "abcdefghijklmnopqrstuvwxyz":
                if f"{n}_{suf}" in self.programs:
                    names.append(f"{n}_{suf}")
        return names

    def render_frame(self, sc, frame):
        self.compute_uniforms(sc, frame)
        # clears
        for i in range(16):
            if self.clears.get(i, True):
                col = self.clear_colors.get(i, [0, 0, 0, 0] if i != 1 else [1, 1, 1, 1])
                if i == 0 and i not in self.clear_colors:
                    col = list(sc.get("fogColor", (0.6, 0.7, 0.9))) + [1.0]
                for t in self.tex[i]:
                    self.fbo_bind([t]); glClearColor(*col); glClear(GL_COLOR_BUFFER_BIT)
        for img in self.images.values():
            if img["clear"]:
                glClearTexImage(img["tex"], 0, img["fmt"], img["type"], None)
        # shadow
        if "shadow" in self.programs:
            prog = self.programs["shadow"]
            R = self.shadow_res
            self.fbo_bind([self.shadowcolor[0], self.shadowcolor[1]][:max(1, len(prog.targets))], self.shadowtex0)
            glViewport(0, 0, R, R)
            glClearColor(1, 1, 1, 1); glClearDepth(1.0); glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT)
            glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL); glDepthMask(GL_TRUE)
            self.set_matrices(self.smv_mv, self.sproj)
            self.bind_program(prog)
            self.draw_mesh(self.vbo_o, len(self.opaque), None)
            self.copy_depth(self.shadowtex0, self.shadowtex1, (R, R))
            wprog = self.programs.get("shadow_water", prog)
            self.fbo_bind([self.shadowcolor[0], self.shadowcolor[1]][:max(1, len(wprog.targets))], self.shadowtex0)
            glViewport(0, 0, R, R)
            glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL); glDepthMask(GL_TRUE)
            self.set_matrices(self.smv_mv, self.sproj)
            self.bind_program(wprog)
            self.draw_mesh(self.vbo_t, len(self.trans), None)
            glDisable(GL_DEPTH_TEST)
        for n in self.passes("shadowcomp"):
            self.compute_pass(n)
        for n in self.passes("prepare"):
            self.fullscreen_pass(n)
        # opaque gbuffers
        self.fbo_bind([], self.depth)
        glViewport(0, 0, self.W, self.H)
        glClearDepth(1.0); glClear(GL_DEPTH_BUFFER_BIT)
        if self.lod == "dh":
            # Distant Horizons draws its opaque LODs first, in its own depth buffer; the
            # game's terrain then goes over them.
            self.fbo_bind([], self.dh_depth0)
            glClearDepth(1.0); glClear(GL_DEPTH_BUFFER_BIT)
            self.gbuffer_pass("dh_terrain", self.vbo_lod_o, self.lod_opaque, depth=self.dh_depth0, proj=self.dh_proj)
        self.gbuffer_pass("gbuffers_terrain", self.vbo_o, len(self.opaque))
        if self.lod == "voxy":
            # Voxy draws at the end of the game's opaque terrain: its opaque LODs, then
            # its translucent ones over a copy of their depth, all before the deferred passes.
            self.fbo_bind([], self.dh_depth1)
            glClearDepth(1.0); glClear(GL_DEPTH_BUFFER_BIT)
            self.gbuffer_pass("voxy_opaque", self.vbo_lod_o, self.lod_opaque, depth=self.dh_depth1, proj=self.dh_proj)
            self.copy_depth(self.dh_depth1, self.dh_depth0, (self.W, self.H))
            self.gbuffer_pass("voxy_translucent", self.vbo_lod_w, self.lod_water, depth=self.dh_depth0, proj=self.dh_proj)
        self.draw_extras(sc, "opaque")
        # Iris: depthtex2 is copied before the solid hand is drawn, depthtex1 after it.
        self.copy_depth(self.depth, self.depth2, (self.W, self.H))
        self.draw_extras(sc, "hand")
        self.copy_depth(self.depth, self.depth1, (self.W, self.H))
        for n in self.passes("deferred"):
            self.fullscreen_pass(n)
        # translucents, sorted back to front by quad
        if len(self.trans):
            q = self.trans.reshape(-1, 4, S.STRIDE)
            centers = q[:, :, :3].mean(axis=1)
            d = np.linalg.norm(centers - np.array(sc["cam"]), axis=1)
            q = q[np.argsort(-d)].reshape(-1, S.STRIDE).copy()
            glBindBuffer(GL_ARRAY_BUFFER, self.vbo_t)
            glBufferData(GL_ARRAY_BUFFER, q.nbytes, q, GL_DYNAMIC_DRAW)
            cam = np.array(sc["cam"], np.float32)
            self.gbuffer_pass("gbuffers_water", self.vbo_t, len(q))
        if self.lod == "dh":
            # ... and its translucent LODs after the deferred passes.
            self.copy_depth(self.dh_depth0, self.dh_depth1, (self.W, self.H))
            self.gbuffer_pass("dh_water", self.vbo_lod_w, self.lod_water, depth=self.dh_depth0, proj=self.dh_proj)
        self.draw_extras(sc, "forward")
        for n in self.passes("composite"):
            self.fullscreen_pass(n)
        self.fullscreen_pass("final")
        if sc.get("autofocus"):
            self.sample_center_depth()
        # end of frame: copy flipped persistent buffers back to main
        for i in range(16):
            if self.read[i] == 1:
                if not self.clears.get(i, True):
                    glCopyImageSubData(self.tex[i][1], GL_TEXTURE_2D, 0, 0, 0, 0, self.tex[i][0], GL_TEXTURE_2D, 0, 0, 0, 0, *self.sizes[i], 1)
                self.read[i] = 0

    def sample_center_depth(self):
        """Iris autofocus (scenes with autofocus=True): the centre of depthtex2 (opaque
        depth before the hand), smoothed over frames like centerDepthSmooth."""
        glBindFramebuffer(GL_FRAMEBUFFER, self.fbo)
        for i in range(8):
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0 + i, GL_TEXTURE_2D, 0, 0)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, self.depth2, 0)
        c = float(np.frombuffer(glReadPixels(self.W // 2, self.H // 2, 1, 1, GL_DEPTH_COMPONENT, GL_FLOAT), np.float32)[0])
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, 0, 0)
        prev = getattr(self, "center_depth", None)
        self.center_depth = c if prev is None else prev + (c - prev) * 0.5

    def reset_history(self):
        """Clear persistent buffers so each scene starts like a fresh world load."""
        self.center_depth = None
        for i in range(16):
            if not self.clears.get(i, True):
                for t in self.tex[i]:
                    self.fbo_bind([t]); glClearColor(0, 0, 0, 0); glClear(GL_COLOR_BUFFER_BIT)

    def read_output(self):
        glBindFramebuffer(GL_FRAMEBUFFER, self.fbo)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, self.out_tex, 0)
        glReadBuffer(GL_COLOR_ATTACHMENT0)
        data = glReadPixels(0, 0, self.W, self.H, GL_RGBA, GL_UNSIGNED_BYTE)
        img = np.frombuffer(data, np.uint8).reshape(self.H, self.W, 4)[::-1, :, :3]
        return img

    def read_buffer(self, i):
        """Debug: read colortex i (current) as float array."""
        glBindFramebuffer(GL_FRAMEBUFFER, self.fbo)
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, self.tex[i][self.read[i]], 0)
        glReadBuffer(GL_COLOR_ATTACHMENT0)
        w, h = self.sizes[i]
        data = glReadPixels(0, 0, w, h, GL_RGBA, GL_FLOAT)
        return np.frombuffer(data, np.float32).reshape(h, w, 4)[::-1]


# ----------------------------------------------------------------------------- scenes
SCENES = {
    "leak_stone_night_dark": dict(world="leakdark", cam=(-4.5, 66.2, -4.5), target=(0.8, 65.0, 0.8), time=18000),
    "leak_planks_night_dark": dict(world="leakdark", cam=(27.5, 66.2, -4.5), target=(32.8, 65.0, 0.8), time=18000),
    "leak_glass_night_dark": dict(world="leakdark", cam=(59.5, 66.2, -4.5), target=(64.8, 65.0, 0.8), time=18000),
    "leak_door_night_dark": dict(world="leakdark", cam=(91.5, 66.2, -4.5), target=(96.8, 65.0, 0.8), time=18000),
    "leak_stairs_night_dark": dict(world="leakdark", cam=(123.5, 66.2, -4.5), target=(128.8, 65.0, 0.8), time=18000),
    "leak_slab_night_dark": dict(world="leakdark", cam=(155.5, 66.2, -4.5), target=(160.8, 65.0, 0.8), time=18000),
    "leak_opendoor_night_dark": dict(world="leakdark", cam=(187.5, 66.2, -4.5), target=(192.8, 65.0, 0.8), time=18000),
    # Sunlight leaks: closed houses without lamps, low morning sun and noon, seen from inside.
    "sunleak_stone_low": dict(world="leakdark", cam=(4.5, 65.6, 4.5), target=(1.0, 64.8, 1.0), time=800),
    "sunleak_planks_low": dict(world="leakdark", cam=(36.5, 65.6, 4.5), target=(33.0, 64.8, 1.0), time=800),
    "sunleak_stairs_low": dict(world="leakdark", cam=(132.5, 65.6, 4.5), target=(129.0, 64.8, 1.0), time=800),
    "sunleak_slab_low": dict(world="leakdark", cam=(164.5, 65.6, 4.5), target=(161.0, 64.8, 1.0), time=800),
    "sunleak_stone_noon": dict(world="leakdark", cam=(4.5, 65.6, 4.5), target=(1.0, 64.8, 1.0), time=6000),
    "sunleak_slab_noon": dict(world="leakdark", cam=(164.5, 65.6, 4.5), target=(161.0, 64.8, 1.0), time=6000),
    "leak_stone_night": dict(world="leakhouse", cam=(-4.5, 66.2, -4.5), target=(0.8, 65.0, 0.8), time=18000),
    "leak_stone_day": dict(world="leakhouse", cam=(-4.5, 66.2, -4.5), target=(0.8, 65.0, 0.8), time=6000),
    "leak_stone_in": dict(world="leakhouse", cam=(4.5, 65.6, 4.5), target=(1.0, 64.8, 1.0), time=18000),
    "leak_planks_night": dict(world="leakhouse", cam=(27.5, 66.2, -4.5), target=(32.8, 65.0, 0.8), time=18000),
    "leak_planks_day": dict(world="leakhouse", cam=(27.5, 66.2, -4.5), target=(32.8, 65.0, 0.8), time=6000),
    "leak_planks_in": dict(world="leakhouse", cam=(36.5, 65.6, 4.5), target=(33.0, 64.8, 1.0), time=18000),
    "leak_glass_night": dict(world="leakhouse", cam=(59.5, 66.2, -4.5), target=(64.8, 65.0, 0.8), time=18000),
    "leak_glass_day": dict(world="leakhouse", cam=(59.5, 66.2, -4.5), target=(64.8, 65.0, 0.8), time=6000),
    "leak_glass_in": dict(world="leakhouse", cam=(68.5, 65.6, 4.5), target=(65.0, 64.8, 1.0), time=18000),
    "leak_door_night": dict(world="leakhouse", cam=(91.5, 66.2, -4.5), target=(96.8, 65.0, 0.8), time=18000),
    "leak_door_day": dict(world="leakhouse", cam=(91.5, 66.2, -4.5), target=(96.8, 65.0, 0.8), time=6000),
    "leak_door_in": dict(world="leakhouse", cam=(100.5, 65.6, 4.5), target=(97.0, 64.8, 1.0), time=18000),
    "leak_stairs_night": dict(world="leakhouse", cam=(123.5, 66.2, -4.5), target=(128.8, 65.0, 0.8), time=18000),
    "leak_stairs_day": dict(world="leakhouse", cam=(123.5, 66.2, -4.5), target=(128.8, 65.0, 0.8), time=6000),
    "leak_stairs_in": dict(world="leakhouse", cam=(132.5, 65.6, 4.5), target=(129.0, 64.8, 1.0), time=18000),
    "leak_slab_night": dict(world="leakhouse", cam=(155.5, 66.2, -4.5), target=(160.8, 65.0, 0.8), time=18000),
    "leak_slab_day": dict(world="leakhouse", cam=(155.5, 66.2, -4.5), target=(160.8, 65.0, 0.8), time=6000),
    "leak_slab_in": dict(world="leakhouse", cam=(164.5, 65.6, 4.5), target=(161.0, 64.8, 1.0), time=18000),
    "leak_opendoor_night": dict(world="leakhouse", cam=(187.5, 66.2, -4.5), target=(192.8, 65.0, 0.8), time=18000),
    "leak_opendoor_day": dict(world="leakhouse", cam=(187.5, 66.2, -4.5), target=(192.8, 65.0, 0.8), time=6000),
    "leak_opendoor_in": dict(world="leakhouse", cam=(196.5, 65.6, 4.5), target=(193.0, 64.8, 1.0), time=18000),
    # Closed door / trapdoor with openings (DOOR_LIGHT): house 7 (oak door, windows in
    # its upper half), house 8 (acacia trapdoor in the floor over a dark cellar), and in
    # the open beside them a door and a roof of trapdoors in the sun.
    "leak_holedoor_night": dict(world="leakhouse", cam=(219.5, 66.2, -4.5), target=(224.8, 65.0, 0.8), time=18000),
    "leak_holedoor_front": dict(world="leakhouse", cam=(227.5, 66.4, -6.5), target=(227.5, 64.4, 0.0), time=18000),
    # Same framing in front of the closed door without openings and of the open door.
    "leak_door_front": dict(world="leakhouse", cam=(99.5, 66.4, -6.5), target=(99.5, 64.4, 0.0), time=18000),
    "leak_opendoor_front": dict(world="leakhouse", cam=(195.5, 66.4, -6.5), target=(195.5, 64.4, 0.0), time=18000),
    "leak_holedoor_in": dict(world="leakhouse", cam=(227.5, 65.8, 5.4), target=(227.5, 64.9, 0.2), time=18000),
    "leak_holedoor_in_close": dict(world="leakhouse", cam=(227.9, 65.4, 3.0), target=(227.4, 64.9, 0.2), time=18000),
    "leak_holedoor_night_dark": dict(world="leakdark", cam=(227.5, 66.4, -6.5), target=(227.5, 64.4, 0.0), time=18000),
    "leak_trapdoor_cellar": dict(world="leakhouse", cam=(257.3, 61.7, 5.5), target=(259.5, 60.9, 3.2), time=18000),
    "leak_trapdoor_in": dict(world="leakhouse", cam=(261.4, 66.0, 5.5), target=(259.5, 63.8, 3.5), time=18000),
    "doors_sun": dict(world="leakhouse", cam=(289.5, 68.5, -20.5), target=(289.5, 63.8, -12.5), time=6000),
    "doors_sun_close": dict(world="leakhouse", cam=(292.5, 66.3, -16.0), target=(292.5, 64.0, -12.6), time=6000),
    "noon":        dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=6000),
    "morning_forest": dict(world="overworld", cam=(-6, 76, -44), target=(-30, 70, -16), time=700),
    "forest_close": dict(world="overworld", cam=(-22, 70, -12), target=(-30, 68, -24), time=1000),
    "godrays":     dict(world="overworld", cam=(-40, 68.5, -14), target=(-12, 74, -16), time=1000),
    "sunset":      dict(world="overworld", cam=(-10, 70, 44), target=(-40, 68, 30), time=12300),
    "night":       dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=18000),
    "cave":        dict(world="overworld", cam=(25, 60.6, -3), target=(32, 59.5, -8), time=6000),
    "cave_hand":   dict(world="overworld", cam=(25, 60.6, -3), target=(32, 59.5, -8), time=6000, held=14, heldId=42),
    "cave_water":  dict(world="overworld", cam=(32, 52.6, -1), target=(27, 50, -7), time=6000),
    "water_close": dict(world="overworld", cam=(-2, 64.2, 26), target=(8, 61.5, 14), time=3500),
    "underwater":  dict(world="overworld", cam=(-7, 60.5, 27), target=(5, 61.8, 16), time=6000, eyeInWater=1,
                        fogColor=(0.05, 0.25, 0.45)),
    "underwater_up": dict(world="overworld", cam=(-7, 60.5, 27), target=(-4, 66, 21), time=4500, eyeInWater=1,
                        fogColor=(0.1, 0.3, 0.6)),
    # Deep sea bench (world "reef"): 8 blocks under the surface, sand floor 15 blocks
    # down (6 to 10 on the bank behind the camera), vanilla underwater fog color (#050533).
    # Forward, up at the surface, down at the bank, low sun, towards the island, night.
    "underwater_sea_noon": dict(world="reef", cam=(0, 55, 0), target=(20, 52.5, -8), time=6000, eyeInWater=1,
                        fogColor=(0.0196, 0.0196, 0.2), far=192.0),
    "underwater_sea_up": dict(world="reef", cam=(0, 55, 0), target=(2.2, 62.5, -2.0), time=4500, eyeInWater=1,
                        fogColor=(0.0196, 0.0196, 0.2), far=192.0),
    "underwater_sea_down": dict(world="reef", cam=(0, 55, 0), target=(-6, 49, 9), time=6000, eyeInWater=1,
                        fogColor=(0.0196, 0.0196, 0.2), far=192.0),
    "underwater_sea_low": dict(world="reef", cam=(0, 55, 0), target=(-20, 58.5, 2), time=11300, eyeInWater=1,
                        fogColor=(0.0196, 0.0196, 0.2), far=192.0),
    "underwater_sea_shore": dict(world="reef", cam=(0, 55, 0), target=(20, 60.5, -5), time=4500, eyeInWater=1,
                        fogColor=(0.0196, 0.0196, 0.2), far=192.0),
    "underwater_sea_night": dict(world="reef", cam=(0, 55, 0), target=(6, 49, -10), time=18000, eyeInWater=1,
                        fogColor=(0.0196, 0.0196, 0.2), far=192.0),
    "waterfall":   dict(world="overworld", cam=(5, 67, 34), target=(10, 66, 27), time=4000),
    "night_sky":   dict(world="overworld", cam=(-8, 74, 40), target=(20, 120, 0), time=18000, cold=1.0),
    "night_wide":  dict(world="overworld", cam=(-8, 74, 40), target=(30, 92, -20), time=20000, cold=1.0),
    # Night look (NIGHT_STYLE): the moon rising over the lake (moon and its reflection in
    # view), a low moon from the side (moonlit faces against shadowed ones), the same
    # landscape against the moon (backlit), and the night scene under a new moon and a
    # quarter moon (moonPhase: 0 full, 2 last quarter, 4 new).
    "night_moonrise": dict(world="overworld", cam=(-30, 74, 30), target=(30, 70, 44), time=14500),
    "night_side":  dict(world="overworld", cam=(5, 74, -40), target=(0, 66, 10), time=21000),
    "night_backlit": dict(world="overworld", cam=(40, 74, 20), target=(0, 72, 15), time=21000),
    "night_new":   dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=18000, moonPhase=4),
    "night_quarter": dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=18000, moonPhase=2),
    "sunset_sky":  dict(world="overworld", cam=(-8, 74, 40), target=(-60, 84, 20), time=12600),
    "sunrise":     dict(world="overworld", cam=(-8, 74, 40), target=(60, 80, 30), time=23300),
    "rainbow":     dict(world="overworld", cam=(-8, 74, 40), target=(-60, 86, 20), time=2200, wet=1.0),
    "end_portal":  dict(world="overworld", cam=(4, 68.5, 36), target=(8.5, 65.5, 31), time=4000),
    "rain_ground": dict(world="overworld", cam=(12, 68.5, 44), target=(2, 64, 30), time=6000, rain=1.0),
    "sky_day":     dict(world="overworld", cam=(-8, 74, 40), target=(30, 110, -20), time=4000),
    "sky_evening": dict(world="overworld", cam=(-8, 74, 40), target=(-60, 90, 20), time=11800),
    "storm":       dict(world="overworld", cam=(-8, 74, 40), target=(30, 95, -20), time=6000, rain=1.0, thunder=1.0),
    # Cumulus lit from behind the viewer (afternoon sun in the west, looking east), and the
    # sky opposite a setting sun: lit tops against shaded bases, warm light against cool shade.
    "clouds_frontlit": dict(world="overworld", cam=(-8, 74, 40), target=(60, 96, 10), time=8500),
    "clouds_dusk_east": dict(world="overworld", cam=(-8, 74, 40), target=(60, 92, 30), time=12200),
    # Night clouds without a moon (new moon): dark shapes against the stars.
    # Night clouds against the moon (full moon, ~40 degrees up): silver edges.
    "clouds_moon": dict(world="overworld", cam=(-8, 74, 40), target=(-43, 103, 68), time=20000, cold=1.0),
    "clouds_newmoon": dict(world="overworld", cam=(-8, 74, 40), target=(30, 92, -20), time=20000, cold=1.0, moonPhase=4),
    "rain_lake":   dict(world="overworld", cam=(-10, 68, 36), target=(5, 61, 18), time=6000, rain=1.0),
    "rain_water_close": dict(world="overworld", cam=(-2, 64.2, 27), target=(4, 62, 20), time=6000, rain=1.0),
    "lake_house":  dict(world="overworld", cam=(4, 66, 32), target=(14, 65, 22), time=4000),
    "sea_glint":   dict(world="sea", cam=(-30, 100, 10), target=(0, 62, 0), time=9500, lookGlint=True, far=256.0),
    "sea_far":     dict(world="sea", cam=(-30, 100, 10), target=(0, 62, 0), time=9500, lookGlint=True, far=256.0,
                        coordOffset=(300000.0, 0.0, -800000.0)),
    "sea_low":     dict(world="sea", cam=(-60, 64.5, 20), target=(40, 70, -30), time=11000, far=256.0),
    "nether":      dict(world="nether", cam=(-20, 44, -20), target=(10, 34, 10), time=6000, fogColor=(0.33, 0.04, 0.03)),
    "end":         dict(world="end", cam=(-30, 70, -30), target=(0, 66, 0), time=6000, fogColor=(0.06, 0.04, 0.08)),
    "nether_soul": dict(world="nether", cam=(-20, 44, -20), target=(10, 34, 10), time=6000, fogColor=(0.106, 0.278, 0.271)),
    "in_lava":     dict(world="nether", cam=(5, 29.5, 15), target=(10, 29, 20), time=6000, fogColor=(0.6, 0.1, 0.0), eyeInWater=2),
    "in_snow":     dict(world="overworld", cam=(-8, 74, 40), target=(30, 74, -20), time=6000, fogColor=(0.62, 0.73, 0.89), eyeInWater=3),
    "nether_glow": dict(world="nether", cam=(-14, 42, 4), target=(-6, 40, -4), time=6000, fogColor=(0.33, 0.04, 0.03)),
    "nether_lava": dict(world="nether", cam=(-12, 36, 30), target=(5, 30, 15), time=6000, fogColor=(0.33, 0.04, 0.03)),
    # Wide Nether cavern (scene.nethercave, NETHER_STYLE bench), vanilla biome fog colours:
    # nether wastes 0x330808, crimson forest 0x330303, warped forest 0x1A051A, soul sand
    # valley 0x1B4745, basalt deltas 0x685F70. Vista over the lava ocean to pillars at
    # several distances; the ceiling above the ocean; the lava surface up close; block
    # lights (shroomlight, soul fire, glowstone, raised lava pool) on the bank.
    "nc_vista":    dict(world="nethercave", cam=(-30, 52, -30), target=(30, 42, 30), time=6000, fogColor=(0.2, 0.031, 0.031)),
    "nc_crimson":  dict(world="nethercave", cam=(-30, 52, -30), target=(30, 42, 30), time=6000, fogColor=(0.2, 0.012, 0.012)),
    "nc_warped":   dict(world="nethercave", cam=(-30, 52, -30), target=(30, 42, 30), time=6000, fogColor=(0.102, 0.02, 0.102)),
    "nc_soul":     dict(world="nethercave", cam=(-30, 52, -30), target=(30, 42, 30), time=6000, fogColor=(0.106, 0.278, 0.271)),
    "nc_basalt":   dict(world="nethercave", cam=(-30, 52, -30), target=(30, 42, 30), time=6000, fogColor=(0.408, 0.373, 0.439)),
    "nc_ceiling":  dict(world="nethercave", cam=(8, 38, 18), target=(34, 70, 40), time=6000, fogColor=(0.2, 0.031, 0.031)),
    "nc_lava":     dict(world="nethercave", cam=(-2, 36, -6), target=(-10, 30, 6), time=6000, fogColor=(0.2, 0.031, 0.031)),
    "nc_lights":   dict(world="nethercave", cam=(-8, 38, -7), target=(-15, 33, -16), time=6000, fogColor=(0.2, 0.031, 0.031)),
    "end_flash":   dict(world="end", cam=(-30, 70, -30), target=(0, 80, 0), time=6000, fogColor=(0.06, 0.04, 0.08),
                        endFlash=1.0, flashDir=(0.45, 0.55, 0.6)),
    "dragon_death": dict(world="end", cam=(-22, 70, -22), target=(0, 77, 0), time=6000, fogColor=(0.06, 0.04, 0.08),
                         extras="dragon_death", death=0.45),
    "dragon_death_late": dict(world="end", cam=(-22, 70, -22), target=(0, 77, 0), time=6000, fogColor=(0.06, 0.04, 0.08),
                         extras="dragon_death", death=0.85),
    "dragon_death_far": dict(world="end", cam=(-55, 76, -40), target=(0, 76, 0), time=6000, fogColor=(0.06, 0.04, 0.08),
                         extras="dragon_death", death=0.7),
    "dragon_close_10": dict(world="end", cam=(-13, 82, -7), target=(0, 78, 1), time=6000, fogColor=(0.06, 0.04, 0.08),
                         extras="dragon_death", death=0.1),
    "dragon_close_40": dict(world="end", cam=(-13, 82, -7), target=(0, 78, 1), time=6000, fogColor=(0.06, 0.04, 0.08),
                         extras="dragon_death", death=0.4),
    "dragon_close_75": dict(world="end", cam=(-13, 82, -7), target=(0, 78, 1), time=6000, fogColor=(0.06, 0.04, 0.08),
                         extras="dragon_death", death=0.75),
    "rain_drops":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 66, 30), time=6000, rain=1.0, extras="rain"),
    "rain_storm":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 66, 30), time=6000, rain=1.0, thunder=1.0, extras="rain"),
    "splash_only": dict(world="overworld", cam=(12, 66.6, 44), target=(8, 65.6, 39), time=6000, rain=1.0, extras="rain",
                        skip=("gbuffers_weather",)),
    "puddles_10":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 64, 30), time=6000, rain=1.0, wet=0.25),
    "puddles_50":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 64, 30), time=6000, rain=1.0, wet=0.55),
    "lens_exit_05": dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=6000, lens=0.87),
    "lens_exit_2": dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=6000, lens=0.57),
    "lens_exit_5": dict(world="overworld", cam=(-8, 72, 40), target=(10, 64, 10), time=6000, lens=0.25),
    "puddles_after": dict(world="overworld", cam=(12, 68.5, 44), target=(2, 64, 30), time=6000, rain=0.0, wet=0.05, puddles=0.55),
    "rain_start":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 64, 30), time=6000, rain=1.0, wet=0.3, extras="rain"),
    # Rain sheets and splash particles over the lake and the ground (near drops, impacts
    # on the water, puddles): the case the player sees, at noon, dusk and night.
    "rain_lake_drops": dict(world="overworld", cam=(-10, 68, 36), target=(5, 61, 18), time=6000, rain=1.0, extras="rain", splashY=62.9),
    "rain_lake_low":   dict(world="overworld", cam=(-2, 64.2, 27), target=(4, 62, 20), time=6000, rain=1.0, extras="rain", splashY=62.9),
    "rain_lake_dusk":  dict(world="overworld", cam=(-10, 68, 36), target=(5, 61, 18), time=12800, rain=1.0, extras="rain", splashY=62.9),
    "rain_lake_low_dusk": dict(world="overworld", cam=(-2, 64.2, 27), target=(4, 62, 20), time=12800, rain=1.0, extras="rain", splashY=62.9),
    "rain_lake_night": dict(world="overworld", cam=(-10, 68, 36), target=(5, 61, 18), time=18000, rain=1.0, extras="rain", splashY=62.9),
    "rain_drops_dusk": dict(world="overworld", cam=(12, 68.5, 44), target=(2, 66, 30), time=12800, rain=1.0, extras="rain"),
    "rain_puddles_drops": dict(world="overworld", cam=(12, 66.6, 44), target=(6, 64.6, 36), time=6000, rain=1.0, wet=1.0, extras="rain"),
    "rain_night":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 66, 30), time=18000, rain=1.0, extras="rain"),
    "snow_fall":   dict(world="overworld", cam=(12, 68.5, 44), target=(2, 66, 30), time=6000, rain=1.0, extras="rain", sheet="snow"),
    "rt_lake_down": dict(world="overworld", cam=(2, 63.4, 26), target=(9, 61.5, 18), time=4000),
    "glass_house": dict(world="overworld", cam=(6, 66.5, 29), target=(14, 65.5, 25.2), time=4000),
    "glass_evening": dict(world="overworld", cam=(20.5, 66.0, 29), target=(15, 65.5, 25.2), time=11500),
    "dof_near":    dict(world="overworld", cam=(6, 66.5, 29), target=(14, 65.5, 25.2), time=4000, focus=4.0),
    # Depth of field (--set DOF). "dofprops" places entity boxes relative to the camera
    # (distance ahead, right, up, half width, half height) and the first-person arm.
    # autofocus: centerDepthSmooth follows the centre of depthtex2 like Iris (DOF_FOCUS_MODE=0).
    "dof_portrait": dict(world="overworld", cam=(2, 71, 40), target=(-30, 67, -10), time=4000,
                         extras="dofprops", boxes=[(2.5, 0.0, 0.0, 0.35, 0.6)], autofocus=True),
    "dof_far":     dict(world="overworld", cam=(2, 71, 40), target=(-30, 67, -10), time=4000,
                        extras="dofprops", boxes=[(1.3, -0.55, 0.0, 0.12, 1.5), (1.8, 0.7, -0.55, 0.2, 0.2)], autofocus=True),
    "dof_hand":    dict(world="overworld", cam=(6, 66.5, 29), target=(14, 65.5, 25.2), time=4000,
                        extras="dofprops", hand=True, autofocus=True),
    "dof_bokeh":   dict(world="overworld", cam=(24.5, 60.4, -1.5), target=(33, 59.5, -9), time=18000,
                        extras="dofprops", boxes=[(1.6, 0.0, 0.0, 0.15, 0.4)], autofocus=True),
    "dof_bokeh_mv": dict(world="overworld", cam=(24.5, 60.4, -1.5), target=(33, 59.5, -9), time=18000,
                         extras="dofprops", boxes=[(1.6, 0.0, 0.0, 0.15, 0.4)], autofocus=True, camVel=(0.12, 0.0, 0.0)),
    "dof_window":  dict(world="overworld", cam=(15.5, 67.0, 23.5), target=(-20, 66.4, 23.5), time=4000, autofocus=True),
    "dof_lake":    dict(world="overworld", cam=(7, 67.5, 31), target=(-2, 58, 21), time=4000, autofocus=True),
    "dof_near_mv": dict(world="overworld", cam=(6, 66.5, 29), target=(14, 65.5, 25.2), time=4000, focus=4.0, camVel=(0.12, 0.0, 0.0)),
    # Path tracing right after a camera move: 23 frames from the first pose, one from the second.
    "pt_move_cave": dict(world="overworld", cam=(26.2, 60.6, -2.2), target=(32, 59.3, -9), time=6000,
                         moveFrom=((25, 60.6, -3), (32, 59.5, -8), 23)),
    "pt_move_house": dict(world="overworld", cam=(5.2, 66.3, 30.5), target=(14, 65.3, 23.5), time=4000,
                          moveFrom=((6, 66.5, 29), (14, 65.5, 25.2), 23)),
    "motion_pan":  dict(world="overworld", cam=(6, 66.5, 29), target=(14, 65.5, 25.2), time=4000, camVel=(0.0, 0.0, 0.35)),
    # Lightning: the vanilla bolt is drawn (scene.bolt) from its strike point "bolt"
    # (relative to the camera); "boltAge" = its age at the last of 24 frames (--frames 24).
    # Strokes of this bolt with LIGHTNING_STYLE 1: 0, 71, 170 and 233 ms.
    # bolt_0: first return stroke, bolt_1: between two strokes, bolt_2: second stroke,
    # bolt_3: afterglow of the flash.
    "bolt_0":      dict(world="overworld", cam=(12, 68.5, 44), target=(2, 69, 30), time=6000, rain=1.0, thunder=1.0, extras="rain+bolt",
                        bolt=(-16.0, -4.0, -22.0), t0=10.00400, boltAge=0.008),
    "bolt_1":      dict(world="overworld", cam=(12, 68.5, 44), target=(2, 69, 30), time=6000, rain=1.0, thunder=1.0, extras="rain+bolt",
                        bolt=(-16.0, -4.0, -22.0), t0=10.04945, boltAge=0.045),
    "bolt_2":      dict(world="overworld", cam=(12, 68.5, 44), target=(2, 69, 30), time=6000, rain=1.0, thunder=1.0, extras="rain+bolt",
                        bolt=(-16.0, -4.0, -22.0), t0=10.09491, boltAge=0.078),
    "bolt_3":      dict(world="overworld", cam=(12, 68.5, 44), target=(2, 69, 30), time=6000, rain=1.0, thunder=1.0, extras="rain+bolt",
                        bolt=(-16.0, -4.0, -22.0), t0=10.14036, boltAge=0.30),
    # The same strike at night, first stroke.
    "bolt_night":  dict(world="overworld", cam=(12, 68.5, 44), target=(2, 69, 30), time=18000, rain=1.0, thunder=1.0, extras="rain+bolt",
                        bolt=(-16.0, -4.0, -22.0), t0=10.00400, boltAge=0.008),
    # Landscape lit by a strike behind the hill, seen from above (direction of the light,
    # shadows away from it), day and night.
    "storm_bolt":  dict(world="overworld", cam=(-8, 74, 40), target=(30, 80, -20), time=6000, rain=1.0, thunder=1.0, extras="bolt",
                        bolt=(52.0, -10.0, -52.0), t0=10.004, boltAge=0.008),
    "storm_bolt_night": dict(world="overworld", cam=(-8, 74, 40), target=(30, 80, -20), time=18000, rain=1.0, thunder=1.0, extras="bolt",
                        bolt=(52.0, -10.0, -52.0), t0=10.004, boltAge=0.008),
    # A strike far away (about 220 blocks), in the rain.
    "storm_bolt_far": dict(world="overworld", cam=(-8, 74, 40), target=(30, 95, -20), time=6000, rain=1.0, thunder=1.0, extras="bolt",
                        bolt=(150.0, -10.0, -160.0), t0=10.004, boltAge=0.008),
    # Discharge inside the cloud deck (STORM_LIGHTNING, style 1 schedule: one starts at 12.96 s).
    "storm_sheet": dict(world="overworld", cam=(-8, 74, 40), target=(30, 95, -20), time=18000, rain=1.0, thunder=1.0, t0=12.59),
    # Far terrain (Distant Horizons emulated: dh_* programs, dhDepthTex, dhProjection).
    "lod_valley":  dict(world="overworld", cam=(6, 110, 29), target=(-300, 60, -160), time=4000, far=72.0, lod=True),
    "lod_sunset":  dict(world="overworld", cam=(6, 110, 29), target=(-300, 80, 60), time=11800, far=72.0, lod=True),
    "lod_lake":    dict(world="overworld", cam=(-330, 92, -60), target=(-470, 60, -120), time=3000, far=72.0, lod=True),
    "lod_dawn":    dict(world="overworld", cam=(-330, 92, -60), target=(-470, 60, -120), time=450, far=72.0, lod=True),
    "lod_storm":   dict(world="overworld", cam=(6, 110, 29), target=(-300, 60, -160), time=6000, rain=1.0, thunder=1.0, far=72.0, lod=True),
    "lod_night":   dict(world="overworld", cam=(6, 110, 29), target=(-300, 90, -160), time=18000, far=72.0, lod=True),
    "lod_relief":  dict(world="overworld", cam=(1500, 330, -650), target=(1500, 180, -1400), time=11300, far=72.0, lod=True),
    # The same far terrain through Voxy (voxy.json and its two patches).
    "voxy_relief": dict(world="overworld", cam=(1500, 330, -650), target=(1500, 180, -1400), time=11300, far=72.0, lod="voxy"),
    "voxy_valley": dict(world="overworld", cam=(6, 110, 29), target=(-300, 60, -160), time=4000, far=72.0, lod="voxy"),
    "voxy_lake":   dict(world="overworld", cam=(-330, 92, -60), target=(-470, 60, -120), time=3000, far=72.0, lod="voxy"),
    "voxy_sunset": dict(world="overworld", cam=(6, 110, 29), target=(-300, 80, 60), time=11800, far=72.0, lod="voxy"),
    "sea_dawn":    dict(world="sea", cam=(-60, 64.5, 20), target=(-160, 62, 26), time=450, far=256.0),
    "sea_sunset":  dict(world="sea", cam=(-60, 64.5, 20), target=(-160, 62, 26), time=11900, far=256.0),
    "end_void":    dict(world="end", cam=(30, 66, 30), target=(75, 40, 75), time=6000, fogColor=(0.06, 0.04, 0.08)),
    # The ringed planet of the End sky (END_PLANET, direction (-0.81, 0.5, 0.30)): over the
    # pillars from the island, through a spyglass-like zoom ("fov"), and low over the void
    # from the western edge of the island.
    "end_planet":  dict(world="end", cam=(30, 68, -10), target=(-51.4, 104, 19.6), time=6000, fogColor=(0.06, 0.04, 0.08)),
    "end_planet_zoom": dict(world="end", cam=(30, 68, -10), target=(-51.4, 118, 19.6), time=6000, fogColor=(0.06, 0.04, 0.08), fov=24.0),
    "end_planet_void": dict(world="end", cam=(-36, 64, 14), target=(-117.4, 80, 43.6), time=6000, fogColor=(0.06, 0.04, 0.08)),
    # Biome water colors: the lake seen from its shore (shallow steps down to ~9 blocks),
    # and the sea from a cliff, under the vanilla water tints of a few biomes.
    "biome_plains": dict(world="overworld", cam=(-12, 69, 36), target=(2, 60, 20), time=5000, waterTint="plains"),
    "biome_swamp":  dict(world="overworld", cam=(-12, 69, 36), target=(2, 60, 20), time=5000, waterTint="swamp"),
    "biome_warm":   dict(world="overworld", cam=(-12, 69, 36), target=(2, 60, 20), time=5000, waterTint="warm_ocean"),
    "biome_cold":   dict(world="overworld", cam=(-12, 69, 36), target=(2, 60, 20), time=5000, waterTint="cold_ocean"),
    "biome_mangrove": dict(world="overworld", cam=(-12, 69, 36), target=(2, 60, 20), time=5000, waterTint="mangrove"),
    "biome_savanna": dict(world="overworld", cam=(-12, 69, 36), target=(2, 60, 20), time=5000, waterTint="savanna_be"),
    "sea_cliff_plains": dict(world="sea", cam=(-20, 82, 30), target=(20, 58, -10), time=5000, far=256.0, waterTint="plains"),
    "sea_cliff_warm": dict(world="sea", cam=(-20, 82, 30), target=(20, 58, -10), time=5000, far=256.0, waterTint="warm_ocean"),
    "sea_cliff_cold": dict(world="sea", cam=(-20, 82, 30), target=(20, 58, -10), time=5000, far=256.0, waterTint="cold_ocean"),
    # Waves: close up looking down at a shallow shore, and at a grazing angle (swell + clouds).
    "waves_close": dict(world="overworld", cam=(-4, 64.0, 28), target=(2, 61.9, 23), time=5000),
    # Close water looking towards a low sun from the shore (white streaks seen in game).
    "water_sun_close": dict(world="overworld", cam=(6, 64.0, 23), target=(1, 61.9, 21.5), time=11300),
    # The same shore 2.6 blocks above the water, looking down ~33 degrees (as in the screenshot).
    "water_sun_down": dict(world="overworld", cam=(6, 65.5, 23), target=(0, 61.5, 21.5), time=11300),
    # Open sea lit by a low sun, looking down at the ripples near the camera (cyan crests).
    "sea_sun_down": dict(world="sea", cam=(-60, 65.6, 20), target=(-66, 61.6, 20.75), time=12000, far=256.0),
    "waves_grazing": dict(world="sea", cam=(-60, 63.6, 20), target=(40, 64.5, -10), time=5000, far=256.0),
    # Glass at a grazing angle: the pane must mirror the sky and the clouds.
    "glass_grazing": dict(world="overworld", cam=(23.0, 66.4, 29.4), target=(12.5, 66.2, 26.2), time=5000),
    # Shadow lab (world "lab"): penumbra growth along a 24-block tower, a fence (thin casters),
    # block steps and contact at the foot of posts, an inside corner (acne), a round tree
    # (dappled light, backlit leaves), a cave mouth (light leaks), stained glass tint.
    "lab_tower":   dict(world="lab", cam=(-8, 76, 4), target=(14, 68, -14), time=11000),
    "lab_fence_top": dict(world="lab", cam=(9.0, 73.5, -17.5), target=(9.5, 69, -14.6), time=9000),
    "lab_contact": dict(world="lab", cam=(9, 71.2, 1.5), target=(10, 69.5, -6), time=9000),
    "lab_wall_am": dict(world="lab", cam=(5, 72.5, -14), target=(-2, 69.5, -22), time=2000),
    "lab_noon":    dict(world="lab", cam=(9, 72.0, 2.5), target=(10, 69, -6), time=6000),
    "lab_sunset":  dict(world="lab", cam=(-8, 74, 4), target=(14, 68, -14), time=12100),
    "lab_tree":    dict(world="lab", cam=(10, 72, -12), target=(18, 68.5, -22), time=9000),
    "lab_tree_back": dict(world="lab", cam=(21, 70.5, -14), target=(16, 72, -20), time=11500),
    "lab_cave_mouth": dict(world="lab", cam=(33, 67.6, -25), target=(47, 67.2, -25), time=1000),
    # Straight down on the shadow of the 24-block tower, 4 to 18 blocks from its foot
    # (penumbra growth; 6 blocks above the ground: ~0.0117 block per pixel at 720p).
    "lab_pen04": dict(world="lab", cam=(4.052, 75.0, -7.136), target=(4.052, 69.0, -7.336), time=10000),
    "lab_pen10": dict(world="lab", cam=(9.380, 75.0, -9.890), target=(9.380, 69.0, -10.090), time=10000),
    "lab_pen14": dict(world="lab", cam=(12.932, 75.0, -11.726), target=(12.932, 69.0, -11.926), time=10000),
    "lab_pen18": dict(world="lab", cam=(16.484, 75.0, -13.562), target=(16.484, 69.0, -13.762), time=10000),
    "lab_glass_tint": dict(world="lab", cam=(12.6, 67.2, 23.6), target=(15.5, 65, 21.5), time=1500),
    # Interior lighting (world "room"): sunlight through plain glass windows into a closed
    # room, no block light. White walls and a plank floor (house A), plank walls (house B).
    "interior_morning": dict(world="room", cam=(2.0, 65.6, 6.8), target=(9.0, 64.6, 2.5), time=2500),
    "interior_morning_back": dict(world="room", cam=(8.6, 65.6, 6.6), target=(1.5, 65.0, 2.0), time=2500),
    "interior_evening": dict(world="room", cam=(2.0, 65.6, 7.0), target=(9.5, 64.6, 3.5), time=11600),
    "interior_evening_window": dict(world="room", cam=(8.6, 65.6, 6.6), target=(0.5, 65.6, 4.0), time=11600),
    "cabin_morning": dict(world="room", cam=(2.0, 65.6, -13.2), target=(9.0, 64.6, -17.5), time=2500),
    # Specular (world "gallery"): a closed room with a polished floor, a west window and
    # metal blocks (vanilla and LabPBR) against the east wall; the same outside (patio).
    "gallery_in": dict(world="gallery", cam=(7.2, 66.6, 4.5), target=(0.0, 64.6, 4.0), time=4000),
    "gallery_noon": dict(world="gallery", cam=(7.2, 66.6, 4.5), target=(0.0, 64.6, 4.0), time=6000),
    "gallery_evening": dict(world="gallery", cam=(7.2, 66.6, 4.5), target=(0.0, 64.6, 4.0), time=11300),
    "gallery_metals": dict(world="gallery", cam=(3.0, 66.4, 4.0), target=(8.0, 65.3, 4.0), time=4000),
    "gallery_metals_eve": dict(world="gallery", cam=(3.0, 66.4, 4.0), target=(8.0, 65.3, 4.0), time=11300),
    "gallery_night": dict(world="gallery_lit", cam=(7.2, 66.6, 4.5), target=(0.0, 64.6, 4.0), time=18000),
    "gallery_out": dict(world="gallery", cam=(4.5, 66.8, 12.2), target=(4.5, 65.0, 19.5), time=4000),
    "gallery_out_eve": dict(world="gallery", cam=(4.5, 66.8, 12.2), target=(4.5, 65.0, 19.5), time=11300),
    "gallery_rain": dict(world="gallery", cam=(7.2, 66.6, 4.5), target=(0.0, 64.6, 4.0), time=6000, rain=1.0, wet=1.0),
    # Colour bleeding (world "cornell"): red and green walls, white floor and ceiling.
    # Morning sun through the skylight onto the red wall; noon sun onto the white floor;
    # night with a lantern against the red wall; the free-standing walls outside.
    "cornell_sun": dict(world="cornell", cam=(4.5, 66.2, 8.6), target=(4.0, 65.0, 0.5), time=1000),
    "cornell_noon": dict(world="cornell", cam=(4.5, 66.2, 8.6), target=(4.0, 65.0, 0.5), time=6000),
    "cornell_lamp": dict(world="cornell_lit", cam=(4.5, 66.2, 8.6), target=(4.0, 65.0, 0.5), time=18000),
    "cornell_out": dict(world="cornell", cam=(4.0, 67.5, 24.5), target=(4.0, 64.0, 16.0), time=1000),
    "cornell_out_eve": dict(world="cornell", cam=(4.0, 67.5, 24.5), target=(4.0, 64.0, 16.0), time=11000),
    # Right after a camera move (23 frames from the first pose, one from the second):
    # history reprojection and disocclusions of the indirect light.
    "cornell_move": dict(world="cornell", cam=(5.6, 66.0, 7.4), target=(3.0, 65.0, 0.5), time=1000,
                         moveFrom=((4.5, 66.2, 8.6), (4.0, 65.0, 0.5), 23)),
    # Low sun mirrored by the patio floor, then by the top of the LabPBR chrome block.
    "gallery_glint": dict(world="gallery", cam=(9.6, 66.8, 14.7), target=(4.5, 65.0, 16.0), time=11300, lookGlint=True),
    "gallery_glint_chrome": dict(world="gallery", cam=(11.7, 67.8, 18.2), target=(6.5, 66.0, 19.5), time=11300, lookGlint=True),
    "gallery_glint_wet": dict(world="gallery", cam=(9.6, 66.8, 14.7), target=(4.5, 65.0, 16.0), time=11300, lookGlint=True,
                              rain=0.0, wet=0.05, puddles=0.6),
    # Sunbeams in a room (world "beamroom"): west and east windows, an oak door with
    # windows in the south wall, a hole in the roof, a glossy marble floor that mirrors
    # the patch of sun back into the room ("beamroom_planks": the same on planks).
    "beam_evening": dict(world="beamroom", cam=(11.0, 65.6, 8.5), target=(0.5, 65.5, 5.0), time=11600),
    "beam_evening_side": dict(world="beamroom", cam=(6.0, 65.6, 9.4), target=(6.0, 65.2, 0.5), time=11600),
    "beam_evening_planks": dict(world="beamroom_planks", cam=(6.0, 65.6, 9.4), target=(6.0, 65.2, 0.5), time=11600),
    "beam_reflect": dict(world="beamroom", cam=(2.0, 65.8, 1.5), target=(10.0, 66.0, 6.0), time=11600),
    "beam_reflect_planks": dict(world="beamroom_planks", cam=(2.0, 65.8, 1.5), target=(10.0, 66.0, 6.0), time=11600),
    "beam_afternoon": dict(world="beamroom", cam=(6.0, 65.6, 9.4), target=(6.0, 65.2, 0.5), time=10000),
    "beam_wet": dict(world="beamroom", cam=(6.0, 65.6, 9.4), target=(6.0, 65.2, 0.5), time=10000, rain=0.0, wet=0.8),
    "beam_morning": dict(world="beamroom", cam=(1.5, 65.6, 8.5), target=(11.5, 65.5, 4.5), time=1000),
    "beam_noon": dict(world="beamroom", cam=(3.0, 65.6, 2.0), target=(7.0, 64.6, 9.0), time=6000),
    "beam_noon_door": dict(world="beamroom", cam=(9.5, 65.6, 3.5), target=(5.5, 64.8, 9.6), time=5000),
    "beam_noon_hole": dict(world="beamroom", cam=(10.5, 65.4, 8.5), target=(7.5, 65.5, 2.0), time=6000),
    # Lamps at night (world "lamps"): lamp posts, a torch and a sea lantern on a wall, a
    # lantern behind a window; clear air, rain, wet air after the rain.
    "lamps_night": dict(world="lamps", cam=(2.0, 65.6, 8.0), target=(0.0, 65.4, -20.0), time=18000),
    "lamps_rain": dict(world="lamps", cam=(2.0, 65.6, 8.0), target=(0.0, 65.4, -20.0), time=18000, rain=1.0),
    "lamps_rain_drops": dict(world="lamps", cam=(2.0, 65.6, 8.0), target=(0.0, 65.4, -20.0), time=18000, rain=1.0, extras="rain"),
    "lamps_humid": dict(world="lamps", cam=(2.0, 65.6, 8.0), target=(0.0, 65.4, -20.0), time=18000, rain=0.0, wet=1.0),
    # Shadows of the block light (BLOCKLIGHT_SHADOWS / RT_BLOCKLIGHT): a torch behind
    # pillars, a glowstone in the ceiling, red stained glass, an L corridor lit around a corner.
    # Emitter showcase (world "lights", BLOCKLIGHT_STYLE): small sources on the ground,
    # lamp blocks side by side (color mixing), a house lit from inside; by day too.
    "lights_row":  dict(world="lights", cam=(-3.5, 68.0, 5.5), target=(-3.5, 63.5, -9.0), time=18000),
    "lights_blocks": dict(world="lights", cam=(-0.5, 66.6, -8.5), target=(-0.5, 64.2, -16.5), time=18000),
    "lights_close": dict(world="lights", cam=(-15.6, 65.3, -12.4), target=(-15.5, 64.4, -16.0), time=18000),
    "lights_house": dict(world="lights", cam=(23.5, 65.6, 0.5), target=(29.5, 65.0, -0.5), time=18000),
    "lights_day":  dict(world="lights", cam=(-3.5, 68.0, 5.5), target=(-3.5, 63.5, -9.0), time=6000),
    # Natural cave (world "cavern", CAVE_STYLE / BLOCKLIGHT_STYLE): unlit, lit by three
    # torches, a lit furnace seen up close (with one torch further away).
    "cavern_dark": dict(world="cavern", cam=(-9.0, 50.6, 1.0), target=(6.0, 49.5, -3.0), time=6000),
    "cavern_torches": dict(world="cavern_torches", cam=(-9.0, 50.6, 1.0), target=(6.0, 49.5, -3.0), time=6000),
    "cavern_furnace": dict(world="cavern_furnace", cam=(-3.2, 49.9, -1.4), target=(-2.5, 49.3, -4.5), time=6000),
    "lamps_room":  dict(world="lamplab", cam=(6.5, 66.8, 6.5), target=(-3.0, 64.2, -3.0), time=18000),
    "lamps_glass": dict(world="lamplab", cam=(-4.0, 66.6, 6.8), target=(-4.0, 63.8, 0.5), time=18000),
    "lamps_glow":  dict(world="lamplab", cam=(-5.5, 66.5, 4.5), target=(4.5, 64.0, -3.5), time=18000),
    "lamps_corridor": dict(world="lamplab", cam=(13.5, 65.6, -2.6), target=(11.0, 64.4, 5.0), time=18000),
    "lamps_room_mv": dict(world="lamplab", cam=(6.0, 66.8, 6.9), target=(-3.0, 64.2, -3.0), time=18000,
                          moveFrom=((6.5, 66.8, 6.5), (-3.0, 64.2, -3.0), 23)),
    # Sunlight mirrored by the water (WATER_REFLECTED_CAUSTICS): pool with walls, a bridge, a
    # pier, an overhang and a floating box; a dry wall as control.
    "pool_evening": dict(world="poolside", cam=(-5.5, 64.8, -5.0), target=(7.0, 64.2, 1.0), time=11300),
    "pool_morning": dict(world="poolside", cam=(34.5, 64.8, 6.0), target=(23.0, 64.2, 0.0), time=700),
    "pool_noon":   dict(world="poolside", cam=(-5.5, 64.8, -5.0), target=(7.0, 64.2, 1.0), time=6000),
    "pool_bridge": dict(world="poolside", cam=(-4.0, 63.4, -5.5), target=(1.0, 64.0, 1.5), time=11300),
    "pool_night":  dict(world="poolside", cam=(-5.5, 64.8, -5.0), target=(7.0, 64.2, 1.0), time=18000),
    "pool_rain":   dict(world="poolside", cam=(-5.5, 64.8, -5.0), target=(7.0, 64.2, 1.0), time=11300, rain=1.0),
    "pool_dry":    dict(world="poolside", cam=(-3.0, 64.8, 13.0), target=(7.0, 64.2, 18.0), time=11300),
    # The evening scenes above lie in the shadow of a cloud (2D cloud map at t0 = 10 s): the
    # same sun with the cloud shadows off. East of the bridge, over the water: the foot of
    # the east wall and the underside of the overhang; then from under the bridge, its
    # shaded underside.
    "pool_wall":   dict(world="poolside", cam=(2.5, 64.3, 2.5), target=(7.0, 63.9, -1.5), time=11300,
                        options={"CLOUD_SHADOWS": False}),
    "pool_under":  dict(world="poolside", cam=(0.5, 63.3, -3.5), target=(0.5, 64.1, 0.5), time=11300,
                        options={"CLOUD_SHADOWS": False}),
    # Gentle swell on a large lake at dusk, 1.8 blocks above the water, looking down about
    # 30 degrees east (away from the afterglow) towards a wooded shore 30 blocks away with two
    # boats (reference framing).
    # Flowing water (WATER_FLOW_STYLE, world "cascade"): a one-block column falling from a
    # notch in a cliff onto stone steps, spreading and spilling from step to step into a
    # pool, meshed as the game does it. Seen from the front and above (as in a player's
    # screenshot), close to the foot of the column, and along the steps from the side.
    "falls":       dict(world="cascade", cam=(-7.5, 68.5, 7.5), target=(0.5, 64.0, -2.5), time=4000),
    "falls_close": dict(world="cascade", cam=(-2.6, 65.6, 1.2), target=(0.4, 64.2, -3.2), time=4000),
    "stream":      dict(world="cascade", cam=(7.5, 63.6, 5.5), target=(0.0, 61.8, -1.5), time=4000),
    "waves_dusk":  dict(world="lakedusk", cam=(-28.0, 64.7, 0.0), target=(-19.3, 59.7, 0.0), time=13000, far=256.0),
}
WORLD_DIRS = {"lights": "world0", "beamroom": "world0", "beamroom_planks": "world0", "lamps": "world0", "room": "world0", "gallery": "world0", "gallery_lit": "world0", "leakhouse": "world0", "leakdark": "world0", "overworld": "world0", "sea": "world0", "lab": "world0", "nether": "world-1", "nethercave": "world-1", "end": "world1", "lamplab": "world0", "poolside": "world0", "reef": "world0", "lakedusk": "world0", "cornell": "world0", "cornell_lit": "world0", "cascade": "world0", "cavern": "world0", "cavern_torches": "world0", "cavern_furnace": "world0"}
WORLD_BUILDERS = {"lights": S.lights, "beamroom": S.beamroom, "beamroom_planks": lambda: S.beamroom("planks"), "lamps": S.lamps, "room": S.room, "gallery": S.gallery, "gallery_lit": lambda: S.gallery(True), "leakhouse": S.leakhouse, "leakdark": lambda: S.leakhouse(False), "overworld": S.overworld, "sea": S.sea, "lab": S.lab, "nether": S.nether, "nethercave": S.nethercave, "end": S.end, "lamplab": S.lamplab, "poolside": S.poolside, "reef": S.reef, "lakedusk": S.lakedusk, "cornell": S.cornell, "cornell_lit": lambda: S.cornell(True), "cascade": S.cascade, "cavern": S.cavern, "cavern_torches": lambda: S.cavern(3), "cavern_furnace": lambda: S.cavern(1, True)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--scene", default="noon")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--out", default=None)
    ap.add_argument("--outdir", default="/tmp/solstice_preview")
    ap.add_argument("--width", type=int, default=640)
    ap.add_argument("--height", type=int, default=360)
    ap.add_argument("--frames", type=int, default=6)
    ap.add_argument("--profile", default=None)
    ap.add_argument("--pbr", action="store_true", help="synthetic LabPBR normal/height maps on every block")
    ap.add_argument("--set", action="append", default=[], help="OPTION=value or OPTION / !OPTION")
    ap.add_argument("--pass-times", action="store_true",
                    help="print the median time of each full-screen pass (software GL: indicative only)")
    args = ap.parse_args()
    global PASS_TIMES
    PASS_TIMES = {} if args.pass_times else None

    glfw.init()
    glfw.window_hint(glfw.VISIBLE, False)
    glfw.window_hint(glfw.CONTEXT_VERSION_MAJOR, 4)
    glfw.window_hint(glfw.CONTEXT_VERSION_MINOR, 5)
    glfw.window_hint(glfw.OPENGL_PROFILE, glfw.OPENGL_COMPAT_PROFILE)
    win = glfw.create_window(64, 64, "preview", None, None)
    glfw.make_context_current(win)

    global PBR_TEST
    PBR_TEST = args.pbr
    overrides = {}
    if args.profile:
        props = V.read_properties(SHADERS / "shaders.properties")
        overrides.update(V.profile_overrides(props)[args.profile])
    for s in args.set:
        if s.startswith("!"):
            overrides[s[1:]] = False
        elif "=" in s:
            k, v = s.split("=", 1); overrides[k] = v
        else:
            overrides[s] = True

    names = list(SCENES) if args.all else args.scene.split(",")
    outdir = Path(args.outdir); outdir.mkdir(parents=True, exist_ok=True)
    renderers, worlds = {}, {}
    for name in names:
        sc = SCENES[name]
        wname = sc["world"]
        # waterTint: biome water color of the scene (name in scene.WATER_TINTS); the mesh is
        # rebuilt for each tint.
        tint = sc.get("waterTint")
        # "options": option values forced by the scene (e.g. no cloud shadow over a bench
        # that must stay in the sun); --set still wins.
        scene_opts = sc.get("options", {})
        key = (wname, sc.get("lod") or None, tuple(sorted(scene_opts.items())))
        wkey = (wname, tint)
        if key not in renderers:
            renderers[key] = Renderer(WORLD_DIRS[wname], args.width, args.height, {**scene_opts, **overrides}, lod=key[1])
        r = renderers[key]
        if getattr(r, "world_key", None) != wkey:
            if wkey not in worlds:
                worlds[wkey] = WORLD_BUILDERS[wname]()
                if tint:
                    worlds[wkey].water_tint = S.WATER_TINTS[tint]
            r.set_scene(worlds[wkey])
            r.world_key = wkey
        r.reset_history()
        r.frames = args.frames
        t0 = time.time()
        for f in range(args.frames):
            r.render_frame(sc, f)
        glFinish()
        img = r.read_output()
        out = Path(args.out) if (args.out and len(names) == 1) else outdir / f"{name}.png"
        Image.fromarray(img).save(out)
        c0 = r.read_buffer(0)
        bad = int(np.count_nonzero(~np.isfinite(c0[..., :3])))
        expo = float(r.read_buffer(3)[-1, 0, 3])
        print(f"{name}: {out} ({time.time() - t0:.1f}s, mean={img.mean():.1f}, exposure={expo:.2f}, nan/inf in colortex0={bad})")
        if PASS_TIMES:
            print("  pass times (ms, median): " + ", ".join(
                f"{k}={sorted(v)[len(v) // 2] * 1e3:.1f}" for k, v in PASS_TIMES.items()))
            PASS_TIMES.clear()


if __name__ == "__main__":
    main()
