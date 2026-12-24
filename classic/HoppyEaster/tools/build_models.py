"""Builds the Hoppy Easter models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/easter_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px decorated egg for the app icon (--icon)

aux per kind:
  bunny      = "vector": wave, the raised forearm swings about the elbow (A runs -1..1)
  butterfly  = "vector": flap, the wings fold back about the body (A runs 0..1)
  egg, basket, jelly = "raw": candy / egg vertices carry (seed 0..1, height -1..1 along the egg, angle 0..1)
  lollipop   = "raw": candy carries its position on the disc (x, y in -1..1, 1)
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
rng = np.random.default_rng(405)

# global material codes shared with the screensaver's shader
NAMES_ = ["fur", "white", "pink", "black", "gold", "eye_dark", "blush", "mouth", "bow", "wicker",
          "grass", "egg", "chocolate", "choc_dark", "foil", "chick", "beak", "shell", "carrot", "leaf",
          "petal", "stem", "jelly", "candy", "stick", "wing", "body"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "fur":       ((0.95, 0.93, 0.97), 0.0, 0.7, None, 0, dict(sheen=1.0)),
    "white":     ((0.97, 0.97, 0.95), 0.0, 0.35, None, 0, dict(coat=0.3)),
    "pink":      ((1.0, 0.42, 0.65), 0.0, 0.45, None, 0, dict(sheen=0.6)),
    "black":     ((0.015, 0.015, 0.02), 0.0, 0.2, None, 0, dict(coat=0.8)),
    "gold":      ((1.0, 0.78, 0.30), 1.0, 0.15, None, 0, {}),
    "eye_dark":  ((0.02, 0.01, 0.04), 0.0, 0.08, None, 0, dict(coat=1.0)),
    "blush":     ((1.0, 0.45, 0.60), 0.0, 0.6, None, 0, {}),
    "mouth":     ((0.35, 0.03, 0.08), 0.0, 0.5, None, 0, {}),
    "bow":       ((0.55, 0.20, 1.0), 0.0, 0.25, None, 0, dict(sheen=0.8)),
    "wicker":    ((0.85, 0.55, 0.22), 0.0, 0.6, None, 0, {}),
    "grass":     ((0.20, 0.95, 0.30), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "egg":       ((1.0, 0.40, 0.70), 0.0, 0.25, None, 0, dict(coat=0.8)),
    "chocolate": ((0.32, 0.13, 0.05), 0.0, 0.22, None, 0, dict(coat=1.0)),
    "choc_dark": ((0.10, 0.04, 0.02), 0.0, 0.3, None, 0, dict(coat=0.6)),
    "foil":      ((1.0, 0.25, 0.60), 1.0, 0.18, None, 0, {}),
    "chick":     ((1.0, 0.85, 0.08), 0.0, 0.8, None, 0, dict(sheen=1.0)),
    "beak":      ((1.0, 0.50, 0.04), 0.0, 0.35, None, 0, dict(coat=0.5)),
    "shell":     ((0.98, 0.95, 0.90), 0.0, 0.4, None, 0, dict(coat=0.4)),
    "carrot":    ((1.0, 0.38, 0.02), 0.0, 0.4, None, 0, dict(coat=0.5)),
    "leaf":      ((0.15, 0.70, 0.10), 0.0, 0.35, None, 0, dict(sheen=0.6)),
    "petal":     ((1.0, 0.15, 0.40), 0.0, 0.35, None, 0, dict(sheen=0.8)),
    "stem":      ((0.12, 0.55, 0.08), 0.0, 0.5, None, 0, {}),
    "jelly":     ((0.9, 0.15, 0.5), 0.0, 0.1, None, 0, dict(coat=1.0, transmission=0.4)),
    "candy":     ((1.0, 0.25, 0.60), 0.0, 0.1, None, 0, dict(coat=1.0)),
    "stick":     ((0.96, 0.96, 0.94), 0.0, 0.4, None, 0, {}),
    "wing":      ((0.25, 0.55, 1.0), 0.0, 0.3, (0.2, 0.4, 1.0), 1.5, dict(sheen=0.8)),
    "body":      ((0.06, 0.03, 0.10), 0.0, 0.3, None, 0, dict(coat=0.5)),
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


# ------------------------------------------------------------------ Easter helpers
def egg_profile(H, R, n=30):
    ts = np.linspace(0, math.pi, n)
    return [(max(R * math.sin(t) * (1 + 0.13 * math.cos(t)), 0.0), -H / 2 * math.cos(t)) for t in ts]


def egg(c, H, R, seed, R3=None, segs=40):
    """a hen's egg, wider at the bottom; raw aux = (seed, height -1..1, angle 0..1)"""
    v, f = lathe(egg_profile(H, R), segs)
    u = v[:, 2] / (H / 2); ang = np.arctan2(v[:, 1], v[:, 0]) / (2 * np.pi) + 0.5
    aux = np.stack([np.full(len(v), seed), u, ang], 1)
    if R3 is not None: v = v @ R3.T
    return v + np.asarray(c, float), f, aux


