"""Run the Lua 5.4 occupancy tests and export their exact grids from the project root."""
import json
import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import ZIP_DEFLATED, ZipFile

import numpy as np
from lupa.lua54 import LuaRuntime


def export():
    out = Path("validation/tree-island-v1")
    out.mkdir(parents=True, exist_ok=True)
    lua = LuaRuntime()
    log = []

    def emit(*args):
        line = " ".join(map(str, args))
        log.append(line)
        print(line)

    meshes = {}

    def record_mesh(name, hex_bytes):
        meshes.setdefault(name, bytearray()).extend(bytes.fromhex(hex_bytes))

    lua.globals().TreeIslandExport = record_mesh
    lua.globals().print = emit
    ctx = lua.execute(Path("tests/ruins/tree_island.lua").read_text())
    palette = lua.eval('require("ruins.TreeIsland").palette')

    def xyz(point):
        return [point.x, point.y, point.z]

    manifest = {
        "unit": "m",
        "coordinates": "Left-handed, Y up, +Z towards the trunk from the south perch.",
        "encoding": "Raw uint8. Air = 0. Byte index x + nx*(y + ny*z). Rotate local offsets about grid_origin.",
        "perch": xyz(ctx.perch),
        "entrance": xyz(ctx.entrance),
        "arena": xyz(ctx.arena),
        "palette": {i: {"name": p[1], "srgb_hex": "#%06x" % p[2], "emission": p[3] or 0}
                    for i, p in palette.items()},
        "volumes": [],
        "mesh_encoding": "Triangle lists. Each little-endian vertex has 8 float32 (island XYZ, normal XYZ, UV) and 4 uint8 RGBA. TreeSpiralTreads uses R as a palette index. TreeSpring uses R for falling water and G for foam.",
        "meshes": [],
    }
    # A failed test or interrupted export must not replace the previous review package.
    with NamedTemporaryFile(dir=out, suffix=".zip", delete=False) as tmp:
        path = Path(tmp.name)
    try:
        # Independently rasterize the rotated volumes to the finest lattice.
        # Disjoint occupied cells cannot emit duplicate outward faces.
        chunks = list(ctx.chunks.values())
        boxes = []
        for c in chunks:
            yaw = round(c.volume.rot.yaw / 90) % 4
            pitch = round(c.size * 4)
            corners = np.array([[0, 0], [c.nx, c.nz]]) * pitch
            for _ in range(yaw):
                corners = np.stack((corners[:, 1], -corners[:, 0]), axis=1)
            x, y, z = np.rint(np.array(xyz(c.volume.pos)) * 4).astype(int)
            boxes.append(((z + min(corners[:, 1]), y, x + min(corners[:, 0])),
                          (z + max(corners[:, 1]), y + c.ny * pitch, x + max(corners[:, 0]))))
        low = np.min([box[0] for box in boxes], axis=0)
        high = np.max([box[1] for box in boxes], axis=0)
        occupied = np.zeros(high - low, dtype=bool)
        with ZipFile(path, "w", compression=ZIP_DEFLATED) as archive:
            for c, (lo, hi) in zip(chunks, boxes):
                v = c.volume
                data = bytearray(c.nx * c.ny * c.nz)
                for p, material in v.grid.cells.items():
                    data[p - 1] = material
                assert len(data) - data.count(0) == c.solids
                grid = np.frombuffer(data, dtype=np.uint8).reshape(c.nz, c.ny, c.nx)
                mask = np.rot90(grid != 0, round(v.rot.yaw / 90) % 4, axes=(0, 2))
                if c.size == .5:
                    for axis in range(3):
                        mask = mask.repeat(2, axis)
                z, y, x = (slice(a, b) for a, b in zip(lo - low, hi - low))
                target = occupied[z, y, x]
                assert not (target & mask).any(), f"overlapping occupied cells in {c.name}"
                target |= mask
                name = f"{c.group}/{c.name}.u8"
                archive.writestr(name, data)
                manifest["volumes"].append({
                    "path": name, "dimensions": [c.nx, c.ny, c.nz], "cell_size": c.size,
                    "grid_origin": xyz(v.pos), "yaw_degrees": v.rot.yaw,
                    "surface_shader": f"Shaders/BLGL/{c.shader}.shader",
                    "render_proxy": c.proxy, "visual_only": c.visual, "solid_count": c.solids,
                })
            for name, data in meshes.items():
                assert len(data) % (36 * 3) == 0
                member = f"surfaces/{name}.bin"
                manifest["meshes"].append({"name": name, "path": member, "vertices": len(data) // 36})
                archive.writestr(member, data)
            emit("PASS world-space voxel ownership: zero overlapping cells and duplicate outward faces at 0.25 m")
            archive.writestr("manifest.json", json.dumps(manifest, indent=2))
        with ZipFile(path) as archive:
            assert archive.testzip() is None
        os.replace(path, out / "voxel-grids.zip")
        (out / "offline.txt").write_text("\n".join(log) + "\n")
    finally:
        path.unlink(missing_ok=True)


if __name__ == "__main__":
    export()
