"""Builds the Aurora Nights models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy metaballs + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/aurora_models.blend the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px howling wolf for the app icon (--icon)

aux per kind ("vector" = an offset in saver axes):
  bear/fox/reindeer/wolf = "vector": legs carry their swing offset in x/y and the gait phase flag +-1 in z;
                           every other vertex carries a morph offset driven by A (head sway, tail swish, nod, howl)
  owl   = "vector": wing flap (A -1..1)      orca = "vector": tail fluke beat (A -1..1)
  pine  = "vector": sway (A -1..1)           others = 0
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
rng = np.random.default_rng(2026)


# global material codes shared with the screensaver's shader
NAMES_ = ["fur", "pale", "antler", "eye", "dark", "feather", "orca", "orcawhite", "ice", "snow", "warm", "needles", "bark"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "fur":       ((0.42, 0.44, 0.50), 0.0, 0.70, None, 0, dict(sheen=0.8)),
    "pale":      ((0.97, 0.96, 0.93), 0.0, 0.70, None, 0, dict(sheen=0.8)),
    "antler":    ((0.60, 0.45, 0.30), 0.0, 0.45, None, 0, {}),
    "eye":       ((0.95, 0.75, 0.15), 0.0, 0.10, (1.0, 0.7, 0.1), 1.5, dict(coat=1.0)),
    "dark":      ((0.02, 0.02, 0.025), 0.0, 0.25, None, 0, dict(coat=0.8)),
    "feather":   ((0.95, 0.95, 0.97), 0.0, 0.65, None, 0, dict(sheen=0.6)),
    "orca":      ((0.02, 0.025, 0.035), 0.0, 0.25, None, 0, dict(coat=1.0)),
    "orcawhite": ((0.95, 0.96, 0.98), 0.0, 0.25, None, 0, dict(coat=1.0)),
    "ice":       ((0.70, 0.90, 1.00), 0.0, 0.03, (0.4, 0.8, 1.0), 0.8, dict(coat=1.0, transmission=0.6, ior=1.31)),
    "snow":      ((0.92, 0.95, 1.00), 0.0, 0.60, None, 0, dict(sheen=0.3)),
    "warm":      ((1.00, 0.60, 0.20), 0.0, 0.40, (1.0, 0.55, 0.18), 10.0, {}),
    "needles":   ((0.03, 0.20, 0.10), 0.0, 0.70, None, 0, {}),
    "bark":      ((0.25, 0.16, 0.10), 0.0, 0.85, None, 0, {}),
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


def eye(parts, c, r, side, add_aux=None):
    """amber eyeball with a black slit pupil, looking out sideways (side = -1 near the viewer)"""
    v, f = ell(c, (r, r * 0.8, r)); parts.append((v, f, "eye", zeros(v) if add_aux is None else add_aux(v)))
    p = np.asarray(c, float) + np.array([r * 0.25, side * r * 0.72, 0.0])
    v, f = ell(p, (r * 0.28, r * 0.25, r * 0.62)); parts.append((v, f, "claw", zeros(v) if add_aux is None else add_aux(v)))



def eye(parts, c, r, side, add_aux=None, look=None):
    """glossy eye with a dark pupil looking out sideways (side = -1 near the viewer), or along look"""
    v, f = ell(c, (r, r * 0.8, r)); parts.append((v, f, "eye", zeros(v) if add_aux is None else add_aux(v)))
    d = np.array([0.25, side * 0.72, 0.0]) if look is None else np.asarray(look, float)
    p = np.asarray(c, float) + d * r
    v, f = ell(p, (r * 0.5, r * 0.5, r * 0.5)); parts.append((v, f, "dark", zeros(v) if add_aux is None else add_aux(v)))


def quad_legs(el, xs, ys, top, r, hoof=None):
    hips = []
    for x, front in xs:
        for s in (-1, 1):
            el += chain([(x, s * ys, top), (x + 0.02, s * ys, top * 0.5), (x, s * ys, 0.08)], [r, r * 0.85, r * 0.8])
            el += [((x + 0.04, s * ys, 0.04), (r * 1.1, r * 0.9, r * 0.45))]
            hips.append(((x, s * ys, top), float(s * front)))
    return hips


# ------------------------------------------------------------------ 1. polar bear (head sway)
def build_bear(coll):
    parts = []
    el = [((0.0, 0, 0.78), (0.75, 0.42, 0.45)), ((0.42, 0, 0.84), (0.42, 0.40, 0.46)), ((-0.42, 0, 0.78), (0.42, 0.40, 0.42)),
          ((1.15, 0, 0.86), (0.26, 0.21, 0.21)), ((1.38, 0, 0.80), (0.15, 0.115, 0.10)), ((-0.78, 0, 0.88), (0.08, 0.08, 0.08))]
    el += chain([(0.70, 0, 0.88), (0.98, 0, 0.88)], [0.28, 0.23])
    for s in (-1, 1): el += [((1.06, s * 0.15, 1.05), (0.065, 0.04, 0.06))]
    hips = quad_legs(el, ((0.45, 1), (-0.45, -1)), 0.27, 0.62, 0.17)
    V, F = blob(el, 0.032)
    sway = lambda v, w=None: rot_off(v, (0.75, 0, 0.88), (0, 1, 0), 0.14, sstep((v[:, 0] - 0.7) / 0.3) if w is None else w)
    A = leg_swing(V, hips, 0.30, 0.30)
    m = np.abs(A[:, 1]) < 0.5; A[m] = sway(V)[m]
    C, N = face_info(V, F)
    parts.append((V, F, ["pale" if n[2] < -0.35 else "fur" for n in N], A))
    one = lambda v: sway(v, np.ones(len(v)))
    for s in (-1, 1):
        eye(parts, (1.28, s * 0.14, 0.93), 0.030, s, one)
    v, f = ell((1.52, 0, 0.83), (0.045, 0.06, 0.04)); parts.append((v, f, "dark", one(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("bear", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. arctic fox (bushy tail swish)
def build_fox(coll):
    parts = []
    el = [((0.0, 0, 0.55), (0.50, 0.22, 0.22)), ((0.35, 0, 0.58), (0.26, 0.20, 0.25)), ((0.72, 0, 0.84), (0.16, 0.135, 0.135))]
    el += chain([(0.50, 0, 0.66), (0.64, 0, 0.80)], [0.14, 0.11])
    el += chain([(0.84, 0, 0.80), (1.02, 0, 0.77)], [0.075, 0.03])
    tail = chain([(-0.45, 0, 0.58), (-0.72, 0, 0.53), (-0.98, 0, 0.62), (-1.15, 0, 0.75)], [0.08, 0.17, 0.16, 0.06])
    el += tail
    hips = quad_legs(el, ((0.36, 1), (-0.36, -1)), 0.12, 0.45, 0.06)
    V, F = blob(el, 0.02)
    swish = lambda v: rot_off(v, (-0.45, 0, 0.58), (0, 1, 0), 0.30, sstep((-0.45 - v[:, 0]) / 0.5))
    A = leg_swing(V, hips, 0.38, 0.12)
    m = np.abs(A[:, 1]) < 0.5; A[m] = swish(V)[m]
    C, N = face_info(V, F)
    pale = [(n[2] < -0.3) or (c[0] < -1.02) or (c[0] > 0.80 and n[2] < 0.1) for c, n in zip(C, N)]
    parts.append((V, F, ["pale" if p else "fur" for p in pale], A))
    for s in (-1, 1):
        v, f = cone((0.68, s * 0.08, 0.93), (-0.1, s * 0.25, 1), 0.17, 0.055, 12); parts.append((v, f, "fur", zeros(v)))
        eye(parts, (0.82, s * 0.085, 0.87), 0.024, s)
    v, f = ell((1.03, 0, 0.775), (0.025, 0.025, 0.022)); parts.append((v, f, "dark", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("fox", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. reindeer (antlers, head nod)
def build_reindeer(coll):
    parts = []
    Ry = lambda a: rotm((0, 1, 0), a)
    el = [((0.0, 0, 1.00), (0.60, 0.30, 0.32)), ((0.40, 0, 1.03), (0.32, 0.29, 0.34)), ((-0.40, 0, 1.03), (0.30, 0.28, 0.30)),
          ((0.86, 0, 1.52), (0.20, 0.11, 0.115), Ry(0.45)), ((1.01, 0, 1.43), (0.11, 0.08, 0.08)), ((-0.64, 0, 1.08), (0.07, 0.06, 0.08))]
    el += chain([(0.50, 0, 1.12), (0.62, 0, 1.30), (0.74, 0, 1.46)], [0.18, 0.14, 0.12])
    el += [((0.55, 0, 1.0), (0.18, 0.18, 0.22))]
    hips = quad_legs(el, ((0.42, 1), (-0.42, -1)), 0.17, 0.88, 0.07)
    V, F = blob(el, 0.025)
    nod = lambda v, w=None: rot_off(v, (0.55, 0, 1.20), (0, 1, 0), 0.15, sstep((v[:, 0] - 0.5) / 0.25) * (v[:, 2] > 1.1) if w is None else w)
    A = leg_swing(V, hips, 0.36, 0.14)
    m = np.abs(A[:, 1]) < 0.5; A[m] = nod(V)[m]
    C, N = face_info(V, F)
    pale = [(n[2] < -0.25 and c[0] > 0.35) or c[0] < -0.62 for c, n in zip(C, N)]
    parts.append((V, F, ["pale" if p else "fur" for p in pale], A))
    one = lambda v: nod(v, np.ones(len(v)))
    for s in (-1, 1):
        base = np.array([0.80, s * 0.07, 1.62])
        beam = smooth_path([base, base + [-0.10, s * 0.10, 0.25], base + [-0.05, s * 0.22, 0.55], base + [0.12, s * 0.28, 0.80]], 24)
        v, f = tube(beam, np.linspace(0.035, 0.012, 24), 10); parts.append((v, f, "antler", one(v)))
        for k, (u, d, L) in enumerate(((0.25, (1, 0.1, 0.6), 0.22), (0.55, (0.8, s * 0.3, 0.9), 0.20), (0.75, (-0.6, s * 0.3, 1.0), 0.16))):
            p0 = beam[int(u * 23)]
            path = smooth_path([p0, p0 + np.array(d) * L * 0.5 + [0, 0, 0.03], p0 + np.array(d) * L], 10)
            v, f = tube(path, np.linspace(0.022, 0.008, 10), 8); parts.append((v, f, "antler", one(v)))
        brow = smooth_path([base + [0.02, 0, 0.05], base + [0.15, s * 0.03, 0.05], base + [0.22, s * 0.02, 0.0]], 8)
        v, f = tube(brow, np.linspace(0.02, 0.006, 8), 8); parts.append((v, f, "antler", one(v)))
        eye(parts, (0.91, s * 0.095, 1.55), 0.025, s, one)
        v, f = ell((0.72, s * 0.10, 1.62), (0.06, 0.03, 0.035)); parts.append((v, f, "fur", one(v)))
    v, f = ell((1.10, 0, 1.43), (0.04, 0.045, 0.04)); parts.append((v, f, "dark", one(v)))
    for x in (0.42, -0.42):
        for s in (-1, 1):
            v, f = ell((x + 0.04, s * 0.17, 0.035), (0.08, 0.07, 0.035)); parts.append((v, f, "dark", leg_swing(v, [((x, s * 0.17, 0.88), s * (1 if x > 0 else -1))], 0.36, 0.14)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("reindeer", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 4. grey wolf (howls: head tips back)
def build_wolf(coll):
    parts = []
    el = [((0.0, 0, 0.75), (0.60, 0.28, 0.30)), ((0.42, 0, 0.78), (0.30, 0.27, 0.33)), ((0.90, 0, 1.05), (0.20, 0.16, 0.16))]
    el += chain([(0.60, 0, 0.90), (0.78, 0, 1.02)], [0.20, 0.16])
    el += chain([(1.04, 0, 1.00), (1.26, 0, 0.97)], [0.09, 0.05])
    el += chain([(-0.55, 0, 0.80), (-0.85, 0, 0.62), (-1.02, 0, 0.45)], [0.09, 0.11, 0.06])
    hips = quad_legs(el, ((0.42, 1), (-0.42, -1)), 0.15, 0.60, 0.075)
    V, F = blob(el, 0.025)
    howl = lambda v, w=None: rot_off(v, (0.58, 0, 0.88), (0, 1, 0), -0.75, sstep((v[:, 0] - 0.55) / 0.25) * (v[:, 2] > 0.72) if w is None else w)
    A = leg_swing(V, hips, 0.36, 0.15)
    m = np.abs(A[:, 1]) < 0.5; A[m] = howl(V)[m]
    C, N = face_info(V, F)
    pale = [(n[2] < -0.3) or (c[0] > 1.05 and n[2] < 0.3) for c, n in zip(C, N)]
    parts.append((V, F, ["pale" if p else "fur" for p in pale], A))
    one = lambda v: howl(v, np.ones(len(v)))
    for s in (-1, 1):
        v, f = cone((0.84, s * 0.09, 1.17), (-0.15, s * 0.2, 1), 0.16, 0.06, 12); parts.append((v, f, "fur", one(v)))
        eye(parts, (1.02, s * 0.11, 1.10), 0.026, s, one)
    v, f = ell((1.28, 0, 0.98), (0.035, 0.035, 0.03)); parts.append((v, f, "dark", one(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("wolf", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. snowy owl, facing you, wings flapping
def build_owl(coll):
    parts = []
    el = [((0.0, 0, 0.0), (0.20, 0.17, 0.30)), ((0.0, -0.02, 0.32), (0.19, 0.17, 0.17)), ((0.0, 0.0, -0.18), (0.15, 0.13, 0.16))]
    V, F = blob(el, 0.015)
    parts.append((V, F, "feather", zeros(V)))
    for s in (-1, 1):
        eye(parts, (s * 0.07, -0.145, 0.35), 0.048, -1, look=(0, -0.75, 0))
        B = np.array([(0.10, 0.18), (0.40, 0.20), (0.70, 0.16), (0.95, 0.06), (0.88, -0.02), (0.78, -0.06), (0.66, -0.07),
                      (0.54, -0.10), (0.42, -0.12), (0.30, -0.16), (0.16, -0.14)])
        B = chaikin(B, 2)
        v, f = puff(B, (0.45, 0.02), 0.03, 6)
        if s < 0: v[:, 0] = -v[:, 0]
        w = sstep((np.abs(v[:, 0]) - 0.10) / 0.45)
        parts.append((v, f, "feather", rot_off(v, (s * 0.12, 0, 0.10), (0, 1, 0), -s * 0.65, w)))
        v, f = cone((s * 0.06, -0.02, -0.40), (s * 0.1, -0.5, -1), 0.06, 0.02, 8); parts.append((v, f, "dark", zeros(v)))
    v, f = cone((0.0, -0.165, 0.29), (0, -0.7, -0.6), 0.06, 0.022, 10); parts.append((v, f, "dark", zeros(v)))
    B = np.array([(-0.12, -0.25), (0.12, -0.25), (0.16, -0.48), (0.0, -0.52), (-0.16, -0.48)])
    v, f = puff(chaikin(B, 2), (0.0, -0.38), 0.02, 5); v[:, 1] += 0.06; parts.append((v, f, "feather", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("owl", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 6. orca (tail fluke beats)
def build_orca(coll):
    parts = []
    el = chain([(-0.95, 0, 0.0), (-0.45, 0, 0.03), (0.25, 0, 0.03), (0.78, 0, 0.0)], [0.07, 0.22, 0.28, 0.20])
    el += [((0.88, 0, -0.01), (0.20, 0.18, 0.17))]
    for s in (-1, 1):
        el += [((-1.08, s * 0.17, 0.0), (0.13, 0.20, 0.025), rotm((0, 0, 1), s * 0.5))]
    V, F = blob(el, 0.02)
    fl = lambda v: rot_off(v, (-0.30, 0, 0.02), (0, 1, 0), 0.28, sstep((-0.30 - v[:, 0]) / 0.7))
    C, N = face_info(V, F)
    white = (N[:, 2] < -0.25) & (C[:, 0] > -0.75)
    patch = (((C[:, 0] - 0.62) / 0.15) ** 2 + ((C[:, 2] - 0.08) / 0.06) ** 2 < 1) & (np.abs(C[:, 1]) > 0.10)
    saddle = (((C[:, 0] + 0.12) / 0.18) ** 2 + ((C[:, 2] - 0.22) / 0.07) ** 2 < 1)
    parts.append((V, F, ["orcawhite" if (a or b) else ("pale" if c else "orca") for a, b, c in zip(white, patch, saddle)], fl(V)))
    v, f = prism([(-0.15, 0.20), (0.15, 0.20), (-0.02, 0.72), (-0.08, 0.70)], -0.025, 0.025); parts.append((v, f, "orca", zeros(v)))
    for s in (-1, 1):
        v, f = ell((0.42, s * 0.27, -0.16), (0.18, 0.035, 0.08), 3, rotm((1, 0, 0), s * 0.6) @ rotm((0, 1, 0), 0.5)); parts.append((v, f, "orca", zeros(v)))
        v, f = ell((0.80, s * 0.165, 0.04), (0.02, 0.012, 0.02)); parts.append((v, f, "dark", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("orca", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. snowflake (dendrite crystal facing you)
def build_snowflake(coll):
    parts = []
    hexa = [(0.22 * math.cos(a), 0.22 * math.sin(a)) for a in np.arange(6) * math.pi / 3 + math.pi / 6]
    v, f = prism(hexa, -0.035, 0.035); parts.append((v, f, "ice"))
    def bar(p0, p1, w, t):
        d = np.asarray(p1, float) - p0; L = np.linalg.norm(d); d /= L; n = np.array([-d[1], d[0]])
        poly = [p0 + n * w, p0 + d * L + n * w * 0.4, p0 + d * (L + w), p0 + d * L - n * w * 0.4, p0 - n * w]
        return prism([tuple(p) for p in poly], -t, t)
    for k in range(6):
        a = math.pi / 2 + k * math.pi / 3
        d = np.array([math.cos(a), math.sin(a)])
        v, f = bar(np.zeros(2), d * 0.95, 0.055, 0.03); parts.append((v, f, "ice"))
        for u, L in ((0.38, 0.30), (0.62, 0.24), (0.82, 0.14)):
            for s in (-1, 1):
                b = math.pi / 3 * s
                dd = np.array([d[0] * math.cos(b) - d[1] * math.sin(b), d[0] * math.sin(b) + d[1] * math.cos(b)])
                v, f = bar(d * u, d * u + dd * L, 0.035, 0.022); parts.append((v, f, "ice"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("snowflake", V_, F_, M_, coll, aux=A_, smooth=False)]


# ------------------------------------------------------------------ 8. igloo with a glowing doorway
def build_igloo(coll):
    parts = []
    prof = [(0.80 * math.cos(t), 0.80 * math.sin(t)) for t in np.linspace(0, math.pi / 2, 24)]
    prof[-1] = (0.0, prof[-1][1])
    v, f = lathe(prof, 72); parts.append((v, f, "snow"))
    # entrance tunnel towards the viewer: an arched vault with thickness
    ys = np.linspace(-0.55, -1.05, 10); a = np.linspace(0, math.pi, 20)
    for R, rev in ((0.36, False), (0.27, True)):
        V = np.array([(R * math.cos(t), y, R * math.sin(t)) for y in ys for t in a])
        F = grid_faces(len(ys), len(a))
        if rev: F = [tuple(reversed(x)) for x in F]
        parts.append((V, F, "snow"))
    V = np.array([(r * math.cos(t), -1.05, r * math.sin(t)) for r in (0.27, 0.36) for t in a]); F = grid_faces(2, len(a))
    parts.append((V, F, "snow"))
    V = np.array([(0.27 * math.cos(t), -0.62, 0.27 * math.sin(t)) for t in a] + [(0, -0.62, 0)])
    F = [(len(a), i, i + 1) for i in range(len(a) - 1)]
    parts.append((V, F, "warm"))
    v, f = box(-0.13, 0.13, -0.79, -0.70, 0.36, 0.52); v = v @ rotm((0, 0, 1), 0.7).T; parts.append((v, f, "warm"))
    v, f = lathe([(0.0, -0.04), (0.92, -0.04), (0.96, 0.0), (0.86, 0.03), (0.0, 0.03)], 72); parts.append((v, f, "snow"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("igloo", V_, F_, M_, coll, aux=A_, recalc=False)]


# ------------------------------------------------------------------ 9. snowy spruce (sways)
def build_pine(coll):
    parts = []
    v, f = tube(np.array([[0, 0, 0.0], [0, 0, 0.5]]), 0.08, 12); parts.append((v, f, "bark"))
    tiers = [(0.25, 0.85, 0.68), (0.55, 1.10, 0.56), (0.82, 1.32, 0.44), (1.08, 1.55, 0.32), (1.32, 1.80, 0.20)]
    for k, (z0, z1, r) in enumerate(tiers):
        jag = lambda a, i, k=k: (1 + 0.13 * abs(math.sin(a * 7 + k)) * (i / 7.0), 0.0)
        prof = [(r * (1 - t) + 0.002, z0 + (z1 - z0) * t ** 0.9) for t in np.linspace(0, 1, 8)][::-1]
        prof = prof[::-1]
        v, f = lathe([(r * 0.7, z0 + 0.05)] + prof, 40, lambda a, i, k=k: (1 + 0.14 * abs(math.sin(a * 7 + k)) * (i < 3), 0.0), cap1=True)
        parts.append((v, f, "needles"))
        sp = [(r * 0.85 * (1 - t) + 0.002, z0 + 0.06 + (z1 - z0 - 0.02) * t ** 0.9) for t in np.linspace(0.35, 1, 6)]
        v, f = lathe(sp, 40, lambda a, i, k=k: (1 + 0.10 * math.sin(a * 5 + k * 2), 0.0), cap1=True)
        parts.append((v, f, "snow"))
    v, f = ell((0, 0, 1.82), (0.06, 0.06, 0.06), 2); parts.append((v, f, "snow"))
    V_, F_, M_, A_ = merge(parts)
    A_ = rot_off(V_, (0, 0, 0), (0, 1, 0), 0.10, sstep(V_[:, 2] / 1.8))
    return [make_obj("pine", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. ice crystal cluster
def build_crystal(coll):
    parts = []
    lr = np.random.default_rng(31)
    dirs = [(0, 0, 1), (0.5, -0.2, 0.85), (-0.55, -0.1, 0.8), (0.25, 0.45, 0.75), (-0.2, -0.5, 0.75), (0.75, 0.2, 0.45), (-0.7, 0.35, 0.5)]
    for k, d in enumerate(dirs):
        L = 0.95 if k == 0 else lr.uniform(0.45, 0.75); r = 0.16 if k == 0 else lr.uniform(0.08, 0.12)
        v, f = lathe([(0.0, -0.1), (r, -0.1), (r, L), (0.0, L + r * 1.6)], 6)
        v = v @ rotm((0, 0, 1), lr.uniform(0, 1)).T
        parts.append((orient(v, d, (0, 0, 0)), f, "ice"))
    v, f = ell((0, 0, -0.05), (0.32, 0.30, 0.10), 2); parts.append((v, f, "snow"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("crystal", V_, F_, M_, coll, aux=A_, smooth=False)]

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
    builders = [("bear", build_bear, "vector"), ("fox", build_fox, "vector"), ("reindeer", build_reindeer, "vector"),
                ("wolf", build_wolf, "vector"), ("owl", build_owl, "vector"), ("orca", build_orca, "vector"),
                ("snowflake", build_snowflake, "none"), ("igloo", build_igloo, "none"), ("pine", build_pine, "vector"),
                ("crystal", build_crystal, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    def walkpose(me, co):
        a = np.zeros(len(co) * 3, np.float32); me.attributes["aux"].data.foreach_get("vector", a); a = a.reshape(-1, 3)
        leg = np.abs(a[:, 1]) > 0.5
        out = co.copy(); out[leg, 0] += a[leg, 0] * a[leg, 1]; out[leg, 2] += a[leg, 2] * a[leg, 1]
        out[~leg] += a[~leg]
        return out
    extra = {"wolf_howl": offset_copy(made["wolf"][0], "wolf_howl", walkpose),
             "owl_flap": offset_copy(made["owl"][0], "owl_flap", lambda me, co: morph(me, co, 1.0))}
    order = [made["bear"][0], made["fox"][0], made["reindeer"][0], made["wolf"][0], extra["wolf_howl"], made["owl"][0],
             extra["owl_flap"], made["orca"][0], made["snowflake"][0], made["igloo"][0], made["pine"][0], made["crystal"][0]]
    sp = 3.0
    for i, ob in enumerate(order):
        xs = np.array([v.co.x for v in ob.data.vertices]); zs = np.array([v.co.z for v in ob.data.vertices])
        if ob.name in ("owl", "owl_flap", "snowflake", "crystal"): ob.scale = (1.8, 1.8, 1.8)
        ob.location = ((i - (len(order) - 1) / 2) * sp - (xs.max() + xs.min()) / 2 * ob.scale[0], 0, -(zs.max() + zs.min()) / 2 * ob.scale[2])
    sc = setup_render(4000, 560, int(os.environ.get("AURORA_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.004, 0.015, 0.03, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 8000, (0.85, 0.92, 1.0), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 7000, (0.2, 1.0, 0.5), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 7000, (0.7, 0.3, 1.0), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.7, 0.8, 1.0), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "aurora_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = extra["wolf_howl"]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (-0.30, 0, -1.05); hero.rotation_euler = (0, 0, math.radians(-20)); hero.scale = (1, 1, 1)
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 2.3; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