def bow_parts(c, s=1.0, mat="bow", tails=True, R3=None):
    """a satin bow facing the viewer (-y) at c"""
    parts = []
    c = np.asarray(c, float)
    def place(v):
        v = v * s
        if R3 is not None: v = v @ R3.T
        return v + c
    for side in (-1, 1):
        v, f = ell((0, 0, 0), (0.11, 0.045, 0.07), 3, rotm((0, 1, 0), side * 0.30))
        v = v + np.array([side * 0.10, 0, 0.01]); parts.append((place(v), f, mat))
        if tails:
            p = np.array([[side * 0.02, -0.01, -0.02], [side * 0.06, -0.02, -0.10], [side * 0.10, -0.015, -0.18]])
            v, f = tube(bez(p, 8), np.linspace(0.028, 0.02, 8), 8); v[:, 1] *= 0.5; parts.append((place(v), f, mat))
    v, f = ell((0, -0.01, 0), (0.04, 0.04, 0.045), 2); parts.append((place(v), f, mat))
    return parts


def carrot_parts(L=1.0, R=0.2, leaves=True):
    """carrot from its tip (origin) up +z to its shoulders at L, a tuft of feathery leaves on top"""
    parts = []
    ts = np.linspace(0.0, 1.0, 26)
    prof = [(0.004, 0.0)] + [(R * t ** 0.7 * (1 - 0.35 * t ** 10) + 0.004, L * t) for t in ts[1:]] + [(0.0, L + 0.01)]
    v, f = lathe(prof, 28, lambda a, i: (1.0 - (0.07 if i % 4 == 2 else 0.0) + 0.02 * math.sin(3 * a + i), 0.0))
    parts.append((v, f, "carrot"))
    if leaves:
        for k in range(5):
            a = k * 2 * math.pi / 5 + 0.3
            d = np.array([0.45 * math.cos(a), 0.45 * math.sin(a), 1.0])
            ln = L * (0.55 + 0.15 * (k % 2))
            p = np.array([[0, 0, L], [d[0] * ln * 0.3, d[1] * ln * 0.3, L + ln * 0.5], [d[0] * ln * 0.75, d[1] * ln * 0.75, L + ln * 0.85]])
            v, f = tube(bez(p, 10), np.linspace(0.022, 0.010, 10) * L / 1.0 + 0.004, 8); parts.append((v, f, "stem"))
            for j, tt in enumerate(np.linspace(0.35, 0.95, 4)):
                q = p[0] + (p[2] - p[0]) * tt + np.array([0, 0, 0.02])
                for s in (-1, 1):
                    side = np.cross(d, (0, 0, 1)); side /= np.linalg.norm(side) + 1e-9
                    dd = d / np.linalg.norm(d) * 0.6 + side * s * 0.8
                    vv, ff, _ = feather(0.16 * L * (1.1 - 0.4 * tt), 0.045 * L, 0.01 * L, 8, 8)
                    parts.append((orient(vv, dd, q), ff, "leaf"))
    return parts


