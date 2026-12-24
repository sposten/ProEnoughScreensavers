"""Builds the Harvest Gathering models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/harvest_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px turkey for the app icon (--icon)

aux per kind (all "vector" morphs, offsets the saver blends in with a per-object amount A):
  turkey    = the "gobble" pose: tail fans wider, head thrusts forward, snood swings
  pilgrim / wampanoag = a wave: the raised forearm swings about the elbow (A runs -1..1)
  others    = 0

The two people are drawn in the same friendly peg-doll style, same size, same smile and the same wave, so
neither is a caricature. The Pilgrim wears a plain capotain hat (no buckle: buckles are a later myth), a
falling-band linen collar and russet wool. The Wampanoag figure (the nation that shared the 1621 harvest)
wears a deerskin mantle with fringe, a wampum (quahog purple and whelk white) necklace, a woven wampum belt
and headband, braided hair and a single turkey feather; no Plains war bonnet, face paint or weapons.
"""
import bpy, bmesh, math, os, sys, gzip, struct
import numpy as np
from mathutils import Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "saver", "assets")
MODELS = os.path.join(ROOT, "models")
os.makedirs(OUT, exist_ok=True); os.makedirs(MODELS, exist_ok=True)
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
rng = np.random.default_rng(1621)

# global material codes shared with the screensaver's shader
NAMES_ = ["tk_body", "tail_a", "tail_b", "tail_c", "tk_tip", "beak", "wattle", "eye_white", "eye_dark",
          "crust", "filling", "cream", "cran", "green", "skin_a", "skin_b", "pil_cloth", "linen", "felt",
          "deerskin", "deerskin2", "wampum_p", "shell", "wampum_belt", "hair", "kernel", "husk", "leaf",
          "blush", "mouth", "band", "feather_t", "brass", "pumpkin", "stem", "wicker", "grape",
          "apple", "acorn", "acorn_cap", "gourd"]
MAT = {n: i for i, n in enumerate(NAMES_)}
# Cycles look of each material: base colour, metallic, roughness, emission colour, emission strength, extras
LOOK = {
    "tk_body":    ((0.16, 0.07, 0.025), 0.3, 0.35, None, 0, dict(coat=0.4)),
    "tail_a":     ((0.85, 0.28, 0.03), 0.0, 0.45, None, 0, dict(sheen=0.5)),
    "tail_b":     ((0.95, 0.62, 0.08), 0.0, 0.45, None, 0, dict(sheen=0.5)),
    "tail_c":     ((0.45, 0.13, 0.03), 0.0, 0.45, None, 0, dict(sheen=0.5)),
    "tk_tip":     ((0.95, 0.88, 0.72), 0.0, 0.55, None, 0, dict(sheen=0.6)),
    "beak":       ((1.0, 0.55, 0.05), 0.0, 0.3, None, 0, dict(coat=0.5)),
    "wattle":     ((0.85, 0.03, 0.04), 0.0, 0.3, None, 0, dict(coat=0.6)),
    "eye_white":  ((0.95, 0.95, 0.93), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "eye_dark":   ((0.01, 0.01, 0.012), 0.0, 0.08, None, 0, dict(coat=1.0)),
    "crust":      ((0.80, 0.50, 0.18), 0.0, 0.6, None, 0, {}),
    "filling":    ((0.75, 0.30, 0.04), 0.0, 0.32, None, 0, dict(coat=0.3)),
    "cream":      ((0.98, 0.96, 0.90), 0.0, 0.45, None, 0, dict(sheen=0.4)),
    "cran":       ((0.45, 0.0, 0.03), 0.0, 0.12, None, 0, dict(coat=1.0)),
    "green":      ((0.10, 0.28, 0.05), 0.0, 0.45, None, 0, {}),
    "skin_a":     ((0.92, 0.70, 0.56), 0.0, 0.5, None, 0, dict(sheen=0.3)),
    "skin_b":     ((0.62, 0.40, 0.26), 0.0, 0.5, None, 0, dict(sheen=0.3)),
    "pil_cloth":  ((0.28, 0.12, 0.06), 0.0, 0.7, None, 0, dict(sheen=0.4)),
    "linen":      ((0.95, 0.94, 0.90), 0.0, 0.6, None, 0, dict(sheen=0.3)),
    "felt":       ((0.03, 0.025, 0.025), 0.0, 0.65, None, 0, dict(sheen=0.5)),
    "deerskin":   ((0.66, 0.47, 0.30), 0.0, 0.7, None, 0, dict(sheen=0.4)),
    "deerskin2":  ((0.52, 0.34, 0.20), 0.0, 0.7, None, 0, dict(sheen=0.4)),
    "wampum_p":   ((0.32, 0.10, 0.38), 0.0, 0.18, None, 0, dict(coat=0.8)),
    "shell":      ((0.94, 0.92, 0.88), 0.0, 0.18, None, 0, dict(coat=0.8)),
    "wampum_belt": ((0.45, 0.25, 0.48), 0.0, 0.35, None, 0, {}),
    "hair":       ((0.035, 0.025, 0.02), 0.0, 0.35, None, 0, dict(sheen=0.5)),
    "kernel":     ((0.95, 0.62, 0.10), 0.0, 0.2, None, 0, dict(coat=0.8)),
    "husk":       ((0.78, 0.70, 0.45), 0.0, 0.6, None, 0, {}),
    "leaf":       ((0.85, 0.20, 0.03), 0.0, 0.5, (1.0, 0.35, 0.05), 0.6, {}),
    "blush":      ((0.95, 0.45, 0.45), 0.0, 0.6, None, 0, {}),
    "mouth":      ((0.25, 0.04, 0.03), 0.0, 0.5, None, 0, {}),
    "band":       ((0.30, 0.18, 0.08), 0.0, 0.5, None, 0, {}),
    "feather_t":  ((0.40, 0.22, 0.10), 0.0, 0.5, None, 0, dict(sheen=0.5)),
    "brass":      ((1.0, 0.76, 0.32), 1.0, 0.15, None, 0, {}),
    "pumpkin":    ((0.90, 0.36, 0.03), 0.0, 0.38, None, 0, dict(coat=0.3)),
    "stem":       ((0.32, 0.27, 0.12), 0.0, 0.7, None, 0, {}),
    "wicker":     ((0.62, 0.42, 0.20), 0.0, 0.65, None, 0, {}),
    "grape":      ((0.20, 0.04, 0.28), 0.0, 0.12, None, 0, dict(coat=0.8)),
    "apple":      ((0.65, 0.03, 0.03), 0.0, 0.2, None, 0, dict(coat=0.8)),
    "acorn":      ((0.45, 0.22, 0.07), 0.0, 0.22, None, 0, dict(coat=0.6)),
    "acorn_cap":  ((0.36, 0.26, 0.13), 0.0, 0.75, None, 0, {}),
    "gourd":      ((0.95, 0.72, 0.10), 0.0, 0.3, None, 0, dict(coat=0.4)),
}

# ------------------------------------------------------------------ scene helpers
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


_mats = {}
def material(name):
    if name in _mats: return _mats[name]
    base, metal, rough, emc, ems, ex = LOOK[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*base, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emc:
        b.inputs["Emission Color"].default_value = (*emc, 1)
        b.inputs["Emission Strength"].default_value = ems
    if "coat" in ex: b.inputs["Coat Weight"].default_value = ex["coat"]
    if "sheen" in ex: b.inputs["Sheen Weight"].default_value = ex["sheen"]
    if "transmission" in ex: b.inputs["Transmission Weight"].default_value = ex["transmission"]
    if "ior" in ex: b.inputs["IOR"].default_value = ex["ior"]
    m["code"] = MAT[name]
    _mats[name] = m
    return m


def collection(name):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name); bpy.context.scene.collection.children.link(c)
    return c


def make_obj(name, verts, faces, mats, coll, smooth=True, aux=None, recalc=True):
    """mats: one material name, or a list with one name per face."""
    verts = np.asarray(verts, float)
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts.tolist(), [], [list(map(int, f)) for f in faces])
    me.validate(clean_customdata=False)
    if recalc:
        bm = bmesh.new(); bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(me); bm.free()
    names = [mats] * len(me.polygons) if isinstance(mats, str) else list(mats)
    uniq = list(dict.fromkeys(names))
    for u in uniq: me.materials.append(material(u))
    me.polygons.foreach_set("material_index", [uniq.index(n) for n in names])
    me.polygons.foreach_set("use_smooth", [bool(smooth)] * len(me.polygons))
    if aux is not None:
        a = me.attributes.new("aux", "FLOAT_VECTOR", "POINT")
        a.data.foreach_set("vector", np.asarray(aux, np.float32).ravel())
    ob = bpy.data.objects.new(name, me)
    coll.objects.link(ob)
    return ob


