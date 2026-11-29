#!/usr/bin/env python3
"""Offline three-view preview for the pure-Lua voxel boss models (exposed cube faces, painter's order).

    python3 tests/boss/boss_preview.py <model> <out.png> [name:yaw:pitch ...]

model: carapace | beast | statue | altar (plinth + dormant carapace + statue)
yaw 0 looks at the front (+Z face), 90 at the +X side; pitch 90 looks straight down.
Crystals are drawn as hexagonal prisms from the socket table, as the runtime mounts them.
"""
import math
import sys
from pathlib import Path

import numpy as np
from lupa import lua54
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent.parent
SCALE = 46.0  # pixels per metre


def rot_x(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_y(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


class Xf:
    def __init__(self, r=None, t=None):
        self.r = np.eye(3) if r is None else r
        self.t = np.zeros(3) if t is None else np.array(t, float)

    def about(self, r, pivot):
        """Rotate about a pivot, applied before the current transform."""
        pivot = np.array(pivot, float)
        return Xf(self.r @ r, self.r @ (pivot - r @ pivot) + self.t)

    def apply(self, p):
        return p @ self.r.T + self.t


def load(model):
    lua = lua54.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(f"package.path = '{ROOT}/scripts/?.lua;' .. package.path")
    lua.execute("""
        function collect(name)
            local Beast = require('combat.enemies.models.ColossusBeast')
            local out = {parts = {}, sockets = {}, stance = Beast.STANCE, dormantY = Beast.DORMANT_Y,
                seat = Beast.SEAT_Y, mode = name}
            local function add(data, space)
                for _, p in ipairs(data.parts) do
                    out.parts[#out.parts + 1] = {part = p, size = data.size, palette = data.palette, space = space or p.space}
                end
            end
            if name == 'beast' then
                local data = Beast.BuildFullBoss()
                add(data); out.sockets = data.crystalSockets
            elseif name == 'carapace' or name == 'altar' then
                local shell, sockets = Beast.BuildCarapace()
                add({parts = {shell}, size = Beast.SIZE, palette = Beast.PALETTE}, 'dormant')
                out.sockets = sockets
                local ok, Plinth = pcall(require, 'combat.enemies.models.ColossusPlinth')
                if ok then add(Plinth.Build(), 'ground') end
            end
            if name == 'statue' or name == 'altar' then
                local Statue = require('combat.enemies.models.TimeSeraphStatue')
                add(Statue.Build(), name == 'altar' and 'seat' or 'ground')
            end
            return out
        end
    """)
    data = lua.globals().collect(model)
    st = data.stance
    torso = Xf().about(rot_x(-st.pitch), (0, 0, st.pivotZ))
    torso.t = torso.t + np.array([0, st.rearY, 0])
    if model != 'beast':
        torso = Xf(t=(0, data.dormantY, 0))
    grids, crystals = [], []
    for entry in data.parts.values():
        part, size = entry.part, entry.size
        space = entry.space or 'ground'
        xf = Xf()
        if space == 'shell' or space == 'dormant':
            xf = torso
            if part.id == 'head' or part.id == 'jaw':
                xf = xf.about(rot_x(st.headPitch), tuple(st.neck.values()))
            if part.id == 'jaw':
                xf = xf.about(rot_x(st.jawOpen), tuple(part.pivot.values()))
        elif space == 'seat':
            xf = Xf(t=(0, data.dormantY + data.seat, 0))
        palette = np.array([tuple(e.rgb.values()) + (e.emission or 0,) for e in entry.palette.values()], float)
        dims = tuple(part.dims.values())
        mn = np.array(tuple(part.min.values()))
        grid = np.zeros((dims[0] + 2, dims[1] + 2, dims[2] + 2), np.int16)
        runs = np.array(list(part.runs.values())).reshape(-1, 5)
        for x, z, y0, y1, m in runs:
            grid[x + 1, y0 + 1:y1 + 2, z + 1] = m
        grids.append((grid, mn, size, palette, xf))
    for s in data.sockets.values():
        crystals.append((s, torso))
    return grids, crystals


FACES = [  # normal, four corner offsets
    ((1, 0, 0), [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)]),
    ((-1, 0, 0), [(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)]),
    ((0, 1, 0), [(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)]),
    ((0, -1, 0), [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)]),
    ((0, 0, 1), [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)]),
    ((0, 0, -1), [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)]),
]
LIGHT = np.array([-.42, .70, .58]) / np.linalg.norm([-.42, .70, .58])


