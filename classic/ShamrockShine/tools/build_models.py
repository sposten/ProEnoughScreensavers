"""Builds the Shamrock Shine (St. Patrick's Day) models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/shamrock_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px four-leaf clover for the app icon (--icon)

aux per kind:
  leprechaun = "vector": wave, the raised forearm swings about the elbow (A runs -1..1)
  clover     = "raw": its own Blender position (the leaves flutter and the shader draws the veins from it)
  rainbow    = "raw": (band 0 inner .. 1 outer, arc 0 left foot .. 1 right foot, 0); clouds = 0
  harp       = "raw": strings = (string 0..1, height along the string 0..1, 1); frame = 0
  bag        = "point": the cinch (the neck) in saver coordinates, for a gentle jingle squash
  others     = 0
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
rng = np.random.default_rng(317)

# global material codes shared with the screensaver's shader
NAMES_ = ["coat", "white", "skin", "black", "gold", "eye_dark", "blush", "mouth", "nose", "beard",
          "hat_green", "hat_band", "bow", "breeches", "coin", "iron", "coin_pile", "sack", "rope", "sign",
          "leaf", "stem", "rainbow", "cloud", "silver", "string", "emerald"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "coat":      ((0.02, 0.35, 0.06), 0.0, 0.45, None, 0, dict(sheen=0.7)),
    "white":     ((0.95, 0.95, 0.93), 0.0, 0.5, None, 0, dict(sheen=0.4)),
    "skin":      ((0.95, 0.70, 0.56), 0.0, 0.5, None, 0, dict(sheen=0.3)),
    "black":     ((0.015, 0.015, 0.015), 0.0, 0.2, None, 0, dict(coat=0.8)),
    "gold":      ((1.0, 0.74, 0.28), 1.0, 0.15, None, 0, {}),
    "eye_dark":  ((0.01, 0.01, 0.012), 0.0, 0.08, None, 0, dict(coat=1.0)),
    "blush":     ((0.98, 0.45, 0.42), 0.0, 0.6, None, 0, {}),
    "mouth":     ((0.30, 0.03, 0.04), 0.0, 0.5, None, 0, {}),
    "nose":      ((0.97, 0.58, 0.50), 0.0, 0.35, None, 0, dict(coat=0.4)),
    "beard":     ((0.85, 0.28, 0.04), 0.0, 0.75, None, 0, dict(sheen=1.0)),
    "hat_green": ((0.03, 0.42, 0.08), 0.0, 0.5, None, 0, dict(sheen=0.8)),
    "hat_band":  ((0.012, 0.012, 0.012), 0.0, 0.3, None, 0, dict(coat=0.5)),
    "bow":       ((0.10, 0.75, 0.15), 0.0, 0.3, None, 0, dict(sheen=0.6)),
    "breeches":  ((0.01, 0.20, 0.05), 0.0, 0.6, None, 0, {}),
    "coin":      ((1.0, 0.78, 0.25), 1.0, 0.12, None, 0, {}),
    "iron":      ((0.02, 0.025, 0.02), 0.6, 0.25, None, 0, dict(coat=0.6)),
    "coin_pile": ((1.0, 0.72, 0.22), 1.0, 0.22, None, 0, {}),
    "sack":      ((0.62, 0.50, 0.30), 0.0, 0.8, None, 0, dict(sheen=0.6)),
    "rope":      ((0.95, 0.70, 0.25), 0.4, 0.4, None, 0, {}),
    "sign":      ((0.02, 0.62, 0.12), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "leaf":      ((0.04, 0.55, 0.08), 0.0, 0.35, None, 0, dict(sheen=0.6, coat=0.4)),
    "stem":      ((0.10, 0.45, 0.06), 0.0, 0.5, None, 0, {}),
    "rainbow":   ((1.0, 0.3, 0.1), 0.0, 0.4, (1.0, 0.5, 0.2), 4, {}),
    "cloud":     ((0.95, 0.96, 1.0), 0.0, 0.7, None, 0, dict(sheen=1.0)),
    "silver":    ((0.92, 0.93, 0.95), 1.0, 0.12, None, 0, {}),
    "string":    ((1.0, 0.92, 0.6), 1.0, 0.1, (1.0, 0.85, 0.5), 6, {}),
    "emerald":   ((0.02, 0.85, 0.25), 0.0, 0.02, None, 0, dict(transmission=0.9, ior=1.58)),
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


# ------------------------------------------------------------------ St. Patrick's helpers
def local_aux(v): return np.asarray(v, float).copy()


def bez(pts, n):
    pts = np.asarray(pts, float); tt = np.linspace(0, 1, n)
    return np.stack([np.interp(tt, np.linspace(0, 1, len(pts)), pts[:, k]) for k in range(3)], 1)


def smooth_path(pts, n, it=3):
    """a smooth open curve through roughly the given control points, resampled to n points"""
    P = chaikin(np.asarray(pts, float), it, closed=False)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    s = np.linspace(0, d[-1], n)
    return np.stack([np.interp(s, d, P[:, k]) for k in range(3)], 1)


def puff(B, c, thick, nr=10, y0=0.0):
    """a pillowy closed solid from the 2D outline B (k x 2, in x/z) round centre c: a lens thick*2 deep in y"""
    B = np.asarray(B, float); c = np.asarray(c, float); k = len(B)
    phis = np.linspace(0.18, math.pi - 0.18, nr)
    V = []
    for ph in phis:
        rho = math.sin(ph) ** 0.55
        for x, z in B:
            V.append((c[0] + (x - c[0]) * rho, y0 - thick * math.cos(ph), c[1] + (z - c[1]) * rho))
    F = grid_faces(nr, k, wrap_v=True)
    f0 = len(V); V.append((c[0], y0 - thick, c[1])); f1 = len(V); V.append((c[0], y0 + thick, c[1]))
    for j in range(k):
        F.append((f0, (j + 1) % k, j))
        F.append((f1, (nr - 1) * k + j, (nr - 1) * k + (j + 1) % k))
    return np.array(V), F


def heart_outline(L, ang, k=56, fat=1.0):
    """heart with its point at the origin, its lobes reaching L along direction ang (in the x/z plane)"""
    t = np.linspace(0, 2 * np.pi, k, endpoint=False)
    hx = 16 * np.sin(t) ** 3 * fat
    hz = 13 * np.cos(t) - 5 * np.cos(2 * t) - 2 * np.cos(3 * t) - np.cos(4 * t) + 17
    s = L / 29.5
    hx, hz = hx * s, hz * s
    ca, sa = math.cos(ang - math.pi / 2), math.sin(ang - math.pi / 2)
    B = np.stack([hx * ca - hz * sa, hx * sa + hz * ca], 1)
    cz = 0.55 * L
    c = np.array([-cz * sa, cz * ca])
    return B, c


def clover_parts(L, leaves=4, thick=0.06, y0=0.0, tilt=0.0, mat="leaf", stem=True, stem_r=0.035):
    parts = []
    for q in range(leaves):
        ang = math.pi / 4 + q * 2 * math.pi / leaves + tilt if leaves == 4 else math.pi / 2 + q * 2 * math.pi / leaves + tilt
        B, c = heart_outline(L, ang)
        v, f = puff(B, c, thick, 9, y0)
        parts.append((v, f, mat))
    if stem:
        p = smooth_path([[0, y0, 0], [0.05 * L, y0 + 0.02, -0.6 * L], [0.22 * L, y0 + 0.03, -1.25 * L], [0.38 * L, y0 + 0.02, -1.7 * L]], 18)
        v, f = tube(p, np.linspace(stem_r, stem_r * 0.7, len(p)), 10); parts.append((v, f, "stem"))
    return parts


def disc(r, t, segs=48, rim=0.0):
    """a coin: axis along z, faces at z = +-t, an optional raised rim"""
    if rim > 0:
        prof = [(0.0, -t), (r * 0.84, -t), (r * 0.90, -t - rim), (r, -t * 0.7), (r, t * 0.7), (r * 0.90, t + rim), (r * 0.84, t), (0.0, t)]
    else:
        prof = [(0.0, -t), (r, -t), (r, t), (0.0, t)]
    return lathe(prof, segs)


def facing(V):
    """rotate a z-axis object so its +z faces the viewer (-y)"""
    return V @ rotm((1, 0, 0), math.pi / 2).T


# ------------------------------------------------------------------ 1. leprechaun (comic peg doll, waving)
def build_leprechaun(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    prof = [(0.0, 0.0), (0.44, 0.0), (0.50, 0.07), (0.53, 0.30), (0.52, 0.55), (0.47, 0.80), (0.40, 0.98), (0.30, 1.10), (0.0, 1.16)]
    zs = np.array([p[1] for p in prof]); rs = np.array([p[0] for p in prof])
    rz = lambda z: float(np.interp(z, zs[1:], rs[1:]))
    v, f = lathe(prof, 72); add(v, f, "coat")
    # white shirt front, green bow tie, gold buttons, coat lapels
    v, f = ell((0, -rz(0.90) + 0.035, 0.90), (0.15, 0.06, 0.16), 3); add(v, f, "white")
    for s in (-1, 1):
        v, f = ell((0, 0, 0), (0.075, 0.035, 0.05), 3, rotm((0, 1, 0), s * 0.35)); add(v + np.array([s * 0.07, -rz(1.03) - 0.025, 1.03]), f, "bow")
        for z in (0.62, 0.76):
            add(*ell((s * 0.10, -rz(z) - 0.004, z), (0.03, 0.018, 0.03), 2), "gold")
        lp = np.array([[s * 0.16, -rz(1.06) - 0.01, 1.06], [s * 0.17, -rz(0.88) - 0.012, 0.88], [s * 0.10, -rz(0.74) - 0.01, 0.74]])
        v, f = tube(bez(lp, 10), 0.022, 8); add(v, f, "coat")
    add(*ell((0, -rz(1.03) - 0.03, 1.03), (0.03, 0.03, 0.035), 2), "bow")
    # wide black belt with a big gold buckle
    v, f = torus(rz(0.42) + 0.012, 0.03, 0.06, 72, 8); v[:, 2] += 0.42; add(v, f, "black")
    yb = -rz(0.42) - 0.05
    for (x0, x1, z0, z1) in ((-0.13, 0.13, 0.48, 0.51), (-0.13, 0.13, 0.33, 0.36), (-0.13, -0.10, 0.33, 0.51), (0.10, 0.13, 0.33, 0.51)):
        v, f = box(x0, x1, yb - 0.02, yb + 0.03, z0, z1); add(v, f, "gold")
    v, f = torus(0.505, 0.02, 0.02, 72, 8); v[:, 2] += 0.03; add(v, f, "gold")
    # knee breeches, white stockings, buckled black shoes
    for s in (-1, 1):
        v, f = tube(np.array([[s * 0.17, 0, 0.06], [s * 0.17, 0, -0.04], [s * 0.17, 0, -0.12]]), np.array([0.13, 0.125, 0.12]), 16); add(v, f, "breeches")
        v, f = tube(np.array([[s * 0.17, 0, -0.10], [s * 0.17, 0, -0.18], [s * 0.17, 0, -0.27]]), np.array([0.10, 0.095, 0.09]), 16); add(v, f, "white")
        add(*ell((s * 0.18, -0.10, -0.31), (0.12, 0.20, 0.075), 3), "black")
        v, f = box(s * 0.18 - 0.05, s * 0.18 + 0.05, -0.27, -0.24, -0.29, -0.23); add(v, f, "gold")
    # head, pointed ears, face
    HC, HR = np.array([0, 0, 1.42]), np.array([0.27, 0.26, 0.29])
    v, f = ell(HC, HR, 4); add(v, f, "skin")
    for s in (-1, 1):
        v, f = ell((0, 0, 0), (0.045, 0.03, 0.10), 3, rotm((0, 1, 0), -s * 0.75)); add(v + np.array([s * 0.30, 0.0, 1.47]), f, "skin")
        add(*ell((s * 0.095, -0.222, 1.49), (0.055, 0.03, 0.065), 3), "white")
        add(*ell((s * 0.088, -0.250, 1.48), (0.032, 0.018, 0.04), 3), "eye_dark")
        xs = np.linspace(-0.06, 0.06, 9) + s * 0.10
        zs_ = 1.60 - 4.0 * (xs - s * 0.10) ** 2 + 0.35 * s * (xs - s * 0.10)
        v, f = tube(np.stack([xs, face_on_head(xs, zs_, HC, HR, -0.004), zs_], 1), 0.024, 8); add(v, f, "beard")
        v, f = ell((0, 0, 0), (0.055, 0.013, 0.035), 3, rotm((0, 0, 1), s * 0.55)); add(v + np.array([s * 0.17, -0.215, 1.39]), f, "blush")
        # bushy ginger sideburns and moustache
        v, f = ell((s * 0.225, -0.03, 1.32), (0.08, 0.12, 0.16), 3); v = fluff(v, (s * 0.225, -0.03, 1.32), 0.014, 10, s); add(v, f, "beard")
        v, f = ell((0, 0, 0), (0.085, 0.035, 0.035), 3, rotm((0, 1, 0), -s * 0.30)); add(v + np.array([s * 0.07, -0.268, 1.355]), f, "beard")
    add(*ell((0, -0.282, 1.405), (0.052, 0.05, 0.06), 3), "nose")
    xs = np.linspace(-0.065, 0.065, 11); zs_ = 1.300 + 2.8 * xs ** 2
    v, f = tube(np.stack([xs, face_on_head(xs, zs_, HC, HR) - 0.004, zs_], 1), 0.014, 8); add(v, f, "mouth")
    v, f = ell((0, -0.15, 1.11), (0.25, 0.17, 0.19), 4); v = fluff(v, (0, -0.15, 1.11), 0.018, 11, 0.4); add(v, f, "beard")
    # the green top hat, flared at the crown, black band, gold buckle, a clover tucked in the band
    hat_parts(parts, 1.64)
    # arms: left resting, right raised in a wave, skin hands
    rest_arm(parts, np.array([-0.38, 0, 0.98]), np.array([-0.58, -0.05, 0.78]), np.array([-0.62, -0.10, 0.56]),
             np.array([-0.63, -0.12, 0.47]), "coat", "skin", "white", 0.09, (0.075, 0.06, 0.085))
    wave_arm(parts, np.array([0.38, 0, 0.98]), np.array([0.62, -0.07, 1.06]), np.array([0.70, -0.12, 1.38]),
             np.array([0.72, -0.13, 1.48]), rotm((0, 1, 0), -0.40), "coat", "skin", "white", 0.09, (0.075, 0.055, 0.085))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("leprechaun", V_, F_, M_, coll, aux=A_)]


def hat_parts(parts, z0, sc=1.0, clover=True):
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    def S(v): v = np.asarray(v, float).copy(); v[:, :2] *= sc; v[:, 2] = z0 + (v[:, 2] - z0) * sc; return v
    v, f = lathe([(0.0, z0 - 0.01), (0.40, z0 - 0.01), (0.45, z0 + 0.02), (0.43, z0 + 0.05), (0.0, z0 + 0.05)], 72,
                 lambda a, i: (1.0, 0.035 * math.cos(a) ** 2 if i in (1, 2, 3) else 0.0)); add(S(v), f, "hat_green")
    v, f = lathe([(0.225, z0 + 0.04), (0.245, z0 + 0.22), (0.30, z0 + 0.48), (0.30, z0 + 0.50), (0.0, z0 + 0.515)], 72); add(S(v), f, "hat_green")
    v, f = lathe([(0.230, z0 + 0.05), (0.240, z0 + 0.06), (0.248, z0 + 0.15), (0.244, z0 + 0.16)], 72)
    v[:, :2] *= 1.04; add(S(v), f, "hat_band")
    zc, h, w = z0 + 0.105, 0.075, 0.085
    yb = -0.262
    for (x0, x1, za, zb) in ((-w, w, zc + h - 0.02, zc + h), (-w, w, zc - h, zc - h + 0.02), (-w, -w + 0.02, zc - h, zc + h), (w - 0.02, w, zc - h, zc + h)):
        v, f = box(x0, x1, yb - 0.02, yb + 0.02, za, zb); add(S(v), f, "gold")
    if clover:
        for p in clover_parts(0.10, 4, 0.012, 0.0, 0.3, stem=False):
            v = p[0] @ rotm((0, 0, 1), -0.55).T + np.array([0.20, -0.17, z0 + 0.20])
            add(S(v), p[1], p[2])


# ------------------------------------------------------------------ 2. pot of gold
def build_pot(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    v, f = lathe([(0.0, 0.0), (0.28, 0.0), (0.50, 0.10), (0.61, 0.30), (0.61, 0.52), (0.53, 0.68), (0.49, 0.74)], 72); add(v, f, "iron")
    v, f = torus(0.50, 0.05, 0.045, 72, 10); v[:, 2] += 0.75; add(v, f, "iron")
    for k in range(3):
        a = k * 2 * math.pi / 3 + 0.5
        add(*ell((0.32 * math.cos(a), 0.32 * math.sin(a), 0.0), (0.07, 0.07, 0.09), 2), "iron")
    for s in (-1, 1):
        v, f = torus(0.09, 0.022, 0.022, 24, 6); v = v @ rotm((1, 0, 0), math.pi / 2).T; v += np.array([s * 0.63, 0, 0.58]); add(v, f, "iron")
    # a heaped dome of gold, studded with coins
    v, f = ell((0, 0, 0.74), (0.50, 0.50, 0.34), 4); v = fluff(v, (0, 0, 0.6), 0.02, 14); v[:, 2] = np.maximum(v[:, 2], 0.70); add(v, f, "coin_pile")
    for k in range(26):
        th = rng.uniform(0, 2 * math.pi); ph = rng.uniform(0.1, 1.25)
        nrm = np.array([math.sin(ph) * math.cos(th) * 0.9, math.sin(ph) * math.sin(th) * 0.9, math.cos(ph) * 1.3])
        pos = np.array([0.50 * math.sin(ph) * math.cos(th), 0.50 * math.sin(ph) * math.sin(th), 0.74 + 0.34 * math.cos(ph)])
        if pos[2] < 0.76: continue
        nn = nrm / np.linalg.norm(nrm) + rng.normal(0, 0.25, 3)
        v, f = disc(0.10, 0.014, 28, 0.006); add(orient(v, nn, pos + nn * 0.005), f, "coin")
    # a couple of coins spilling over the rim
    for (p, d) in (((0.42, -0.30, 0.80), (0.4, -0.8, 0.4)), ((-0.48, -0.22, 0.70), (-0.6, -0.7, -0.2)), ((0.10, -0.52, 0.82), (0.0, -1.0, 0.3))):
        v, f = disc(0.11, 0.015, 28, 0.006); add(orient(v, d, p), f, "coin")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("pot", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. comic gold coin with an embossed shamrock
def build_coin(coll):
    parts = []
    v, f = disc(1.0, 0.075, 72, 0.03); parts.append((facing(v), f, "coin"))
    for side in (-1, 1):
        for p in clover_parts(0.36, 3, 0.03, 0.0, 0.0, stem=True, stem_r=0.04):
            v = p[0].copy(); v[:, 2] += 0.12
            v[:, 2] *= 1.0
            v[:, 0] *= side
            v[:, 1] = v[:, 1] * 0.8 + side * 0.078
            parts.append((v, p[1], "gold"))
        # a ring of beads inside the rim
        for k in range(28):
            a = k * 2 * math.pi / 28
            parts.append((*ell((0.76 * math.cos(a), side * 0.08, 0.76 * math.sin(a)), (0.03, 0.018, 0.03), 1), "gold"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("coin", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 4. bag of money (cinched sack with a big $)
def build_bag(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    prof = [(0.0, 0.0), (0.40, 0.02), (0.58, 0.14), (0.65, 0.34), (0.62, 0.56), (0.48, 0.77), (0.26, 0.91), (0.15, 0.98),
            (0.16, 1.03), (0.26, 1.10), (0.35, 1.18), (0.38, 1.22), (0.33, 1.23), (0.20, 1.16), (0.0, 1.12)]
    zs = np.array([p[1] for p in prof[:9]]); rs = np.array([p[0] for p in prof[:9]])
    v, f = lathe(prof, 72, lambda a, i: (1 + (0.16 * math.sin(9 * a) if i >= 9 else 0.035 * math.sin(5 * a + i * 0.8)), 0.0)); add(v, f, "sack")
    v, f = torus(0.165, 0.035, 0.035, 48, 8); v[:, 2] += 0.985; add(v, f, "rope")
    for s in (-1, 1):
        p = smooth_path([[s * 0.10, -0.15, 0.98], [s * 0.20, -0.22, 0.90], [s * 0.24, -0.30, 0.78]], 10)
        v, f = tube(p, 0.03, 8); add(v, f, "rope")
        add(*ell(p[-1] + np.array([0, -0.005, -0.03]), (0.045, 0.045, 0.06), 2), "rope")
    rz = lambda z: float(np.interp(z, zs[1:], rs[1:]))
    def on_front(x, z, push=0.03):
        r = rz(z); return -math.sqrt(max(r * r - x * x, 0.0)) * (1 - 0.02) - push
    t1 = np.radians(np.linspace(20, 270, 26)); t2 = np.radians(np.linspace(90, -160, 26))
    up = np.stack([0.12 * np.cos(t1), 0.50 + 0.105 * np.sin(t1)], 1)
    lo = np.stack([0.12 * np.cos(t2), 0.29 + 0.105 * np.sin(t2)], 1)
    S2 = np.vstack([up, lo[1:]])
    path = np.array([[x, on_front(x, z), z] for x, z in S2])
    v, f = tube(path, 0.036, 10); add(v, f, "sign")
    bar = np.array([[0.0, on_front(0, z, 0.04), z] for z in np.linspace(0.12, 0.68, 8)])
    v, f = tube(bar, 0.028, 10); add(v, f, "sign")
    # a few coins peeking out of the top
    for (p, d) in (((0.05, -0.05, 1.20), (0.2, -0.5, 1.0)), ((-0.10, 0.06, 1.19), (-0.4, 0.2, 1.0)), ((0.12, 0.10, 1.17), (0.6, 0.6, 1.0))):
        v, fc = disc(0.11, 0.015, 28, 0.006); add(orient(v, d, p), fc, "coin")
    V_, F_, M_, A_ = merge(parts)
    A_ = np.tile([0, 0, 0.98], (len(V_), 1))
    return [make_obj("bag", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. four-leaf clover
def build_clover(coll):
    parts = clover_parts(0.62, 4, 0.07, 0.0, 0.0, stem=True, stem_r=0.04)
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("clover", V_, F_, M_, coll, aux=local_aux(V_))]


# ------------------------------------------------------------------ 6. rainbow with clouds at its feet
def build_rainbow(coll):
    parts = []
    R, a, b = 0.86, 0.20, 0.07
    nu, nv = 120, 16
    us = np.linspace(0, 1, nu); vs = np.linspace(0, 2 * np.pi, nv, endpoint=False)
    uu, vv = np.meshgrid(us, vs, indexing="ij")
    th = np.pi * (1 - uu)
    rr = R + a * np.cos(vv)
    P = np.stack([rr * np.cos(th), b * np.sin(vv), rr * np.sin(th)], -1).reshape(-1, 3)
    A = np.stack([(rr - (R - a)) / (2 * a), uu, np.zeros_like(uu)], -1).reshape(-1, 3)
    parts.append((P, grid_faces(nu, nv, wrap_v=True), "rainbow", A))
    for s in (-1, 1):
        cx = s * R
        for (dx, dz, r) in ((0, 0.0, 0.17), (-0.17, -0.06, 0.12), (0.17, -0.06, 0.12), (-0.08, 0.10, 0.11), (0.09, 0.09, 0.12), (0.0, -0.10, 0.13)):
            c = (cx + dx, -0.04, dz - 0.02)
            v, f = ell(c, (r, r * 0.85, r), 3); v = fluff(v, c, r * 0.10, 9, dx * 20); parts.append((v, f, "cloud", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("rainbow", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. lucky horseshoe (opening up, to hold the luck)
def build_horseshoe(coll):
    parts = []
    th2 = np.radians(np.linspace(-62, 242, 64))
    path = np.stack([0.62 * np.cos(th2), np.zeros_like(th2), -0.70 * np.sin(th2)], 1)
    v, f = tube(path, 0.15, 14); v[:, 1] *= 0.42
    parts.append((v, f, "gold"))
    for e in (path[0], path[-1]):
        v, f = box(e[0] - 0.13, e[0] + 0.13, -0.08, 0.08, e[2] - 0.02, e[2] + 0.07); parts.append((v, f, "gold"))
    for k in range(4):
        for s in (-1, 1):
            ang = math.radians(-32 + 25 * k) if s > 0 else math.radians(212 - 25 * k)
            p = np.array([0.62 * math.cos(ang), -0.064, -0.70 * math.sin(ang)])
            parts.append((*ell(p, (0.035, 0.012, 0.05), 2), "black"))
            parts.append((*ell(p + np.array([0, -0.004, 0]), (0.022, 0.012, 0.03), 2), "silver"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("horseshoe", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 8. leprechaun's buckled hat
def build_hat(coll):
    parts = []
    hat_parts(parts, 0.0, 1.0, clover=True)
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("hat", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 9. golden Irish harp
def build_harp(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    B = np.array([-0.30, 0, -0.95]); S = np.array([0.52, 0, 0.82]); P = np.array([-0.60, 0, 0.66])
    box_ = np.array([B + (S - B) * t for t in np.linspace(0, 1, 16)])
    v, f = tube(box_, np.linspace(0.13, 0.06, 16), 16); v[:, 1] *= 0.75; add(v, f, "sign")
    for t in (0.18, 0.5, 0.82):
        c = B + (S - B) * t
        v, f = tube(np.array([c - (S - B) * 0.012, c + (S - B) * 0.012]), (0.135 - 0.07 * t) * 1.05, 16); v[:, 1] = (v[:, 1]) * 0.78; add(v, f, "gold")
    pil = smooth_path([B, [-0.58, 0, -0.62], [-0.78, 0, -0.05], [-0.72, 0, 0.40], P], 30)
    v, f = tube(pil, np.linspace(0.07, 0.05, len(pil)), 14); add(v, f, "gold")
    neck = smooth_path([P, [-0.42, 0, 0.98], [-0.10, 0, 0.86], [0.12, 0, 0.68], [0.36, 0, 0.98], S + np.array([0.06, 0, 0.06])], 40)
    v, f = tube(neck, 0.055, 14); add(v, f, "gold")
    add(*ell(P + np.array([-0.02, 0, 0.04]), (0.09, 0.07, 0.09), 3), "gold")
    add(*ell(B + np.array([0, 0, -0.03]), (0.14, 0.10, 0.06), 3), "gold")
    for (x, z) in ((-0.73, 0.10), (-0.70, -0.32)):
        add(*ell((x, -0.03, z), (0.05, 0.03, 0.05), 2), "emerald")
    nx = neck[:, 0]; order = np.argsort(nx)
    ns = 10
    for k in range(ns):
        x = -0.40 + 0.82 * k / (ns - 1)
        zt = float(np.interp(x, nx[order], neck[order, 2])) - 0.04
        tb = (x - B[0]) / (S[0] - B[0]); zb = B[2] + (S[2] - B[2]) * tb + 0.06
        if zt - zb < 0.08: continue
        sp = np.array([[x, 0, z] for z in np.linspace(zb, zt, 8)])
        v, f = tube(sp, 0.009, 6, cap=False)
        hh = (v[:, 2] - zb) / (zt - zb)
        add(v, f, "string", np.stack([np.full(len(v), k / (ns - 1)), hh, np.ones(len(v))], 1))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("harp", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. emerald (round brilliant, table to the viewer)
def build_emerald(coll):
    prof = [(0.0, 0.34), (0.50, 0.34), (0.72, 0.20), (0.80, 0.06), (0.80, 0.0), (0.62, -0.22), (0.30, -0.48), (0.0, -0.62)]
    v, f = lathe(prof, 12, lambda a, i: (1.0, 0.0))
    v = facing(v)
    ob = make_obj("emerald", v, f, "emerald", coll, smooth=False)
    return [ob]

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
    builders = [("leprechaun", build_leprechaun, "vector"), ("pot", build_pot, "none"), ("coin", build_coin, "none"),
                ("bag", build_bag, "point"), ("clover", build_clover, "raw"), ("rainbow", build_rainbow, "raw"),
                ("horseshoe", build_horseshoe, "none"), ("hat", build_hat, "none"), ("harp", build_harp, "raw"),
                ("emerald", build_emerald, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    extra = {"lep_wave": offset_copy(made["leprechaun"][0], "lep_wave", lambda me, co: morph(me, co, 1.0))}
    order = [made["leprechaun"][0], extra["lep_wave"], made["pot"][0], made["coin"][0], made["bag"][0], made["clover"][0],
             made["rainbow"][0], made["horseshoe"][0], made["hat"][0], made["harp"][0], made["emerald"][0]]
    sp = 2.7
    for i, ob in enumerate(order):
        zs = np.array([v.co.z for v in ob.data.vertices])
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, -(zs.max() + zs.min()) / 2)
        if ob.name.startswith("lep"): ob.rotation_euler = (0, 0, math.radians(-12))
        if ob.name in ("pot", "bag", "hat"): ob.rotation_euler = (math.radians(12), 0, math.radians(-10))
        if ob.name == "coin": ob.rotation_euler = (0, 0, math.radians(-25))
        if ob.name == "emerald": ob.rotation_euler = (math.radians(-15), 0, math.radians(20))
    sc = setup_render(3600, 560, int(os.environ.get("SHAMROCK_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.005, 0.04, 0.015, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.95, 0.85), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (0.2, 1.0, 0.3), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 6000, (1.0, 0.75, 0.2), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.85, 0.9, 0.8), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "shamrock_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["clover"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (0.0, 0, 0.12); hero.rotation_euler = (0, 0, math.radians(-8))
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 2.05; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
