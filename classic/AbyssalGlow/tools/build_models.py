"""Builds the Abyssal Glow (bioluminescent ocean) models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy metaballs + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/ocean_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px jellyfish for the app icon (--icon)

aux ("vector", driven by A): jelly bell pulse + tentacle drift, manta wing flap, turtle flipper stroke,
squid arm wave, fish tail beat; others = 0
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
rng = np.random.default_rng(1000)


# global material codes shared with the screensaver's shader
NAMES_ = ["bell", "arm", "tentacle", "manta", "eye", "angler", "fin", "teeth", "lure", "glassbody", "comb", "shell", "turtle",
          "seahorse", "nautilus", "coral", "polyp", "rock", "squid", "fish", "photo"]
MAT = {n: i for i, n in enumerate(NAMES_)}
E = lambda c, s: (c, s)
LOOK = {
    "bell":      ((0.20, 0.80, 1.00), 0.0, 0.10, (0.1, 0.8, 1.0), 3.0, dict(transmission=0.6)),
    "arm":       ((1.00, 0.30, 0.80), 0.0, 0.30, (1.0, 0.3, 0.8), 4.0, {}),
    "tentacle":  ((0.30, 0.90, 1.00), 0.0, 0.30, (0.3, 0.9, 1.0), 5.0, {}),
    "manta":     ((0.05, 0.08, 0.15), 0.0, 0.40, None, 0, {}),
    "eye":       ((0.02, 0.02, 0.03), 0.0, 0.10, None, 0, dict(coat=1.0)),
    "angler":    ((0.10, 0.08, 0.10), 0.0, 0.50, None, 0, {}),
    "fin":       ((0.20, 0.40, 0.60), 0.0, 0.40, (0.2, 0.5, 0.8), 1.0, {}),
    "teeth":     ((0.90, 0.92, 0.95), 0.0, 0.20, None, 0, {}),
    "lure":      ((0.70, 1.00, 0.80), 0.0, 0.20, (0.6, 1.0, 0.7), 20.0, {}),
    "glassbody": ((0.70, 0.90, 1.00), 0.0, 0.05, None, 0, dict(transmission=0.9)),
    "comb":      ((1.00, 0.50, 1.00), 0.0, 0.20, (0.6, 0.5, 1.0), 6.0, {}),
    "shell":     ((0.35, 0.25, 0.12), 0.0, 0.30, None, 0, dict(coat=0.8)),
    "turtle":    ((0.25, 0.35, 0.25), 0.0, 0.50, None, 0, {}),
    "seahorse":  ((1.00, 0.55, 0.20), 0.0, 0.40, (1.0, 0.5, 0.2), 1.0, {}),
    "nautilus":  ((0.95, 0.90, 0.80), 0.3, 0.25, None, 0, dict(coat=1.0)),
    "coral":     ((1.00, 0.20, 0.60), 0.0, 0.50, (1.0, 0.2, 0.6), 1.5, {}),
    "polyp":     ((0.50, 1.00, 0.70), 0.0, 0.30, (0.5, 1.0, 0.7), 8.0, {}),
    "rock":      ((0.10, 0.10, 0.12), 0.0, 0.90, None, 0, {}),
    "squid":     ((0.30, 0.20, 0.40), 0.0, 0.30, (0.2, 0.4, 1.0), 1.0, dict(transmission=0.3)),
    "fish":      ((0.25, 0.30, 0.38), 1.0, 0.30, None, 0, {}),
    "photo":     ((0.30, 0.70, 1.00), 0.0, 0.20, (0.3, 0.7, 1.0), 15.0, {}),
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

def flame_parts(parts, c, h, r, rank):
    """a candle flame at c; raw aux (w 0 base .. 1 tip, rank, 1) - rank 0 = always lit, 1..8 = lit from that night on"""
    v, f, w = flame(c, h, r)
    parts.append((v, f, "flame", np.stack([w[:, 0], np.full(len(v), float(rank)), np.ones(len(v))], 1)))






# ------------------------------------------------------------------ 1. jellyfish: a glowing bell that pulses, frilled oral arms and long tentacles (A -1..1)
def build_jelly(coll):
    parts = []
    prof = [(0.0, 0.42)] + [(0.40 * math.sin(t) * (1 + 0.04 * math.sin(t * 5)), 0.42 * math.cos(t) ** 0.8) for t in np.linspace(0.08, math.pi / 2, 24)]
    prof += [(0.36, -0.02), (0.30, 0.02), (0.0, 0.06)]
    mod = lambda a, i: (1.0 + (0.05 * math.cos(a * 16) if i > 18 else 0.0), 0.0)
    v, f = lathe(prof, 64, mod)
    contract = np.stack([-v[:, 0] * 0.14, -v[:, 1] * 0.14, 0.05 * (v[:, 2] < 0.2)], 1) * np.clip((0.45 - v[:, 2]) / 0.45, 0, 1)[:, None]
    parts.append((v, f, "bell", contract))
    for k in range(4):
        a = k * math.pi / 2 + 0.4
        path = np.array([[0.06 * math.cos(a) + 0.08 * math.cos(a) * u + 0.05 * math.sin(u * 9 + k), 0.06 * math.sin(a) + 0.08 * math.sin(a) * u + 0.05 * math.cos(u * 7 + k), -0.75 * u] for u in np.linspace(0, 1, 30)])
        rad = 0.045 * (1 - 0.7 * np.linspace(0, 1, 30)) * (1 + 0.4 * np.abs(np.sin(np.linspace(0, 1, 30) * 30)))
        v, f = tube(path, rad, 8)
        parts.append((v, f, "arm", np.stack([0.06 * np.sin(-v[:, 2] * 6), 0.06 * np.cos(-v[:, 2] * 5), np.zeros(len(v))], 1) * (-v[:, 2] / 0.75)[:, None]))
    for k in range(16):
        a = k * 2 * math.pi / 16
        L = 0.9 + 0.35 * ((k * 7) % 5) / 4
        path = np.array([[0.36 * math.cos(a) * (1 - 0.15 * u), 0.36 * math.sin(a) * (1 - 0.15 * u), -0.02 - L * u] for u in np.linspace(0, 1, 34)])
        v, f = tube(path, np.linspace(0.010, 0.003, 34), 5)
        w = np.clip(-v[:, 2] / L, 0, 1)
        parts.append((v, f, "tentacle", np.stack([0.10 * np.sin(w * 7 + k), 0.10 * np.cos(w * 6 + k), np.zeros(len(v))], 1) * w[:, None]))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("jelly", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. manta ray (head along +x, wings flap, A -1..1)
def build_manta(coll):
    parts = []
    B = chaikin(np.array([(0.45, 0.0), (0.30, 0.18), (0.05, 0.75), (-0.10, 0.80), (-0.10, 0.55), (-0.30, 0.10), (-0.32, 0.0),
                          (-0.30, -0.10), (-0.10, -0.55), (-0.10, -0.80), (0.05, -0.75), (0.30, -0.18)]), 3)
    v, f = puff(B, (0.0, 0.0), 0.07, 8)
    v = v @ rotm((1, 0, 0), -math.pi / 2).T
    span = np.abs(v[:, 1])
    v[:, 2] += 0.05 * np.exp(-(span / 0.2) ** 2)
    flap = np.stack([np.zeros(len(v)), np.zeros(len(v)), 0.32 * np.clip((span - 0.12) / 0.7, 0, 1) ** 1.5], 1)
    parts.append((v, f, "manta", flap))
    for s in (-1, 1):
        lobe = smooth_path([[0.38, s * 0.12, 0.0], [0.50, s * 0.16, -0.02], [0.55, s * 0.12, -0.06]], 10)
        v, f = tube(lobe, np.linspace(0.035, 0.015, 10), 8); parts.append((v, f, "manta", zeros(v)))
        v, f = ell((0.34, s * 0.17, 0.03), (0.02, 0.012, 0.02), 1); parts.append((v, f, "eye", zeros(v)))
    v, f = tube(smooth_path([[-0.30, 0, 0.0], [-0.70, 0, 0.02], [-1.0, 0, 0.0]], 16), np.linspace(0.025, 0.004, 16), 6); parts.append((v, f, "manta", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    T = rotm((1, 0, 0), 0.75)
    V_ = V_ @ T.T; A_ = A_ @ T.T
    return [make_obj("manta", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. anglerfish with a glowing lure (head along +x)
def build_angler(coll):
    parts = []
    el = [((0.0, 0, 0.0), (0.32, 0.22, 0.26)), ((0.20, 0, 0.03), (0.22, 0.20, 0.24)), ((-0.30, 0, 0.0), (0.14, 0.08, 0.12)),
          ((0.30, 0, -0.10), (0.16, 0.18, 0.08))]
    V, F = blob(el, 0.02)
    parts.append((V, F, "angler"))
    B = chaikin(np.array([(-0.40, 0.0), (-0.62, 0.18), (-0.66, 0.0), (-0.62, -0.18)]), 2)
    v, f = puff(B, (-0.56, 0.0), 0.015, 3); parts.append((v, f, "fin"))
    for k in range(9):
        x = 0.20 + 0.035 * (k - 4)
        for s, z0, dz in ((1, 0.03, -1), (-1, -0.08, 1)):
            v, f = cone((x + 0.17 - abs(k - 4) * 0.01, 0.0 + 0.12 * (k - 4) / 4, z0), (0.3, 0, dz * 1.0), 0.09 - 0.012 * abs(k - 4), 0.012, 6)
            parts.append((v, f, "teeth"))
    rod = smooth_path([[0.25, 0, 0.24], [0.32, 0, 0.45], [0.48, 0, 0.52], [0.58, 0, 0.42]], 20)
    v, f = tube(rod, np.linspace(0.015, 0.006, 20), 6); parts.append((v, f, "angler"))
    v, f = ell((0.59, 0, 0.38), (0.05, 0.05, 0.05), 3); parts.append((v, f, "lure"))
    for s in (-1, 1):
        v, f = ell((0.24, s * 0.17, 0.12), (0.035, 0.02, 0.035), 2); parts.append((v, f, "eye"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("angler", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 4. comb jelly (ctenophore): a clear oval with eight rainbow comb rows
def build_comb(coll):
    parts = []
    v, f = ell((0, 0, 0), (0.26, 0.26, 0.42), 4); parts.append((v, f, "glassbody"))
    for k in range(8):
        a = k * math.pi / 4
        path = np.array([[0.265 * math.sin(t) * math.cos(a), 0.265 * math.sin(t) * math.sin(a), 0.425 * math.cos(t)] for t in np.linspace(0.35, math.pi - 0.35, 30)])
        v, f = tube(path, 0.016, 6); parts.append((v, f, "comb"))
    for s in (-1, 1):
        v, f = tube(smooth_path([[s * 0.05, 0, -0.38], [s * 0.15, 0, -0.65], [s * 0.05, 0, -0.95]], 20), 0.006, 5); parts.append((v, f, "tentacle"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("comb", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. sea turtle (head along +x, flippers stroke, A -1..1)
def build_turtle(coll):
    parts = []
    V, F = blob([((0, 0, 0.0), (0.42, 0.34, 0.14)), ((0, 0, 0.06), (0.36, 0.28, 0.10))], 0.02)
    parts.append((V, F, "shell", zeros(V)))
    V, F = blob(chain([(0.30, 0, 0.0), (0.48, 0, 0.02), (0.60, 0, 0.03)], [0.08, 0.075, 0.07]), 0.016)
    parts.append((V, F, "turtle", zeros(V)))
    for s in (-1, 1):
        v, f = ell((0.62, s * 0.05, 0.06), (0.018, 0.012, 0.018), 1); parts.append((v, f, "eye", zeros(v)))
        B = chaikin(np.array([(0.0, 0.0), (0.10, 0.08), (0.05, 0.40), (-0.06, 0.48), (-0.08, 0.30), (-0.05, 0.05)]), 2)
        v, f = puff(B, (0.0, 0.2), 0.02, 4); v = v @ rotm((1, 0, 0), -math.pi / 2).T; v[:, 1] *= s; v += [0.20, s * 0.26, -0.02]
        parts.append((v, f, "turtle", rot_off(v, (0.20, s * 0.26, 0), (1, 0, 0), s * 0.5, np.clip(np.abs(v[:, 1]) - 0.26, 0, 1) / 0.45)))
        B = chaikin(np.array([(0.0, 0.0), (0.06, 0.05), (0.02, 0.18), (-0.06, 0.16)]), 2)
        v, f = puff(B, (0.0, 0.08), 0.015, 3); v = v @ rotm((1, 0, 0), -math.pi / 2).T; v[:, 1] *= s; v += [-0.30, s * 0.22, -0.02]
        parts.append((v, f, "turtle", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    T = rotm((1, 0, 0), 0.55)
    V_ = V_ @ T.T; A_ = A_ @ T.T
    return [make_obj("turtle", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 6. seahorse in profile (snout along +x)
def build_seahorse(coll):
    parts = []
    spine = smooth_path([[0.10, 0, 0.55], [0.02, 0, 0.42], [0.06, 0, 0.20], [0.02, 0, 0.0], [-0.06, 0, -0.18], [-0.02, 0, -0.34],
                         [0.08, 0, -0.42], [0.12, 0, -0.34], [0.06, 0, -0.30]], 60)
    rad = np.interp(np.linspace(0, 1, 60), [0, 0.12, 0.35, 0.55, 0.80, 1.0], [0.07, 0.08, 0.11, 0.08, 0.03, 0.015])
    v, f = tube(spine, rad * (1 + 0.12 * np.abs(np.sin(np.linspace(0, 1, 60) * 70))), 12); parts.append((v, f, "seahorse"))
    snout = smooth_path([[0.12, 0, 0.53], [0.25, 0, 0.50], [0.34, 0, 0.48]], 10)
    v, f = tube(snout, np.linspace(0.035, 0.022, 10), 8); parts.append((v, f, "seahorse"))
    v, f = cone((0.04, 0, 0.60), (-0.3, 0, 1), 0.10, 0.03, 8); parts.append((v, f, "seahorse"))
    for s in (-1, 1):
        v, f = ell((0.12, s * 0.05, 0.56), (0.016, 0.012, 0.016), 1); parts.append((v, f, "eye"))
    B = chaikin(np.array([(-0.06, 0.12), (-0.22, 0.18), (-0.20, 0.02), (-0.06, 0.0)]), 2)
    v, f = puff(B, (-0.13, 0.08), 0.008, 3); parts.append((v, f, "fin"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("seahorse", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. nautilus (opening along +x)
def build_nautilus(coll):
    th = np.linspace(0.0, 2.6 * np.pi, 220)
    r = 0.07 * np.exp(0.19 * th)
    path = np.stack([r * np.cos(th + math.pi), np.zeros_like(th), r * np.sin(th + math.pi)], 1)
    rad = 0.52 * r
    v, f = tube(path, rad, 22)
    v[:, 1] *= 0.62
    parts = [(v, f, "nautilus")]
    end = path[-1]
    for k in range(10):
        a = k * 0.35 - 1.5
        p = smooth_path([end + [0.02, 0, 0.05 * math.sin(a)], end + [0.18, 0.03 * math.cos(a), 0.09 * math.sin(a)], end + [0.30, 0.05 * math.cos(a * 2), 0.12 * math.sin(a) - 0.05]], 10)
        vv, ff = tube(p, np.linspace(0.016, 0.004, 10), 5); parts.append((vv, ff, "tentacle"))
    V_, F_, M_, A_ = merge(parts)
    V_ = V_ @ rotm((0, 0, 1), math.pi).T
    return [make_obj("nautilus", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 8. branching glowing coral
def build_coral(coll):
    parts = []
    lr = np.random.default_rng(14)
    def branch(p, d, L, r, depth):
        q = p + d * L
        path = smooth_path([p, p + d * L * 0.5 + lr.normal(0, 0.03, 3), q], 10)
        v, f = tube(path, np.linspace(r, r * 0.7, 10), 8); parts.append((v, f, "coral"))
        if depth == 0:
            v, f = ell(q, (r * 1.3, r * 1.3, r * 1.3), 2); parts.append((v, f, "polyp"))
            return
        for k in range(2 + (depth > 1)):
            nd = d + lr.normal(0, 0.55, 3); nd[2] = abs(nd[2]) + 0.3; nd /= np.linalg.norm(nd)
            branch(q, nd, L * 0.72, r * 0.72, depth - 1)
    branch(np.array([0, 0, 0.0]), np.array([0, 0, 1.0]), 0.32, 0.05, 4)
    v, f = ell((0, 0, 0.0), (0.18, 0.18, 0.06), 2); parts.append((v, f, "rock"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("coral", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 9. firefly squid (mantle along +x, arms trailing, A waves the arms)
def build_squid(coll):
    parts = []
    V, F = blob(chain([(0.45, 0, 0.0), (0.20, 0, 0.0), (-0.05, 0, 0.0)], [0.03, 0.10, 0.09]) + [((-0.10, 0, 0.0), (0.08, 0.08, 0.08))], 0.016)
    parts.append((V, F, "squid", zeros(V)))
    for s in (-1, 1):
        B = chaikin(np.array([(0.45, 0.0), (0.32, 0.12), (0.22, 0.0)]), 2)
        v, f = puff(B, (0.32, 0.05), 0.008, 3); v = v @ rotm((1, 0, 0), -math.pi / 2).T; v[:, 1] *= s; parts.append((v, f, "squid", zeros(v)))
        v, f = ell((-0.10, s * 0.07, 0.02), (0.03, 0.02, 0.03), 2); parts.append((v, f, "eye", zeros(v)))
    for k in range(8):
        a = k * 2 * math.pi / 8
        path = np.array([[-0.16 - 0.45 * u, 0.05 * math.cos(a) * (1 + u), 0.05 * math.sin(a) * (1 + u)] for u in np.linspace(0, 1, 24)])
        v, f = tube(path, np.linspace(0.016, 0.004, 24), 6)
        w = np.clip((-0.16 - v[:, 0]) / 0.45, 0, 1)
        parts.append((v, f, "squid", np.stack([np.zeros(len(v)), 0.08 * np.sin(w * 6 + k), 0.08 * np.cos(w * 6 + k)], 1) * w[:, None]))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("squid", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 10. lanternfish with glowing photophores (head along +x, tail beats A -1..1)
def build_fish(coll):
    parts = []
    V, F = blob([((0.0, 0, 0.0), (0.30, 0.08, 0.12)), ((0.18, 0, 0.0), (0.14, 0.075, 0.11)), ((-0.25, 0, 0.0), (0.12, 0.05, 0.07))], 0.012)
    wig = lambda v: rot_off(v, (-0.05, 0, 0), (0, 0, 1), 0.45, np.clip((-0.05 - v[:, 0]) / 0.45, 0, 1))
    parts.append((V, F, "fish", wig(V)))
    B = chaikin(np.array([(-0.32, 0.0), (-0.50, 0.14), (-0.46, 0.0), (-0.50, -0.14)]), 2)
    v, f = puff(B, (-0.44, 0.0), 0.01, 3); parts.append((v, f, "fin", wig(v)))
    B = chaikin(np.array([(0.05, 0.10), (-0.10, 0.20), (-0.15, 0.10)]), 2)
    v, f = puff(B, (-0.05, 0.12), 0.006, 3); parts.append((v, f, "fin", wig(v)))
    for s in (-1, 1):
        v, f = ell((0.24, s * 0.065, 0.03), (0.032, 0.015, 0.032), 2); parts.append((v, f, "eye", zeros(v)))
        for k in range(9):
            x = 0.18 - 0.055 * k
            v, f = ell((x, s * 0.072 * (1 - 0.3 * (k / 8)), -0.06 + 0.005 * k), (0.012, 0.006, 0.012), 1); parts.append((v, f, "photo", wig(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("fish", V_, F_, M_, coll, aux=A_)]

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
    builders = [("jelly", build_jelly, "vector"), ("manta", build_manta, "vector"), ("angler", build_angler, "none"),
                ("comb", build_comb, "none"), ("turtle", build_turtle, "vector"), ("seahorse", build_seahorse, "none"),
                ("nautilus", build_nautilus, "none"), ("coral", build_coral, "none"), ("squid", build_squid, "vector"),
                ("fish", build_fish, "vector")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")
    order = [made[k][0] for k in ("jelly", "manta", "angler", "comb", "turtle", "seahorse", "nautilus", "coral", "squid", "fish")]
    sp = 3.2
    for i, ob in enumerate(order):
        xs = np.array([v.co.x for v in ob.data.vertices]); zs = np.array([v.co.z for v in ob.data.vertices])
        s = 1.6 if ob.name in ("jelly", "manta") else 2.2
        ob.scale = (s, s, s)
        ob.location = ((i - (len(order) - 1) / 2) * sp - (xs.max() + xs.min()) / 2 * s, 0, -(zs.max() + zs.min()) / 2 * s)
    sc = setup_render(4000, 560, int(os.environ.get("OCEAN_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.0, 0.01, 0.03, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 4000, (0.6, 0.8, 1.0), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (0.1, 0.8, 1.0), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 6000, (0.8, 0.2, 1.0), 5)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "ocean_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["jelly"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        zs = np.array([v.co.z for v in hero.data.vertices])
        hero.location = (0, 0, -(zs.max() + zs.min()) / 2); hero.scale = (1, 1, 1); hero.rotation_euler = (math.radians(12), 0, 0)
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.view_settings.view_transform = "Standard"; sc.view_settings.look = "None"
        sc.camera.data.ortho_scale = (zs.max() - zs.min()) * 1.05; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
