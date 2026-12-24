"""Builds the Día de los Muertos ("Noche de Ofrenda") models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy metaballs + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/muertos_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px sugar skull for the app icon (--icon)

aux per kind:
  candle    = "raw": the flame carries (w 0 base .. 1 tip, 0, 0) for its flicker
  butterfly = "vector": wing flap (A -1..1)      papel = "vector": flutter (A -1..1)
  hummer    = "vector": wing beat (A -1..1)      others = 0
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
rng = np.random.default_rng(1102)


# global material codes shared with the screensaver's shader
NAMES_ = ["bone", "socket", "dark", "petal", "leaf", "wax", "flame", "wing", "wingdark", "paper", "bread", "wood", "metal",
          "gourd", "feather", "throat", "center", "ember", "teeth", "paint"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "bone":     ((0.97, 0.94, 0.88), 0.0, 0.35, None, 0, dict(coat=0.5)),
    "socket":   ((1.00, 0.35, 0.05), 0.0, 0.30, None, 0, dict(coat=0.6)),
    "dark":     ((0.03, 0.02, 0.03), 0.0, 0.30, None, 0, {}),
    "petal":    ((1.00, 0.45, 0.02), 0.0, 0.55, None, 0, dict(sheen=0.5)),
    "leaf":     ((0.08, 0.40, 0.08), 0.0, 0.55, None, 0, {}),
    "wax":      ((0.95, 0.90, 0.80), 0.0, 0.40, None, 0, dict(transmission=0.2)),
    "flame":    ((1.00, 0.60, 0.15), 0.0, 0.50, (1.0, 0.6, 0.2), 12.0, {}),
    "wing":     ((1.00, 0.45, 0.02), 0.0, 0.50, None, 0, {}),
    "wingdark": ((0.02, 0.02, 0.02), 0.0, 0.50, None, 0, {}),
    "paper":    ((1.00, 0.10, 0.55), 0.0, 0.50, None, 0, {}),
    "bread":    ((0.80, 0.45, 0.15), 0.0, 0.60, None, 0, {}),
    "wood":     ((0.55, 0.30, 0.12), 0.0, 0.30, None, 0, dict(coat=1.0)),
    "metal":    ((0.85, 0.82, 0.75), 1.0, 0.20, None, 0, {}),
    "gourd":    ((0.10, 0.75, 0.70), 0.0, 0.35, None, 0, dict(coat=1.0)),
    "feather":  ((0.10, 0.60, 0.30), 0.6, 0.30, None, 0, {}),
    "throat":   ((0.90, 0.05, 0.35), 0.7, 0.25, None, 0, {}),
    "center":   ((1.00, 0.80, 0.10), 0.0, 0.50, None, 0, {}),
    "ember":    ((1.00, 0.25, 0.05), 0.0, 0.40, (1.0, 0.25, 0.05), 20.0, {}),
    "teeth":    ((0.97, 0.96, 0.92), 0.0, 0.25, None, 0, dict(coat=1.0)),
    "paint":    ((0.90, 0.10, 0.40), 0.0, 0.25, None, 0, dict(coat=1.0)),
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



# ------------------------------------------------------------------ dinosaur helpers
SURF = 0.575          # a Blender metaball element's surface sits at 0.575 x its radius (threshold 0.6)


def sstep(x):
    x = np.clip(x, 0.0, 1.0); return x * x * (3 - 2 * x)


def blob(elems, res=0.03, th=0.6):
    """smooth organic skin: a metaball union of ellipsoids. elems: (centre, surface semi-axes[, rotation matrix])"""
    mb = bpy.data.metaballs.new("blob"); mb.resolution = res; mb.render_resolution = res; mb.threshold = th
    ob = bpy.data.objects.new("blob", mb); bpy.context.scene.collection.objects.link(ob)
    for e in elems:
        c, r = e[0], np.broadcast_to(np.asarray(e[1], float), (3,))
        el = mb.elements.new(type="ELLIPSOID")
        m = float(r.max()); el.radius = m / SURF
        el.size_x, el.size_y, el.size_z = (r / m).tolist()
        el.co = tuple(float(x) for x in c)
        if len(e) > 2 and e[2] is not None: el.rotation = Matrix(np.asarray(e[2]).tolist()).to_quaternion()
        if len(e) > 3 and e[3]: el.use_negative = True; el.stiffness = e[3] if not isinstance(e[3], bool) else 2.0
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    V = np.array([v.co[:] for v in me.vertices]); F = [tuple(p.vertices) for p in me.polygons]
    bpy.data.objects.remove(ob); bpy.data.metaballs.remove(mb); bpy.data.meshes.remove(me)
    return V, F


def chain(pts, radii, k=0.8, step=0.45):
    """balls along a smooth path, radius tapering through radii (k shrinks them: overlapping balls fatten)"""
    pts = np.asarray(pts, float); radii = np.asarray(radii, float)
    P = smooth_path(pts, 200, 2) if len(pts) > 2 else bez(pts, 200)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    rr = np.interp(d / d[-1], np.linspace(0, 1, len(radii)), radii)
    out, s = [], 0.0
    while s <= d[-1] + 1e-6:
        i = min(len(P) - 1, int(np.searchsorted(d, s)))
        out.append((P[i], rr[i] * k))
        s += max(0.012, step * rr[i])
    return out


def face_info(V, F):
    C = np.array([V[list(f)].mean(0) for f in F])
    N = np.array([np.cross(V[f[1]] - V[f[0]], V[f[2]] - V[f[0]]) for f in F])
    if np.sum(np.einsum("ij,ij->i", N, C - V.mean(0))) < 0: N = -N
    N /= np.maximum(np.linalg.norm(N, axis=1), 1e-12)[:, None]
    return C, N


def skin_mats(V, F, nz=-0.32, top=None):
    """skin on top, cream belly underneath (faces whose normal points down)"""
    C, N = face_info(V, F)
    return ["belly" if n[2] < nz else "skin" for n in N]


def rot_off(V, pivot, axis, ang, w=None):
    d = np.asarray(V, float) - np.asarray(pivot, float)
    off = d @ rotm(axis, ang).T - d
    return off if w is None else off * np.asarray(w, float)[:, None]


def leg_swing(V, hips, ang=0.36, reach=0.30):
    """walk cycle aux: legs swing about their hips (Blender y axis); aux.y carries the gait phase flag +-1"""
    A = np.zeros((len(V), 3))
    for pv, flag in hips:
        pv = np.asarray(pv, float)
        near = np.hypot(V[:, 0] - pv[0], V[:, 1] - pv[1]) < reach
        w = sstep((pv[2] - V[:, 2]) / (pv[2] * 0.85)) * near
        off = rot_off(V, pv, (0, 1, 0), ang, w)
        sel = w > 0.02
        A[sel, 0] = off[sel, 0]; A[sel, 2] = off[sel, 2]; A[sel, 1] = flag
    return A


def cone(base, d, L, r, segs=12):
    v, f = lathe([(r, 0.0), (r * 0.55, L * 0.55), (0.0, L)], segs, cap0=True)
    return orient(v, d, base), f



# ------------------------------------------------------------------ 1. sugar skull (calavera), facing you; decorations painted in the shader
PAINT = {"magenta": (0.95, 0.05, 0.45), "red": (0.85, 0.03, 0.08), "orange": (1.0, 0.42, 0.02), "yellow": (1.0, 0.82, 0.05),
         "turq": (0.0, 0.68, 0.75), "blue": (0.08, 0.22, 0.90), "green": (0.12, 0.62, 0.15), "purple": (0.50, 0.10, 0.85),
         "pink": (1.0, 0.45, 0.70), "black": (0.02, 0.02, 0.02), "white": (0.97, 0.96, 0.93)}


def build_skull(coll):
    """a sugar skull in the traditional glazed-ceramic style: a real skull shape (hollow sockets, nasal cavity, big
    teeth) covered in raised painted decoration - a flower filling each eye socket, big layered flowers on the
    forehead and crown, rings and fields of raised dots - stuck onto the surface by ray casting.
    Painted parts carry their RGB colour in raw aux (material 'paint')."""
    from mathutils.bvhtree import BVHTree
    from mathutils import Vector
    parts = []
    Ry = lambda a: rotm((0, 1, 0), a)
    el = [((0, 0.04, 0.22), (0.46, 0.52, 0.48)),
          ((0, -0.30, 0.07), (0.36, 0.17, 0.10)),
          ((0, -0.20, -0.17), (0.28, 0.30, 0.19)),
          ((0, -0.17, -0.42), (0.21, 0.25, 0.10)),
          ((0, -0.33, -0.47), (0.09, 0.07, 0.06))]
    for s_ in (-1, 1):
        el += [((s_ * 0.27, -0.24, -0.11), (0.11, 0.15, 0.08), rotm((0, 0, 1), s_ * 0.5))]
        el += [((s_ * 0.20, -0.10, -0.42), (0.07, 0.20, 0.13), Ry(s_ * 0.5))]
        el += [((s_ * 0.17, -0.45, -0.01), (0.125, 0.17, 0.12), None, 3.0)]
        el += [((s_ * 0.50, -0.08, 0.0), (0.10, 0.22, 0.14), None, 2.0)]
        el += [((s_ * 0.18, -0.36, -0.27), (0.07, 0.10, 0.08), None, 2.0)]
        el += [((s_ * 0.034, -0.47, -0.17), (0.036, 0.10, 0.06), rotm((0, 1, 0), -s_ * 0.45), 3.0)]
    el += [((0, -0.44, -0.345), (0.19, 0.10, 0.04), None, 2.5)]
    V, F = blob(el, 0.03)
    C, N = face_info(V, F)
    sock = np.zeros(len(C), bool)
    for s_ in (-1, 1):
        sock |= ((C[:, 0] - s_ * 0.17) / 0.14) ** 2 + ((C[:, 2] + 0.01) / 0.135) ** 2 < 1.0
    sock &= C[:, 1] > -0.40
    nose = (np.abs(C[:, 0]) < 0.08) & (C[:, 2] < -0.10) & (C[:, 2] > -0.24) & (C[:, 1] > -0.43)
    mouth = (np.abs(C[:, 0]) < 0.19) & (np.abs(C[:, 2] + 0.345) < 0.045) & (C[:, 1] > -0.42)
    parts.append((V, F, ["socket" if a else "dark" if (b or c) else "bone" for a, b, c in zip(sock, nose, mouth)], zeros(V)))
    bvh = BVHTree.FromPolygons([tuple(v) for v in V], [list(f) for f in F])

    def hit(origin, direction):
        loc, nrm, idx, d = bvh.ray_cast(Vector(origin), Vector(direction))
        if loc is None: return None, None
        n = np.array(nrm); dd = np.asarray(direction, float)
        if np.dot(n, dd) > 0: n = -n
        return np.array(loc), n / np.linalg.norm(n)

    def paint(v, f, col): parts.append((v, f, "paint", np.tile(PAINT[col] if isinstance(col, str) else col, (len(v), 1))))

    def frame(n):
        t1 = np.cross(n, [0, 0, 1.0]) if abs(n[2]) < 0.9 else np.cross(n, [1.0, 0, 0]); t1 /= np.linalg.norm(t1)
        return t1, np.cross(n, t1)

    def dot_at(pos, n, r, col, sub=1):
        v, f = ell((0, 0, 0), (r, r, r * 0.55), sub); paint(orient(v, n, pos + n * r * 0.15), f, col)

    def flower(pos, n, R, cols, petals=10, layers=2, rot=0.0):
        """raised flower: petal rings flat on the surface, a domed centre and a ring of tiny dots"""
        for L in range(layers):
            k = petals - 2 * L; rr = R * (1 - 0.32 * L)
            for q in range(k):
                a = rot + (q + 0.5 * L) * 2 * math.pi / k
                v, f = ell((0, 0, 0), (rr * 0.48, rr * 0.22, rr * 0.09), 2 if R >= 0.09 else 1)
                v = v @ rotm((0, 0, 1), a).T + np.array([rr * 0.55 * math.cos(a), rr * 0.55 * math.sin(a), 0.012 + 0.012 * L])
                paint(orient(v, n, pos), f, cols[L % len(cols)])
        v, f = ell((0, 0, 0), (R * 0.26, R * 0.26, R * 0.12), 2); paint(orient(v + [0, 0, 0.03], n, pos), f, cols[-1])
        for q in range(8):
            a = rot + q * 2 * math.pi / 8
            v, f = ell((R * 0.34 * math.cos(a), R * 0.34 * math.sin(a), 0.035), (R * 0.05, R * 0.05, R * 0.04), 1)
            paint(orient(v, n, pos), f, "white" if cols[-1] != "white" else "black")

    def front(x, z, origin_y=-2.0):
        return hit((x, origin_y, z), (0, 1, 0))

    flowers = []
    # eye sockets: a big flower filling each
    for s_ in (-1, 1):
        pos = np.array([s_ * 0.17, -0.37, -0.01])
        flower(pos, np.array([0, -1.0, 0.0]), 0.115, ["red", "magenta", "black"], petals=12, layers=2, rot=0.2 * s_)
        v, f = ell(pos + [0, -0.03, 0], (0.022, 0.022, 0.02), 2); paint(v, f, "yellow")
        for q in range(16):                                      # ring of dots round the rim
            a = q * 2 * math.pi / 16
            pp, nn = front(s_ * 0.17 + 0.165 * math.cos(a), -0.01 + 0.155 * math.sin(a))
            if pp is not None and pp[1] < -0.40: dot_at(pp, nn, 0.021, ["yellow", "turq", "orange", "blue"][q % 4])
        for q in range(16):                                      # a crown of petals round the socket
            a = q * 2 * math.pi / 16 + 0.1
            pp, nn = front(s_ * 0.17 + 0.225 * math.cos(a), -0.01 + 0.21 * math.sin(a))
            if pp is None or pp[1] > -0.30: continue
            v, f = ell((0, 0, 0), (0.048, 0.026, 0.010), 2)
            t1, t2 = frame(nn)
            dirv = np.array([math.cos(a), 0.0, math.sin(a)]); dirv -= nn * np.dot(dirv, nn); dirv /= np.linalg.norm(dirv)
            ang = math.atan2(np.dot(dirv, t2), np.dot(dirv, t1))
            v = v @ rotm((0, 0, 1), ang).T
            paint(orient(v, nn, pp + nn * 0.004), f, ["orange", "magenta"][q % 2])
        flowers.append((s_ * 0.17, -0.01, 0.26))
    # forehead: one big flower, two side flowers, leaves
    for (x, z, R, cols, k) in ((0.0, 0.36, 0.15, ["magenta", "orange", "yellow"], 12), (-0.25, 0.30, 0.09, ["orange", "yellow", "red"], 10),
                               (0.25, 0.30, 0.09, ["blue", "turq", "yellow"], 10)):
        pp, nn = front(x, z)
        flower(pp, nn, R, cols, petals=k, layers=3 if R > 0.1 else 2)
        flowers.append((x, z, R + 0.03))
    for s_ in (-1, 1):
        for (dx, dz, a) in ((0.13, 0.27, -0.5), (0.13, 0.45, 0.6)):
            pp, nn = front(s_ * dx, dz)
            v, f = ell((0, 0, 0), (0.055, 0.022, 0.01), 2)
            v = v @ rotm((0, 0, 1), s_ * a + (0 if s_ > 0 else math.pi)).T
            paint(orient(v, nn, pp + nn * 0.004), f, "green")
    # an arc of dots over the brow, dots down the nose and round the cheekbones
    for q in range(13):
        x = -0.30 + 0.6 * q / 12
        pp, nn = front(x, 0.17 + 0.05 * math.cos(x * 5))
        if pp is not None: dot_at(pp, nn, 0.020, ["turq", "magenta", "yellow"][q % 3])
    for s_ in (-1, 1):
        for q in range(6):
            a = -0.6 - q * 0.32
            pp, nn = front(s_ * (0.17 + 0.25 * math.cos(a)), -0.02 + 0.25 * math.sin(a))
            if pp is not None: dot_at(pp, nn, 0.018 - 0.0015 * q, ["orange", "magenta", "blue"][q % 3])
        for q in range(4):
            pp, nn = front(s_ * (0.07 + 0.02 * q), -0.12 - 0.04 * q)
            if pp is not None: dot_at(pp, nn, 0.011, "blue")
        pp, nn = front(s_ * 0.12, -0.50)
        if pp is not None: flower(pp, nn, 0.05, ["purple", "yellow"], petals=8, layers=1)
    for s_ in (-1, 1):
        pp, nn = front(s_ * 0.29, -0.19)
        if pp is not None: flower(pp, nn, 0.06, ["turq", "yellow", "red"], petals=9, layers=2, rot=0.3)
        flowers.append((s_ * 0.29, -0.19, 0.08))
    for q in range(13):                                          # a heart of dots round the nose
        t = q / 12.0 * 2 * math.pi
        hx = 16 * math.sin(t) ** 3; hz = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pp, nn = front(hx * 0.0062, -0.17 - hz * 0.0062)
        if pp is not None: dot_at(pp, nn, 0.012, "magenta")
    pp, nn = front(0.0, -0.53)
    if pp is not None: flower(pp, nn, 0.045, ["orange", "red"], petals=8, layers=1)
    # crown, sides and back: smaller flowers and a field of polka dots (so it stays decorated as it turns)
    lr = np.random.default_rng(23)
    ctr = np.array([0, 0.04, 0.20])
    gold = math.pi * (3 - math.sqrt(5))
    placed = []
    for q in range(420):
        zz = 1 - 2 * (q + 0.5) / 420; rr = math.sqrt(1 - zz * zz); th = gold * q
        d = np.array([rr * math.cos(th), rr * math.sin(th), zz])
        if d[2] < -0.1: continue
        pp, nn = hit(ctr + d * 2.0, -d)
        if pp is None: continue
        if pp[1] < -0.25 and pp[2] < 0.42: continue
        if any(np.hypot(pp[0] - fx, pp[2] - fz) < fr + 0.04 and pp[1] < -0.1 for fx, fz, fr in flowers): continue
        if any(np.linalg.norm(pp - o) < 0.058 for o in placed): continue
        placed.append(pp)
        if lr.uniform() < 0.20:
            flower(pp, nn, lr.uniform(0.05, 0.08), [["pink", "yellow"], ["turq", "orange"], ["purple", "white"], ["red", "yellow"]][q % 4], petals=8, layers=1, rot=lr.uniform(0, 6))
        else:
            dot_at(pp, nn, lr.uniform(0.018, 0.030), list(PAINT.keys())[q % 9])
    # big white teeth, upper and lower rows
    for k, x in enumerate(np.linspace(-0.16, 0.16, 9)):
        y = -0.43 + 0.45 * x * x
        v, f = rbox((x, y, -0.318), (0.0165, 0.022, 0.032), 5, 3); parts.append((v, f, "teeth", zeros(v)))
        v, f = rbox((x * 0.94, y + 0.012, -0.378), (0.0155, 0.02, 0.028), 5, 3); parts.append((v, f, "teeth", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    print("  skull centre", ((V_.max(0) + V_.min(0)) / 2).round(3), "faces", len(F_))
    return [make_obj("skull", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. marigold (cempasúchil) flower head
def build_marigold(coll):
    parts = []
    V, F = ico(5)
    n = V.copy()
    k = (np.abs(np.sin(n[:, 0] * 23 + 1) * np.sin(n[:, 1] * 21) * np.sin(n[:, 2] * 25 + 2)) ** 0.5)
    V = V * (0.36 + 0.07 * k)[:, None]
    V[:, 2] = np.where(V[:, 2] < -0.15, -0.15 + (V[:, 2] + 0.15) * 0.4, V[:, 2])
    parts.append((V, F, "petal"))
    v, f = lathe([(0.12, -0.17), (0.06, -0.24), (0.035, -0.28), (0.0, -0.28)], 24); parts.append((v, f, "leaf"))
    v, f = tube(smooth_path([[0, 0, -0.27], [0.03, 0, -0.55], [0.0, 0, -0.80]], 12), 0.022, 8); parts.append((v, f, "leaf"))
    for s in (-1, 1):
        L = smooth_path([[0, 0, -0.55], [s * 0.18, 0, -0.50], [s * 0.32, 0, -0.42]], 10)
        B = np.array([(0.0, 0.0), (0.12, 0.05), (0.30, 0.06), (0.32, 0.0), (0.30, -0.04), (0.12, -0.05)])
        v, f = puff(B, (0.16, 0.0), 0.012, 4)
        v = v @ rotm((0, 1, 0), -s * 0.35).T
        if s < 0: v[:, 0] = -v[:, 0]
        v += np.array([0, 0, -0.55]); parts.append((v, f, "leaf"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("marigold", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. candle with a flickering flame (raw aux on the flame: w 0 base .. 1 tip)
def build_candle(coll):
    parts = []
    mod = lambda a, i: (1.0 + (0.10 * max(0.0, math.sin(a * 7)) ** 3 if i >= 5 else 0.0), -0.06 * max(0.0, math.sin(a * 7)) ** 3 if i == 6 else 0.0)
    prof = [(0.0, 0.0), (0.17, 0.0), (0.175, 0.02), (0.175, 0.30), (0.175, 0.50), (0.172, 0.58), (0.16, 0.62), (0.10, 0.60), (0.0, 0.59)]
    v, f = lathe(prof, 64, mod); parts.append((v, f, "wax", zeros(v)))
    v, f = tube(np.array([[0, 0, 0.58], [0.005, 0, 0.66]]), 0.008, 6); parts.append((v, f, "dark", zeros(v)))
    v, f, w = flame((0, 0, 0.64), 0.30, 0.065)
    parts.append((v, f, "flame", w))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("candle", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 4. monarch butterfly, facing you, wings flapping
def build_butterfly(coll):
    parts = []
    fore = [(0.04, 0.05), (0.30, 0.40), (0.58, 0.52), (0.70, 0.40), (0.55, 0.12), (0.15, -0.02)]
    hind = [(0.04, -0.02), (0.40, -0.04), (0.52, -0.28), (0.36, -0.50), (0.12, -0.42), (0.04, -0.15)]
    for s in (-1, 1):
        for B, c in ((fore, (0.36, 0.22)), (hind, (0.27, -0.22))):
            Bc = chaikin(np.array(B), 2)
            for mat, sc, yo in (("wingdark", 1.0, 0.0), ("wing", 0.80, 0.008)):
                Bi = np.asarray(c) + (Bc - np.asarray(c)) * sc
                for yy in (-yo, yo):
                    v, f = puff(Bi, c, 0.006 if mat == "wingdark" else 0.004, 3, yy)
                    if s < 0: v[:, 0] = -v[:, 0]
                    w = sstep((np.abs(v[:, 0]) - 0.03) / 0.35)
                    parts.append((v, f, mat, rot_off(v, (0, 0, 0), (0, 0, 1), s * 0.85, w)))
    v, f = tube(np.array([[0, 0, -0.40], [0, 0, 0.0], [0, 0, 0.18]]), np.array([0.025, 0.04, 0.035]), 10); parts.append((v, f, "dark", zeros(v)))
    v, f = ell((0, 0, 0.22), (0.04, 0.04, 0.04), 2); parts.append((v, f, "dark", zeros(v)))
    for s in (-1, 1):
        v, f = tube(smooth_path([[s * 0.01, 0, 0.24], [s * 0.06, 0, 0.38], [s * 0.12, 0, 0.48]], 10), 0.005, 5); parts.append((v, f, "dark", zeros(v)))
        v, f = ell((s * 0.12, 0, 0.48), (0.015, 0.015, 0.015), 2); parts.append((v, f, "dark", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("butterfly", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. papel picado flag on its string (cut-outs drawn by the shader; flutters by A)
def build_papel(coll):
    nx, nz = 26, 20
    xs = np.linspace(-0.42, 0.42, nx); zs = np.linspace(-0.60, 0.0, nz)
    V = np.array([(x, 0.0, z) for z in zs for x in xs])
    F = [tuple(reversed(f)) for f in grid_faces(nz, nx)]
    hang = (0.0 - V[:, 2]) / 0.6
    A = np.stack([np.zeros(len(V)), 0.07 * np.sin(V[:, 0] * 7 + 1) * hang + 0.05 * hang ** 2, np.zeros(len(V))], 1)
    parts = [(V, F, "paper", A)]
    v, f = tube(np.array([[-0.48, 0, 0.012], [0.48, 0, 0.012]]), 0.008, 6); parts.append((v, f, "dark", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("papel", V_, F_, M_, coll, aux=A_, recalc=False)]


# ------------------------------------------------------------------ 6. pan de muerto (bread with crossed bones and a sugar dusting)
def build_bread(coll):
    parts = []
    prof = [(0.0, 0.0), (0.44, 0.0), (0.47, 0.04), (0.45, 0.12), (0.36, 0.22), (0.20, 0.28), (0.0, 0.30)]
    v, f = lathe(prof, 72); parts.append((v, f, "bread"))
    def surf(r):
        return np.interp(r, [0, 0.20, 0.36, 0.45, 0.47], [0.30, 0.28, 0.22, 0.12, 0.04])
    for k in range(4):
        a = k * math.pi / 2 + 0.4
        rr = np.linspace(0.06, 0.44, 30)
        path = np.stack([rr * math.cos(a), rr * math.sin(a), surf(rr) + 0.01], 1)
        rad = 0.034 * (1 + 0.35 * np.abs(np.sin(rr * 40)))
        v, f = tube(path, rad, 10); parts.append((v, f, "bread"))
    v, f = ell((0, 0, 0.33), (0.07, 0.07, 0.06), 3); parts.append((v, f, "bread"))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((1, 0, 0), 0.5).T
    return [make_obj("bread", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. guitar (neck along +x), facing you
def build_guitar(coll):
    parts = []
    t = np.linspace(0, 2 * np.pi, 90, endpoint=False)
    def body_r(a):
        lower = 0.36; upper = 0.27
        return 0.5 * (lower + upper) + 0.5 * (lower - upper) * np.cos(a)
    xs, zs = [], []
    for a in t:
        x = -0.30 + 0.62 * math.cos(a) * 0.62
        z = 0.31 * math.sin(a) * (1.0 - 0.28 * math.exp(-((math.cos(a) - 0.15) / 0.30) ** 2)) * (1.12 - 0.20 * (math.cos(a) + 1) / 2)
        xs.append(x); zs.append(z)
    B = np.stack([xs, zs], 1)
    v, f = puff(B, (-0.30, 0.0), 0.05, 6); v[:, 1] *= 1.0; parts.append((v, f, "wood"))
    v, f = disc(0.075, 0.004, 40, 0.0); v = facing(v) + np.array([-0.12, -0.052, 0.0]); parts.append((v, f, "dark"))
    v, f = torus(0.09, 0.01, 0.004, 48, 6); v = facing(v) + np.array([-0.12, -0.052, 0.0]); parts.append((v, f, "gourd"))
    v, f = box(-0.62, -0.52, -0.062, -0.045, -0.09, 0.09); parts.append((v, f, "dark"))
    v, f = box(0.0, 0.72, -0.035, 0.035, -0.045, 0.045); parts.append((v, f, "wood"))
    v, f = box(0.0, 0.72, -0.05, -0.034, -0.042, 0.042); parts.append((v, f, "dark"))
    v, f = box(0.72, 0.92, -0.03, 0.03, -0.06, 0.06); v = v - [0.72, 0, 0]; v = v @ rotm((0, 1, 0), 0.25).T + [0.72, 0, 0]; parts.append((v, f, "wood"))
    for k in range(3):
        for s in (-1, 1):
            v, f = tube(np.array([[0.77 + 0.05 * k, 0, s * 0.06], [0.77 + 0.05 * k, 0, s * 0.10]]), 0.01, 6)
            v = v - [0.72, 0, 0]; v = v @ rotm((0, 1, 0), 0.25).T + [0.72, 0, 0]; parts.append((v, f, "metal"))
    for k in range(6):
        z = (k - 2.5) * 0.013
        v, f = tube(np.array([[-0.57, -0.06, z], [0.74, -0.056, z]]), 0.0025, 4); parts.append((v, f, "metal"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("guitar", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 8. painted maraca
def build_maraca(coll):
    parts = []
    v, f = lathe([(0.0, 0.0), (0.12, 0.02), (0.22, 0.12), (0.25, 0.26), (0.22, 0.40), (0.12, 0.49), (0.0, 0.51)], 48); parts.append((v, f, "gourd"))
    v, f = lathe([(0.0, -0.45), (0.04, -0.45), (0.045, -0.40), (0.032, -0.30), (0.036, 0.02), (0.0, 0.03)], 24); parts.append((v, f, "wood"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("maraca", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 9. hummingbird (colibrí), head along +x, wings blurring
def build_hummer(coll):
    parts = []
    el = [((0.0, 0, 0.0), (0.20, 0.10, 0.11)), ((0.20, 0, 0.06), (0.09, 0.08, 0.08))]
    el += chain([(-0.15, 0, -0.02), (-0.30, 0, -0.06)], [0.06, 0.03])
    V, F = blob(el, 0.012)
    C, N = face_info(V, F)
    throat = (C[:, 0] > 0.12) & (C[:, 2] < 0.04) & (C[:, 0] < 0.30)
    parts.append((V, F, ["throat" if t else "feather" for t in throat], zeros(V)))
    v, f = tube(np.array([[0.27, 0, 0.06], [0.45, 0, 0.045], [0.60, 0, 0.03]]), np.array([0.014, 0.008, 0.003]), 8); parts.append((v, f, "dark", zeros(v)))
    for s in (-1, 1):
        v, f = ell((0.24, s * 0.06, 0.09), (0.018, 0.012, 0.018), 2); parts.append((v, f, "dark", zeros(v)))
        B = chaikin(np.array([(0.0, 0.0), (0.10, 0.05), (0.18, 0.25), (0.12, 0.48), (0.02, 0.40), (-0.06, 0.15)]), 2)
        v, f = puff(B, (0.06, 0.2), 0.006, 3)
        v = v @ rotm((1, 0, 0), s * 0.35).T + np.array([0.0, s * 0.06, 0.06])
        parts.append((v, f, "feather", rot_off(v, (0, s * 0.05, 0.06), (1, 0, 0), s * 0.9, sstep(v[:, 2] / 0.3 - 0.2))))
    B = chaikin(np.array([(-0.28, -0.04), (-0.48, -0.02), (-0.52, -0.10), (-0.46, -0.16), (-0.30, -0.10)]), 2)
    v, f = puff(B, (-0.40, -0.08), 0.008, 3); parts.append((v, f, "feather", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("hummer", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. dahlia, facing you
def build_dahlia(coll):
    parts = []
    rings = [(0.40, 16, 0.15, 0.30), (0.33, 14, 0.13, 0.55), (0.26, 13, 0.11, 0.80), (0.19, 11, 0.09, 1.05), (0.12, 9, 0.07, 1.30), (0.06, 7, 0.05, 1.50)]
    for k, (R, n, L, tilt) in enumerate(rings):
        for j in range(n):
            a = (j + 0.5 * (k % 2)) * 2 * math.pi / n
            v, f = ell((0, 0, 0), (0.032 + 0.15 * L, 0.016, L), 2)
            v[:, 1] += 2.2 * (v[:, 0] / (0.032 + 0.15 * L)) ** 2 * 0.012
            v = v + np.array([0, 0, L * 0.85 + R * 0.45])
            v = v @ rotm((1, 0, 0), tilt).T
            v = v @ rotm((0, 1, 0), a).T
            parts.append((v, f, "petal"))
    v, f = ell((0, -0.02, 0), (0.06, 0.04, 0.06), 3); parts.append((v, f, "center"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("dahlia", V_, F_, M_, coll, aux=A_)]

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
    builders = [("skull", build_skull, "raw"), ("marigold", build_marigold, "none"), ("candle", build_candle, "raw"),
                ("butterfly", build_butterfly, "vector"), ("papel", build_papel, "vector"), ("bread", build_bread, "none"),
                ("guitar", build_guitar, "none"), ("maraca", build_maraca, "none"), ("hummer", build_hummer, "vector"),
                ("dahlia", build_dahlia, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")
    extra = {"butterfly_up": offset_copy(made["butterfly"][0], "butterfly_up", lambda me, co: morph(me, co, 0.8))}
    order = [made["skull"][0], made["marigold"][0], made["candle"][0], made["butterfly"][0], extra["butterfly_up"], made["papel"][0],
             made["bread"][0], made["guitar"][0], made["maraca"][0], made["hummer"][0], made["dahlia"][0]]
    sp = 3.0
    for i, ob in enumerate(order):
        xs = np.array([v.co.x for v in ob.data.vertices]); zs = np.array([v.co.z for v in ob.data.vertices])
        s = 2.2 if ob.name in ("skull", "marigold", "candle", "bread", "maraca", "dahlia", "butterfly", "butterfly_up", "papel", "hummer") else 1.6
        ob.scale = (s, s, s)
        ob.location = ((i - (len(order) - 1) / 2) * sp - (xs.max() + xs.min()) / 2 * s, 0, -(zs.max() + zs.min()) / 2 * s)
    sc = setup_render(4000, 560, int(os.environ.get("MUERTOS_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.02, 0.005, 0.03, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 8000, (1.0, 0.90, 0.75), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 7000, (1.0, 0.45, 0.05), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 7000, (1.0, 0.15, 0.6), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.8, 0.7, 1.0), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "muertos_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["skull"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (0, 0, 0.05); hero.scale = (1, 1, 1); hero.rotation_euler = (0, 0, math.radians(-18))
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 1.15; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
