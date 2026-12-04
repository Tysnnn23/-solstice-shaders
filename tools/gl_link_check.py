#!/usr/bin/env python3
"""Compile + link shader programs on a real OpenGL 4.5 compatibility driver.
Called by validate.py --gl under xvfb-run. Prints 'ERR <msg>' lines."""
import json
import sys

import glfw
from OpenGL.GL import *  # noqa


def compile_shader(src, kind):
    s = glCreateShader(kind)
    glShaderSource(s, src)
    glCompileShader(s)
    if not glGetShaderiv(s, GL_COMPILE_STATUS):
        return None, glGetShaderInfoLog(s).decode(errors="replace")
    return s, None


def main():
    work = json.load(open(sys.argv[1]))
    if not glfw.init():
        print("ERR glfw init failed")
        return 1
    glfw.window_hint(glfw.VISIBLE, False)
    glfw.window_hint(glfw.CONTEXT_VERSION_MAJOR, 4)
    glfw.window_hint(glfw.CONTEXT_VERSION_MINOR, 5)
    glfw.window_hint(glfw.OPENGL_PROFILE, glfw.OPENGL_COMPAT_PROFILE)
    win = glfw.create_window(64, 64, "check", None, None)
    glfw.make_context_current(win)
    kinds = {"vert": GL_VERTEX_SHADER, "frag": GL_FRAGMENT_SHADER, "geom": GL_GEOMETRY_SHADER, "comp": GL_COMPUTE_SHADER}
    n = 0
    for entry in work:
        prog = glCreateProgram()
        ok = True
        for key, kind in kinds.items():
            if key in entry:
                sh, log = compile_shader(entry[key], kind)
                if log:
                    print(f"ERR {entry['name']}.{key}: {log.strip()[:600]}")
                    ok = False
                    continue
                glAttachShader(prog, sh)
        if not ok:
            continue
        glLinkProgram(prog)
        if not glGetProgramiv(prog, GL_LINK_STATUS):
            print(f"ERR {entry['name']} (link): {glGetProgramInfoLog(prog).decode(errors='replace').strip()[:600]}")
        n += 1
    print(f"linked {n} programs")
    return 0


if __name__ == "__main__":
    sys.exit(main())