def render(grids, crystals, yaw, pitch):
    # The viewer stands on +Z at yaw 0 and looks back at the model.
    view = rot_x(pitch) @ rot_y(-yaw)
    flip = np.diag([-1.0, 1.0, 1.0])
    to_camera = (rot_y(yaw) @ rot_x(-pitch)) @ np.array([0, 0, 1.0])
    light = rot_y(yaw) @ LIGHT
    quads, depth, cols = [], [], []
    for grid, mn, size, palette, xf in grids:
        solid = grid > 0
        for normal, corners in FACES:
            n_world = xf.r @ np.array(normal, float)
            if n_world @ to_camera <= 1e-6:
                continue
            neighbour = np.roll(solid, tuple(-c for c in normal), axis=(0, 1, 2))
            idx = np.argwhere(solid & ~neighbour)
            if not len(idx):
                continue
            mats = grid[idx[:, 0], idx[:, 1], idx[:, 2]]
            base = (idx - 1 + mn) * size
            pts = np.stack([base + np.array(c) * size for c in corners], axis=1)  # n,4,3
            world = xf.apply(pts.reshape(-1, 3))
            cam = (world @ view.T) @ flip
            cam = cam.reshape(-1, 4, 3)
            shade = .50 + .62 * max(0.0, float(n_world @ light))
            c = palette[mats - 1]
            e = np.clip(c[:, 3:4], 0, 1)
            rgb = c[:, :3] * (shade * (1 - e * .7) + e * .95)
            quads.append(cam[:, :, :2]); depth.append(cam[:, :, 2].mean(axis=1)); cols.append(rgb)
    for s, xf in crystals:
        sock = Xf(t=(s.x, s.y, s.z)).about(rot_y(s.yaw) @ rot_x(s.tilt), (0, 0, 0))
        for (ox, oz, k, hs, lean) in ((0, 0, 1, 1, 0), (s.radius * 1.15, s.radius * .45, .62, .58, 12),
                                      (-s.radius * .95, s.radius * .7, .5, .40, -14)):
            h, r = s.length * hs, s.radius * k
            c, sn = math.cos(math.radians(lean)), math.sin(math.radians(lean))
            local = Xf(np.array([[c, -sn, 0], [sn, c, 0], [0, 0, 1]]), (ox, 0, oz))
            ring = [(math.cos(math.radians(a)) * r, math.sin(math.radians(a)) * r) for a in range(0, 360, 60)]
            polys = []
            for i in range(6):
                a, b = ring[i], ring[(i + 1) % 6]
                polys.append([(a[0] * .9, 0, a[1] * .9), (b[0] * .9, 0, b[1] * .9), (b[0], h * .72, b[1]), (a[0], h * .72, a[1])])
                polys.append([(a[0], h * .72, a[1]), (b[0], h * .72, b[1]), (0, h, 0), (0, h, 0)])
            for poly in polys:
                world = xf.apply(sock.apply(local.apply(np.array(poly, float))))
                n = np.cross(world[1] - world[0], world[2] - world[0])
                n = n / (np.linalg.norm(n) + 1e-9)
                if n @ to_camera < 0:
                    n = -n
                cam = (world @ view.T) @ flip
                glint = max(0.0, float(n @ light))
                rgb = np.array([0x10, 0x58, 0xd4], float) * (.62 + .55 * glint) + 70 * glint ** 6
                quads.append(cam[None, :, :2]); depth.append(np.array([cam[:, 2].mean() + .02])); cols.append(rgb[None])
    quads, depth, cols = np.concatenate(quads), np.concatenate(depth), np.concatenate(cols)
    x0, x1 = quads[..., 0].min() - .4, quads[..., 0].max() + .4
    y0, y1 = quads[..., 1].min() - .4, quads[..., 1].max() + .4
    w, h = int((x1 - x0) * SCALE) + 1, int((y1 - y0) * SCALE) + 1
    img = Image.new('RGB', (w, h), (176, 176, 178))
    draw = ImageDraw.Draw(img)
    sx = (quads[..., 0] - x0) * SCALE
    sy = (y1 - quads[..., 1]) * SCALE
    cols = np.clip(cols, 0, 255).astype(int)
    for i in np.argsort(depth):
        draw.polygon([(sx[i, j], sy[i, j]) for j in range(4)], fill=tuple(cols[i]))
    return img


def main():
    model, out = sys.argv[1], sys.argv[2]
    views = sys.argv[3:] or ['front:0:9', 'side:90:9', 'back:180:9']
    grids, crystals = load(model)
    print(model, 'solid cells per part:', [int((g[0] > 0).sum()) for g in grids])
    images = [render(grids, crystals, float(v.split(':')[1]), float(v.split(':')[2])) for v in views]
    gap = 34
    sheet = Image.new('RGB', (sum(i.width for i in images) + gap * (len(images) + 1),
                              max(i.height for i in images) + gap * 2), (176, 176, 178))
    x = gap
    for img in images:
        sheet.paste(img, (x, sheet.height - gap - img.height))
        x += img.width + gap
    if sheet.width > 1900:
        sheet = sheet.resize((1900, int(sheet.height * 1900 / sheet.width)), Image.LANCZOS)
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)
    print('saved', out, sheet.size)


if __name__ == '__main__':
    main()
