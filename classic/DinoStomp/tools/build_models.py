"""Builds the Dino Stomp models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy metaballs + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/dino_models.blend   the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px T-rex for the app icon (--icon)

aux per kind ("vector" = an offset in saver axes):
  trex/brachio/trike/stego  = "vector": legs carry their swing offset in x/y and the gait phase flag +-1 in z;
                              every other vertex carries a morph offset driven by A (jaw roar, neck sway, head nod, tail swish)
  ptero   = "vector": wing flap offset (A -1..1)
  fern    = "vector": frond sway offset (A -1..1)
  volcano = "raw": lava bombs carry (1, phase 0..1, drift -1..1)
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
rng = np.random.default_rng(1905)


# global material codes shared with the screensaver's shader
NAMES_ = ["skin", "belly", "horn", "eye", "teeth", "plates", "wing", "shell", "lava", "rock",
          "amber", "nacre", "stone", "leaf", "bark", "mouth", "claw"]
MAT = {n: i for i, n in enumerate(NAMES_)}
LOOK = {
    "skin":   ((0.05, 0.30, 0.04), 0.0, 0.55, None, 0, dict(sheen=0.3)),
    "belly":  ((0.80, 0.58, 0.28), 0.0, 0.60, None, 0, {}),
    "horn":   ((0.93, 0.86, 0.68), 0.0, 0.35, None, 0, dict(coat=0.5)),
    "eye":    ((1.00, 0.60, 0.05), 0.0, 0.10, (1.0, 0.55, 0.05), 3.0, dict(coat=1.0)),
    "teeth":  ((0.97, 0.95, 0.88), 0.0, 0.25, None, 0, dict(coat=0.6)),
    "plates": ((1.00, 0.32, 0.05), 0.0, 0.35, (1.0, 0.3, 0.05), 1.2, {}),
    "wing":   ((0.75, 0.32, 0.12), 0.0, 0.60, None, 0, dict(transmission=0.2)),
    "shell":  ((0.90, 0.86, 0.72), 0.0, 0.45, None, 0, dict(coat=0.3)),
    "lava":   ((1.00, 0.35, 0.03), 0.0, 0.40, (1.0, 0.35, 0.03), 14.0, {}),
    "rock":   ((0.07, 0.06, 0.06), 0.0, 0.90, None, 0, {}),
    "amber":  ((1.00, 0.50, 0.04), 0.0, 0.05, (1.0, 0.45, 0.03), 2.5, dict(coat=1.0, transmission=0.5)),
    "nacre":  ((0.30, 0.80, 0.65), 0.7, 0.15, None, 0, dict(coat=1.0)),
    "stone":  ((0.55, 0.48, 0.38), 0.0, 0.85, None, 0, {}),
    "leaf":   ((0.12, 0.50, 0.08), 0.0, 0.50, None, 0, dict(sheen=0.4)),
    "bark":   ((0.28, 0.18, 0.10), 0.0, 0.85, None, 0, {}),
    "mouth":  ((0.55, 0.06, 0.07), 0.0, 0.35, None, 0, {}),
    "claw":   ((0.04, 0.035, 0.03), 0.0, 0.30, None, 0, dict(coat=0.6)),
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


# ------------------------------------------------------------------ 1. Tyrannosaurus (roaring jaw, walking legs)
def build_trex(coll):
    parts = []
    Ry = lambda a: rotm((0, 1, 0), a)
    el = [((0.0, 0, 1.05), (0.62, 0.40, 0.46), Ry(-0.18)), ((0.42, 0, 1.15), (0.42, 0.36, 0.44)),
          ((-0.10, 0, 0.86), (0.50, 0.33, 0.30)),
          ((1.08, 0, 1.76), (0.36, 0.23, 0.24)), ((1.40, 0, 1.71), (0.25, 0.17, 0.15)), ((0.92, 0, 1.64), (0.25, 0.22, 0.20))]
    for s in (-1, 1):
        el += [((1.14, s * 0.13, 1.93), (0.13, 0.07, 0.05))]
        el += [((-0.05, s * 0.27, 0.82), (0.32, 0.17, 0.36), Ry(0.2))]
        el += chain([(0.02, s * 0.29, 0.60), (-0.10, s * 0.30, 0.32), (-0.02, s * 0.30, 0.12)], [0.14, 0.095, 0.08])
        el += [((0.10, s * 0.30, 0.06), (0.23, 0.11, 0.06))]
        el += chain([(0.55, s * 0.25, 1.02), (0.68, s * 0.29, 0.92), (0.78, s * 0.29, 0.90)], [0.065, 0.045, 0.035])
    el += chain([(0.55, 0, 1.30), (0.75, 0, 1.55), (0.90, 0, 1.68)], [0.30, 0.25, 0.23])
    el += chain([(-0.50, 0, 1.08), (-1.0, 0, 1.03), (-1.5, 0, 0.93), (-1.95, 0, 0.84), (-2.30, 0, 0.80)], [0.36, 0.26, 0.17, 0.09, 0.035])
    V, F = blob(el, 0.032)
    hips = [((-0.05, 0.28, 0.80), 1.0), ((-0.05, -0.28, 0.80), -1.0)]
    parts.append((V, F, skin_mats(V, F), leg_swing(V, hips)))
    # lower jaw: its own skin so it can swing open about the hinge (aux = fully open offset)
    hinge = np.array([0.86, 0, 1.63]); jaw = lambda v: rot_off(v, hinge, (0, 1, 0), 0.55)
    V, F = blob([((1.18, 0, 1.55), (0.36, 0.16, 0.075), Ry(-0.08)), ((0.98, 0, 1.55), (0.22, 0.18, 0.10))], 0.025)
    parts.append((V, F, skin_mats(V, F, -0.1), jaw(V)))
    v, f = ell((1.16, 0, 1.615), (0.30, 0.10, 0.025)); parts.append((v, f, "mouth", jaw(v)))          # tongue
    v, f = ell((1.20, 0, 1.585), (0.36, 0.13, 0.03)); parts.append((v, f, "mouth", zeros(v)))         # palate
    for x in np.linspace(1.02, 1.58, 8):
        for s in (-1, 1):
            w = 0.13 * (1 - 0.45 * (x - 1.0) / 0.6)
            v, f = cone((x, s * w, 1.585), (0.05, 0, -1), 0.075, 0.021, 8); parts.append((v, f, "teeth", zeros(v)))
            if x < 1.46:
                v, f = cone((x + 0.03, s * w * 0.92, 1.595), (-0.05, 0, 1), 0.055, 0.017, 8); parts.append((v, f, "teeth", jaw(v)))
    for s in (-1, 1):
        eye(parts, (1.17, s * 0.185, 1.84), 0.052, s)
        v, f = ell((1.60, s * 0.08, 1.77), (0.03, 0.02, 0.018)); parts.append((v, f, "claw", zeros(v)))
        for k in (-1, 0, 1):
            v, f = cone((0.30, s * 0.30 + k * 0.07, 0.05), (1, k * 0.25, -0.15), 0.09, 0.025, 8)
            parts.append((v, f, "claw", leg_swing(v, [((-0.05, s * 0.28, 0.80), s)])))
        for k in (0, 1):
            v, f = cone((0.80, s * 0.29 + (k - 0.5) * 0.03, 0.89), (0.4, 0, -1), 0.05, 0.012, 6); parts.append((v, f, "claw", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("trex", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. Brachiosaurus (swaying neck)
def build_brachio(coll):
    parts = []
    Ry = lambda a: rotm((0, 1, 0), a)
    el = [((0.0, 0, 1.25), (0.80, 0.48, 0.52), Ry(-0.12)), ((0.45, 0, 1.38), (0.50, 0.45, 0.50)), ((-0.45, 0, 1.20), (0.45, 0.42, 0.45)),
          ((1.27, 0, 3.12), (0.22, 0.12, 0.115), Ry(0.25)), ((1.18, 0, 3.22), (0.11, 0.085, 0.085))]
    el += chain([(0.60, 0, 1.50), (0.85, 0, 1.95), (1.0, 0, 2.45), (1.08, 0, 2.85), (1.13, 0, 3.05)], [0.33, 0.23, 0.17, 0.14, 0.12])
    el += chain([(-0.75, 0, 1.25), (-1.25, 0, 1.05), (-1.70, 0, 0.80), (-2.1, 0, 0.60), (-2.4, 0, 0.50)], [0.32, 0.22, 0.14, 0.08, 0.035])
    hips = []
    for x, front in ((0.50, 1), (-0.45, -1)):
        for s in (-1, 1):
            el += chain([(x, s * 0.30, 1.10), (x, s * 0.30, 0.55), (x + 0.02, s * 0.30, 0.12)], [0.18, 0.15, 0.15])
            el += [((x + 0.04, s * 0.30, 0.06), (0.18, 0.16, 0.07))]
            hips.append(((x, s * 0.30, 1.05), float(s * front)))
    V, F = blob(el, 0.034)
    neck = lambda v: rot_off(v, (0.62, 0, 1.45), (0, 1, 0), -0.16, sstep((v[:, 2] - 1.45) / 1.5) * (v[:, 0] > 0.35))
    A = leg_swing(V, hips, 0.30, 0.32)
    m = np.abs(A[:, 1]) < 0.5; A[m] = neck(V)[m]
    parts.append((V, F, skin_mats(V, F), A))
    for s in (-1, 1):
        eye(parts, (1.31, s * 0.095, 3.17), 0.032, s, neck)
        v, f = ell((1.47, s * 0.04, 3.10), (0.02, 0.012, 0.012)); parts.append((v, f, "claw", neck(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("brachio", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. Triceratops (nodding head, frill, three horns)
def build_trike(coll):
    parts = []
    Ry = lambda a: rotm((0, 1, 0), a)
    el = [((0.0, 0, 0.78), (0.75, 0.48, 0.45)), ((-0.45, 0, 0.82), (0.45, 0.44, 0.42)),
          ((0.88, 0, 0.80), (0.36, 0.30, 0.30)), ((1.22, 0, 0.66), (0.19, 0.13, 0.15), Ry(0.3))]
    for s in (-1, 1): el += [((0.80, s * 0.18, 0.70), (0.16, 0.12, 0.13))]
    el += chain([(-0.80, 0, 0.78), (-1.2, 0, 0.62), (-1.55, 0, 0.50)], [0.27, 0.15, 0.05])
    hips = []
    for x, front in ((0.40, 1), (-0.42, -1)):
        for s in (-1, 1):
            el += chain([(x, s * 0.33, 0.62), (x, s * 0.34, 0.32), (x + 0.02, s * 0.34, 0.10)], [0.17, 0.14, 0.14])
            el += [((x + 0.05, s * 0.34, 0.05), (0.17, 0.15, 0.06))]
            hips.append(((x, s * 0.33, 0.62), float(s * front)))
    V, F = blob(el, 0.03)
    nod = lambda v, w=None: rot_off(v, (0.55, 0, 0.85), (0, 1, 0), 0.16, sstep((v[:, 0] - 0.5) / 0.3) if w is None else w)
    A = leg_swing(V, hips, 0.34, 0.30)
    m = np.abs(A[:, 1]) < 0.5; A[m] = nod(V)[m]
    parts.append((V, F, skin_mats(V, F), A))
    one = lambda v: nod(v, np.ones(len(v)))
    # frill: a scalloped shield behind the head, tilted back
    ang = np.linspace(-1.75, 1.75, 61)
    rr = 0.58 * (1 + 0.07 * np.maximum(0, np.cos(ang * 9)) ** 3)
    B = np.stack([rr * np.sin(ang), rr * np.cos(ang)], 1)
    B = np.vstack([B, [[0.22, -0.12], [0.0, -0.18], [-0.22, -0.12]]])
    v, f = puff(B, (0.0, 0.25), 0.035, 7)
    FR = rotm((0, 1, 0), -0.55) @ rotm((0, 0, 1), 0.45)
    v = v @ FR.T + np.array([0.62, 0, 0.98])
    parts.append((v, f, "plates", one(v)))
    for a in ang[::6]:
        p = FR @ np.array([0.58 * 1.07 * math.sin(a), 0.0, 0.58 * 1.07 * math.cos(a)]) + np.array([0.62, 0, 0.98])
        v, f = ell(p, (0.04, 0.04, 0.04), 2); parts.append((v, f, "horn", one(v)))
    for s in (-1, 1):
        path = smooth_path([[0.98, s * 0.14, 1.00], [1.20, s * 0.17, 1.15], [1.46, s * 0.17, 1.25]], 14)
        v, f = tube(path, np.linspace(0.065, 0.006, 14), 12); parts.append((v, f, "horn", one(v)))
        eye(parts, (1.00, s * 0.245, 0.93), 0.045, s, one)
    path = smooth_path([[1.22, 0, 0.78], [1.28, 0, 0.90], [1.26, 0, 0.99]], 10)
    v, f = tube(path, np.linspace(0.055, 0.005, 10), 12); parts.append((v, f, "horn", one(v)))
    v, f = cone((1.36, 0, 0.62), (1, 0, -0.6), 0.10, 0.07, 12); parts.append((v, f, "claw", one(v)))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("trike", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 4. Stegosaurus (glowing back plates, swishing spiked tail)
def build_stego(coll):
    parts = []
    el = [((0.0, 0, 0.88), (0.80, 0.42, 0.50)), ((-0.30, 0, 0.98), (0.50, 0.40, 0.50)), ((1.27, 0, 0.45), (0.18, 0.10, 0.10))]
    el += chain([(0.70, 0, 0.78), (0.95, 0, 0.56), (1.15, 0, 0.48)], [0.26, 0.15, 0.10])
    el += chain([(-0.75, 0, 0.95), (-1.2, 0, 0.80), (-1.6, 0, 0.64), (-1.95, 0, 0.58)], [0.28, 0.17, 0.09, 0.045])
    hips = []
    for x, front, top in ((0.50, 1, 0.62), (-0.40, -1, 0.78)):
        for s in (-1, 1):
            el += chain([(x, s * 0.28, top), (x, s * 0.29, top * 0.5), (x + 0.02, s * 0.29, 0.10)], [0.15, 0.13, 0.13])
            el += [((x + 0.04, s * 0.29, 0.05), (0.15, 0.13, 0.06))]
            hips.append(((x, s * 0.28, top), float(s * front)))
    V, F = blob(el, 0.03)
    swish = lambda v, w=None: rot_off(v, (-0.80, 0, 0.92), (0, 1, 0), 0.20, sstep((-0.80 - v[:, 0]) / 0.9) if w is None else w)
    A = leg_swing(V, hips, 0.32, 0.28)
    m = np.abs(A[:, 1]) < 0.5; A[m] = swish(V)[m]
    parts.append((V, F, skin_mats(V, F), A))
    # plates along the arched back, two staggered rows
    mid = np.abs(V[:, 1]) < 0.06
    def top(x):
        sel = mid & (np.abs(V[:, 0] - x) < 0.04)
        return V[sel, 2].max() if sel.any() else 0.9
    xs = np.linspace(-1.35, 0.72, 11)
    for k, x in enumerate(xs):
        h = 0.18 + 0.30 * math.sin(math.pi * (x + 1.45) / 2.3) ** 1.5; w = 0.16 + 0.22 * h
        poly = [(-w / 2, 0), (-w * 0.48, h * 0.45), (-w * 0.15, h * 0.92), (0.03 * w, h), (w * 0.42, h * 0.42), (w / 2, 0)]
        v, f = prism([(x + px, top(x) - 0.06 + pz) for px, pz in poly], -0.022, 0.022)
        side = 1 if k % 2 else -1
        v = v - np.array([x, 0, top(x)]); v = v @ rotm((1, 0, 0), side * 0.14).T + np.array([x + 0.04 * side, side * 0.06, top(x)])
        parts.append((v, f, "plates", swish(v)))
    for s in (-1, 1):
        for x in (-1.58, -1.78):
            base = np.array([x, s * 0.05, 0.66 + 0.25 * (x + 1.6)])
            v, f = cone(base, (-0.35, s * 0.75, 0.55), 0.30, 0.035, 10); parts.append((v, f, "horn", swish(v)))
        eye(parts, (1.33, s * 0.085, 0.50), 0.028, s, swish)
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("stego", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 5. Pteranodon (flapping wings, crest and beak)
def build_ptero(coll):
    parts = []
    el = chain([(-0.28, 0, 0.0), (0.0, 0, 0.0), (0.16, 0, 0.02)], [0.07, 0.095, 0.08])
    el += chain([(0.18, 0, 0.03), (0.30, 0, 0.08)], [0.06, 0.05])
    el += [((0.39, 0, 0.10), (0.095, 0.06, 0.07))]
    V, F = blob(el, 0.014)
    parts.append((V, F, skin_mats(V, F), zeros(V)))
    path = smooth_path([[0.44, 0, 0.09], [0.65, 0, 0.05], [0.90, 0, -0.01]], 16)
    v, f = tube(path, np.linspace(0.045, 0.004, 16), 12); v[:, 1] *= 0.7; parts.append((v, f, "horn", zeros(v)))
    path = smooth_path([[0.37, 0, 0.15], [0.22, 0, 0.24], [0.04, 0, 0.32]], 14)
    v, f = tube(path, np.linspace(0.035, 0.004, 14), 10); v[:, 1] *= 0.45; parts.append((v, f, "plates", zeros(v)))
    for s in (-1, 1):
        eye(parts, (0.42, s * 0.05, 0.125), 0.022, s)
        Bw = np.array([(0.10, 0.06), (0.17, 0.30), (0.20, 0.48), (0.10, 0.80), (-0.05, 1.18), (-0.13, 0.95), (-0.20, 0.72),
                       (-0.28, 0.45), (-0.30, 0.22), (-0.24, 0.06)])
        Bw = chaikin(Bw, 2, closed=True)
        v, f = puff(Bw, (-0.06, 0.45), 0.012, 5)
        v = v @ rotm((1, 0, 0), -math.pi / 2).T
        if s < 0: v[:, 1] = -v[:, 1]
        w = sstep((np.abs(v[:, 1]) - 0.05) / 0.5)
        flap = rot_off(v, (0, s * 0.06, 0), (1, 0, 0), s * 0.62, w)
        parts.append((v, f, "wing", flap))
        lead = np.array([[0.10, s * 0.06, 0.0], [0.17, s * 0.30, 0.0], [0.20, s * 0.48, 0.0], [0.10, s * 0.80, 0.0], [-0.05, s * 1.18, 0.0]])
        lead = smooth_path(lead, 30)
        v, f = tube(lead, np.linspace(0.028, 0.008, 30), 8)
        parts.append((v, f, "skin", rot_off(v, (0, s * 0.06, 0), (1, 0, 0), s * 0.62, sstep((np.abs(v[:, 1]) - 0.05) / 0.5))))
        v, f = tube(np.array([[-0.22, s * 0.05, -0.02], [-0.36, s * 0.10, -0.05], [-0.44, s * 0.11, -0.04]]), 0.018, 8)
        parts.append((v, f, "skin", zeros(v)))
    V_, F_, M_, A_ = merge(parts)
    T = rotm((0, 0, 1), -1.05) @ rotm((1, 0, 0), 0.45)
    V_ = V_ @ T.T; A_ = A_ @ T.T
    return [make_obj("ptero", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 6. dinosaur egg in a twig nest, its crack glowing
def build_egg(coll):
    parts = []
    t = np.linspace(-1, 1, 72)
    prof = [(0.36 * math.sqrt(max(0.0, 1 - x * x)) * (1 - 0.13 * x) + 1e-4, 0.5 + 0.5 * x) for x in t]
    v, f = lathe(prof, 80)
    C = np.array([v[list(ff)].mean(0) for ff in f])
    a = np.arctan2(C[:, 1], C[:, 0])
    tri = lambda u: 2 * np.abs(u - np.floor(u + 0.5))
    zc = 0.60 + 0.07 * (tri(a * 7 / (2 * np.pi)) - 0.5)
    zb = 0.60 + 0.20 * np.clip((a + 1.9) / 0.7, 0, 1) * (np.abs(a + 1.55) < 0.38)
    crack = (np.abs(C[:, 2] - zc) < 0.014) | ((np.abs(C[:, 2] - zb) < 0.012) & (np.abs(a + 1.55) < 0.38) & (C[:, 2] > 0.6))
    parts.append((v, f, ["lava" if c else "shell" for c in crack]))
    lr = np.random.default_rng(8)
    for k in range(26):
        ph = lr.uniform(0, 2 * np.pi); rr = lr.uniform(0.33, 0.46); zz = lr.uniform(0.02, 0.13)
        da = lr.uniform(0.7, 1.4)
        p = np.array([[rr * math.cos(ph + da * u), rr * math.sin(ph + da * u), zz + 0.05 * math.sin(3 * u + k)] for u in np.linspace(0, 1, 8)])
        v, f = tube(p, lr.uniform(0.016, 0.026), 8); parts.append((v, f, "bark"))
    for k in range(5):
        ph = k * 2 * np.pi / 5 + 0.4
        v, f = ell((0.42 * math.cos(ph), 0.42 * math.sin(ph), 0.06), (0.09, 0.07, 0.05), 2); parts.append((v, f, "stone"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("egg", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. erupting volcano (lava streams, a fountain of lava bombs)
def build_volcano(coll):
    parts = []
    key = np.array([(1.00, 0.0), (0.93, 0.10), (0.72, 0.28), (0.50, 0.52), (0.34, 0.74), (0.26, 0.86), (0.22, 0.88), (0.17, 0.82), (0.08, 0.78), (0.0, 0.77)])
    tt = np.linspace(0, 1, 46)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(key, axis=0), axis=1))]; d /= d[-1]
    prof = np.stack([np.interp(tt, d, key[:, 0]), np.interp(tt, d, key[:, 1])], 1)
    mod = lambda a, i: (1 + 0.05 * math.sin(5 * a + i * 0.4) + 0.03 * math.sin(13 * a + i) + 0.02 * math.sin(29 * a + 2 * i), 0.0)
    v, f = lathe(prof, 112, mod, cap0=True)
    C = np.array([v[list(ff)].mean(0) for ff in f])
    a = np.arctan2(C[:, 1], C[:, 0]); z = C[:, 2]; r = np.hypot(C[:, 0], C[:, 1])
    lava = (z > 0.74) & (r < 0.17)
    for k, a0 in enumerate((-1.95, -1.35, -0.80, 2.4)):
        ak = a0 + 0.22 * np.sin(z * 7 + k * 1.7)
        da = np.abs((a - ak + np.pi) % (2 * np.pi) - np.pi)
        wid = 0.05 + 0.10 * (0.86 - z)
        lava |= (z > 0.06) & (z < 0.87) & (da * np.maximum(r, 0.2) < wid * 0.5)
    parts.append((v, f, ["lava" if l else "rock" for l in lava]))
    lr = np.random.default_rng(3)
    for k in range(12):
        ph = lr.uniform(0, 1)
        c = (lr.normal(0, 0.06), lr.normal(0, 0.06), 0.80)
        v, f = ell(c, (0.035, 0.035, 0.035) * np.array(lr.uniform(0.7, 1.4)), 2)
        parts.append((v, f, "lava", np.tile([1.0, ph, lr.uniform(-1, 1)], (len(v), 1))))
    for k in range(7):
        ph = lr.uniform(0, 2 * np.pi); rr = lr.uniform(0.75, 1.05)
        v, f = ell((rr * math.cos(ph), rr * math.sin(ph), 0.03), lr.uniform(0.05, 0.10, 3), 2); parts.append((v, f, "rock"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("volcano", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 8. glowing amber nugget
def build_amber(coll):
    V, F = ico(3)
    lr = np.random.default_rng(21)
    V = V * (1 + 0.08 * np.sin(V @ np.array([3.1, 2.3, 4.2]) * 2.0) [:, None] + lr.uniform(-0.03, 0.03, (len(V), 1)))
    V = V * np.array([0.50, 0.34, 0.40])
    V = V @ rotm((0, 1, 0), 0.4).T
    return [make_obj("amber", V, F, "amber", coll, smooth=False)]


# ------------------------------------------------------------------ 9. opalised ammonite
def build_ammonite(coll):
    th = np.linspace(0.0, 3.3 * np.pi, 260)
    r = 0.05 * np.exp(0.205 * th)
    path = np.stack([r * np.cos(th), np.zeros_like(th), r * np.sin(th)], 1)
    rad = 0.46 * r * (1 + 0.07 * np.cos(th * 9) ** 8)
    v, f = tube(path, rad, 22)
    v[:, 1] *= 0.68
    return [make_obj("ammonite", v, f, "nacre", coll)]


# ------------------------------------------------------------------ 10. cycad fern (swaying fronds)
def frond(base, phi, elev, L, W, n=40):
    u = np.linspace(0, 1, n)
    dh = np.array([math.cos(phi), math.sin(phi), 0.0]); side = np.array([-math.sin(phi), math.cos(phi), 0.0])
    P = base + dh[None] * (L * u * math.cos(elev))[:, None] + np.array([0, 0, 1.0])[None] * (L * (u * math.sin(elev) - 0.55 * u * u))[:, None]
    w = W * np.sin(np.pi * np.minimum(1.0, u * 1.15)) ** 0.7 * (0.35 + 0.65 * np.abs(np.sin(u * np.pi * 9)) ** 0.5)
    V, F = [], []
    for i in range(n):
        V.append(P[i] - side * w[i] + np.array([0, 0, -0.25 * w[i]])); V.append(P[i]); V.append(P[i] + side * w[i] + np.array([0, 0, -0.25 * w[i]]))
    for i in range(n - 1):
        a, b = 3 * i, 3 * (i + 1)
        F.append((a, b, b + 1, a + 1)); F.append((a + 1, b + 1, b + 2, a + 2))
    V = np.array(V)
    sway = rot_off(V, base, side, 0.22, np.repeat(u, 3))
    return V, F, sway


def build_fern(coll):
    parts = []
    path = smooth_path([[0, 0, 0.0], [0.04, 0, 0.45], [0.02, 0, 0.92]], 24)
    v, f = tube(path, np.linspace(0.13, 0.085, 24), 18); parts.append((v, f, "bark", zeros(v)))
    top = path[-1]
    for k in range(11):
        phi = k * 2 * np.pi / 11 + 0.3
        elev = 0.95 if k % 2 else 0.55
        v, f, sw = frond(top, phi, elev, 1.05 + 0.12 * (k % 3), 0.21)
        parts.append((v, f, "leaf", sw))
    for k in range(6):
        phi = k * 2 * np.pi / 6
        v, f, sw = frond(top + np.array([0, 0, 0.02]), phi, 1.3, 0.35, 0.07, 20)
        parts.append((v, f, "leaf", sw * 0.5))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("fern", V_, F_, M_, coll, aux=A_, recalc=False)]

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
    builders = [("trex", build_trex, "vector"), ("brachio", build_brachio, "vector"), ("trike", build_trike, "vector"),
                ("stego", build_stego, "vector"), ("ptero", build_ptero, "vector"), ("egg", build_egg, "none"),
                ("volcano", build_volcano, "raw"), ("amber", build_amber, "none"), ("ammonite", build_ammonite, "none"),
                ("fern", build_fern, "vector")]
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
    extra = {"trex_roar": offset_copy(made["trex"][0], "trex_roar", walkpose),
             "ptero_flap": offset_copy(made["ptero"][0], "ptero_flap", lambda me, co: morph(me, co, 1.0))}
    order = [made["trex"][0], extra["trex_roar"], made["brachio"][0], made["trike"][0], made["stego"][0], made["ptero"][0],
             extra["ptero_flap"], made["egg"][0], made["volcano"][0], made["amber"][0], made["ammonite"][0], made["fern"][0]]
    sp = 3.6
    for i, ob in enumerate(order):
        xs = np.array([v.co.x for v in ob.data.vertices]); zs = np.array([v.co.z for v in ob.data.vertices])
        ob.location = ((i - (len(order) - 1) / 2) * sp - (xs.max() + xs.min()) / 2, 0, -(zs.max() + zs.min()) / 2)
        if ob.name in ("egg", "amber", "ammonite", "fern", "volcano"): ob.scale = (1.8, 1.8, 1.8) if ob.name != "volcano" else (1.5, 1.5, 1.5)
        if ob.name == "brachio": ob.scale = (0.85, 0.85, 0.85)
        ob.location.z *= ob.scale[2]
    sc = setup_render(4400, 560, int(os.environ.get("DINO_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.03, 0.025, 0.01, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.92, 0.80), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (1.0, 0.55, 0.15), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 6000, (0.4, 1.0, 0.5), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.8, 0.9, 0.7), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "dino_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["trex"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not extra["trex_roar"]
        hero = extra["trex_roar"]
        xs = np.array([v.co.x for v in hero.data.vertices]); zs = np.array([v.co.z for v in hero.data.vertices])
        hero.location = (-0.98, 0, -1.66); hero.rotation_euler = (0, 0, math.radians(-25))
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 1.55; sc.camera.location = (0, -20, 0.0)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