def grid_faces(nu, nv, wrap_v=False, wrap_u=False):
    f = []
    for i in range(nu - (0 if wrap_u else 1)):
        for j in range(nv - (0 if wrap_v else 1)):
            a = i * nv + j; b = i * nv + (j + 1) % nv
            c = ((i + 1) % nu) * nv + (j + 1) % nv; d = ((i + 1) % nu) * nv + j
            f.append((a, b, c, d))
    return f


def tube(path, radius, segs=12, cap=True):
    path = np.asarray(path, float); n = len(path)
    r = np.broadcast_to(np.asarray(radius, float), (n,))
    T = np.gradient(path, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]
    up = np.array([0, 0, 1.0]) if abs(T[0][2]) < 0.9 else np.array([1.0, 0, 0])
    N = [np.cross(T[0], up)]; N[0] /= np.linalg.norm(N[0])
    for i in range(1, n):
        v = N[-1] - np.dot(N[-1], T[i]) * T[i]; N.append(v / np.linalg.norm(v))
    N = np.array(N); B = np.cross(T, N)
    ang = np.linspace(0, 2 * np.pi, segs, endpoint=False)
    V = path[:, None, :] + r[:, None, None] * (np.cos(ang)[None, :, None] * N[:, None, :] + np.sin(ang)[None, :, None] * B[:, None, :])
    V = list(V.reshape(-1, 3)); F = grid_faces(n, segs, wrap_v=True)
    if cap:
        c0 = len(V); V.append(path[0]); c1 = len(V); V.append(path[-1])
        for j in range(segs):
            F.append((c0, (j + 1) % segs, j))
            F.append((c1, (n - 1) * segs + j, (n - 1) * segs + (j + 1) % segs))
    return np.array(V), F


