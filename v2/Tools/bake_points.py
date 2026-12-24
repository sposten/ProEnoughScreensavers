"""Bake a GLB into an oriented point cloud for Leviathan.
blender -b -P Tools/bake_points.py -- in.glb out.bin perm [count] [preview.png]
perm: three signed axes giving (span x, up y, forward z) from the model's Blender axes, e.g. "x,z,-y".
Output: count x (int16 x,y,z,  int8 oct normal u,v), length normalised so the body spans z in [-1, 1] (head +1).
Points are shuffled, so any prefix is an even sample."""
import bpy, sys, os, numpy as np
a = sys.argv[sys.argv.index("--") + 1:]
src, out, perm = a[0], a[1], a[2].split(","); N = int(a[3]) if len(a) > 3 else 262144
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=src)
rng = np.random.default_rng(7); T = []
for o in bpy.context.scene.objects:
    if o.type != "MESH": continue
    m = o.data; m.calc_loop_triangles()
    v = np.empty(len(m.vertices) * 3); m.vertices.foreach_get("co", v); v = v.reshape(-1, 3)
    M = np.array(o.matrix_world); v = v @ M[:3, :3].T + M[:3, 3]
    t = np.empty(len(m.loop_triangles) * 3, int); m.loop_triangles.foreach_get("vertices", t); T.append(v[t.reshape(-1, 3)])
T = np.concatenate(T)
ax = {"x": 0, "y": 1, "z": 2}
T = np.stack([T[..., ax[p[-1]]] * (-1 if p[0] == "-" else 1) for p in perm], -1)
def norm(T):
    lo, hi = T.min((0, 1)), T.max((0, 1)); return (T - (lo + hi) / 2) / ((hi[2] - lo[2]) / 2)
def ramp(a, b, x): k = np.clip((x - a) / (b - a), 0, 1); return k * k * (3 - 2 * k)
T = norm(T); name = os.path.basename(src).split(".")[0]
if name == "whale":      # generated with a fish's upright tail: roll the flukes flat
    g = ramp(-.60, -.76, T[..., 2]) * np.pi / 2; x, y = T[..., 0].copy(), T[..., 1].copy() - .112
    T[..., 0], T[..., 1] = x * np.cos(g) - y * np.sin(g) * 1.35, x * np.sin(g) + y * np.cos(g) + .112
if name == "phoenix":    # lift the head so the beak points where it flies
    y0, z0 = -.02, .56; g = ramp(.50, .64, T[..., 2]) * np.radians(68) * (np.abs(T[..., 0]) < .22); y, z = T[..., 1] - y0, T[..., 2] - z0
    T[..., 1], T[..., 2] = y0 + y * np.cos(g) + z * np.sin(g), z0 + z * np.cos(g) - y * np.sin(g)
if name == "dragon":     # stretch the body between the legs into a proper serpent
    z = T[..., 2]; T[..., 2] = z + 3.4 * (np.clip(z, -.26, .03) + np.clip(z, .24, .53)); T = norm(T)
flip = np.linalg.det(np.array([[(-1 if p[0] == "-" else 1) * (ax[p[-1]] == i) for i in range(3)] for p in perm]))
n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]) * flip; A = np.linalg.norm(n, axis=1); n /= np.maximum(A, 1e-12)[:, None]
f = rng.choice(len(T), N, p=A / A.sum()); r = np.sqrt(rng.random(N)); s = rng.random(N)
P = T[f, 0] * (1 - r)[:, None] + T[f, 1] * (r * (1 - s))[:, None] + T[f, 2] * (r * s)[:, None]; n = n[f]
if name == "whale":      # mirror the better-posed flipper onto both sides
    k = P[:, 0] > 0; j = rng.choice(np.flatnonzero(k), N); P, n = P[j], n[j]; m = np.where(rng.random(N) < .5, -1, 1); P[:, 0] *= m; n[:, 0] *= m
print("EXTENT", src, T.min((0, 1)), T.max((0, 1)), "tris", len(T))
S = max(1.0, np.abs(P).max()); print("SCALE", S)
o = n / np.abs(n).sum(1)[:, None]; u, w = o[:, 0].copy(), o[:, 1].copy(); neg = o[:, 2] < 0
uu = (1 - np.abs(w)) * np.where(u >= 0, 1, -1); ww = (1 - np.abs(u)) * np.where(w >= 0, 1, -1); u[neg] = uu[neg]; w[neg] = ww[neg]
rec = np.zeros(N, dtype=[("p", "<i2", 3), ("n", "i1", 2)])
rec["p"] = np.round(P / S * 32767); rec["n"] = np.round(np.stack([u, w], 1) * 127)
if out != "-":
    with open(out, "wb") as fh: fh.write(np.array([S], "<f4").tobytes() + np.array([N], "<u4").tobytes() + rec.tobytes())
if len(a) > 4:   # three density views: top (x,z), side (z,y), front (x,y)
    W = 420; im = np.zeros((W, W * 3))
    for k, (i, j) in enumerate([(0, 2), (2, 1), (0, 1)]):
        X = ((P[:, i] / S * .48 + .5) * W).astype(int).clip(0, W - 1); Y = ((P[:, j] / S * .48 + .5) * W).astype(int).clip(0, W - 1)
        np.add.at(im, (Y, X + k * W), 1)
    im = np.clip(im / 8, 0, 1) ** .6; img = bpy.data.images.new("p", W * 3, W); px = np.ones((W, W * 3, 4), "f4"); px[..., :3] = im[..., None]
    img.pixels.foreach_set(px.ravel()); img.filepath_raw = a[4]; img.file_format = "PNG"; img.save()
