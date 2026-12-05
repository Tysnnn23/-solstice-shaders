#!/usr/bin/env python3
"""Copy shaders/lang/fr_FR.lang to the other French locales of Minecraft.

Iris loads lang/<code>.lang by the lowercased file name, and Minecraft looks a key up in
the selected locale first, then in en_us. Without its own file, a player in fr_ca or fr_ch
would see the English menu: every French locale gets an exact copy of fr_FR.lang.
en_US.lang is the fallback for every other language (en_gb, de_de...).

Usage: python3 tools/sync_lang.py          write the copies
       python3 tools/sync_lang.py --check  exit 1 if a copy is missing or differs
"""
import sys
from pathlib import Path

LANG = Path(__file__).resolve().parent.parent / "shaders" / "lang"
SOURCE = "fr_FR.lang"
# French locales of Minecraft 26.2 other than fr_fr (assets/minecraft/lang: fr_ca
# "Français (Canada)", fr_ch "Français (Suisse)").
COPIES = ["fr_CA.lang", "fr_CH.lang"]


def out_of_sync():
    """Names of the copies that are missing or differ from fr_FR.lang."""
    src = (LANG / SOURCE).read_bytes()
    return [n for n in COPIES if not (LANG / n).exists() or (LANG / n).read_bytes() != src]


def main():
    if "--check" in sys.argv[1:]:
        bad = out_of_sync()
        for n in bad:
            print(f"lang/{n} differs from {SOURCE}: run python3 tools/sync_lang.py")
        return 1 if bad else 0
    src = (LANG / SOURCE).read_bytes()
    for n in COPIES:
        (LANG / n).write_bytes(src)
    print(f"{SOURCE} -> {', '.join(COPIES)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
