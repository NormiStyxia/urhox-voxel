import json, os, math
import numpy as np
from PIL import Image

data_dir = 'validation/tree-island-v1/extracted'
manifest = json.load(open(os.path.join(data_dir, 'manifest.json')))

palette = {}
for k, v in manifest['palette'].items():
    hex_str = v['srgb_hex'].lstrip('#')
    palette[int(k)] = np.array([int(hex_str[i:i+2], 16) for i in (0, 2, 4)], dtype=np.float32) / 255.0

print("Extracting all voxels...")
all_pts = []
all_colors = []
all_sizes = []

fixture_palette = {int(slot): np.array(rgb) for slot, rgb in manifest.get("fixture_palette", {}).items()}
for vol in manifest['volumes'] + manifest.get("fixture_volumes", []):
    if vol.get('render_proxy'):
        continue
    rel_path = vol['path']
    fpath = os.path.join(data_dir, rel_path)
    if not os.path.exists(fpath):
        continue
    data = np.fromfile(fpath, dtype=np.uint8)
    nx, ny, nz = vol['dimensions']
    size = vol['cell_size']
    ox, oy, oz = vol['grid_origin']
    yaw_deg = vol.get('yaw_degrees', 0)
    yaw_rad = math.radians(yaw_deg)
    co, si = math.cos(yaw_rad), math.sin(yaw_rad)

    # find non-zero voxels
    occupied = (data != 0).reshape(nz, ny, nx)
    padded = np.pad(occupied, 1)
    interior = (padded[1:-1, 1:-1, :-2] & padded[1:-1, 1:-1, 2:] &
                padded[1:-1, :-2, 1:-1] & padded[1:-1, 2:, 1:-1] &
                padded[:-2, 1:-1, 1:-1] & padded[2:, 1:-1, 1:-1])
    occupied_idx = np.flatnonzero(occupied & ~interior)
    if len(occupied_idx) == 0:
        continue
    
    mat_ids = data[occupied_idx]
    
    # decode coordinates
    # p = x + nx*(y + ny*z)
    ix = occupied_idx % nx
    iy = (occupied_idx // nx) % ny
    iz = occupied_idx // (nx * ny)
    
    # world coords
    # x = ox + size * (co * (ix + 0.5) + si * (iz + 0.5))
    # z = oz + size * (-si * (ix + 0.5) + co * (iz + 0.5))
    # y = oy + size * (iy + 0.5)
    wx = ox + size * (co * (ix + 0.5) + si * (iz + 0.5))
    wy = oy + size * (iy + 0.5)
    wz = oz + size * (-si * (ix + 0.5) + co * (iz + 0.5))
    
    pts = np.stack([wx, wy, wz], axis=-1)
    all_pts.append(pts)
    all_sizes.append(np.full(len(pts), size, dtype=np.float32))
    
    colors = np.zeros((len(pts), 3), dtype=np.float32)
    colors_by_slot = fixture_palette if rel_path.startswith("fixtures/") else palette
    for mid, rgb in colors_by_slot.items():
        mask = (mat_ids == mid)
        if np.any(mask):
            colors[mask] = rgb
    all_colors.append(colors)

# Sample the authored triangle surfaces for this point-splat overview. The
# archive retains the full triangles and shader inputs for mesh rasterizers.
vertex_format = np.dtype([("p", "<f4", 3), ("n", "<f4", 3), ("uv", "<f4", 2), ("rgba", "u1", 4)])
for mesh in manifest.get("meshes", []):
    verts = np.fromfile(os.path.join(data_dir, mesh["path"]), dtype=vertex_format).reshape(-1, 3)
    points = verts["p"]
    edge = np.maximum(np.linalg.norm(points[:, 1] - points[:, 0], axis=1),
                      np.linalg.norm(points[:, 2] - points[:, 0], axis=1))
    levels = np.maximum(1, np.ceil(edge / .22).astype(int))
    rgb = verts["rgba"][:, 0, :3].astype(np.float32) / 255.
    if mesh["name"] in ("TreeSpiralTreads", "TreeCorbels"):
        rgb = np.array([palette[int(i)] for i in verts["rgba"][:, 0, 0]])
    elif mesh["name"] == "TreeSpring":
        rgb = np.where(rgb[:, :1] > .5, palette[27], palette[26])
    elif mesh["name"] == "Tufts":
        rgb *= np.array([.36, .55, .24])
    cards = mesh["name"] == "TreeGardenCards"
    if cards:
        leaf_tex = np.asarray(Image.open(os.path.join(data_dir, "textures/RuinsLeaves.png")).convert("RGBA")) / 255.
    for count in np.unique(levels):
        take = levels == count
        tri = points[take]
        spacing = np.minimum(.25, edge[take] / count)
        for j in range(count):
            for k in range(count-j):
                u, v = (j + 1/3) / count, (k + 1/3) / count
                xyz = tri[:, 0] * (1-u-v) + tri[:, 1] * u + tri[:, 2] * v
                if cards:
                    uv = verts["uv"][take]
                    texel = np.clip(uv[:, 0]*(1-u-v)+uv[:, 1]*u+uv[:, 2]*v, 0, .99999)
                    sample = leaf_tex[(texel[:, 1]*leaf_tex.shape[0]).astype(int), (texel[:, 0]*leaf_tex.shape[1]).astype(int)]
                    keep = sample[:, 3] >= .5
                    value = np.clip((sample[keep,:3] @ [.30,.55,.15] - .06)*1.9,0,1)[:,None]
                    all_pts.append(xyz[keep])
                    all_colors.append((np.array([.10,.22,.07])+value*[.46,.52,.19])*(.50+.62*rgb[take][keep,:1]))
                    all_sizes.append(spacing[keep])
                else:
                    all_pts.append(xyz)
                    all_colors.append(rgb[take])
                    all_sizes.append(spacing)

all_pts = np.concatenate(all_pts, axis=0)
all_colors = np.concatenate(all_colors, axis=0)
all_sizes = np.concatenate(all_sizes, axis=0)
print(f"Total solid voxels extracted: {len(all_pts)}")

out_dir = 'validation/tree-island-v1/renders'
os.makedirs(out_dir, exist_ok=True)

def render_view(cam_pos, target_pos, fov_deg, img_w, img_h, filename):
    cam_pos = np.array(cam_pos, dtype=np.float32)
    target_pos = np.array(target_pos, dtype=np.float32)
    
    # Camera coordinate system
    forward = target_pos - cam_pos
    dist = np.linalg.norm(forward)
    forward /= dist
    
    world_up = np.array([0, 1, 0], dtype=np.float32)
    right = np.cross(forward, world_up)
    r_norm = np.linalg.norm(right)
    if r_norm < 1e-4:
        right = np.array([1, 0, 0], dtype=np.float32)
    else:
        right /= r_norm
    up = np.cross(right, forward)
    
    # Project points to camera space
    rel_pts = all_pts - cam_pos
    cx = np.dot(rel_pts, right)
    cy = np.dot(rel_pts, up)
    cz = np.dot(rel_pts, forward)
    
    # Filter points in front of camera
    valid = cz > 0.5
    cx, cy, cz = cx[valid], cy[valid], cz[valid]
    colors = all_colors[valid]
    sizes = all_sizes[valid]
    
    # Perspective projection
    fov_rad = math.radians(fov_deg)
    focal = (img_h / 2.0) / math.tan(fov_rad / 2.0)
    
    px = focal * (cx / cz) + (img_w / 2.0)
    py = -focal * (cy / cz) + (img_h / 2.0)
    # Projected radius in pixels
    pr = focal * (sizes * 0.75 / cz)
    pr = np.clip(pr, 1.0, 30.0)
    
    # Simple directional lighting
    # Light direction: from upper-front-right (0.5, 0.8, -0.3)
    light_dir = np.array([0.5, 0.8, -0.3], dtype=np.float32)
    light_dir /= np.linalg.norm(light_dir)
    # Ambient + simple depth fog
    ambient = 0.45
    diffuse = 0.55
    # Shading based on height and subtle depth
    shading = ambient + diffuse * np.clip(0.5 + 0.5 * (all_pts[valid, 1] / 50.0), 0.2, 1.0)
    shaded_colors = colors * shading[:, None]
    
    # Z-buffer rasterizer
    zbuf = np.full((img_h, img_w), 1e9, dtype=np.float32)
    img_arr = np.full((img_h, img_w, 3), 0.92, dtype=np.float32) # sky background
    # sky gradient
    sky_top = np.array([0.55, 0.75, 0.95], dtype=np.float32)
    sky_bottom = np.array([0.88, 0.92, 0.98], dtype=np.float32)
    for y in range(img_h):
        t = y / img_h
        img_arr[y, :] = sky_top * (1 - t) + sky_bottom * t

    # Sort back-to-front or front-to-back
    order = np.argsort(cz) # front to back
    px, py, cz, pr = px[order], py[order], cz[order], pr[order]
    shaded_colors = shaded_colors[order]
    
    # Rasterize voxels as anti-aliased square splats with z-testing
    for i in range(len(cz)):
        x_c = int(round(px[i]))
        y_c = int(round(py[i]))
        r = int(math.ceil(pr[i]))
        z = cz[i]
        
        x0 = max(0, x_c - r)
        x1 = min(img_w, x_c + r + 1)
        y0 = max(0, y_c - r)
        y1 = min(img_h, y_c + r + 1)
        
        if x0 < x1 and y0 < y1:
            mask = z < zbuf[y0:y1, x0:x1]
            zbuf[y0:y1, x0:x1][mask] = z
            img_arr[y0:y1, x0:x1][mask] = shaded_colors[i]
            
    final_img = (np.clip(img_arr, 0.0, 1.0) * 255.0).astype(np.uint8)
    im = Image.fromarray(final_img)
    im.save(os.path.join(out_dir, filename))
    print(f"Saved {filename}")

# Render 4 key perspectives:
print("Rendering view 1: elevated isometric...")
render_view(cam_pos=[-82, 49, -98], target_pos=[0, 14, 0], fov_deg=53, img_w=1280, img_h=720, filename='01_elevated_isometric.png')

print("Rendering view 2: landing perch arrival (front view)...")
render_view(cam_pos=[0, 3.7, -42], target_pos=[0, 21, -5], fov_deg=74, img_w=1280, img_h=720, filename='02_perch_arrival_front.png')

print("Rendering view 3: top canopy boss arena...")
render_view(cam_pos=[-12, 46, -12], target_pos=[0, 38, 0], fov_deg=48, img_w=1280, img_h=720, filename='03_canopy_arena.png')

print("Rendering view 4: side profile (east view)...")
render_view(cam_pos=[120, 26, 0], target_pos=[0, 14, 0], fov_deg=56, img_w=1280, img_h=720, filename='04_side_profile.png')

print("Rendering view 5: guest room interior & window lattice closeup...")
render_view(cam_pos=[-4.0, 16.5, -13.5], target_pos=[-5.5, 15.0, -8.5], fov_deg=65, img_w=1280, img_h=720, filename='05_guest_room_closeup.png')

print("Rendering view 6: tea house interior & table closeup...")
render_view(cam_pos=[12.0, 23.0, -9.0], target_pos=[15.0, 21.0, -5.5], fov_deg=60, img_w=1280, img_h=720, filename='06_tea_house_closeup.png')

print("Rendering view 7: walkway railing & stair nosing closeup...")
render_view(cam_pos=[2.0, 4.5, -14.0], target_pos=[0.0, 3.2, -10.5], fov_deg=55, img_w=1280, img_h=720, filename='07_stair_nosing_closeup.png')

print("Done rendering all views!")