def ear(base, mid, tip, r, flat=0.45, inner=True):
    path = smooth_path([base, mid, tip], 26)
    n = len(path); t = np.linspace(0, 1, n)
    rad = r * np.sin(np.pi * (0.10 + 0.88 * t)) ** 0.55 + 0.02
    v, f = tube(path, rad, 14)
    yc = np.interp(v[:, 2], path[:, 2], path[:, 1]) if np.all(np.diff(path[:, 2]) > 0) else path[:, 1].mean()
    v[:, 1] = yc + (v[:, 1] - yc) * flat
    out = [(v, f, "fur")]
    if inner:
        pin = path + np.array([0, -r * flat * 0.55, 0])
        vi, fi = tube(pin, rad * 0.62, 12)
        vi[:, 1] = pin[:, 1].mean() + (vi[:, 1] - pin[:, 1].mean()) * 0.22
        out.append((vi, fi, "pink"))
    return out


# ------------------------------------------------------------------ 1. comic Easter bunny (waving, carrot in hand)
def build_bunny(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    prof = [(0.0, 0.0), (0.36, 0.0), (0.44, 0.06), (0.48, 0.26), (0.46, 0.50), (0.40, 0.70), (0.30, 0.84), (0.0, 0.92)]
    zs = np.array([p[1] for p in prof]); rs = np.array([p[0] for p in prof])
    rz = lambda z: float(np.interp(z, zs[1:], rs[1:]))
    v, f = lathe(prof, 72); v = fluff(v, (0, 0, 0.45), 0.006, 14); add(v, f, "fur")
    v, f = ell((0, -rz(0.38) + 0.075, 0.38), (0.29, 0.07, 0.31), 3); add(v, f, "white")
    for p in bow_parts((0, -rz(0.84) - 0.06, 0.86), 1.0, "bow", tails=False): add(*p)
    # big feet with pink toe pads, a cotton tail
    for s in (-1, 1):
        add(*ell((s * 0.19, -0.16, 0.05), (0.14, 0.27, 0.075), 3), "fur")
        add(*ell((s * 0.19, -0.415, 0.07), (0.07, 0.02, 0.045), 2), "pink")
    v, f = ell((0, 0.45, 0.25), (0.15, 0.13, 0.15), 3); v = fluff(v, (0, 0.45, 0.25), 0.02, 11); add(v, f, "fur")
    # head and face
    HC, HR = np.array([0, 0, 1.20]), np.array([0.36, 0.32, 0.33])
    v, f = ell(HC, HR, 4); add(v, f, "fur")
    for s in (-1, 1):
        add(*ell((s * 0.10, -0.25, 1.10), (0.12, 0.10, 0.09), 3), "white")
        add(*ell((s * 0.13, -0.268, 1.31), (0.085, 0.042, 0.11), 3), "white")
        add(*ell((s * 0.115, -0.302, 1.295), (0.050, 0.020, 0.066), 3), "eye_dark")
        add(*ell((s * 0.098, -0.322, 1.335), (0.017, 0.008, 0.021), 2), "white")
        v, f = ell((0, 0, 0), (0.055, 0.013, 0.035), 3, rotm((0, 0, 1), s * 0.45)); add(v + np.array([s * 0.235, -0.232, 1.13]), f, "blush")
        # brows, raised in a happy arch
        xs = np.linspace(-0.05, 0.05, 9) + s * 0.13
        zz = 1.455 - 5.0 * (xs - s * 0.13) ** 2
        v, f = tube(np.stack([xs, face_on_head(xs, zz, HC, HR, -0.004), zz], 1), 0.012, 6); add(v, f, "eye_dark")
        # whiskers
        for k, dz in enumerate((-0.03, 0.0, 0.03)):
            p = np.array([[s * 0.17, -0.31, 1.11 + dz], [s * 0.30, -0.30, 1.11 + dz * 1.6 + 0.01], [s * 0.44, -0.26, 1.10 + dz * 2.6 + 0.03]])
            v, f = tube(bez(p, 8), 0.0055, 5); add(v, f, "black")
    add(*ell((0, -0.345, 1.17), (0.055, 0.04, 0.045), 3), "pink")
    add(*ell((0, -0.268, 1.03), (0.07, 0.03, 0.05), 3), "mouth")
    for (x0, x1) in ((-0.048, -0.004), (0.004, 0.048)):
        v, f = box(x0, x1, -0.322, -0.282, 0.975, 1.055); add(v, f, "white")
    # long ears, one standing tall, one flopped over at the tip
    for p in ear((-0.13, 0.03, 1.42), (-0.19, 0.04, 1.85), (-0.24, 0.03, 2.26), 0.12): add(*p)
    for p in ear((0.13, 0.03, 1.42), (0.22, 0.04, 1.86), (0.50, 0.0, 2.04), 0.12): add(*p)
    # arms: the left holds a carrot, the right is raised in a wave
    rest_arm(parts, np.array([-0.36, 0, 0.74]), np.array([-0.52, -0.06, 0.56]), np.array([-0.50, -0.17, 0.42]),
             np.array([-0.48, -0.19, 0.36]), "fur", "fur", None, 0.08, (0.08, 0.07, 0.08))
    for p in carrot_parts(0.42, 0.075):
        v = orient(p[0] - np.array([0, 0, 0.30]), (0.15, -0.35, -1.0), (-0.47, -0.24, 0.34))
        add(v, p[1], p[2])
    wave_arm(parts, np.array([0.36, 0, 0.74]), np.array([0.58, -0.06, 0.82]), np.array([0.64, -0.10, 1.08]),
             np.array([0.65, -0.11, 1.17]), rotm((0, 1, 0), -0.40), "fur", "fur", None, 0.08, (0.08, 0.055, 0.09))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("bunny", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. Easter basket with grass and eggs
def build_basket(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = lathe([(0.0, 0.0), (0.42, 0.0), (0.58, 0.10), (0.66, 0.30), (0.70, 0.50)], 72); add(v, f, "wicker")
    for z, R in ((0.50, 0.70), (0.08, 0.53)):
        v, f = torus(R, 0.045, 0.04, 72, 10, lambda u, w: 1 + 0.15 * np.sin(u * 36)); v[:, 2] += z; add(v, f, "wicker")
    th = np.linspace(0.05, math.pi - 0.05, 44)
    hp = np.stack([0.66 * np.cos(th), np.zeros_like(th), 0.50 + 0.78 * np.sin(th)], 1)
    v, f = tube(hp, 0.045, 10); add(v, f, "wicker")
    for p in bow_parts((-0.60, -0.06, 0.95), 0.9, "bow", R3=rotm((0, 1, 0), 0.9)): add(*p)
    v, f = ell((0, 0, 0.50), (0.66, 0.66, 0.17), 4); v = fluff(v, (0, 0, 0.3), 0.035, 22); v[:, 2] = np.maximum(v[:, 2], 0.47); add(v, f, "grass")
    for k, (x, y, z, ax, an) in enumerate(((-0.33, -0.10, 0.63, (1, 0.3, 0), 0.35), (0.0, -0.27, 0.64, (1, 0, 0.2), -0.25),
                                          (0.31, -0.08, 0.63, (0.2, 1, 0), 0.45), (-0.12, 0.20, 0.68, (1, 1, 0), 0.2),
                                          (0.22, 0.24, 0.66, (0, 1, 0.3), -0.35))):
        e = egg((x, y, z), 0.40, 0.15, (k + 0.5) / 5.0, rotm(ax, an), 28); add(e[0], e[1], "egg", e[2])
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("basket", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. decorated egg (pattern drawn by the shader)
def build_egg(coll):
    v, f, a = egg((0, 0, 0), 1.3, 0.48, 0.37, None, 56)
    return [make_obj("egg", v, f, "egg", coll, aux=a)]


# ------------------------------------------------------------------ 4. chocolate bunny with a foil bow (one ear nibbled)
def build_chocbunny(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    add(*ell((0, 0.05, 0.42), (0.40, 0.34, 0.44), 4), "chocolate")
    for s in (-1, 1):
        add(*ell((s * 0.27, 0.08, 0.27), (0.18, 0.27, 0.24), 3), "chocolate")
        add(*ell((s * 0.18, -0.24, 0.06), (0.11, 0.18, 0.07), 3), "chocolate")
        add(*ell((s * 0.13, -0.27, 0.55), (0.075, 0.07, 0.10), 3), "chocolate")
        add(*ell((s * 0.075, -0.275, 0.92), (0.085, 0.06, 0.06), 3), "chocolate")
        add(*ell((s * 0.10, -0.235, 1.05), (0.035, 0.02, 0.05), 2), "choc_dark")
    add(*ell((0, -0.05, 0.98), (0.28, 0.26, 0.27), 4), "chocolate")
    add(*ell((0, -0.325, 0.96), (0.04, 0.03, 0.032), 2), "choc_dark")
    for p in ear((-0.10, -0.02, 1.18), (-0.15, -0.01, 1.48), (-0.20, -0.02, 1.80), 0.10, 0.5, False): add(p[0], p[1], "chocolate")
    for p in ear((0.10, -0.02, 1.18), (0.15, -0.01, 1.38), (0.19, -0.02, 1.56), 0.10, 0.5, False):
        v = p[0]; top = v[:, 2] > 1.50; v[top, 2] = 1.50 + (v[top, 2] - 1.50) * 0.2   # nibbled flat
        add(v, p[1], "chocolate")
    for k in range(4):
        a = k * 2.1 + 0.4
        add(*ell((0.19 + 0.06 * math.cos(a), -0.02 + 0.03 * math.sin(a), 1.515), (0.035, 0.03, 0.02), 2), "choc_dark")
    v, f = torus(0.205, 0.035, 0.03, 64, 8); v[:, 2] += 0.75; v[:, 1] -= 0.02; add(v, f, "foil")
    for p in bow_parts((0, -0.245, 0.75), 1.1, "foil"): add(*p)
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("chocbunny", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. fluffy chick hatching from its shell
def build_chick(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    H, R = 1.2, 0.5
    ts = np.linspace(0.0, 0.58 * math.pi, 16)
    outer = [(max(R * math.sin(t) * (1 + 0.13 * math.cos(t)), 0.0), -H / 2 * math.cos(t) + H / 2) for t in ts]
    inner = [(max(r - 0.035, 0.0), z + 0.01) for r, z in outer[::-1]]
    prof = outer + inner
    top = (len(outer) - 1, len(outer))
    def zig(a, i):
        if i in top:
            x = (a * 7 / (2 * math.pi)) % 1.0
            return 1.0, 0.11 * (1 - abs(2 * x - 1)) - 0.03
        return 1.0, 0.0
    v, f = lathe(prof, 70, zig); add(v, f, "shell")
    v, f = ell((0, 0, 0.72), (0.40, 0.38, 0.36), 4); v = fluff(v, (0, 0, 0.72), 0.012, 13); add(v, f, "chick")
    HC = np.array([0, -0.02, 1.12]); HR = np.array([0.28, 0.27, 0.27])
    v, f = ell(HC, HR, 4); v = fluff(v, HC, 0.008, 13, 1.0); add(v, f, "chick")
    for s in (-1, 1):
        v, f = ell((0, 0, 0), (0.08, 0.15, 0.20), 3, rotm((0, 1, 0), -s * 0.75)); add(v + np.array([s * 0.40, -0.02, 0.86]), f, "chick")
        add(*ell((s * 0.11, -0.255, 1.18), (0.042, 0.02, 0.057), 3), "eye_dark")
        add(*ell((s * 0.098, -0.272, 1.20), (0.013, 0.006, 0.016), 2), "white")
        v, f = ell((0, 0, 0), (0.05, 0.012, 0.03), 3, rotm((0, 0, 1), s * 0.4)); add(v + np.array([s * 0.19, -0.225, 1.06]), f, "blush")
    add(*ell((0, -0.30, 1.085), (0.075, 0.08, 0.035), 3), "beak")
    add(*ell((0, -0.28, 1.045), (0.055, 0.06, 0.025), 3), "beak")
    for k, a in enumerate((-0.5, 0.0, 0.5)):
        p = np.array([[0.02 * a, -0.02, 1.37], [0.10 * a, -0.03, 1.47], [0.16 * a + 0.03, -0.02, 1.52], [0.14 * a + 0.07, -0.03, 1.48]])
        v, f = tube(bez(p, 10), np.linspace(0.03, 0.012, 10), 8); add(v, f, "chick")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("chick", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 6. carrot
def build_carrot(coll):
    parts = carrot_parts(1.2, 0.24)
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((0, 1, 0), 0.35).T
    return [make_obj("carrot", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. tulip (colour chosen per instance by the shader)
def build_tulip(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    for layer, (ph, sc, lift) in enumerate(((0.0, 1.0, 0.0), (math.pi / 3, 1.07, -0.05))):
        out = [(0.05, 0.0), (0.22, 0.05), (0.30, 0.18), (0.31, 0.36), (0.25, 0.54)]
        inn = [(0.23, 0.52), (0.285, 0.36), (0.275, 0.18), (0.20, 0.07), (0.0, 0.065)]
        prof = [(r * sc, z * sc + lift) for r, z in out + inn]
        def tips(a, i, ph=ph):
            if i in (3, 4, 5, 6):
                k = abs(math.cos(1.5 * (a - ph))) ** 0.7
                w = 1.0 if i in (4, 5) else 0.35
                return 1.0 + 0.05 * k * w, 0.20 * k * w
            return 1.0, 0.0
        v, f = lathe(prof, 72, tips); add(v, f, "petal")
    for k in range(6):
        a = k * math.pi / 3
        p = np.array([[0, 0, 0.08], [0.05 * math.cos(a), 0.05 * math.sin(a), 0.30], [0.07 * math.cos(a), 0.07 * math.sin(a), 0.36]])
        v, f = tube(p, 0.012, 6); add(v, f, "stem")
        add(*ell(p[-1], (0.022, 0.022, 0.04), 2), "gold")
    path = smooth_path([[0, 0, 0.02], [0.04, 0, -0.45], [0.10, 0, -1.05]], 20)
    v, f = tube(path, 0.035, 10); add(v, f, "stem")
    for s, (L, h) in ((-1, (0.75, -0.95)), (1, (0.62, -0.85))):
        vv, ff, _ = feather(L, 0.13, 0.02, 18, 10)
        vv[:, 0] *= 1.0
        add(orient(vv, (s * 0.45, -0.15, 1.0), (0.09, 0, h)), ff, "leaf")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("tulip", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 8. a little heap of jelly beans
def build_jelly(coll):
    parts = []
    spots = [(-0.30, 0.0, 0.10), (0.0, -0.05, 0.10), (0.30, 0.02, 0.11), (-0.16, 0.20, 0.12), (0.16, 0.22, 0.12),
             (-0.15, -0.10, 0.30), (0.14, -0.08, 0.31), (0.0, 0.10, 0.48), (-0.42, -0.12, 0.08), (0.43, -0.12, 0.09)]
    for k, c in enumerate(spots):
        t = np.linspace(0, 1, 18)
        L, r = 0.34, 0.11
        path = np.stack([(t - 0.5) * L, 0.06 * np.sin(np.pi * t) * 0 , -0.07 * np.sin(np.pi * t)], 1)
        rad = r * np.sin(np.pi * (0.04 + 0.92 * t)) ** 0.42 + 0.002
        v, f = tube(path, rad, 14)
        v = v @ rotm(rng.normal(0, 1, 3), rng.uniform(0, 2 * math.pi)).T + np.asarray(c, float)
        seed = (k + 0.5) / len(spots)
        parts.append((v, f, "jelly", np.stack([np.full(len(v), seed), np.zeros(len(v)), np.zeros(len(v))], 1)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("jelly", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 9. swirl lollipop with a bow
def build_lollipop(coll):
    parts = []
    Rd = 0.56
    v, f = lathe([(0.0, -0.09), (0.45, -0.09), (0.53, -0.065), (0.56, 0.0), (0.53, 0.065), (0.45, 0.09), (0.0, 0.09)], 72)
    v = facing(v)
    a = np.stack([v[:, 0] / Rd, v[:, 2] / Rd, np.ones(len(v))], 1)
    parts.append((v + np.array([0, 0, 0.56]), f, "candy", a))
    th = np.linspace(0.3, 2 * math.pi * 2.6, 140)
    rr = 0.03 + 0.46 * th / th[-1]
    sp = np.stack([rr * np.cos(th), np.full_like(th, -0.092), rr * np.sin(th)], 1)
    v, f = tube(sp, 0.02, 8)
    a = np.stack([v[:, 0] / Rd, v[:, 2] / Rd, np.full(len(v), 2.0)], 1)
    parts.append((v + np.array([0, 0, 0.56]), f, "candy", a))
    v, f = tube(np.array([[0, 0, 0.05], [0, 0, -0.45], [0, 0, -0.95]]), 0.035, 12); parts.append((v, f, "stick", zeros(v)))
    for p in bow_parts((0, -0.03, 0.0), 0.9, "bow"): parts.append((p[0], p[1], p[2], zeros(p[0])))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("lollipop", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. spring butterfly (flap morph)
def build_butterfly(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    up = [(0.03, 0.06), (0.30, 0.42), (0.62, 0.62), (0.84, 0.52), (0.78, 0.22), (0.55, 0.04), (0.20, -0.02)]
    lo = [(0.03, -0.02), (0.30, -0.06), (0.56, -0.24), (0.52, -0.54), (0.30, -0.66), (0.12, -0.45), (0.03, -0.20)]
    for s in (-1, 1):
        Rf = rotm((0, 0, 1), s * 1.15)
        for poly, c in ((up, (0.42, 0.30)), (lo, (0.28, -0.30))):
            B = chaikin(np.array([(s * x, z) for x, z in poly]), 3, True)
            v, f = puff(B, (s * c[0], c[1]), 0.018, 6, 0.0)
            add(v, f, "wing", v @ Rf.T - v)
    p = np.array([[0, 0, -0.42], [0, -0.01, 0.0], [0, 0, 0.30]])
    v, f = tube(bez(p, 16), 0.045 * np.sin(np.pi * np.linspace(0.08, 0.92, 16)) ** 0.5 + 0.015, 10); add(v, f, "body")
    add(*ell((0, -0.01, 0.36), (0.065, 0.06, 0.065), 3), "body")
    for s in (-1, 1):
        add(*ell((s * 0.03, -0.055, 0.38), (0.018, 0.01, 0.02), 2), "white")
        pa = np.array([[s * 0.02, 0, 0.40], [s * 0.10, -0.02, 0.58], [s * 0.20, -0.01, 0.68]])
        v, f = tube(bez(pa, 10), 0.008, 5); add(v, f, "body")
        add(*ell(pa[-1], (0.028, 0.028, 0.028), 2), "gold")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("butterfly", V_, F_, M_, coll, aux=A_)]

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
    builders = [("bunny", build_bunny, "vector"), ("basket", build_basket, "raw"), ("egg", build_egg, "raw"),
                ("chocbunny", build_chocbunny, "none"), ("chick", build_chick, "none"), ("carrot", build_carrot, "none"),
                ("tulip", build_tulip, "none"), ("jelly", build_jelly, "raw"), ("lollipop", build_lollipop, "raw"),
                ("butterfly", build_butterfly, "vector")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    extra = {"bun_wave": offset_copy(made["bunny"][0], "bun_wave", lambda me, co: morph(me, co, 1.0)),
             "fly_flap": offset_copy(made["butterfly"][0], "fly_flap", lambda me, co: morph(me, co, 0.6))}
    order = [made["bunny"][0], extra["bun_wave"], made["basket"][0], made["egg"][0], made["chocbunny"][0], made["chick"][0],
             made["carrot"][0], made["tulip"][0], made["jelly"][0], made["lollipop"][0], made["butterfly"][0], extra["fly_flap"]]
    sp = 2.7
    for i, ob in enumerate(order):
        zs = np.array([v.co.z for v in ob.data.vertices])
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, -(zs.max() + zs.min()) / 2)
        if ob.name.startswith("bun"): ob.rotation_euler = (0, 0, math.radians(-12))
        if ob.name in ("basket", "jelly"): ob.rotation_euler = (math.radians(18), 0, math.radians(-10))
        if ob.name in ("chocbunny", "chick"): ob.rotation_euler = (0, 0, math.radians(-15))
    sc = setup_render(3900, 560, int(os.environ.get("EASTER_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.03, 0.015, 0.05, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.95, 0.9), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (1.0, 0.4, 0.8), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 6000, (0.4, 0.9, 1.0), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.9, 0.85, 1.0), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "easter_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["egg"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (0.0, 0, 0.0); hero.rotation_euler = (0, math.radians(-12), 0)
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 1.55; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
