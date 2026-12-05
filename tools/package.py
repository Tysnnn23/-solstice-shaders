#!/usr/bin/env python3
"""Build dist/Solstice-<version>.zip in the layout Iris expects:

    Solstice-<version>.zip
      shaders/...
      CREDITS.md
      LICENSE        (only if present at the repository root)

Usage: python3 tools/package.py [--version X.Y.Z]
The version defaults to the first "## [x.y.z]" heading of CHANGELOG.md.
"""
import argparse
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHADERS = ROOT / "shaders"
DIST = ROOT / "dist"
SKIP_SUFFIXES = {".pyc", ".swp", ".orig", ".bak"}
SKIP_NAMES = {".DS_Store", "Thumbs.db"}


def changelog_version():
    text = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    m = re.search(r"^## \[(\d+\.\d+\.\d+[^\]]*)\]", text, re.M)
    if not m:
        sys.exit("package: no version heading found in CHANGELOG.md")
    return m.group(1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--version")
    args = ap.parse_args()
    version = args.version or changelog_version()
    DIST.mkdir(exist_ok=True)
    out = DIST / f"Solstice-{version}.zip"
    # Keep only the latest build in dist/ (it is committed so the player can download it).
    for old in DIST.glob("Solstice-*.zip"):
        if old != out:
            old.unlink()

    files = []
    for p in sorted(SHADERS.rglob("*")):
        if p.is_dir() or p.name in SKIP_NAMES or p.suffix in SKIP_SUFFIXES or "__pycache__" in p.parts:
            continue
        files.append((p, Path("shaders") / p.relative_to(SHADERS)))
    for extra in ("CREDITS.md", "LICENSE"):
        p = ROOT / extra
        if p.exists():
            files.append((p, Path(extra)))
    if not (ROOT / "CREDITS.md").exists():
        sys.exit("package: CREDITS.md is missing")

    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for src, arc in files:
            z.write(src, arc.as_posix())

    # Sanity check: the archive must open and contain shaders/shaders.properties.
    with zipfile.ZipFile(out) as z:
        names = set(z.namelist())
        bad = z.testzip()
    if bad or "shaders/shaders.properties" not in names:
        sys.exit(f"package: broken archive {out}")
    print(f"OK: {out.relative_to(ROOT)} ({len(files)} files, {out.stat().st_size / 1024:.0f} KiB)")


if __name__ == "__main__":
    main()
