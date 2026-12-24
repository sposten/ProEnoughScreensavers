"""Builds the Cosmic Voyage models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/scifi_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px rocket for the app icon (--icon)

aux per kind:
  robot   = "vector": wave, the raised forearm swings about the elbow (A runs -1..1)
  rocket  = "raw": flame vertices carry (w 0 at the nozzle .. 1 at the tip, 0, 0)
  planet  = "raw": planet vertices carry their unit position (bands), ring vertices (radius 0..1, angle 0..1, 0)
  saucer  = "raw": rim lights carry (angle 0..1, 1, 0)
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
rng = np.random.default_rng(405)


# global material codes shared with the screensaver's shader
NAMES_ = ["steel", "steel_dark", "chrome", "blue", "glow", "glass", "flame", "planet", "ring", "moon",
          "star", "energy", "panel", "foil", "accent", "rubber", "lights", "halo"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "steel":      ((0.62, 0.66, 0.72), 1.0, 0.30, None, 0, {}),
    "steel_dark": ((0.16, 0.18, 0.22), 1.0, 0.38, None, 0, {}),
    "chrome":     ((0.92, 0.94, 0.98), 1.0, 0.06, None, 0, {}),
    "blue":       ((0.05, 0.28, 1.00), 0.0, 0.25, None, 0, dict(coat=1.0)),
    "glow":       ((0.10, 0.80, 1.00), 0.0, 0.20, (0.10, 0.85, 1.0), 8.0, {}),
    "glass":      ((0.05, 0.12, 0.22), 0.0, 0.03, None, 0, dict(coat=1.0, transmission=0.5)),
    "flame":      ((1.00, 0.55, 0.15), 0.0, 0.50, (1.0, 0.55, 0.2), 12.0, {}),
    "planet":     ((0.45, 0.30, 1.00), 0.0, 0.55, None, 0, {}),
    "ring":       ((0.70, 0.85, 1.00), 0.0, 0.40, (0.3, 0.6, 1.0), 0.6, {}),
    "moon":       ((0.55, 0.58, 0.66), 0.0, 0.85, None, 0, {}),
    "star":       ((1.00, 0.85, 0.30), 0.0, 0.15, (1.0, 0.8, 0.3), 5.0, {}),
    "energy":     ((1.00, 0.15, 0.85), 0.0, 0.20, (1.0, 0.2, 0.9), 10.0, {}),
    "panel":      ((0.03, 0.08, 0.35), 0.3, 0.12, None, 0, dict(coat=1.0)),
    "foil":       ((1.00, 0.72, 0.22), 1.0, 0.22, None, 0, {}),
    "accent":     ((1.00, 0.30, 0.05), 0.0, 0.25, None, 0, dict(coat=1.0)),
    "rubber":     ((0.02, 0.02, 0.03), 0.0, 0.55, None, 0, {}),
    "lights":     ((1.00, 0.90, 0.40), 0.0, 0.20, (1.0, 0.85, 0.3), 10.0, {}),
    "halo":       ((0.40, 0.90, 1.00), 1.0, 0.15, (0.2, 0.7, 1.0), 2.0, {}),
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


# ------------------------------------------------------------------ sci-fi helpers
def rbox(c, half, p=6.0, sub=4):
    """rounded box (superellipsoid |x|^p + |y|^p + |z|^p = 1) centred at c with half extents half"""
    V, F = ico(sub)
    V = np.sign(V) * np.abs(V) ** (2.0 / p)
    return V * np.asarray(half, float) + np.asarray(c, float), F


def along_x(v, origin=(0, 0, 0)):
    """a lathe built along +z, turned to point along +x and moved to origin"""
    return orient(v, (1, 0, 0), origin)


def ring_along_x(R, a, x, c=(0, 0, 0), nu=40, nv=10):
    v, f = torus(R, a, a, nu, nv)
    return along_x(v, (c[0] + x, c[1], c[2])), f


def lens(c, r, d, mat_ring="chrome", mat_glass="glass", depth=0.03):
    """a round porthole / lens facing direction d at c: a chrome ring with a domed glass pane"""
    out = []
    v, f = torus(r, r * 0.22, r * 0.22, 40, 10); out.append((orient(v, d, c), f, mat_ring))
    v, f = ell((0, 0, 0), (r * 0.95, r * 0.95, depth), 3); out.append((orient(v, d, c), f, mat_glass))
    return out


# ------------------------------------------------------------------ 1. retro robot (waving)
def build_robot(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    # legs and boots
    for s in (-1, 1):
        v, f = tube(np.array([[s * 0.19, 0, 0.78], [s * 0.21, -0.02, 0.48], [s * 0.22, 0, 0.20]]), 0.075, 14); add(v, f, "steel")
        add(*ell((s * 0.21, -0.02, 0.48), (0.095, 0.095, 0.095), 3), "chrome")
        for k, z in enumerate((0.62, 0.34)):
            v, f = torus(0.085, 0.018, 0.018, 32, 8); v[:, 0] += s * (0.20 + 0.01 * k); v[:, 2] += z; add(v, f, "steel_dark")
        add(*rbox((s * 0.22, -0.06, 0.09), (0.15, 0.22, 0.09), 5), "blue")
        add(*rbox((s * 0.22, -0.07, 0.015), (0.155, 0.225, 0.02), 6), "rubber")
    add(*rbox((0, 0, 0.82), (0.30, 0.22, 0.10), 5), "steel_dark")
    # torso: candy-blue chest with a control panel of glowing lights and a gauge
    add(*rbox((0, 0, 1.20), (0.42, 0.30, 0.36), 5, 5), "blue")
    add(*rbox((0, -0.29, 1.25), (0.25, 0.035, 0.17), 6), "steel_dark")
    for k, x in enumerate((-0.13, 0.0, 0.13)):
        add(*ell((x, -0.33, 1.33), (0.042, 0.022, 0.042), 3), "glow")
    v, f = box(-0.17, 0.17, -0.335, -0.315, 1.15, 1.19); add(v, f, "glow")
    for p in lens((0.31, -0.25, 1.40), 0.055, (0.45, -1, 0.2)): add(*p)
    for s in (-1, 1):
        v, f = box(s * 0.25 - 0.05, s * 0.25 + 0.05, -0.31, -0.29, 0.92, 0.97); add(v, f, "chrome")
    # neck (accordion) and head with a glowing visor, mouth grille, ear bolts and an antenna
    for k in range(4):
        v, f = torus(0.085 - 0.006 * (k % 2), 0.025, 0.02, 32, 8); v[:, 2] += 1.57 + 0.035 * k; add(v, f, "steel_dark" if k % 2 else "steel")
    add(*rbox((0, 0, 1.86), (0.31, 0.26, 0.22), 5, 5), "steel")
    add(*rbox((0, -0.235, 1.90), (0.25, 0.05, 0.075), 5), "glow")
    for x in np.linspace(-0.12, 0.12, 5):
        v, f = box(x - 0.012, x + 0.012, -0.27, -0.24, 1.72, 1.79); add(v, f, "steel_dark")
    for s in (-1, 1):
        v, f = disc(0.075, 0.025, 32, 0.008); add(orient(v, (s, 0, 0), (s * 0.32, 0, 1.86)), f, "chrome")
        add(*ell((s * 0.355, 0, 1.86), (0.02, 0.035, 0.035), 2), "glow")
    v, f = tube(np.array([[0.16, 0, 2.06], [0.19, 0, 2.20], [0.23, 0, 2.34]]), 0.014, 8); add(v, f, "steel")
    add(*ell((0.235, 0, 2.37), (0.05, 0.05, 0.05), 3), "glow")
    # arms: shoulder balls, the left at rest, the right raised in a wave
    for s in (-1, 1): add(*ell((s * 0.47, 0, 1.45), (0.11, 0.11, 0.11), 3), "chrome")
    rest_arm(parts, np.array([-0.47, 0, 1.45]), np.array([-0.60, -0.05, 1.16]), np.array([-0.58, -0.12, 0.90]),
             np.array([-0.57, -0.13, 0.83]), "steel", "steel_dark", "blue", 0.065, (0.075, 0.06, 0.085))
    wave_arm(parts, np.array([0.47, 0, 1.45]), np.array([0.72, -0.06, 1.52]), np.array([0.78, -0.10, 1.80]),
             np.array([0.79, -0.11, 1.88]), rotm((0, 1, 0), -0.40), "steel", "steel_dark", "blue", 0.065, (0.075, 0.055, 0.09))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("robot", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. finned rocket with an exhaust flame
def build_rocket(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    body = [(0.0, 0.30), (0.22, 0.30), (0.27, 0.36), (0.30, 0.55), (0.31, 0.90), (0.305, 1.20), (0.29, 1.40)]
    v, f = lathe(body, 64); add(v, f, "steel")
    nose = [(0.29, 1.40)] + [(0.29 * (1 - t ** 1.7) ** 0.75 + 0.002, 1.40 + 0.90 * t) for t in np.linspace(0.05, 1.0, 22)] + [(0.0, 2.31)]
    v, f = lathe(nose, 64); add(v, f, "blue")
    for z, R in ((1.40, 0.295), (0.34, 0.27)):
        v, f = torus(R, 0.022, 0.022, 64, 8); v[:, 2] += z; add(v, f, "chrome")
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        fin = [(0.26, 0.30), (0.66, -0.12), (0.70, 0.08), (0.27, 0.92)]
        v, f = prism(fin, -0.03, 0.03)
        add(v @ rotm((0, 0, 1), a).T, f, "accent")
    for z, r in ((1.05, 0.085), (0.72, 0.06)):
        for p in lens((0, -0.305, z), r, (0, -1, 0)): add(*p)
    nozzle = [(0.12, 0.31), (0.14, 0.22), (0.19, 0.08), (0.23, -0.01), (0.21, -0.01), (0.17, 0.08), (0.12, 0.20), (0.0, 0.24)]
    v, f = lathe(nozzle, 48); add(v, f, "steel_dark")
    v, f, w = flame((0, 0, 0), 0.95, 0.17)
    v[:, 2] = -v[:, 2] - 0.0
    add(v, f, "flame", w)
    v, f, w = flame((0, 0, 0), 0.55, 0.10)
    v[:, 2] = -v[:, 2] - 0.0
    add(v, f, "flame", np.stack([w[:, 0], np.ones(len(w)), w[:, 2]], 1))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("rocket", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. ringed planet (bands drawn by the shader)
def build_planet(coll):
    parts = []
    v, f = ell((0, 0, 0), (0.70, 0.70, 0.70), 5)
    parts.append((v, f, "planet", v / 0.70))
    r0, r1 = 0.92, 1.62
    prof = [(r0, -0.008), (r1, -0.008), (r1, 0.008), (r0, 0.008)]
    v, f = lathe(prof, 160, wrap_u=True)
    rad = (np.linalg.norm(v[:, :2], axis=1) - r0) / (r1 - r0)
    ang = np.arctan2(v[:, 1], v[:, 0]) / (2 * np.pi) + 0.5
    parts.append((v, f, "ring", np.stack([rad, ang, np.zeros(len(v))], 1)))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ (rotm((0, 1, 0), 0.30) @ rotm((1, 0, 0), 0.38)).T
    return [make_obj("planet", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 4. cratered moon
def build_moon(coll):
    V, F = ico(6)
    lrng = np.random.default_rng(11)
    h = np.zeros(len(V))
    for k in range(34):
        c = lrng.normal(0, 1, 3); c /= np.linalg.norm(c)
        r = lrng.uniform(0.10, 0.42) if k < 8 else lrng.uniform(0.04, 0.14)
        a = np.arccos(np.clip(V @ c, -1, 1))
        x = a / r
        h += np.where(x < 1, -0.10 * r * (1 - x * x), 0) + 0.045 * r * np.exp(-((x - 1.0) / 0.22) ** 2)
    h += 0.008 * np.sin(V[:, 0] * 13 + 1) * np.sin(V[:, 1] * 11) * np.sin(V[:, 2] * 15 + 2)
    V = V * (0.75 * (1 + h))[:, None]
    return [make_obj("moon", V, F, "moon", coll)]


# ------------------------------------------------------------------ 5. faceted star
def build_star(coll):
    v, f = star_solid(0.95, 0.40, 0.30, 0.07)
    return [make_obj("star", v, f, "star", coll, smooth=False)]


# ------------------------------------------------------------------ 6. retro ray gun (points along +x)
def build_raygun(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    O = np.array([-0.05, 0, 0.12])
    prof = [(0.0, -0.58), (0.10, -0.57), (0.19, -0.48), (0.24, -0.30), (0.245, -0.12), (0.20, 0.08), (0.12, 0.28), (0.085, 0.45), (0.085, 0.70), (0.0, 0.71)]
    v, f = lathe(prof, 56); add(along_x(v, O), f, "blue")
    for z in (0.36, 0.47, 0.58):
        v, f = torus(0.115, 0.032, 0.032, 40, 10); v[:, 2] += z; add(along_x(v, O), f, "chrome")
    dish = [(0.05, 0.70), (0.14, 0.80), (0.22, 0.92), (0.235, 0.94), (0.20, 0.93), (0.12, 0.83), (0.0, 0.79)]
    v, f = lathe(dish, 48); add(along_x(v, O), f, "chrome")
    add(*ell(O + np.array([0.86, 0, 0]), (0.07, 0.07, 0.07), 3), "energy")
    v, f = torus(0.20, 0.022, 0.022, 48, 8); v[:, 2] += -0.20; add(along_x(v, O), f, "accent")
    # glass energy chamber on top with a glowing plasma core
    tp = np.array([[-0.38, 0, 0.42], [0.12, 0, 0.42]])
    v, f = tube(tp, 0.075, 20); add(v, f, "glass")
    v, f = tube(tp, 0.034, 12); add(v, f, "energy")
    for x in (-0.40, 0.14):
        v, f = disc(0.09, 0.025, 32, 0.0); add(orient(v, (1, 0, 0), (x, 0, 0.42)), f, "chrome")
        v, f = tube(np.array([[x, 0, 0.34], [x, 0, 0.27]]), 0.025, 10); add(v, f, "steel")
    # grip, trigger, tail fins
    v, f = prism([(-0.40, 0.02), (-0.20, 0.02), (-0.30, -0.58), (-0.52, -0.54)], -0.075, 0.075); add(v, f, "steel_dark")
    for z in np.linspace(-0.12, -0.48, 5):
        v, f = box(-0.43 + 0.1 * (z + 0.1), -0.25 + 0.06 * (z + 0.1), -0.082, 0.082, z - 0.012, z + 0.012); add(v, f, "rubber")
    v, f = tube(bez(np.array([[-0.16, 0, -0.02], [-0.10, 0, -0.14], [-0.16, 0, -0.22]]), 10), 0.018, 8); add(v, f, "chrome")
    v, f = tube(np.array([[-0.18, 0, -0.01], [-0.02, 0, -0.06], [-0.05, 0, -0.27], [-0.22, 0, -0.30]]), 0.012, 8, cap=False); add(v, f, "steel")
    for s in (-1, 1):
        fin = [(-0.62, 0.10), (-0.40, 0.18), (-0.38, 0.42), (-0.58, 0.40)]
        v, f = prism(fin, -0.02, 0.02)
        v = v @ rotm((1, 0, 0), s * 0.9).T + np.array([0, 0, 0.02]); add(v, f, "accent")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("raygun", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. flying saucer with chasing rim lights
def build_saucer(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    hull = [(0.0, -0.20), (0.30, -0.19), (0.62, -0.13), (0.88, -0.05), (1.0, 0.0), (0.90, 0.055), (0.62, 0.10), (0.42, 0.14), (0.36, 0.15), (0.0, 0.15)]
    v, f = lathe(hull, 96); add(v, f, "steel")
    dome = [(0.37 * math.cos(t), 0.15 + 0.32 * math.sin(t)) for t in np.linspace(0, math.pi / 2, 14)]
    dome[-1] = (0.0, dome[-1][1])
    v, f = lathe(dome, 64); add(v, f, "glass")
    v, f = torus(0.375, 0.03, 0.03, 64, 8); v[:, 2] += 0.15; add(v, f, "chrome")
    v, f = torus(0.97, 0.018, 0.018, 96, 8); add(v, f, "chrome")
    v, f = lathe([(0.0, -0.24), (0.20, -0.235), (0.27, -0.20), (0.0, -0.20)], 48); add(v, f, "glow")
    for k in range(3):
        a = k * 2 * math.pi / 3 + 0.5
        add(*ell((0.52 * math.cos(a), 0.52 * math.sin(a), -0.17), (0.08, 0.08, 0.05), 2), "steel_dark")
    n = 18
    for j in range(n):
        a = j * 2 * math.pi / n
        v, f = ell((0.90 * math.cos(a), 0.90 * math.sin(a), 0.035), (0.042, 0.042, 0.03), 2)
        add(v, f, "lights", np.tile([j / n, 1.0, 0.0], (len(v), 1)))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((1, 0, 0), 0.30).T
    return [make_obj("saucer", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 8. satellite with solar wings and a dish
def build_satellite(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    add(*rbox((0, 0, 0), (0.26, 0.26, 0.32), 8, 4), "foil")
    for z in (0.32, -0.32):
        v, f = box(-0.24, 0.24, -0.24, 0.24, z - 0.02, z + 0.02); add(v, f, "steel")
    for s in (-1, 1):
        v, f = tube(np.array([[s * 0.26, 0, 0], [s * 0.46, 0, 0]]), 0.025, 10); add(v, f, "steel")
        add(*ell((s * 0.47, 0, 0), (0.04, 0.04, 0.04), 2), "chrome")
        for seg in range(2):
            x0 = s * (0.50 + seg * 0.56); x1 = s * (1.02 + seg * 0.56)
            v, f = box(min(x0, x1), max(x0, x1), -0.012, 0.012, -0.30, 0.30); add(v, f, "panel")
            v, f = box(min(x0, x1) - 0.01, max(x0, x1) + 0.01, -0.016, 0.016, 0.30, 0.32); add(v, f, "steel")
            v, f = box(min(x0, x1) - 0.01, max(x0, x1) + 0.01, -0.016, 0.016, -0.32, -0.30); add(v, f, "steel")
    dish = [(0.0, 0.0)] + [(0.40 * t, 0.16 * t * t) for t in np.linspace(0.1, 1.0, 12)]
    dish += [(0.40 * t, 0.16 * t * t - 0.018) for t in np.linspace(1.0, 0.1, 12)] + [(0.0, -0.018)]
    v, f = lathe(dish, 48)
    d = np.array([0, -1, 0.55]); O = np.array([0, -0.30, 0.40])
    add(orient(v, d, O), f, "chrome")
    v, f = tube(np.array([O, O + d / np.linalg.norm(d) * 0.30]), 0.015, 8); add(v, f, "steel")
    add(*ell(O + d / np.linalg.norm(d) * 0.31, (0.035, 0.035, 0.035), 2), "glow")
    v, f = tube(np.array([[0.12, 0, 0.32], [0.15, 0, 0.60], [0.17, 0, 0.82]]), 0.010, 6); add(v, f, "steel")
    add(*ell((0.17, 0, 0.84), (0.03, 0.03, 0.03), 2), "glow")
    v, f = lathe([(0.06, -0.33), (0.08, -0.40), (0.11, -0.48), (0.09, -0.48), (0.0, -0.42)], 32); add(v, f, "steel_dark")
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((0, 0, 1), 0.35).T
    return [make_obj("satellite", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 9. laser rifle (points along +x)
def build_rifle(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    add(*rbox((0, 0, 0), (0.55, 0.09, 0.13), 6), "steel_dark")
    add(*rbox((0.62, 0, 0.03), (0.22, 0.08, 0.085), 6), "blue")
    v, f = tube(np.array([[0.55, 0, 0.03], [1.20, 0, 0.03]]), 0.045, 14); add(v, f, "steel")
    for x in np.linspace(0.90, 1.12, 5):
        v, f = torus(0.065, 0.014, 0.014, 32, 8); add(along_x(v, (x, 0, 0.03)), f, "chrome")
    v, f = lathe([(0.04, 0.0), (0.075, 0.02), (0.08, 0.10), (0.05, 0.12), (0.0, 0.11)], 32); add(along_x(v, (1.18, 0, 0.03)), f, "chrome")
    add(*ell((1.31, 0, 0.03), (0.04, 0.04, 0.04), 2), "energy")
    for s in (-1, 1):
        v, f = box(-0.42, 0.42, s * 0.092 - 0.008, s * 0.092 + 0.008, -0.03, 0.02); add(v, f, "energy")
        for x in np.linspace(0.46, 0.78, 5):
            v, f = box(x - 0.02, x + 0.02, s * 0.083 - 0.006, s * 0.083 + 0.006, -0.02, 0.08); add(v, f, "steel_dark")
    v, f = prism([(-0.55, 0.10), (-1.05, 0.03), (-1.10, -0.18), (-1.00, -0.23), (-0.55, -0.08)], -0.06, 0.06); add(v, f, "blue")
    v, f = prism([(-1.12, 0.05), (-1.08, 0.05), (-1.03, -0.25), (-1.07, -0.25)], -0.065, 0.065); add(v, f, "rubber")
    v, f = prism([(-0.26, -0.11), (-0.08, -0.11), (-0.14, -0.50), (-0.34, -0.47)], -0.055, 0.055); add(v, f, "steel_dark")
    add(*rbox((0.14, 0, -0.23), (0.075, 0.065, 0.13), 6), "glass")
    add(*rbox((0.14, 0, -0.23), (0.045, 0.04, 0.10), 6), "energy")
    v, f = tube(np.array([[-0.27, 0, 0.25], [0.25, 0, 0.25]]), 0.052, 16); add(v, f, "steel")
    for x, d in ((-0.28, -1), (0.26, 1)):
        for p in lens((x, 0, 0.25), 0.052, (d, 0, 0), "chrome", "glass", 0.02): add(*p)
    for x in (-0.12, 0.10):
        v, f = box(x - 0.03, x + 0.03, -0.03, 0.03, 0.12, 0.21); add(v, f, "steel")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("rifle", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. hovering orb drone with a halo ring
def build_drone(coll):
    parts = []
    def add(v, f, m): parts.append((v, f, m, zeros(v)))
    add(*ell((0, 0, 0), (0.45, 0.45, 0.45), 5), "chrome")
    v, f = torus(0.452, 0.045, 0.03, 96, 10); add(v, f, "steel_dark")
    v, f = torus(0.47, 0.012, 0.012, 96, 6); add(v, f, "glow")
    v, f = torus(0.17, 0.035, 0.035, 48, 10); add(orient(v, (0, -1, 0), (0, -0.405, 0.04)), f, "steel_dark")
    add(*ell((0, -0.40, 0.04), (0.15, 0.06, 0.15), 3), "glow")
    add(*ell((0, -0.445, 0.04), (0.06, 0.02, 0.06), 2), "rubber")
    v, f = torus(0.74, 0.03, 0.03, 128, 8); add(v @ rotm((1, 0, 0), 0.25).T, f, "halo")
    for s in (-1, 1):
        add(*ell((s * 0.48, 0.02, -0.02), (0.08, 0.13, 0.08), 3), "steel_dark")
        add(*ell((s * 0.48, 0.02, -0.11), (0.05, 0.08, 0.03), 2), "glow")
    v, f = tube(np.array([[0, 0, 0.44], [0.02, 0, 0.62]]), 0.012, 6); add(v, f, "steel")
    add(*ell((0.02, 0, 0.64), (0.03, 0.03, 0.03), 2), "energy")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("drone", V_, F_, M_, coll, aux=A_)]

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
    builders = [("robot", build_robot, "vector"), ("rocket", build_rocket, "raw"), ("planet", build_planet, "raw"),
                ("moon", build_moon, "none"), ("star", build_star, "none"), ("raygun", build_raygun, "none"),
                ("saucer", build_saucer, "raw"), ("satellite", build_satellite, "none"), ("rifle", build_rifle, "none"),
                ("drone", build_drone, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    extra = {"robot_wave": offset_copy(made["robot"][0], "robot_wave", lambda me, co: morph(me, co, 1.0))}
    order = [made["robot"][0], extra["robot_wave"], made["rocket"][0], made["planet"][0], made["moon"][0], made["star"][0],
             made["raygun"][0], made["saucer"][0], made["satellite"][0], made["rifle"][0], made["drone"][0]]
    sp = 3.0
    for i, ob in enumerate(order):
        zs = np.array([v.co.z for v in ob.data.vertices])
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, -(zs.max() + zs.min()) / 2)
        if ob.name.startswith("robot"): ob.rotation_euler = (0, 0, math.radians(-15))
        if ob.name == "rocket": ob.rotation_euler = (0, math.radians(20), math.radians(-20))
        if ob.name in ("raygun", "rifle"): ob.rotation_euler = (0, 0, math.radians(-20))
        if ob.name == "rifle": ob.scale = (0.8, 0.8, 0.8)
    sc = setup_render(4000, 560, int(os.environ.get("SCIFI_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.004, 0.012, 0.04, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (0.95, 0.97, 1.0), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 7000, (0.2, 0.6, 1.0), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 7000, (0.3, 1.0, 1.0), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.7, 0.8, 1.0), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "scifi_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["rocket"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        zs = np.array([v.co.z for v in hero.data.vertices])
        hero.location = (0.0, 0, -(zs.max() + zs.min()) / 2); hero.rotation_euler = (0, math.radians(35), 0)
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 3.3; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
