#!/usr/bin/env python3
"""Copy a shader tree without comments (used for the release zip).

Kept, because Iris reads them:
  - block comments holding config (`const ...`, RENDERTARGETS, DRAWBUFFERS);
  - option value lists `// [a b c]` after #define / const;
  - disabled boolean options `//#define NAME`;
  - preprocessor lines of .properties files (#if, #ifdef, #else, #endif...).

Usage: python3 tools/strip_comments.py SRC_DIR DST_DIR
"""
import re
import shutil
import sys
from pathlib import Path

GLSL_SUFFIXES = {".glsl", ".fsh", ".vsh", ".gsh", ".csh", ".tcs", ".tes"}
PROP_SUFFIXES = {".properties", ".lang"}
KEEP_BLOCK = re.compile(r"\bconst\b|RENDERTARGETS|DRAWBUFFERS")
PROP_DIRECTIVE = re.compile(r"#\s*(if|ifdef|ifndef|else|elif|endif|define|undef|include)\b")
DISABLED_DEFINE = re.compile(r"^(\s*)//\s*(#\s*define\b.*)$")


def strip_line_comment(code, comment):
    """Return the code plus the part of a // comment Iris needs (value list)."""
    body = comment.lstrip()
    if body.startswith("["):
        end = body.find("]")
        if end != -1:
            return code.rstrip() + " // " + body[:end + 1]
    return code.rstrip()


def strip_glsl(text):
    lines = []          # finished lines
    cur = []            # characters of the current line
    i, n = 0, len(text)
    while i < n:
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j == -1 else j + 2
            block = text[i:j]
            if KEEP_BLOCK.search(block):
                cur.append(block)
            i = j
            continue
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j == -1 else j
            comment = text[i + 2:j]
            code = "".join(cur)
            m = DISABLED_DEFINE.match(code + "//" + comment) if not code.strip() else None
            if m:
                cur = [m.group(1) + "//" + strip_glsl(m.group(2)).rstrip("\n")]
            else:
                cur = [strip_line_comment(code, comment)]
            i = j
            continue
        c = text[i]
        if c == "\n":
            lines.append("".join(cur))
            cur = []
        else:
            cur.append(c)
        i += 1
    lines.append("".join(cur))
    return "\n".join(lines)


def tidy(text, had_comment_lines):
    """Drop lines emptied by stripping, keep at most one blank line in a row."""
    lines = [l.rstrip() for l in text.split("\n")]
    res = []
    for l in lines:
        if not l and res and not res[-1]:
            continue
        res.append(l)
    while res and not res[0]:
        res.pop(0)
    return "\n".join(res).rstrip("\n") + "\n"


def strip_props(text):
    res = []
    for l in text.split("\n"):
        s = l.lstrip()
        if (s.startswith("#") and not PROP_DIRECTIVE.match(s)) or s.startswith("!"):
            continue
        res.append(l)
    return tidy("\n".join(res), True)


def strip_tree(src, dst):
    src, dst = Path(src), Path(dst)
    if dst.exists():
        shutil.rmtree(dst)
    for p in sorted(src.rglob("*")):
        if p.is_dir() or "__pycache__" in p.parts:
            continue
        q = dst / p.relative_to(src)
        q.parent.mkdir(parents=True, exist_ok=True)
        if p.suffix in GLSL_SUFFIXES:
            q.write_text(tidy(strip_glsl(p.read_text(encoding="utf-8")), True), encoding="utf-8")
        elif p.suffix in PROP_SUFFIXES:
            q.write_text(strip_props(p.read_text(encoding="utf-8")), encoding="utf-8")
        else:
            shutil.copy2(p, q)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    strip_tree(sys.argv[1], sys.argv[2])
