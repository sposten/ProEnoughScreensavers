"""Builds the Star Spangled (4th of July) models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/spangled_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px Uncle Sam for the app icon (--icon)

aux per kind:
  sam     = "vector": wave, the raised forearm swings about the elbow (A runs -1..1); hat parts carry their
            local position instead (the shader draws the stripes and stars from it and skips the wave)
  eagle   = "vector": wing flap about the shoulders (A runs -0.3..1)
  flag    = "raw": cloth u (0 at the pole .. 1 fly end), v (0 bottom .. 1 top), 1   (pole = 0)
  rocket  = "raw": paper = its own Blender position (spiral stripes); flame/sparks = (height 0..1, 0, 0)
  burst   = "raw": the streak direction times its tier (1 outer shell, 0.6 inner pistil)
  bell    = "point": the swing pivot (the yoke axle), in saver coordinates
  torch   = "raw": flame height (0 base .. 1 tip) in aux.x
  bunting = "raw": its own Blender position (the shader places the stars from it)
  others  = 0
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
rng = np.random.default_rng(1776)

# global material codes shared with the screensaver's shader
NAMES_ = ["coat", "white", "skin", "black", "gold", "eye_dark", "blush", "mouth", "nose", "hair",
          "hat_stripe", "hat_band", "bowtie", "trouser", "flag", "pole", "paper", "nose_cone", "stick", "fire",
          "spark", "bronze", "crack", "wood", "feather", "eagle_white", "beak", "star", "bunting_blue", "bunting_red",
          "leather", "stitch", "ash", "eye_white", "torch_fire", "silver"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "coat":        ((0.03, 0.06, 0.35), 0.0, 0.45, None, 0, dict(sheen=0.7)),
    "white":       ((0.95, 0.95, 0.95), 0.0, 0.5, None, 0, dict(sheen=0.4)),
    "skin":        ((0.92, 0.68, 0.55), 0.0, 0.5, None, 0, dict(sheen=0.3)),
    "black":       ((0.015, 0.015, 0.015), 0.0, 0.2, None, 0, dict(coat=0.8)),
    "gold":        ((1.0, 0.74, 0.28), 1.0, 0.15, None, 0, {}),
    "eye_dark":    ((0.01, 0.01, 0.012), 0.0, 0.08, None, 0, dict(coat=1.0)),
    "blush":       ((0.98, 0.42, 0.42), 0.0, 0.6, None, 0, {}),
    "mouth":       ((0.30, 0.03, 0.04), 0.0, 0.5, None, 0, {}),
    "nose":        ((0.95, 0.55, 0.48), 0.0, 0.35, None, 0, dict(coat=0.4)),
    "hair":        ((0.96, 0.96, 0.96), 0.0, 0.8, None, 0, dict(sheen=1.0)),
    "hat_stripe":  ((0.95, 0.30, 0.30), 0.0, 0.35, None, 0, dict(coat=0.4)),
    "hat_band":    ((0.03, 0.08, 0.50), 0.0, 0.35, None, 0, dict(coat=0.4)),
    "bowtie":      ((0.80, 0.02, 0.05), 0.0, 0.3, None, 0, dict(sheen=0.6)),
    "trouser":     ((0.9, 0.35, 0.35), 0.0, 0.6, None, 0, {}),
    "flag":        ((0.85, 0.15, 0.18), 0.0, 0.6, None, 0, dict(sheen=0.6)),
    "pole":        ((0.92, 0.93, 0.95), 1.0, 0.12, None, 0, {}),
    "paper":       ((0.9, 0.2, 0.2), 0.0, 0.4, None, 0, {}),
    "nose_cone":   ((0.85, 0.02, 0.04), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "stick":       ((0.55, 0.38, 0.20), 0.0, 0.7, None, 0, {}),
    "fire":        ((1.0, 0.6, 0.2), 0.0, 0.5, (1.0, 0.55, 0.15), 25, {}),
    "spark":       ((1.0, 0.3, 0.3), 0.0, 0.5, (1.0, 0.25, 0.3), 30, {}),
    "bronze":      ((0.55, 0.36, 0.18), 1.0, 0.32, None, 0, {}),
    "crack":       ((0.02, 0.015, 0.01), 0.0, 0.9, None, 0, {}),
    "wood":        ((0.30, 0.17, 0.07), 0.0, 0.65, None, 0, {}),
    "feather":     ((0.22, 0.12, 0.05), 0.0, 0.6, None, 0, dict(sheen=0.6)),
    "eagle_white": ((0.95, 0.95, 0.93), 0.0, 0.7, None, 0, dict(sheen=0.8)),
    "beak":        ((1.0, 0.72, 0.08), 0.0, 0.25, None, 0, dict(coat=0.6)),
    "star":        ((0.9, 0.9, 0.95), 0.6, 0.12, None, 0, dict(coat=1.0)),
    "bunting_blue": ((0.03, 0.08, 0.50), 0.0, 0.55, None, 0, dict(sheen=0.6)),
    "bunting_red": ((0.80, 0.02, 0.05), 0.0, 0.55, None, 0, dict(sheen=0.6)),
    "leather":     ((0.95, 0.93, 0.88), 0.0, 0.55, None, 0, {}),
    "stitch":      ((0.85, 0.03, 0.05), 0.0, 0.5, None, 0, {}),
    "ash":         ((0.80, 0.62, 0.40), 0.0, 0.3, None, 0, dict(coat=0.7)),
    "eye_white":   ((0.95, 0.95, 0.93), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "torch_fire":  ((1.0, 0.75, 0.25), 0.0, 0.5, (1.0, 0.7, 0.2), 25, {}),
    "silver":      ((0.92, 0.93, 0.95), 1.0, 0.12, None, 0, {}),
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


# ------------------------------------------------------------------ Christmas helpers
def box(x0, x1, y0, y1, z0, z1):
    return prism([(x0, z0), (x1, z0), (x1, z1), (x0, z1)], y0, y1)


def torus(R, a, b=None, nu=64, nv=12, rmod=None):
    """ring in the x/y plane round the z axis; a = radial half-thickness, b = vertical. rmod(u, v) -> radius scale"""
    b = a if b is None else b
    us = np.linspace(0, 2 * np.pi, nu, endpoint=False); vs = np.linspace(0, 2 * np.pi, nv, endpoint=False)
    uu, vv = np.meshgrid(us, vs, indexing="ij")
    k = rmod(uu, vv) if rmod else 1.0
    rr = R + a * k * np.cos(vv)
    P = np.stack([rr * np.cos(uu), rr * np.sin(uu), b * k * np.sin(vv)], -1).reshape(-1, 3)
    return P, grid_faces(nu, nv, wrap_v=True, wrap_u=True)


def chaikin(P, it=3, closed=True):
    P = np.asarray(P, float)
    for _ in range(it):
        Q = []
        n = len(P)
        rng_ = range(n) if closed else range(n - 1)
        if not closed: Q.append(P[0])
        for i in rng_:
            a, b = P[i], P[(i + 1) % n]
            Q.append(0.75 * a + 0.25 * b); Q.append(0.25 * a + 0.75 * b)
        if not closed: Q.append(P[-1])
        P = np.array(Q)
    return P


def fluff(V, c, amp, f=9.0, seed=0.0):
    """push vertices along their direction from c by a lumpy amount (fur, beards, needles)"""
    d = V - np.asarray(c, float); l = np.linalg.norm(d, axis=1)[:, None]; n = d / np.maximum(l, 1e-6)
    k = (np.sin(f * n[:, 0] + seed) * np.sin(f * n[:, 1] + 1.3 * seed) * np.sin(f * n[:, 2] + 2.1)
         + 0.5 * np.sin(2.3 * f * n[:, 0] + 2.7 * f * n[:, 2] + seed))
    return V + n * amp * k[:, None]


def set_flat(ob, mats):
    me = ob.data; idx = {me.materials.find(m) for m in mats}
    me.polygons.foreach_set("use_smooth", [p.material_index not in idx for p in me.polygons])


def centre_aux(v, c=None):
    c = v.mean(0) if c is None else np.asarray(c, float)
    return np.tile(c, (len(v), 1))


def star_gem(R, r, t, pts=5):
    """faceted five-point star in the x/z plane, t thick at the centre"""
    V = [(0, -t, 0), (0, t, 0)]
    for k in range(2 * pts):
        a = math.pi / 2 + k * math.pi / pts
        rr = R if k % 2 == 0 else r
        V.append((rr * math.cos(a), 0, rr * math.sin(a)))
    F = []
    n = 2 * pts
    for k in range(n):
        i, j = 2 + k, 2 + (k + 1) % n
        F.append((0, i, j)); F.append((1, j, i))
    return np.array(V, float), F


# ------------------------------------------------------------------ peg-doll figure with a waving right arm
def face_on_head(x, z, hc, hr, push=0.004):
    """y on the front of an ellipsoid head (centre hc, radii hr) for points x, z"""
    s = 1 - ((x - hc[0]) / hr[0]) ** 2 - ((z - hc[2]) / hr[2]) ** 2
    return hc[1] - hr[1] * np.sqrt(np.maximum(s, 0)) - push


def wave_arm(parts, shoulder, elbow, wrist, hand, R_, cloth, mitt, cuff, rad=0.075, mitt_r=(0.085, 0.06, 0.10)):
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    def waving(v): return (v - elbow) @ R_.T + elbow - v
    v, f = tube(np.array([shoulder, (shoulder + elbow) / 2 + np.array([0, -0.02, 0.05]), elbow]), rad, 12); add(v, f, cloth)
    v, f = ell(elbow, (rad, rad, rad), 2); add(v, f, cloth)
    v, f = tube(np.array([elbow, (elbow + wrist) / 2, wrist]), rad * 0.94, 12); add(v, f, cloth, waving(v))
    v, f = ell(hand, mitt_r, 3); add(v, f, mitt, waving(v))
    v, f = ell(hand + np.array([-mitt_r[0] * 0.9, -0.02, -0.01]), (mitt_r[0] * 0.38, mitt_r[0] * 0.38, mitt_r[2] * 0.45), 2); add(v, f, mitt, waving(v))
    if cuff:
        d = wrist - elbow
        v, f = tube(np.array([wrist - d * 0.10, wrist + d * 0.04]), rad * 1.22, 14); add(v, f, cuff, waving(v))


def rest_arm(parts, shoulder, elbow, wrist, hand, cloth, mitt, cuff, rad=0.075, mitt_r=(0.085, 0.07, 0.10)):
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    v, f = tube(np.array([shoulder, elbow, wrist]), rad, 12); add(v, f, cloth)
    v, f = ell(hand, mitt_r, 3); add(v, f, mitt)
    v, f = ell(hand + np.array([mitt_r[0] * 0.9, -0.03, 0.0]), (mitt_r[0] * 0.38, mitt_r[0] * 0.38, mitt_r[2] * 0.45), 2); add(v, f, mitt)
    if cuff:
        d = wrist - elbow
        v, f = tube(np.array([wrist - d * 0.12, wrist + d * 0.04]), rad * 1.22, 14); add(v, f, cuff)

# ------------------------------------------------------------------ 8. decorated chimney hearth
def flame(c, h, r):
    n = 20
    prof = [(r * math.sin(math.pi * min(1.0, t * 1.6)) ** 0.6 * (1 - t) ** 0.8 + 0.003, h * t) for t in np.linspace(0, 1, n)]
    v, f = lathe(prof, 20, lambda a, i: (1 + 0.15 * math.sin(3 * a + i * 0.7), 0.0), cap0=True)
    w = np.clip(v[:, 2] / h, 0, 1)
    v = v + np.asarray(c, float)
    return v, f, np.stack([w, np.zeros_like(w), np.zeros_like(w)], 1)


# ------------------------------------------------------------------ 4th of July helpers
def local_aux(v): return np.asarray(v, float).copy()


def bez(pts, n):
    pts = np.asarray(pts, float); tt = np.linspace(0, 1, n)
    return np.stack([np.interp(tt, np.linspace(0, 1, len(pts)), pts[:, k]) for k in range(3)], 1)


def star_solid(R, r, t, rim, pts=5):
    """five-point star in the x/z plane: pointed front/back apexes (y = -t, +t) and a short straight rim"""
    ring = []
    for k in range(2 * pts):
        a = math.pi / 2 + k * math.pi / pts
        rr = R if k % 2 == 0 else r
        ring.append((rr * math.cos(a), rr * math.sin(a)))
    n = len(ring)
    V = [(0, -t, 0), (0, t, 0)] + [(x, -rim, z) for x, z in ring] + [(x, rim, z) for x, z in ring]
    F = []
    for k in range(n):
        i, j = k, (k + 1) % n
        F.append((0, 2 + i, 2 + j)); F.append((1, 2 + n + j, 2 + n + i))
        F.append((2 + i, 2 + n + i, 2 + n + j, 2 + j))
    return np.array(V, float), F


# ------------------------------------------------------------------ 1. Uncle Sam
def build_sam(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    prof = [(0.0, 0.0), (0.44, 0.0), (0.50, 0.07), (0.53, 0.30), (0.52, 0.55), (0.47, 0.80), (0.40, 0.98), (0.30, 1.10), (0.0, 1.16)]
    zs = np.array([p[1] for p in prof]); rs = np.array([p[0] for p in prof])
    rz = lambda z: float(np.interp(z, zs[1:], rs[1:]))
    v, f = lathe(prof, 72); add(v, f, "coat")
    # white shirt front, red bow tie, two rows of gold buttons, coat lapel edges
    v, f = ell((0, -rz(0.90) + 0.035, 0.90), (0.15, 0.06, 0.16), 3); add(v, f, "white")
    for s in (-1, 1):
        v, f = ell((0, 0, 0), (0.075, 0.035, 0.05), 3, rotm((0, 1, 0), s * 0.35)); add(v + np.array([s * 0.07, -rz(1.03) - 0.025, 1.03]), f, "bowtie")
        for z in (0.30, 0.48, 0.66):
            add(*ell((s * 0.10, -rz(z) - 0.004, z), (0.03, 0.018, 0.03), 2), "gold")
        lp = np.array([[s * 0.16, -rz(1.06) - 0.01, 1.06], [s * 0.17, -rz(0.88) - 0.012, 0.88], [s * 0.10, -rz(0.74) - 0.01, 0.74]])
        v, f = tube(bez(lp, 10), 0.022, 8); add(v, f, "coat")
    add(*ell((0, -rz(1.03) - 0.03, 1.03), (0.03, 0.03, 0.035), 2), "bowtie")
    # coat hem in gold braid
    v, f = torus(0.505, 0.02, 0.02, 72, 8); v[:, 2] += 0.03; add(v, f, "gold")
    # star-spangled trousers and glossy black shoes
    for s in (-1, 1):
        v, f = tube(np.array([[s * 0.17, 0, 0.06], [s * 0.17, 0, -0.10], [s * 0.17, 0, -0.26]]), np.array([0.12, 0.115, 0.11]), 16)
        add(v, f, "trouser")
        add(*ell((s * 0.18, -0.09, -0.31), (0.12, 0.19, 0.075), 3), "black")
    # head and face
    HC, HR = np.array([0, 0, 1.42]), np.array([0.27, 0.26, 0.29])
    v, f = ell(HC, HR, 4); add(v, f, "skin")
    for s in (-1, 1):
        add(*ell((s * 0.095, -0.222, 1.48), (0.055, 0.03, 0.065), 3), "eye_white")
        add(*ell((s * 0.088, -0.250, 1.47), (0.032, 0.018, 0.04), 3), "eye_dark")
        xs = np.linspace(-0.06, 0.06, 9) + s * 0.10
        zs_ = 1.585 - 5.0 * (xs - s * 0.10) ** 2 - 0.30 * s * (xs - s * 0.10)
        v, f = tube(np.stack([xs, face_on_head(xs, zs_, HC, HR, -0.004), zs_], 1), 0.022, 8); add(v, f, "hair")
        v, f = ell((0, 0, 0), (0.055, 0.013, 0.035), 3, rotm((0, 0, 1), s * 0.55)); add(v + np.array([s * 0.17, -0.215, 1.38]), f, "blush")
        v, f = ell((s * 0.235, 0.05, 1.36), (0.07, 0.12, 0.11), 3); v = fluff(v, (s * 0.235, 0.05, 1.36), 0.012, 10); add(v, f, "hair")
    add(*ell((0, -0.275, 1.40), (0.05, 0.05, 0.06), 3), "nose")
    xs = np.linspace(-0.08, 0.08, 11); zs_ = 1.30 + 2.6 * xs ** 2
    v, f = tube(np.stack([xs, face_on_head(xs, zs_, HC, HR), zs_], 1), 0.013, 8); add(v, f, "mouth")
    v, f = ell((0, -0.19, 1.15), (0.075, 0.06, 0.11), 3); v = fluff(v, (0, -0.19, 1.15), 0.01, 12); add(v, f, "hair")
    # the star-spangled top hat; its parts keep their local position in aux for the shader (no wave)
    v, f = lathe([(0.0, 1.63), (0.40, 1.63), (0.43, 1.655), (0.40, 1.68), (0.0, 1.68)], 72,
                 lambda a, i: (1.0, 0.03 * math.cos(a) ** 2 if i in (1, 2, 3) else 0.0)); add(v, f, "hat_band", local_aux(v))
    v, f = lathe([(0.235, 1.67), (0.25, 1.85), (0.27, 2.12), (0.0, 2.13)], 72); add(v, f, "hat_stripe", local_aux(v))
    v, f = lathe([(0.248, 1.68), (0.258, 1.70), (0.258, 1.81), (0.248, 1.83)], 72); add(v, f, "hat_band", local_aux(v))
    # arms: left resting, right raised in a wave, white gloves
    rest_arm(parts, np.array([-0.38, 0, 0.98]), np.array([-0.58, -0.05, 0.78]), np.array([-0.62, -0.10, 0.56]),
             np.array([-0.63, -0.12, 0.46]), "coat", "white", "white", 0.09, (0.085, 0.07, 0.095))
    wave_arm(parts, np.array([0.38, 0, 0.98]), np.array([0.62, -0.07, 1.06]), np.array([0.70, -0.12, 1.38]),
             np.array([0.72, -0.13, 1.49]), rotm((0, 1, 0), -0.40), "coat", "white", "white", 0.09, (0.085, 0.065, 0.095))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("sam", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. Stars and Stripes on a pole
FLAG_W, FLAG_H = 1.9, 1.0


def build_flag(coll):
    parts = []
    nu, nv = 64, 34
    us, vs = np.linspace(0, 1, nu), np.linspace(0, 1, nv)
    uu, vv = np.meshgrid(us, vs, indexing="ij")
    x = -0.95 + FLAG_W * uu; z = FLAG_H * vv; y = 0.05 * np.sin(uu * 5.0) * uu
    P = np.stack([x, y, z], -1).reshape(-1, 3)
    A = np.stack([uu, vv, np.ones_like(uu)], -1).reshape(-1, 3)
    parts.append((P, grid_faces(nu, nv), "flag", A))
    v, f = tube(np.array([[-0.985, 0, -0.45], [-0.985, 0, 1.08]]), 0.03, 14); parts.append((v, f, "pole"))
    v, f = ell((-0.985, 0, 1.13), (0.06, 0.06, 0.06), 3); parts.append((v, f, "gold"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("flag", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. bottle rocket, nose up, flame below
def build_rocket(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = lathe([(0.0, 0.0), (0.11, 0.0), (0.115, 0.02), (0.115, 0.83), (0.11, 0.85), (0.0, 0.85)], 40); add(v, f, "paper", local_aux(v))
    v, f = lathe([(0.12, 0.85), (0.105, 0.95), (0.065, 1.08), (0.0, 1.19)], 40); add(v, f, "nose_cone")
    for z in (0.03, 0.85):
        v, f = torus(0.118, 0.012, 0.012, 40, 6); v[:, 2] += z; add(v, f, "gold")
    v, f = star_solid(0.07, 0.03, 0.012, 0.004); v = v + np.array([0, -0.118, 0.55]); add(v, f, "white")
    v, f = tube(np.array([[0.15, 0, 0.60], [0.15, 0, -0.30], [0.15, 0, -1.25]]), 0.018, 8); add(v, f, "stick")
    for z in (0.15, 0.55):
        v, f = torus(0.035, 0.008, 0.008, 16, 5); v[:, 0] += 0.135; v[:, 2] += z; add(v, f, "stick")
    v, f, a = flame((0, 0, 0), 0.55, 0.10); v[:, 2] = -v[:, 2]; add(v, f, "fire", a)
    for j in range(14):
        h = rng.uniform(0.3, 1.0)
        c = (rng.normal(0, 0.05 * h + 0.01), rng.normal(0, 0.05 * h + 0.01), -0.12 - 0.75 * h)
        v, f = ell(c, (0.016, 0.016, 0.016), 1); add(v, f, "fire", np.tile([min(1.0, h + 0.2), 0, 0], (len(v), 1)))
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("rocket", V_, F_, M_, coll, aux=A_)
    set_flat(ob, ["white"])
    return [ob]


# ------------------------------------------------------------------ 4. firework burst (a peony with a pistil)
def fib_sphere(n, seed=0.0):
    i = np.arange(n) + 0.5
    phi = np.arccos(1 - 2 * i / n); th = np.pi * (1 + 5 ** 0.5) * i + seed
    return np.stack([np.cos(th) * np.sin(phi), np.sin(th) * np.sin(phi), np.cos(phi)], 1)


def build_burst(coll):
    parts = []
    for tier, n, r0, seed in ((1.0, 120, 0.22, 0.0), (0.6, 46, 0.10, 1.3)):
        for d in fib_sphere(n, seed):
            d = d + rng.normal(0, 0.04, 3); d /= np.linalg.norm(d)
            L = tier * rng.uniform(0.93, 1.0)
            path = np.array([d * r0, d * (r0 + L) / 2, d * L])
            v, f = tube(path, np.array([0.004, 0.010, 0.018]) * (0.7 + 0.3 * tier), 6)
            parts.append((v, f, "spark", np.tile(d * tier, (len(v), 1))))
            bv, bf = ell(d * L, (0.032, 0.032, 0.032), 1)
            parts.append((bv, bf, "spark", np.tile(d * tier, (len(bv), 1))))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("burst", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. Liberty Bell in its yoke (swings about the axle)
def build_bell(coll):
    parts = []
    out = [(0.0, 1.02), (0.18, 1.02), (0.30, 0.98), (0.355, 0.86), (0.37, 0.62), (0.41, 0.36), (0.50, 0.16), (0.61, 0.04), (0.64, -0.01), (0.61, -0.04)]
    inn = [(0.55, -0.01), (0.46, 0.13), (0.37, 0.35), (0.33, 0.62), (0.31, 0.85), (0.0, 0.93)]
    v, f = lathe(out + inn, 72); parts.append((v, f, "bronze"))
    for z, r in ((0.86, 0.358), (0.80, 0.362), (0.16, 0.505)):
        tv, tf = torus(r, 0.014, 0.014, 72, 8); tv[:, 2] += z; parts.append((tv, tf, "bronze"))
    zo = np.array([p[1] for p in out[2:9]]); ro = np.array([p[0] for p in out[2:9]])
    zc = np.linspace(0.02, 0.62, 18)
    xc = 0.03 * np.sin(zc * 23.0) + 0.02 * np.sin(zc * 51.0) - 0.04
    rr = np.interp(zc, zo[::-1], ro[::-1]) + 0.004
    yc = -np.sqrt(np.maximum(rr ** 2 - xc ** 2, 0))
    v, f = tube(np.stack([xc, yc, zc], 1), 0.013, 6); parts.append((v, f, "crack"))
    v, f = ell((0, 0, 0.0), (0.06, 0.06, 0.09), 2); v[:, 2] += 0.12; parts.append((v, f, "black"))
    v, f = tube(np.array([[0, 0, 0.9], [0, 0, 0.15]]), 0.02, 8); parts.append((v, f, "black"))
    v, f = box(-0.62, 0.62, -0.13, 0.13, 1.06, 1.30); parts.append((v, f, "wood"))
    for x in (-0.12, 0.12):
        v, f = box(x - 0.035, x + 0.035, -0.14, 0.14, 0.92, 1.12); parts.append((v, f, "black"))
    for x in (-0.66, 0.66):
        v, f = tube(np.array([[x, 0, 1.18], [x * 1.06, 0, 1.18]]), 0.04, 12); parts.append((v, f, "black"))
    V_, F_, M_, A_ = merge(parts)
    A_ = np.tile([0, 0, 1.18], (len(V_), 1))
    ob = make_obj("bell", V_, F_, M_, coll, aux=A_)
    set_flat(ob, ["wood"])
    return [ob]


# ------------------------------------------------------------------ 6. bald eagle (side on, facing +x, wings raised)
def build_eagle(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = ell((0, 0, 0.9), (0.50, 0.24, 0.27), 4, rotm((0, 1, 0), -0.30)); add(v, f, "feather")
    v, f = tube(np.array([[0.36, 0, 1.02], [0.48, 0, 1.12], [0.58, 0, 1.20]]), np.array([0.17, 0.15, 0.13]), 16); add(v, f, "eagle_white")
    v, f = ell((0.62, 0, 1.24), (0.19, 0.145, 0.155), 4); v = fluff(v, (0.62, 0, 1.24), 0.008, 12); add(v, f, "eagle_white")
    v, f = tube(bez([[0.74, 0, 1.25], [0.84, 0, 1.25], [0.90, 0, 1.20], [0.91, 0, 1.12]], 12), np.linspace(0.065, 0.012, 12), 12); add(v, f, "beak")
    v, f = tube(np.array([[0.74, 0, 1.19], [0.80, 0, 1.18], [0.84, 0, 1.17]]), np.array([0.05, 0.035, 0.02]), 10); add(v, f, "beak")
    for s in (-1, 1):
        add(*ell((0.70, s * 0.112, 1.29), (0.036, 0.018, 0.034), 2), "beak")
        add(*ell((0.71, s * 0.124, 1.29), (0.020, 0.012, 0.022), 2), "eye_dark")
        add(*ell((0.69, s * 0.105, 1.335), (0.065, 0.03, 0.02), 2, rotm((0, 1, 0), 0.25)), "eagle_white")
        # feathered legs, yellow feet and talons
        add(*ell((0.02, s * 0.11, 0.66), (0.12, 0.09, 0.12), 3), "feather")
        v, f = tube(np.array([[0.05, s * 0.11, 0.58], [0.07, s * 0.11, 0.47]]), 0.032, 8); add(v, f, "beak")
        for k in (-1, 0, 1):
            v, f = tube(bez([[0.07, s * 0.11, 0.47], [0.13, s * 0.11 + k * 0.04, 0.46], [0.16, s * 0.11 + k * 0.05, 0.43]], 6), np.linspace(0.018, 0.008, 6), 6)
            add(v, f, "black" if k == 0 else "beak")
    # white tail fan
    for k in range(-2, 3):
        pv, pf, _ = feather(0.42, 0.075, 0.016)
        add(orient(pv, (-1.0, k * 0.25, -0.30), (-0.36, k * 0.03, 0.80)), pf, "eagle_white")
    # wings, raised; the flap swings each about its shoulder (A = 1 is the down stroke)
    xh = np.array([1.0, 0, 0])
    for s in (-1, 1):
        sh = np.array([0.12, s * 0.18, 1.05])
        d = np.array([-0.30, s * 0.45, 0.85]); d /= np.linalg.norm(d)
        R = rotm((1, 0, 0), -s * 0.75)
        flap = lambda v: (v - sh) @ R.T + sh - v
        wv, wf = ell((0, 0, 0), (0.22, 0.035, 0.45), 3); wv = orient(wv, d, sh + d * 0.42); add(wv, wf, "feather", flap(wv))
        wv, wf = ell((0, 0, 0), (0.17, 0.03, 0.36), 3); wv = orient(wv, d, sh + d * 0.36 - xh * 0.16); add(wv, wf, "feather", flap(wv))
        for k in range(5):
            dk = d + xh * (0.40 - 0.22 * k); dk /= np.linalg.norm(dk)
            pv, pf, _ = feather(0.45 - 0.03 * abs(k - 2), 0.06, 0.012)
            pv = orient(pv, dk, sh + d * 0.66 + xh * (0.10 - 0.07 * k))
            add(pv, pf, "feather", flap(pv))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("eagle", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. patriotic star (the shader colours each one red, white, blue or gold)
def build_star(coll):
    v, f = star_solid(1.0, 0.42, 0.24, 0.05)
    ob = make_obj("star", v, f, "star", coll, smooth=False)
    return [ob]


# ------------------------------------------------------------------ 8. Liberty torch
def build_torch(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = lathe([(0.0, -1.0), (0.075, -1.0), (0.08, -0.95), (0.06, -0.9), (0.065, -0.42), (0.095, -0.36), (0.095, -0.30),
                  (0.07, -0.25), (0.08, -0.05), (0.11, 0.0)], 40); add(v, f, "gold")
    v, f = lathe([(0.11, 0.0), (0.16, 0.08), (0.26, 0.22), (0.33, 0.33), (0.345, 0.36), (0.30, 0.36), (0.0, 0.34)], 64,
                 lambda a, i: (1 + 0.04 * abs(math.cos(8 * a)), 0.0)); add(v, f, "gold")
    v, f = torus(0.335, 0.02, 0.02, 64, 8); v[:, 2] += 0.355; add(v, f, "gold")
    for z in (-0.33, -0.05):
        v, f = torus(0.09, 0.015, 0.015, 32, 6); v[:, 2] += z; add(v, f, "gold")
    for (x, y, h, r) in ((0.0, 0.0, 0.85, 0.27), (-0.13, 0.04, 0.50, 0.12), (0.14, -0.03, 0.55, 0.12), (0.03, 0.12, 0.45, 0.10)):
        v, f, a = flame((x, y, 0.30), h, r); add(v, f, "torch_fire", a)
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("torch", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 9. pleated bunting fan
BANDS = [(0.0, 0.33, "bunting_blue"), (0.33, 0.50, "white"), (0.50, 0.67, "bunting_red"), (0.67, 0.84, "white"), (0.84, 1.01, "bunting_red")]


def build_bunting(coll):
    parts = []
    nr, na = 34, 121
    rs = np.linspace(0.03, 1.0, nr); a = np.linspace(np.pi, 2 * np.pi, na)
    rr, aa = np.meshgrid(rs, a, indexing="ij")
    pleat = np.abs(np.sin(9 * (aa - np.pi)))
    R_ = rr * (1 - 0.05 * pleat * (rr > 0.97))
    P = np.stack([R_ * np.cos(aa), -0.07 * pleat * rr ** 0.8, R_ * np.sin(aa)], -1).reshape(-1, 3)
    F = grid_faces(nr, na)
    M = []
    for (i0, i1, i2, i3) in F:
        rc = (rs[i0 // na] + rs[i2 // na]) / 2
        M.append(next(m for lo, hi, m in BANDS if lo <= rc < hi))
    parts.append((P, F, M, local_aux(P)))
    v, f = tube(np.array([[-1.04, 0, 0.0], [1.04, 0, 0.0]]), 0.035, 12); parts.append((v, f, "white", zeros(v)))
    for x in (-1.04, 1.04):
        v, f = ell((x, -0.02, 0.0), (0.07, 0.04, 0.07), 2); parts.append((v, f, "gold", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("bunting", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. baseball and bat
def build_baseball(coll):
    parts = []
    v, f = ell((0, 0, 0), (0.5, 0.5, 0.5), 4); parts.append((v, f, "leather"))
    t = np.linspace(0, 2 * np.pi, 400, endpoint=False)
    b = 0.3; c = 2 * math.sqrt(b)
    S = np.stack([np.cos(t) + b * np.cos(3 * t), np.sin(t) - b * np.sin(3 * t), c * np.sin(2 * t)], 1)
    S = S @ rotm((1, 0, 0), 0.6).T @ rotm((0, 0, 1), 0.5).T
    S /= np.linalg.norm(S, axis=1)[:, None]
    T = np.roll(S, -1, 0) - np.roll(S, 1, 0); T /= np.linalg.norm(T, axis=1)[:, None]
    for i in range(0, 400, 5):
        p, tt = S[i], T[i]; side = np.cross(tt, p); side /= np.linalg.norm(side)
        for sgn in (-1, 1):
            a0 = p + side * sgn * 0.075 - tt * 0.025; a1 = p + side * sgn * 0.02 + tt * 0.02
            path = np.array([a0, (a0 + a1) / 2, a1]); path = path / np.linalg.norm(path, axis=1)[:, None] * 0.505
            v, f = tube(path, 0.009, 5); parts.append((v, f, "stitch"))
    bv, bf = lathe([(0.0, 0.0), (0.075, 0.0), (0.08, 0.03), (0.045, 0.06), (0.042, 0.12), (0.045, 0.55), (0.07, 0.95),
                    (0.095, 1.30), (0.105, 1.60), (0.10, 1.70), (0.06, 1.76), (0.0, 1.77)], 32)
    tape = bv[:, 2] < 0.45
    d = np.array([0.55, 0.0, 0.84])
    bv = orient(bv, d, (-0.62, 0.42, -0.95))
    fl = [(f_, "black" if all(tape[list(f_)]) else "ash") for f_ in bf]
    parts.append((bv, [x for x, _ in fl], [m for _, m in fl]))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("baseball", V_, F_, M_, coll, aux=A_)]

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
    if mode in ("island", "vector", "point"):
        A = sw(A)
        if mode in ("island", "point"): A -= ctr
    norm = 1.0 / float(np.abs(P).max())
    data = np.concatenate([P, N, A, Mt[:, None]], 1).astype("<f4")
    with gzip.open(os.path.join(OUT, kind + ".mesh"), "wb", compresslevel=9) as f:
        f.write(b"LOVM" + struct.pack("<if", len(data), norm) + data.tobytes())
    ext = (P.max(0) - P.min(0)) * norm
    print(f"{kind:8s} {len(data)//3:6d} tris  norm={norm:.3f}  extent={ext.round(2)}  ctr={ctr.round(3)}")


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
    builders = [("sam", build_sam, "vector"), ("flag", build_flag, "raw"), ("rocket", build_rocket, "raw"),
                ("burst", build_burst, "raw"), ("bell", build_bell, "point"), ("eagle", build_eagle, "vector"),
                ("star", build_star, "none"), ("torch", build_torch, "raw"), ("bunting", build_bunting, "raw"),
                ("baseball", build_baseball, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    def wave_only(me, co):
        a = np.zeros(len(co) * 3, np.float32); me.attributes["aux"].data.foreach_get("vector", a); a = a.reshape(-1, 3)
        hat = np.array([me.materials[p.material_index]["code"] in (MAT["hat_stripe"], MAT["hat_band"]) for p in me.polygons])
        vh = np.zeros(len(co), bool)
        for p, h in zip(me.polygons, hat):
            if h: vh[list(p.vertices)] = True
        a[vh] = 0
        return co + a
    extra = {"sam_wave": offset_copy(made["sam"][0], "sam_wave", wave_only),
             "eagle_flap": offset_copy(made["eagle"][0], "eagle_flap", lambda me, co: morph(me, co, 1.0))}
    order = [made["sam"][0], extra["sam_wave"], made["flag"][0], made["rocket"][0], made["burst"][0], made["bell"][0],
             made["eagle"][0], extra["eagle_flap"], made["star"][0], made["torch"][0], made["bunting"][0], made["baseball"][0]]
    sp = 2.7
    for i, ob in enumerate(order):
        zs = np.array([v.co.z for v in ob.data.vertices])
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, -(zs.max() + zs.min()) / 2)
        if ob.name.startswith("sam"): ob.rotation_euler = (0, 0, math.radians(-12))
        if ob.name.startswith("eagle"): ob.rotation_euler = (0, 0, math.radians(-20))
        if ob.name.startswith("flag"): ob.rotation_euler = (0, 0, math.radians(-15))
    sc = setup_render(3600, 560, int(os.environ.get("SPANGLED_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.01, 0.015, 0.06, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.95, 0.90), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (1.0, 0.2, 0.2), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 6000, (0.25, 0.4, 1.0), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.8, 0.8, 0.9), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "spangled_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = extra["sam_wave"]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (0, 0, -0.95); hero.rotation_euler = (0, 0, math.radians(-12))
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 2.6; sc.camera.location = (0, -20, 0.02)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