def prism(poly, y0, y1):
    """2D polygon in the x/z plane extruded along y from y0 to y1."""
    poly = np.asarray(poly, float); n = len(poly)
    V = [(x, y0, z) for x, z in poly] + [(x, y1, z) for x, z in poly]
    F = [tuple(range(n))[::-1], tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n; F.append((i, j, n + j, n + i))
    return np.array(V), F


def merge(parts):
    V, F, M, A = [], [], [], []
    off = 0
    for p in parts:
        v, f, m = p[0], p[1], p[2]
        a = p[3] if len(p) > 3 and p[3] is not None else np.zeros((len(v), 3))
        V.append(np.asarray(v, float)); A.append(np.asarray(a, float))
        F += [tuple(i + off for i in face) for face in f]
        M += [m] * len(f) if isinstance(m, str) else list(m)
        off += len(v)
    return np.concatenate(V), F, M, np.concatenate(A)



# ------------------------------------------------------------------ extra geometry helpers
def rotm(axis, ang):
    a = np.asarray(axis, float); a = a / np.linalg.norm(a)
    K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    return np.eye(3) + math.sin(ang) * K + (1 - math.cos(ang)) * K @ K


def ico(sub):
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    V = np.array([v.co[:] for v in bm.verts]); F = [tuple(v.index for v in f.verts) for f in bm.faces]
    bm.free()
    return V, F


def ell(c, r, sub=3, R=None):
    V, F = ico(sub)
    V = V * np.asarray(r, float)
    if R is not None: V = V @ R.T
    return V + np.asarray(c, float), F


def lathe(prof, segs=48, mod=None, wrap_u=False, cap0=False, cap1=False):
    """prof: list of (r, z). mod(a, i) -> (r multiplier, z offset) per angle and profile row."""
    prof = np.asarray(prof, float); n = len(prof)
    a = np.linspace(0, 2 * np.pi, segs, endpoint=False)
    V = []
    for i, (r, z) in enumerate(prof):
        for aj in a:
            m, dz = mod(aj, i) if mod else (1.0, 0.0)
            V.append((r * m * math.cos(aj), r * m * math.sin(aj), z + dz))
    F = grid_faces(n, segs, wrap_v=True, wrap_u=wrap_u)
    if cap0:
        c = len(V); V.append((0, 0, prof[0][1]))
        F += [(c, (j + 1) % segs, j) for j in range(segs)]
    if cap1:
        c = len(V); V.append((0, 0, prof[-1][1]))
        F += [(c, (n - 1) * segs + j, (n - 1) * segs + (j + 1) % segs) for j in range(segs)]
    return np.array(V), F


def orient(V, d, origin):
    """rotate local +z onto direction d, then move to origin"""
    d = np.asarray(d, float); d /= np.linalg.norm(d)
    z = np.array([0, 0, 1.0]); ax = np.cross(z, d)
    if np.linalg.norm(ax) < 1e-6: R = np.eye(3) if d[2] > 0 else rotm((1, 0, 0), math.pi)
    else: R = rotm(ax, math.acos(np.clip(np.dot(z, d), -1, 1)))
    return V @ R.T + np.asarray(origin, float)


def feather(L, W, T, nu=18, nv=14):
    """flat teardrop vane along local +z from 0 to L; returns verts, faces, u per face row"""
    us = np.linspace(0, 1, nu); vs = np.linspace(0, 2 * np.pi, nv, endpoint=False)
    uu, vv = np.meshgrid(us, vs, indexing="ij")
    w = W * np.sin(np.pi * uu) ** 0.6 * (0.45 + 0.55 * uu)
    t = T * np.sin(np.pi * uu) ** 0.5 + 0.003
    P = np.stack([w * np.cos(vv), t * np.sin(vv) + 0.10 * L * uu ** 2, uu * L], -1).reshape(-1, 3)
    F = grid_faces(nu, nv, wrap_v=True)
    rows = [us[i] for i in range(nu - 1) for _ in range(nv)]
    return P, F, rows


def zeros(V): return np.zeros((len(V), 3))


# ------------------------------------------------------------------ 1. comic turkey
def build_turkey(coll):
    parts = []
    HEAD = np.array([0, -0.11, -0.05])
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = ell((0, 0, 0.72), (0.60, 0.55, 0.60), 5); add(v, f, "tk_body")
    for s in (-1, 1):
        v, f = ell((0, 0, 0), (0.13, 0.38, 0.30), 3, rotm((0, 1, 0), s * 0.3)); add(v + np.array([s * 0.57, 0.04, 0.70]), f, "tk_body")
    nv_, nf = tube(np.array([[0, -0.12, 0.95], [0, -0.26, 1.15], [0, -0.36, 1.30]]), np.array([0.22, 0.18, 0.16]), 16)
    w = np.clip((nv_[:, 2] - 0.95) / 0.35, 0, 1)[:, None]
    add(nv_, nf, "tk_body", HEAD * w)
    v, f = ell((0, -0.40, 1.42), (0.25, 0.25, 0.27), 4); add(v, f, "tk_body", np.tile(HEAD, (len(v), 1)))
    for s in (-1, 1):
        v, f = ell((s * 0.10, -0.60, 1.50), (0.10, 0.07, 0.12), 3); add(v, f, "eye_white", np.tile(HEAD, (len(v), 1)))
        v, f = ell((s * 0.082, -0.665, 1.485), (0.045, 0.025, 0.055), 3); add(v, f, "eye_dark", np.tile(HEAD, (len(v), 1)))
        # comic eyebrows
        bx = np.linspace(-0.06, 0.06, 6)
        bp = np.stack([s * 0.10 + bx, np.full(6, -0.66), 1.655 - 0.30 * bx * s - 2.0 * bx ** 2], 1)
        v, f = tube(bp, 0.016, 8); add(v, f, "tk_body", np.tile(HEAD, (len(v), 1)))
    bv, bf = lathe([(0.085, 0), (0.06, 0.1), (0.0, 0.2)], 24, cap0=True)
    bv = orient(bv, (0, -1, -0.35), (0, -0.60, 1.36)); add(bv, bf, "beak", np.tile(HEAD, (len(bv), 1)))
    sp = np.array([[0, -0.64, 1.44], [0.05, -0.73, 1.40], [0.075, -0.78, 1.28], [0.075, -0.75, 1.15]])
    sv, sf = tube(sp, np.array([0.035, 0.045, 0.05, 0.04]), 12)
    sw_ = np.clip((1.44 - sv[:, 2]) / 0.29, 0, 1)[:, None]
    add(sv, sf, "wattle", HEAD + np.array([0.10, -0.02, 0.0]) * sw_)
    v, f = ell((0, -0.53, 1.20), (0.07, 0.06, 0.11), 3); add(v, f, "wattle", np.tile(HEAD * 0.8, (len(v), 1)))
    for s in (-1, 1):
        v, f = tube(np.array([[s * 0.2, -0.05, 0.22], [s * 0.21, -0.08, 0.0], [s * 0.22, -0.1, -0.18]]), 0.045, 10); add(v, f, "beak")
        for dx, dy in ((-0.11, -0.16), (0.0, -0.2), (0.11, -0.16), (0.0, 0.1)):
            v, f = tube(np.array([[s * 0.22, -0.1, -0.18], [s * 0.22 + dx, -0.1 + dy, -0.22]]), np.array([0.03, 0.018]), 8); add(v, f, "beak")
    # the tail fan: nine banded feathers in a semicircle behind the body
    piv = np.array([0, 0.34, 0.62]); K = 9
    cyc = ["tail_a", "tail_b", "tail_c"]
    for k, phi in enumerate(np.linspace(-1.35, 1.35, K)):
        P, F, rows = feather(1.05, 0.25, 0.03)
        P = P + np.array([0, 0, 0.15])
        R = rotm((0, 1, 0), phi)
        Pw = P @ R.T + piv + np.array([0, 0.18 + 0.012 * k, 0])
        Rg = rotm((0, 1, 0), phi * 0.24) @ rotm((1, 0, 0), -0.12)
        aux = (Pw - piv) @ Rg.T + piv - Pw
        mats = [cyc[k % 3] if u < 0.58 else "tk_body" if u < 0.70 else "tk_tip" for u in rows]
        parts.append((Pw, F, mats, aux))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("turkey", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. pumpkin pie with whipped cream
def build_pie(coll):
    parts = []
    def flute(a, i):
        if i >= 3: return 1 + 0.022 * math.cos(26 * a), (0.025 * math.cos(26 * a) if 3 <= i <= 6 else 0.0)
        return 1.0, 0.0
    v, f = lathe([(0.0, 0.0), (0.82, 0.0), (0.95, 0.20), (1.04, 0.28), (1.10, 0.33), (1.07, 0.39), (0.98, 0.38), (0.92, 0.33), (0.90, 0.31)],
                 156, flute)
    parts.append((v, f, "crust"))
    v, f = lathe([(0.0, 0.335), (0.5, 0.33), (0.80, 0.318), (0.925, 0.31)], 96)
    parts.append((v, f, "filling"))
    n = 36
    prof = []
    for i in range(n):
        t = i / (n - 1)
        prof.append((0.30 * (1 - t) ** 0.75 + 0.002, 0.32 + 0.36 * t))
    def swirl(a, i):
        t = i / (n - 1)
        return 1 + 0.16 * math.cos(5 * a + 14 * t) * (1 - t * 0.5), 0.0
    v, f = lathe(prof, 72, swirl, cap1=True)
    v = v + np.array([0.0, 0.0, 0.0])
    parts.append((v, f, "cream"))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((1, 0, 0), math.radians(58)).T
    return [make_obj("pie", V_, F_, M_, coll)]


# ------------------------------------------------------------------ 3. Pilgrim hat with a buckle
def box(x0, x1, y0, y1, z0, z1):
    return prism([(x0, z0), (x1, z0), (x1, z1), (x0, z1)], y0, y1)


def build_hat(coll):
    parts = []
    def crown_r(z): return 0.55 - 0.07 * z / 1.05
    v, f = lathe([(0.545, 0.03), (0.52, 0.40), (0.49, 0.85), (0.48, 1.02), (0.40, 1.07), (0.0, 1.09)], 72)
    parts.append((v, f, "felt"))
    v, f = lathe([(0.52, -0.02), (1.02, -0.035), (1.04, 0.0), (1.02, 0.035), (0.52, 0.04)], 96, wrap_u=False)
    parts.append((v, f, "felt"))
    v, f = lathe([(0.553, 0.04), (0.562, 0.05), (0.555, 0.29), (0.542, 0.30)], 72, wrap_u=True)
    parts.append((v, f, "band"))
    # the buckle: a square brass frame with a prong, on the front of the band
    yb = -crown_r(0.17) - 0.012
    ox, oz, ix, iz, zc, t = 0.20, 0.17, 0.12, 0.095, 0.17, 0.045
    for b in (box(-ox, ox, yb - t, yb, zc + iz, zc + oz), box(-ox, ox, yb - t, yb, zc - oz, zc - iz),
              box(-ox, -ix, yb - t, yb, zc - iz, zc + iz), box(ix, ox, yb - t, yb, zc - iz, zc + iz),
              box(-0.018, 0.018, yb - t * 0.8, yb, zc - iz, zc + iz)):
        parts.append((b[0], b[1], "brass"))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((1, 0, 0), math.radians(18)).T
    ob = make_obj("hat", V_, F_, M_, coll)
    me = ob.data; br = me.materials.find("brass")
    me.polygons.foreach_set("use_smooth", [p.material_index != br for p in me.polygons])
    return [ob]


# ------------------------------------------------------------------ 6. pumpkin
def pumpkin_parts(c, s, stem=True):
    n = 40
    prof = []
    for i in range(n):
        t = i / (n - 1)
        r = math.sin(math.pi * t) ** 0.85
        z = -math.cos(math.pi * t) * 0.70
        if t > 0.82: z -= (t - 0.82) / 0.18 * 0.20
        if t < 0.12: z += (0.12 - t) / 0.12 * 0.12
        prof.append((r + 0.004, z))
    def ribs(a, i): return 0.92 + 0.08 * abs(math.sin(5 * a)) ** 0.5, 0.0
    v, f = lathe(prof, 120, ribs)
    out = [(v * s + c, f, "pumpkin")]
    if stem:
        top = prof[-1][1]
        sp = np.array([[0, 0, top - 0.05], [0, 0, top + 0.15], [0.05, 0, top + 0.30], [0.14, 0, top + 0.38]])
        def sm(a, i): return 1 + 0.12 * abs(math.cos(3 * a)), 0.0
        sv, sf = tube(sp, np.array([0.13, 0.10, 0.085, 0.07]), 18)
        out.append((sv * s + c, sf, "stem"))
        tt = np.linspace(0, 1, 60)
        tp = np.stack([-0.12 - 0.12 * np.cos(tt * 14) * (1 - 0.6 * tt), 0.12 * np.sin(tt * 14) * (1 - 0.6 * tt) - 0.05, top + 0.05 + 0.35 * tt], 1)
        tv, tf = tube(tp, 0.018, 6)
        out.append((tv * s + c, tf, "green"))
        lv, lf = ell((0, 0, 0), (0.28, 0.03, 0.18), 3, rotm((0, 1, 0), 0.5) @ rotm((1, 0, 0), -0.3))
        out.append((lv * s + c + np.array([0.28, -0.05, top + 0.08]) * s, lf, "green"))
    return out


def build_pumpkin(coll):
    V_, F_, M_, A_ = merge(pumpkin_parts(np.zeros(3), 1.0))
    return [make_obj("pumpkin", V_, F_, M_, coll)]


# ------------------------------------------------------------------ 7. cornucopia, the horn of plenty
def build_cornucopia(coll):
    parts = []
    u = np.linspace(0, 1, 90)
    cx = -0.55 + 1.45 * u - 0.15 * u ** 3
    cy = 0.25 * u
    cz = 0.05 - 0.10 * u + 0.75 * u ** 3.2
    # the tip curls round and up
    cx = cx - 0.25 * np.clip((u - 0.8) / 0.2, 0, 1) ** 2
    rad = (0.48 * (1 - u) ** 1.05 + 0.025) * (1 + 0.05 * np.abs(np.sin(u * np.pi * 16)))
    v, f = tube(np.stack([cx, cy, cz], 1), rad, 28, cap=False)
    parts.append((v, f, "wicker"))
    # a woven lip round the mouth
    a = np.linspace(0, 2 * np.pi, 49)[:-1]
    lip = np.stack([np.full_like(a, -0.555), 0.50 * np.cos(a), 0.05 + 0.50 * np.sin(a)], 1)
    v, f = tube(np.vstack([lip, lip[:1]]), 0.045, 10, cap=False); parts.append((v, f, "wicker"))
    # the harvest spilling out
    parts += pumpkin_parts(np.array([-0.78, -0.15, -0.18]), 0.30)
    parts += pumpkin_parts(np.array([-0.55, -0.05, 0.30]), 0.20, stem=True)
    v, f = ell((-0.95, -0.30, -0.32), (0.18, 0.17, 0.16), 3); parts.append((v, f, "apple"))
    v, f = tube(np.array([[-0.95, -0.30, -0.18], [-0.93, -0.30, -0.10]]), 0.015, 6); parts.append((v, f, "stem"))
    for k in range(11):
        gp = np.array([-0.98, -0.20, 0.22]) + np.array([0.09 * ((k * 7) % 5 - 2) * 0.8, -0.04 * (k % 3), -0.08 * (k // 3) + 0.02 * (k % 2)])
        v, f = ell(gp, (0.075, 0.075, 0.08), 2); parts.append((v, f, "grape"))
    v, f = tube(np.array([[-0.98, -0.18, 0.28], [-0.97, -0.15, 0.36], [-0.92, -0.12, 0.42]]), 0.015, 6); parts.append((v, f, "stem"))
    gz = np.linspace(0, 1, 30)
    gr = 0.13 * np.sin(np.pi * np.clip(gz, 0.02, 0.98)) ** 0.6 * (0.55 + 0.45 * (gz < 0.55) + 0.45 * (gz >= 0.55) * np.exp(-((gz - 0.55) / 0.25) ** 2))
    gpath = np.stack([-0.70 - 0.45 * gz, -0.42 + 0.10 * gz, -0.42 + 0.12 * gz ** 2], 1)
    v, f = tube(gpath, gr + 0.01, 16); parts.append((v, f, "gourd"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("cornucopia", V_, F_, M_, coll, recalc=False)]


# ------------------------------------------------------------------ 8. acorn
def build_acorn(coll):
    parts = []
    n = 30
    prof = []
    for i in range(n):
        t = i / (n - 1)
        z = -0.75 + 1.05 * t
        r = 0.52 * math.sin(math.pi * 0.5 * min(1.0, t * 1.25)) ** 0.75 * (1 - 0.15 * t)
        prof.append((r + 0.01 * (i == 0), z))
    v, f = lathe(prof, 64, cap1=True); parts.append((v, f, "acorn"))
    v, f = ell((0, 0, -0.76), (0.035, 0.035, 0.05), 2); parts.append((v, f, "acorn_cap"))
    def scales(a, i): return 1 + 0.035 * abs(math.sin(9 * a + i * 1.2)), 0.0
    v, f = lathe([(0.40, 0.05), (0.53, 0.10), (0.60, 0.22), (0.58, 0.36), (0.45, 0.46), (0.22, 0.52), (0.0, 0.53),
                  (0.0, 0.44), (0.42, 0.38), (0.50, 0.12)], 72, scales, wrap_u=True)
    parts.append((v, f, "acorn_cap"))
    v, f = tube(np.array([[0, 0, 0.50], [0.03, 0, 0.66], [0.09, 0, 0.74]]), np.array([0.06, 0.045, 0.04]), 10)
    parts.append((v, f, "stem"))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((0, 1, 0), 0.3).T
    return [make_obj("acorn", V_, F_, M_, coll, recalc=False)]

# ------------------------------------------------------------------ 4/5. the two people
BODY = [(0.0, 0.0), (0.48, 0.0), (0.50, 0.08), (0.44, 0.40), (0.37, 0.72), (0.31, 0.95), (0.30, 1.02), (0.22, 1.12), (0.12, 1.16), (0.0, 1.17)]
ELBOW = np.array([0.46, -0.06, 1.18])
WAVE = rotm((0, 1, 0), -0.38)


def figure_common(parts, skin, cloth, cuffs):
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = lathe(BODY, 64); add(v, f, cloth)
    v, f = ell((0, 0, 1.47), (0.32, 0.30, 0.34), 4); add(v, f, skin)
    for s in (-1, 1):
        v, f = ell((s * 0.11, -0.272, 1.50), (0.036, 0.02, 0.052), 3); add(v, f, "eye_dark")
        v, f = ell((0, 0, 0), (0.05, 0.012, 0.035), 3, rotm((0, 0, 1), s * 0.55)); add(v + np.array([s * 0.19, -0.232, 1.41]), f, "blush")
    xs = np.linspace(-0.09, 0.09, 11); zs = 1.37 + 2.8 * xs ** 2
    ys = -0.30 * np.sqrt(np.maximum(1 - (xs / 0.32) ** 2 - ((zs - 1.47) / 0.34) ** 2, 0)) - 0.004
    v, f = tube(np.stack([xs, ys, zs], 1), 0.013, 8); add(v, f, "mouth")
    # left arm resting, right arm raised in a wave (the forearm swings about the elbow)
    v, f = tube(np.array([[-0.25, 0, 1.03], [-0.35, -0.03, 0.82], [-0.38, -0.06, 0.57]]), 0.075, 12); add(v, f, cloth)
    v, f = ell((-0.38, -0.07, 0.47), (0.085, 0.07, 0.10), 3); add(v, f, skin)
    v, f = tube(np.array([[0.25, 0, 1.03], [0.37, -0.03, 1.12], ELBOW]), 0.075, 12); add(v, f, cloth)
    v, f = ell(ELBOW, (0.075, 0.075, 0.075), 2); add(v, f, cloth)
    W = np.array([0.56, -0.10, 1.50])
    def waving(v): return (v - ELBOW) @ WAVE.T + ELBOW - v
    v, f = tube(np.array([ELBOW, (ELBOW + W) / 2, W]), 0.07, 12); add(v, f, cloth, waving(v))
    v, f = ell((0.58, -0.11, 1.61), (0.085, 0.06, 0.10), 3); add(v, f, skin, waving(v))
    for s in (-1, 1):                                   # thumbs make the mittens read as hands
        c = np.array([0.58 - 0.075, -0.13, 1.60]) if s > 0 else np.array([-0.38 + 0.075, -0.09, 0.49])
        v, f = ell(c, (0.03, 0.03, 0.045), 2); add(v, f, skin, waving(v) if s > 0 else None)
    if cuffs:
        v, f = tube(np.array([W - (W - ELBOW) * 0.08, W + (W - ELBOW) * 0.02]), 0.082, 12); add(v, f, "linen", waving(v))
        v, f = tube(np.array([[-0.378, -0.058, 0.585], [-0.38, -0.062, 0.555]]), 0.082, 12); add(v, f, "linen")


def build_pilgrim(coll):
    parts = []
    figure_common(parts, "skin_a", "pil_cloth", True)
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    v, f = lathe([(0.14, 1.185), (0.47, 1.08), (0.48, 1.06), (0.15, 1.155)], 64, wrap_u=True); add(v, f, "linen")
    v, f = lathe([(0.355, 0.64), (0.383, 0.655), (0.375, 0.745), (0.345, 0.76)], 64, wrap_u=True); add(v, f, "felt")
    v, f = ell((0, 0.05, 1.50), (0.335, 0.30, 0.33), 4); add(v, f, "hair")
    v, f = lathe([(0.265, 1.70), (0.225, 2.10), (0.0, 2.12)], 48, cap1=False); add(v, f, "felt")
    v, f = lathe([(0.24, 1.69), (0.54, 1.655), (0.54, 1.69), (0.24, 1.73)], 64, wrap_u=True); add(v, f, "felt")
    v, f = lathe([(0.258, 1.725), (0.268, 1.73), (0.262, 1.80), (0.252, 1.80)], 48, wrap_u=True); add(v, f, "band")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("pilgrim", V_, F_, M_, coll, aux=A_)]


def build_wampanoag(coll):
    parts = []
    figure_common(parts, "skin_b", "deerskin", False)
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    # fringed deerskin mantle over the shoulders
    v, f = lathe([(0.20, 1.165), (0.36, 1.055), (0.425, 0.91), (0.44, 0.84)], 64); add(v, f, "deerskin2")
    for j in range(56):
        a = j / 56 * 2 * np.pi
        p0 = np.array([0.435 * math.cos(a), 0.435 * math.sin(a), 0.85])
        p1 = np.array([0.455 * math.cos(a), 0.455 * math.sin(a), 0.72 + 0.03 * math.sin(j * 1.7)])
        v, f = tube(np.array([p0, p1]), np.array([0.013, 0.008]), 6); add(v, f, "deerskin2")
    # wampum necklace: quahog purple and whelk white beads
    for j in range(28):
        a = j / 28 * 2 * np.pi
        front = max(0.0, -math.sin(a))
        c = (0.31 * math.cos(a), 0.31 * math.sin(a), 1.10 - 0.07 * front ** 2)
        v, f = ell(c, (0.03, 0.03, 0.03), 2); add(v, f, "wampum_p" if j % 2 else "shell")
    v, f = ell((0, -0.33, 0.97), (0.05, 0.02, 0.06), 3); add(v, f, "shell")
    v, f = lathe([(0.355, 0.64), (0.383, 0.655), (0.375, 0.745), (0.345, 0.76)], 64, wrap_u=True); add(v, f, "wampum_belt")
    v, f = ell((0, 0.05, 1.50), (0.335, 0.30, 0.33), 4); add(v, f, "hair")
    v, f = ell((0, 0.14, 1.18), (0.26, 0.13, 0.36), 3); add(v, f, "hair")
    for s in (-1, 1):
        bp = np.array([[s * 0.28, -0.05, 1.42], [s * 0.27, -0.24, 1.18], [s * 0.22, -0.37, 0.98], [s * 0.21, -0.41, 0.80]])
        tt = np.linspace(0, 1, 40)
        path = np.stack([np.interp(tt, np.linspace(0, 1, 4), bp[:, k]) for k in range(3)], 1)
        rad = 0.045 * (1 + 0.2 * np.abs(np.sin(tt * np.pi * 9))) * (1 - 0.3 * tt)
        v, f = tube(path, rad, 10); add(v, f, "hair")
        v, f = ell(bp[-1] + np.array([0, 0, -0.02]), (0.035, 0.035, 0.03), 2); add(v, f, "shell")
    v, f = lathe([(0.29, 1.555), (0.307, 1.56), (0.307, 1.635), (0.29, 1.64)], 64, wrap_u=True)
    v[:, 1] *= 0.935; add(v, f, "wampum_belt")
    P, F, rows = feather(0.44, 0.07, 0.012, 16, 10)
    P = orient(P, (0.15, 0.25, 1.0), (0.03, 0.26, 1.60))
    parts.append((P, F, ["feather_t" if u < 0.78 else "tk_tip" for u in rows], zeros(P)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("wampanoag", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 6. flint corn with husks
def build_corn(coll):
    parts = []
    rows, kz = 14, 24
    n = kz * 5
    zs = np.linspace(-0.82, 0.88, n)
    prof = [(0.30 * max(1 - ((z - 0.03) / 0.88) ** 2, 0) ** 0.42 + 0.01, z) for z in zs]
    def kern(a, i):
        z = zs[i]
        b = abs(math.cos(rows / 2 * a)) ** 0.45 * abs(math.cos(math.pi * kz * (z + 0.82) / 1.70 + (0.5 * math.pi if int(a / (2 * math.pi) * rows) % 2 else 0))) ** 0.45
        return 1 + 0.13 * b, 0.0
    v, f = lathe(prof, rows * 6, kern, cap0=True, cap1=True); parts.append((v, f, "kernel"))
    for k in range(4):
        al = k * math.pi / 2 + 0.4
        us = np.linspace(0, 1, 18); ws = np.linspace(-1, 1, 9)
        uu, ww = np.meshgrid(us, ws, indexing="ij")
        R = 0.2 + 0.42 * uu ** 1.2
        z = -0.70 - 0.55 * uu + 0.65 * uu ** 2.2
        wid = 0.30 * np.sin(np.pi * (0.12 + 0.82 * uu)) ** 0.7
        th = al + ww * wid / np.maximum(R, 0.2)
        rr = R + 0.06 * ww ** 2
        P = np.stack([rr * np.cos(th), rr * np.sin(th), z], -1).reshape(-1, 3)
        parts.append((P, grid_faces(18, 9), "husk"))
    v, f = tube(np.array([[0, 0, -0.80], [0, 0.02, -0.95], [0.02, 0.05, -1.05]]), np.array([0.09, 0.075, 0.07]), 12); parts.append((v, f, "husk"))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((0, 1, 0), 0.35).T
    return [make_obj("corn", V_, F_, M_, coll)]


# ------------------------------------------------------------------ export
def export(kind, objs, mode):
    dg = bpy.context.evaluated_depsgraph_get()
    Ps, Ns, As, Ms = [], [], [], []
    for ob in objs:
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
        me.calc_loop_triangles()
        nv, nl, nt = len(me.vertices), len(me.loops), len(me.loop_triangles)
        co = np.zeros(nv * 3, np.float32); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
        cn = np.zeros(nl * 3, np.float32); me.corner_normals.foreach_get("vector", cn); cn = cn.reshape(-1, 3)
        lv = np.zeros(nl, np.int32); me.loops.foreach_get("vertex_index", lv)
        tl = np.zeros(nt * 3, np.int32); me.loop_triangles.foreach_get("loops", tl)
        tm = np.zeros(nt, np.int32); me.loop_triangles.foreach_get("material_index", tm)
        codes = np.array([float(s["code"]) for s in me.materials], np.float32)
        M = np.asarray(ob.matrix_world); R3 = M[:3, :3]
        co = co @ R3.T + M[:3, 3]
        cn = cn @ np.linalg.inv(R3)
        vi = lv[tl]
        if mode == "island":
            lab = np.arange(nv)
            t3 = vi.reshape(-1, 3)
            for _ in range(200):
                m = np.minimum(np.minimum(lab[t3[:, 0]], lab[t3[:, 1]]), lab[t3[:, 2]])
                old = lab.copy()
                for c in range(3): np.minimum.at(lab, t3[:, c], m)
                lab = lab[lab]
                if np.array_equal(old, lab): break
            u, inv = np.unique(lab, return_inverse=True)
            cent = np.zeros((len(u), 3)); np.add.at(cent, inv, co); cent /= np.bincount(inv)[:, None]
            aux = cent[inv]
            print(f"  {kind}: {len(u)} shards")
        elif "aux" in me.attributes:
            aux = np.zeros(nv * 3, np.float32); me.attributes["aux"].data.foreach_get("vector", aux); aux = aux.reshape(-1, 3)
            if mode == "vector": aux = aux @ R3.T
        else:
            aux = np.zeros((nv, 3))
        Ps.append(co[vi]); Ns.append(cn[tl]); As.append(aux[vi]); Ms.append(np.repeat(codes[tm], 3))
        bpy.data.meshes.remove(me)
    P = np.concatenate(Ps); N = np.concatenate(Ns); A = np.concatenate(As); Mt = np.concatenate(Ms)
    sw = lambda v: np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)      # Blender (z up, -y front) -> saver (y up, +z front)
    P = sw(P); N = sw(N)
    N /= np.maximum(np.linalg.norm(N, axis=1), 1e-8)[:, None]
    ctr = (P.max(0) + P.min(0)) / 2
    P -= ctr
    if mode in ("island", "vector"):
        A = sw(A)
        if mode == "island": A -= ctr
    norm = 1.0 / float(np.abs(P).max())
    data = np.concatenate([P, N, A, Mt[:, None]], 1).astype("<f4")
    with gzip.open(os.path.join(OUT, kind + ".mesh"), "wb", compresslevel=9) as f:
        f.write(b"LOVM" + struct.pack("<if", len(data), norm) + data.tobytes())
    ext = (P.max(0) - P.min(0)) * norm
    print(f"{kind:8s} {len(data)//3:6d} tris  norm={norm:.3f}  extent={ext.round(2)}")


# ------------------------------------------------------------------ preview render
def add_light(name, kind, loc, rot, energy, color, size=1.0):
    ld = bpy.data.lights.new(name, kind); ld.energy = energy; ld.color = color
    if kind == "AREA": ld.size = size
    ob = bpy.data.objects.new(name, ld); bpy.context.scene.collection.objects.link(ob)
    ob.location = loc; ob.rotation_euler = [math.radians(a) for a in rot]
    return ob


def setup_render(w, h, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"; sc.cycles.samples = samples; sc.cycles.use_denoising = True
    sc.render.resolution_x = w; sc.render.resolution_y = h; sc.render.resolution_percentage = 100
    world = bpy.data.worlds.new("w"); sc.world = world; world.use_nodes = True
    bg = world.node_tree.nodes["Background"]; bg.inputs[0].default_value = (0.06, 0.03, 0.012, 1); bg.inputs[1].default_value = 1.5
    sc.view_settings.view_transform = "AgX"; sc.view_settings.look = "AgX - Punchy"
    return sc


def camera(loc, ortho):
    cd = bpy.data.cameras.new("cam"); cd.type = "ORTHO"; cd.ortho_scale = ortho
    cam = bpy.data.objects.new("cam", cd); bpy.context.scene.collection.objects.link(cam)
    cam.location = loc; cam.rotation_euler = (math.radians(90), 0, 0)
    bpy.context.scene.camera = cam
    return cam


def offset_copy(ob, name, fn):
    """an applied copy of ob with fn(co, aux) moving its vertices (burst / pucker previews)"""
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    co = np.array([v.co[:] for v in me.vertices])
    co = fn(me, co)
    me.vertices.foreach_set("co", co.ravel()); me.update()
    c = bpy.data.objects.new(name, me); ob.users_collection[0].objects.link(c)
    return c


def morph(me, co, amt=1.0):
    a = np.zeros(len(co) * 3, np.float32); me.attributes["aux"].data.foreach_get("vector", a)
    return co + a.reshape(-1, 3) * amt


def main():
    reset()
    builders = [("turkey", build_turkey, "vector"), ("pie", build_pie, "none"), ("hat", build_hat, "none"),
                ("pilgrim", build_pilgrim, "vector"), ("wampanoag", build_wampanoag, "vector"), ("corn", build_corn, "none"),
                ("pumpkin", build_pumpkin, "none"), ("cornucopia", build_cornucopia, "none"), ("acorn", build_acorn, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    extra = {"turkey_gobble": offset_copy(made["turkey"][0], "turkey_gobble", lambda me, co: morph(me, co, 1.0))}
    order = [made["turkey"][0], extra["turkey_gobble"], made["pie"][0], made["hat"][0], made["pilgrim"][0],
             made["wampanoag"][0], made["corn"][0], made["pumpkin"][0],
             made["cornucopia"][0], made["acorn"][0]]
    sp = 2.6
    for i, ob in enumerate(order):
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, 0)
        if ob.name.startswith("turkey"): ob.location.z -= 0.7; ob.rotation_euler = (0, 0, math.radians(-18))
        if ob.name in ("pilgrim", "wampanoag"): ob.location.z -= 1.0; ob.rotation_euler = (0, 0, math.radians(10 if ob.name == "pilgrim" else -10))
    sc = setup_render(3400, 600, int(os.environ.get("HARVEST_SAMPLES", "48")))
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.93, 0.85), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (1.0, 0.55, 0.2), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 5000, (1.0, 0.8, 0.4), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.8, 0.7, 0.6), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "harvest_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["turkey"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (0, 0, -0.75); hero.rotation_euler = (0, 0, math.radians(-15))
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 3.3; sc.camera.location = (0, -20, 0.1)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
