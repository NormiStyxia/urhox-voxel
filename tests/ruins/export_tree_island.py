"""Run the Lua 5.4 occupancy tests and export their exact grids from the project root."""
import json
import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import ZIP_DEFLATED, ZipFile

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
    }
    # A failed test or interrupted export must not replace the previous review package.
    with NamedTemporaryFile(dir=out, suffix=".zip", delete=False) as tmp:
        path = Path(tmp.name)
    try:
        with ZipFile(path, "w", compression=ZIP_DEFLATED) as archive:
            for i in range(1, len(ctx.chunks) + 1):
                c = ctx.chunks[i]
                v = c.volume
                data = bytearray(c.nx * c.ny * c.nz)
                for p, material in v.grid.cells.items():
                    data[p - 1] = material
                assert len(data) - data.count(0) == c.solids
                name = f"{c.group}/{c.name}.u8"
                archive.writestr(name, data)
                manifest["volumes"].append({
                    "path": name, "dimensions": [c.nx, c.ny, c.nz], "cell_size": c.size,
                    "grid_origin": xyz(v.pos), "yaw_degrees": v.rot.yaw,
                    "surface_shader": f"Shaders/BLGL/{c.shader}.shader",
                    "visual_only": c.visual, "solid_count": c.solids,
                })
            archive.writestr("manifest.json", json.dumps(manifest, indent=2))
        with ZipFile(path) as archive:
            assert archive.testzip() is None
        os.replace(path, out / "voxel-grids.zip")
        (out / "offline.txt").write_text("\n".join(log) + "\n")
    finally:
        path.unlink(missing_ok=True)


if __name__ == "__main__":
    export()
