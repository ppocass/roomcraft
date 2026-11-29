#!/usr/bin/env python3
"""Software z-buffer OBJ renderer: 1600x800 PNG (left: ortho top-down, right: 3/4 perspective)."""
import os
import sys
import numpy as np
from PIL import Image


def load_mtl(mtl_path):
    colors = {}
    if not os.path.isfile(mtl_path):
        return colors
    cur = None
    with open(mtl_path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            if s.startswith("newmtl "):
                cur = s[7:].strip()
            elif cur is not None and s.startswith("Kd "):
                parts = s.split()
                if len(parts) >= 4:
                    colors[cur] = (
                        float(parts[1]),
                        float(parts[2]),
                        float(parts[3]),
                    )
    return colors


def load_obj(obj_path):
    obj_dir = os.path.dirname(os.path.abspath(obj_path))
    mtl_colors = {}

    verts = []
    tris = []
    tri_colors = []
    cur_color = (0.8, 0.8, 0.8)

    with open(obj_path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if not line or line[0] == "#":
                continue
            s = line.strip()
            if not s:
                continue
            if s.startswith("v "):
                parts = s.split()
                verts.append((float(parts[1]), float(parts[2]), float(parts[3])))
            elif s.startswith("f "):
                parts = s.split()[1:]
                n_v = len(verts)
                idx = []
                for p in parts:
                    vi = int(p.split("/")[0])
                    idx.append(vi - 1 if vi > 0 else n_v + vi)
                v0 = idx[0]
                for i in range(1, len(idx) - 1):
                    tris.append((v0, idx[i], idx[i + 1]))
                    tri_colors.append(cur_color)
            elif s.startswith("usemtl "):
                mat = s[7:].strip()
                cur_color = mtl_colors.get(mat, (0.8, 0.8, 0.8))
            elif s.startswith("mtllib "):
                lib = s[7:].strip()
                mtl_colors.update(load_mtl(os.path.join(obj_dir, lib)))

    v_arr = np.asarray(verts, dtype=np.float64)
    t_arr = np.asarray(tris, dtype=np.int32)
    c_arr = np.asarray(tri_colors, dtype=np.float64)
    return v_arr, t_arr, c_arr


def compute_face_normals_and_shading(verts, tris, base_colors):
    p0 = verts[tris[:, 0]]
    p1 = verts[tris[:, 1]]
    p2 = verts[tris[:, 2]]
    e1 = p1 - p0
    e2 = p2 - p0
    normals = np.cross(e1, e2)
    lengths = np.linalg.norm(normals, axis=1, keepdims=True)
    valid = lengths[:, 0] > 1e-12
    normals = np.divide(normals, np.where(lengths > 1e-12, lengths, 1.0))

    light_dir = np.array([0.40, 0.85, 0.35], dtype=np.float64)
    light_dir /= np.linalg.norm(light_dir)
    ndotl = np.maximum(0.0, np.sum(normals * light_dir, axis=1))
    intensity = 0.38 + 0.62 * ndotl
    shaded = np.clip(base_colors * intensity[:, None] * 255.0, 0.0, 255.0).astype(np.uint8)
    return normals, p0, valid, shaded


def rasterize_triangles(sx, sy, depth, shaded_rgb, w, h, bg_rgb):
    """Vectorized z-buffer rasterizer minimizing `depth` (smaller depth = closer)."""
    color_buf = np.empty((h, w, 3), dtype=np.uint8)
    color_buf[:, :] = bg_rgb
    z_buf = np.full((h, w), np.inf, dtype=np.float64)

    if len(sx) == 0:
        return color_buf

    x0, x1, x2 = sx[:, 0], sx[:, 1], sx[:, 2]
    y0, y1, y2 = sy[:, 0], sy[:, 1], sy[:, 2]
    z0, z1, z2 = depth[:, 0], depth[:, 1], depth[:, 2]

    area2 = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0)
    keep = np.abs(area2) > 1e-3

    bx0 = np.maximum(0, np.floor(np.minimum(x0, np.minimum(x1, x2))).astype(np.int32))
    bx1 = np.minimum(w - 1, np.ceil(np.maximum(x0, np.maximum(x1, x2))).astype(np.int32))
    by0 = np.maximum(0, np.floor(np.minimum(y0, np.minimum(y1, y2))).astype(np.int32))
    by1 = np.minimum(h - 1, np.ceil(np.maximum(y0, np.maximum(y1, y2))).astype(np.int32))

    keep &= (bx1 >= bx0) & (by1 >= by0)
    if not np.any(keep):
        return color_buf

    x0, x1, x2 = x0[keep], x1[keep], x2[keep]
    y0, y1, y2 = y0[keep], y1[keep], y2[keep]
    z0, z1, z2 = z0[keep], z1[keep], z2[keep]
    area2 = area2[keep]
    bx0, bx1, by0, by1 = bx0[keep], bx1[keep], by0[keep], by1[keep]
    colors = shaded_rgb[keep]

    bw = bx1 - bx0 + 1
    bh = by1 - by0 + 1
    areas = bw * bh

    large_mask = areas > 512
    # Rasterize large triangles (walls, floors) with per-triangle NumPy slices
    for i in np.flatnonzero(large_mask):
        ix0, ix1 = int(bx0[i]), int(bx1[i]) + 1
        iy0, iy1 = int(by0[i]), int(by1[i]) + 1
        xs = np.arange(ix0, ix1, dtype=np.float64)[None, :] + 0.5
        ys = np.arange(iy0, iy1, dtype=np.float64)[:, None] + 0.5

        inv_a = 1.0 / area2[i]
        w0 = ((x1[i] - xs) * (y2[i] - ys) - (y1[i] - ys) * (x2[i] - xs)) * inv_a
        w1 = ((x2[i] - xs) * (y0[i] - ys) - (y2[i] - ys) * (x0[i] - xs)) * inv_a
        w2 = 1.0 - w0 - w1

        inside = (w0 >= -1e-5) & (w1 >= -1e-5) & (w2 >= -1e-5)
        if not np.any(inside):
            continue
        pz = w0 * z0[i] + w1 * z1[i] + w2 * z2[i]
        sub_z = z_buf[iy0:iy1, ix0:ix1]
        hit = inside & (pz < sub_z)
        if np.any(hit):
            sub_z[hit] = pz[hit]
            color_buf[iy0:iy1, ix0:ix1][hit] = colors[i]

    # Batch-rasterize small/medium triangles
    small_idx = np.flatnonzero(~large_mask)
    if len(small_idx) == 0:
        return color_buf

    z_flat = z_buf.ravel()
    c_flat = color_buf.reshape(-1, 3)

    s_areas = areas[small_idx]
    max_batch_pixels = 2_000_000
    n_small = len(small_idx)
    start = 0
    while start < n_small:
        cum = np.cumsum(s_areas[start:])
        count = int(np.searchsorted(cum, max_batch_pixels, side="right"))
        if count == 0:
            count = 1
        end = start + count
        batch = small_idx[start:end]
        b_areas = s_areas[start:end]
        start = end

        total_px = int(b_areas.sum())
        tri_ids = np.repeat(np.arange(len(batch), dtype=np.int32), b_areas)
        b_cum = np.cumsum(b_areas)
        b_starts = b_cum - b_areas
        local = np.arange(total_px, dtype=np.int32) - np.repeat(b_starts, b_areas)

        b_bw = bw[batch]
        dx = local % b_bw[tri_ids]
        dy = local // b_bw[tri_ids]
        px_i = bx0[batch][tri_ids] + dx
        py_i = by0[batch][tri_ids] + dy
        px = px_i.astype(np.float64) + 0.5
        py = py_i.astype(np.float64) + 0.5

        tx0, tx1, tx2 = x0[batch][tri_ids], x1[batch][tri_ids], x2[batch][tri_ids]
        ty0, ty1, ty2 = y0[batch][tri_ids], y1[batch][tri_ids], y2[batch][tri_ids]
        inv_a = 1.0 / area2[batch][tri_ids]

        w0 = ((tx1 - px) * (ty2 - py) - (ty1 - py) * (tx2 - px)) * inv_a
        w1 = ((tx2 - px) * (ty0 - py) - (ty2 - py) * (tx0 - px)) * inv_a
        w2 = 1.0 - w0 - w1

        inside = (w0 >= -1e-5) & (w1 >= -1e-5) & (w2 >= -1e-5)
        if not np.any(inside):
            continue

        tri_in = tri_ids[inside]
        w0 = w0[inside]
        w1 = w1[inside]
        w2 = w2[inside]
        pz = w0 * z0[batch][tri_in] + w1 * z1[batch][tri_in] + w2 * z2[batch][tri_in]
        pix_idx = py_i[inside].astype(np.int64) * w + px_i[inside].astype(np.int64)

        cur_z = z_flat[pix_idx]
        closer = pz < cur_z
        if not np.any(closer):
            continue

        pix_idx = pix_idx[closer]
        pz = pz[closer]
        tri_win = tri_in[closer]

        np.minimum.at(z_flat, pix_idx, pz)
        winners = pz <= z_flat[pix_idx] + 1e-12
        if np.any(winners):
            c_flat[pix_idx[winners]] = colors[batch][tri_win[winners]]

    return color_buf


def render_ortho_top(verts, tris, normals, valid, shaded_rgb, size=800):
    bg = np.array([38, 42, 50], dtype=np.uint8)
    if len(verts) == 0 or len(tris) == 0:
        return np.full((size, size, 3), bg, dtype=np.uint8)

    bmin = verts.min(axis=0)
    bmax = verts.max(axis=0)
    center = 0.5 * (bmin + bmax)
    span = max(bmax[0] - bmin[0], bmax[2] - bmin[2], 1.0)
    scale = (size * 0.90) / span

    # Cull downward-facing triangles (ceilings have normal -Y) and degenerate ones
    vis = valid & (normals[:, 1] > 1e-5)
    t_vis = tris[vis]
    c_vis = shaded_rgb[vis]
    if len(t_vis) == 0:
        return np.full((size, size, 3), bg, dtype=np.uint8)

    p = verts[t_vis]  # (Nt, 3, 3)
    sx = (p[:, :, 0] - center[0]) * scale + size * 0.5
    sy = (p[:, :, 2] - center[2]) * scale + size * 0.5
    depth = -p[:, :, 1]
    return rasterize_triangles(sx, sy, depth, c_vis, size, size, bg)


def render_perspective_34(verts, tris, normals, p0, valid, shaded_rgb, size=800):
    bg = np.array([38, 42, 50], dtype=np.uint8)
    if len(verts) == 0 or len(tris) == 0:
        return np.full((size, size, 3), bg, dtype=np.uint8)

    bmin = verts.min(axis=0)
    bmax = verts.max(axis=0)
    center = 0.5 * (bmin + bmax)
    target = np.array([center[0], bmin[1] + 0.35 * (bmax[1] - bmin[1]), center[2]], dtype=np.float64)
    radius = 0.5 * float(np.linalg.norm(bmax - bmin))
    radius = max(radius, 1.0)

    fov_deg = 45.0
    fov_rad = np.deg2rad(fov_deg)
    dist = (radius / np.sin(fov_rad * 0.5)) * 0.95

    view_dir = np.array([0.62, 0.88, 0.72], dtype=np.float64)
    view_dir /= np.linalg.norm(view_dir)
    cam_pos = target + view_dir * dist

    forward = target - cam_pos
    forward /= np.linalg.norm(forward)
    world_up = np.array([0.0, 1.0, 0.0], dtype=np.float64)
    right = np.cross(forward, world_up)
    right /= np.linalg.norm(right)
    up = np.cross(right, forward)

    # Backface culling in world space (also culls ceilings facing -Y when camera is above)
    to_cam = cam_pos[None, :] - p0
    facing = np.sum(normals * to_cam, axis=1) > 0.0
    vis = valid & facing
    t_vis = tris[vis]
    c_vis = shaded_rgb[vis]
    if len(t_vis) == 0:
        return np.full((size, size, 3), bg, dtype=np.uint8)

    rel = verts - cam_pos[None, :]
    xc = rel @ right
    yc = rel @ up
    zc = rel @ forward  # positive in front of camera

    t_zc = zc[t_vis]
    in_front = np.all(t_zc > 1.0, axis=1)
    t_vis = t_vis[in_front]
    c_vis = c_vis[in_front]
    t_zc = t_zc[in_front]
    if len(t_vis) == 0:
        return np.full((size, size, 3), bg, dtype=np.uint8)

    f = (size * 0.5) / np.tan(fov_rad * 0.5)
    t_xc = xc[t_vis]
    t_yc = yc[t_vis]
    sx = size * 0.5 + f * (t_xc / t_zc)
    sy = size * 0.5 - f * (t_yc / t_zc)
    return rasterize_triangles(sx, sy, t_zc, c_vis, size, size, bg)


def main():
    if len(sys.argv) != 3:
        sys.stderr.write("usage: render-obj.py <in.obj> <out.png>\n")
        sys.exit(2)

    in_obj, out_png = sys.argv[1], sys.argv[2]
    verts, tris, base_colors = load_obj(in_obj)
    normals, p0, valid, shaded_rgb = compute_face_normals_and_shading(verts, tris, base_colors)

    left_img = render_ortho_top(verts, tris, normals, valid, shaded_rgb, size=800)
    right_img = render_perspective_34(verts, tris, normals, p0, valid, shaded_rgb, size=800)

    combined = np.concatenate([left_img, right_img], axis=1)
    Image.fromarray(combined, mode="RGB").save(out_png)


if __name__ == "__main__":
    main()
