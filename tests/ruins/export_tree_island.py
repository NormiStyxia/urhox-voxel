"""Run the Lua 5.4 occupancy tests and export their exact grids from the project root."""
import json
import os
from io import BytesIO
from pathlib import Path
from tempfile import NamedTemporaryFile, TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

import numpy as np
from PIL import Image
from lupa.lua54 import LuaRuntime


def sync_extracted(archive, destination):
    """Stage a complete extract, then replace only files owned by the grid export."""
    destination.mkdir(parents=True, exist_ok=True)
    index = destination / "manifest.json"
    previous = json.loads(index.read_bytes()) if index.exists() else {}
    current = set(archive.namelist())
    with TemporaryDirectory(dir=destination.parent) as staging:
        stage = Path(staging)
        archive.extractall(stage)
        for member in sorted(current - {"manifest.json"}):
            target = destination / member
            target.parent.mkdir(parents=True, exist_ok=True)
            (stage / member).replace(target)
        for group in ("volumes", "meshes", "textures", "fixture_volumes"):
            for entry in previous.get(group, []):
                member = entry["path"]
                target = destination / member
                if member not in current and destination.resolve() in target.resolve().parents:
                    target.unlink(missing_ok=True)
        (stage / "manifest.json").replace(index)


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

    def collider(volume):
        # The one-cell proxy's local origin is its lower corner; its shape is centred.
        return {"center": [value + .125 for value in xyz(volume.pos)], "dimensions": xyz(volume.box)}

    frame = ctx.ground.params.ground_frame_c
    height_range = ctx.ground.params.ground_range_c
    manifest = {
        "unit": "m",
        "coordinates": "Left-handed, Y up, +Z towards the trunk from the south perch.",
        "encoding": "Raw uint8. Air = 0. Byte index x + nx*(y + ny*z). Rotate local offsets about grid_origin.",
        "perch": xyz(ctx.perch),
        "entrance": xyz(ctx.entrance),
        "arena": xyz(ctx.arena),
        "gate_trim_collision": [collider(v) for v in ctx.gateTrim.values()],
        "waterwheel_lift": {
            "station_heights": list(ctx.lift.stations.values()),
            "floor_at_lower_station": collider(ctx.lift.floor),
            "moving_parts": ["lift_cage", "lift_rope", "waterwheel", "winch_gear"],
        },
        "palette": {i: {"name": p[1], "srgb_hex": "#%06x" % p[2], "emission": p[3] or 0}
                    for i, p in palette.items()},
        "fixture_volumes": [],
        "fixture_palette": {},
        "warm_lamps": [],
        "night_spotlights": [
            {"position": xyz(light.node.position), "direction": xyz(light.node.direction),
             "color": [light.color.r, light.color.g, light.color.b], "range": light.range,
             "fov": light.fov, "brightness": light.brightness}
            for light in ctx.lights.values()
        ],
        "night_wood_bounce": {
            key: [value.x, value.y, value.z, value.w]
            for key, value in ctx.materials["RuinsVoxel/corbels"].params.items()
            if key.startswith("inn_bounce_")
        },
        "textures": [{"path": "textures/GroundContactC.png", "encoding": "Linear RGB8. World height = base + (R + G / 256) * unit. B is footprint occlusion.",
                      "size": [int(frame.w), int(height_range.z)], "first_sample_xz": [frame.x, frame.y],
                      "sample_step_xz": [1 / frame.z, -1 / frame.z], "base": height_range.x, "unit": height_range.y},
                     {"path": "textures/RuinsLeaves.png", "resource": "Textures/RuinsLeaves.png", "alpha_cut": .5}],
        "volumes": [],
        "mesh_encoding": "Triangle lists. Each little-endian vertex has 8 float32 (island XYZ, normal XYZ, UV) and 4 uint8 RGBA. TreeSpiralTreads and TreeCorbels use R as a palette index. TreeCorbels UV encodes the member axis azimuth/elevation. TreeGardenCards uses RuinsLeafCard with the supplied leaf texture and UVs. TreeSpring uses R for falling water and G for foam.",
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
            contact = ctx.ground.textures.ground_height_c.image
            pixels = np.fromiter((contact.texels[i+1] for i in range(contact.width*contact.height)), dtype=np.uint32)
            rgb = np.stack([(pixels >> shift) & 255 for shift in (0, 8, 16)], axis=-1).astype(np.uint8)
            image = BytesIO()
            Image.fromarray(rgb.reshape(contact.height, contact.width, 3)).save(image, format="PNG")
            archive.writestr("textures/GroundContactC.png", image.getvalue())
            archive.write("assets/Textures/RuinsLeaves.png", "textures/RuinsLeaves.png")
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
            # Lamps use the shared world palette and a finer grid than the island.
            # Keep them separate from the quarter-metre terrain ownership check.
            volumes = iter(ctx.warm.volumes.values())
            for index, lamp in enumerate(ctx.warm.lamps.values(), 1):
                entry = {"kind": lamp.kind, "room": lamp.room, "priority": lamp.priority,
                         "position": xyz(lamp.node.worldPosition), "range": lamp.light.range,
                         "brightness": lamp.brightness, "color": [lamp.color.r, lamp.color.g, lamp.color.b],
                         "effect": lamp["def"].effect if len(lamp.fx) else None}
                if lamp.shell is not None:
                    v = next(volumes)
                    dims = v.grid.GetDimensions(v.grid)
                    dims = [int(dims[k]) for k in ("x", "y", "z")]
                    assert max(dims) <= 256
                    data = bytearray(int(np.prod(dims)))
                    for address, slot in v.grid.cells.items():
                        data[address - 1] = slot
                        if slot not in manifest["fixture_palette"]:
                            color = ctx.world.palette[slot]
                            manifest["fixture_palette"][slot] = [color.r, color.g, color.b]
                    name = f"fixtures/{index:02}-{lamp.kind}.u8"
                    entry["fixture"] = name
                    archive.writestr(name, data)
                    manifest["fixture_volumes"].append({"path": name, "dimensions": dims, "cell_size": v.cellSize,
                        "grid_origin": xyz(v.pos), "yaw_degrees": v.rot.yaw, "visual_only": v.collidable is False,
                        "solid_count": v.grid.GetSolidCount(v.grid)})
                manifest["warm_lamps"].append(entry)
            assert next(volumes, None) is None
            for name, data in meshes.items():
                assert len(data) % (36 * 3) == 0
                member = f"surfaces/{name}.bin"
                manifest["meshes"].append({"name": name, "path": member, "vertices": len(data) // 36})
                archive.writestr(member, data)
            emit("PASS world-space voxel ownership: zero overlapping cells and duplicate outward faces at 0.25 m")
            archive.writestr("manifest.json", json.dumps(manifest, indent=2))
        with ZipFile(path) as archive:
            assert archive.testzip() is None
            sync_extracted(archive, out / "extracted")
        os.replace(path, out / "voxel-grids.zip")
        (out / "offline.txt").write_text("\n".join(log) + "\n")
    finally:
        path.unlink(missing_ok=True)


if __name__ == "__main__":
    export()
