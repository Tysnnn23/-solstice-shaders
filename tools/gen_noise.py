#!/usr/bin/env python3
"""Generate the tileable 3D noise used by the volumetric clouds.

Output: shaders/textures/cloud_noise.dat (64^3 RGBA8, raw) + .mcmeta (repeat, linear).
  R = Perlin-Worley (large rounded shapes)
  G = Worley fbm, 4 cells per tile
  B = Worley fbm, 8 cells per tile
  A = Worley fbm, 16 cells per tile (edge erosion detail)
Every channel tiles over the 64^3 cube. Deterministic (fixed seed): run again to rebuild.
    python3 tools/gen_noise.py
"""
import json
from pathlib import Path

import numpy as np

N = 64
OUT = Path(__file__).resolve().parent.parent / "shaders" / "textures" / "cloud_noise.dat"
rng = np.random.default_rng(20260621)

g = (np.arange(N) + 0.5) / N
X, Y, Z = np.meshgrid(g, g, g, indexing="ij")
P = np.stack([X, Y, Z], axis=-1)  # [N,N,N,3] in [0,1)


def worley(cells):
    """1 - distance to the nearest feature point, periodic over the tile."""
    feat = rng.random((cells, cells, cells, 3))
    q = P * cells
    base = np.floor(q).astype(int)
    best = np.full(X.shape, 1e9)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = base + np.array([dx, dy, dz])
                cw = c % cells
                fp = feat[cw[..., 0], cw[..., 1], cw[..., 2]]
                d = np.sum((c + fp - q) ** 2, axis=-1)
                best = np.minimum(best, d)
    return 1.0 - np.clip(np.sqrt(best), 0.0, 1.0)


def perlin(cells):
    """Periodic gradient noise in [0, 1]."""
    ang = rng.random((cells, cells, cells, 2))
    theta = ang[..., 0] * 2 * np.pi
    z = ang[..., 1] * 2 - 1
    r = np.sqrt(1 - z * z)
    grads = np.stack([r * np.cos(theta), r * np.sin(theta), z], axis=-1)
    q = P * cells
    base = np.floor(q).astype(int)
    f = q - base
    u = f * f * f * (f * (f * 6 - 15) + 10)
    total = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                c = (base + np.array([dx, dy, dz])) % cells
                gv = grads[c[..., 0], c[..., 1], c[..., 2]]
                d = f - np.array([dx, dy, dz])
                dot = np.sum(gv * d, axis=-1)
                w = (u[..., 0] if dx else 1 - u[..., 0]) * (u[..., 1] if dy else 1 - u[..., 1]) * (u[..., 2] if dz else 1 - u[..., 2])
                total = total + w * dot
    return np.clip(total * 0.9 + 0.5, 0, 1)


def fbm(fn, cells, octaves=3):
    s, a, t = 0.0, 1.0, 0.0
    for i in range(octaves):
        s = s + a * fn(cells * 2 ** i)
        t += a
        a *= 0.5
    return s / t


def remap(v, lo, hi, nlo, nhi):
    return nlo + (v - lo) * (nhi - nlo) / (hi - lo)


def main():
    p = fbm(perlin, 4, 4)
    w = fbm(worley, 4, 3)
    perlin_worley = np.clip(remap(p, w - 1.0, 1.0, 0.0, 1.0), 0, 1)
    channels = [perlin_worley, fbm(worley, 4, 3), fbm(worley, 8, 3), fbm(worley, 16, 2)]
    data = np.stack(channels, axis=-1)
    # Normalize each channel to the full byte range.
    lo = data.reshape(-1, 4).min(axis=0)
    hi = data.reshape(-1, 4).max(axis=0)
    data = (data - lo) / (hi - lo)
    # GL expects x fastest, then y, then z.
    raw = (np.transpose(data, (2, 1, 0, 3)) * 255 + 0.5).astype(np.uint8)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(raw.tobytes())
    meta = {"texture": {"blur": True, "clamp": False}}
    OUT.with_suffix(".dat.mcmeta").write_text(json.dumps(meta, indent=2) + "\n")
    print(f"wrote {OUT.relative_to(OUT.parents[2])} ({raw.nbytes // 1024} KiB)")


if __name__ == "__main__":
    main()
