"""Builds the Jolly Christmas models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/jolly_models.blend  the scene, with Cycles materials
  models/preview.exr|png     a Cycles render of the line-up
  models/icon.png            256 px Santa for the app icon (--icon)

aux per kind:
  santa / elf  = "vector": a wave, the raised forearm swings about the elbow (A runs -1..1)
  reindeer     = "vector": a prance, front legs swing forward while the back legs swing back (A runs -1..1)
  tree / sleigh / hearth = "raw": the centre of each bulb, bauble and gift (the shader hashes it into a colour);
                 on the hearth the flames carry their height (0 base .. 1 tip) in aux.x for the flicker
  others       = 0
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
rng = np.random.default_rng(1225)

# global material codes shared with the screensaver's shader
NAMES_ = ["suit", "fur", "skin", "belt", "gold", "eye_dark", "blush", "mouth", "nose", "needle",
          "wood", "star", "bulb", "bauble", "tinsel", "elf_green", "elf_red", "silver", "glass", "ribbon",
          "berry", "holly", "pinecone", "deer", "deer_light", "antler", "nose_black", "harness", "lacquer", "sack",
          "gift", "brick", "stone", "fire", "ember", "stocking", "eye_white", "candy", "soot", "candle"]
MAT = {n: i for i, n in enumerate(NAMES_)}
# Cycles look of each material: base colour, metallic, roughness, emission colour, emission strength, extras
LOOK = {
    "suit":       ((0.70, 0.01, 0.02), 0.0, 0.5, None, 0, dict(sheen=0.8)),
    "fur":        ((0.95, 0.95, 0.93), 0.0, 0.85, None, 0, dict(sheen=1.0)),
    "skin":       ((0.92, 0.68, 0.55), 0.0, 0.5, None, 0, dict(sheen=0.3)),
    "belt":       ((0.015, 0.015, 0.015), 0.0, 0.25, None, 0, dict(coat=0.8)),
    "gold":       ((1.0, 0.74, 0.28), 1.0, 0.15, None, 0, {}),
    "eye_dark":   ((0.01, 0.01, 0.012), 0.0, 0.08, None, 0, dict(coat=1.0)),
    "blush":      ((0.98, 0.42, 0.42), 0.0, 0.6, None, 0, {}),
    "mouth":      ((0.30, 0.03, 0.04), 0.0, 0.5, None, 0, {}),
    "nose":       ((0.95, 0.35, 0.32), 0.0, 0.3, None, 0, dict(coat=0.5)),
    "needle":     ((0.02, 0.25, 0.07), 0.0, 0.55, None, 0, dict(sheen=0.5)),
    "wood":       ((0.30, 0.15, 0.06), 0.0, 0.65, None, 0, {}),
    "star":       ((1.0, 0.80, 0.25), 1.0, 0.1, (1.0, 0.75, 0.2), 8, {}),
    "bulb":       ((1.0, 0.3, 0.2), 0.0, 0.2, (1.0, 0.3, 0.15), 10, {}),
    "bauble":     ((0.8, 0.03, 0.05), 0.9, 0.12, None, 0, {}),
    "tinsel":     ((1.0, 0.78, 0.30), 1.0, 0.25, None, 0, {}),
    "elf_green":  ((0.03, 0.42, 0.10), 0.0, 0.55, None, 0, dict(sheen=0.6)),
    "elf_red":    ((0.75, 0.02, 0.04), 0.0, 0.5, None, 0, dict(sheen=0.5)),
    "silver":     ((0.92, 0.93, 0.95), 1.0, 0.12, None, 0, {}),
    "glass":      ((0.80, 0.02, 0.05), 0.6, 0.06, None, 0, dict(coat=1.0)),
    "ribbon":     ((0.85, 0.02, 0.04), 0.0, 0.22, None, 0, dict(sheen=0.8, coat=0.5)),
    "berry":      ((0.75, 0.0, 0.02), 0.0, 0.08, None, 0, dict(coat=1.0)),
    "holly":      ((0.02, 0.22, 0.05), 0.0, 0.18, None, 0, dict(coat=0.8)),
    "pinecone":   ((0.36, 0.20, 0.08), 0.0, 0.7, None, 0, {}),
    "deer":       ((0.42, 0.22, 0.09), 0.0, 0.6, None, 0, dict(sheen=0.6)),
    "deer_light": ((0.88, 0.76, 0.60), 0.0, 0.7, None, 0, dict(sheen=0.6)),
    "antler":     ((0.75, 0.62, 0.42), 0.0, 0.45, None, 0, {}),
    "nose_black": ((0.02, 0.02, 0.02), 0.0, 0.1, None, 0, dict(coat=1.0)),
    "harness":    ((0.60, 0.02, 0.03), 0.0, 0.3, None, 0, dict(coat=0.6)),
    "lacquer":    ((0.75, 0.01, 0.02), 0.0, 0.1, None, 0, dict(coat=1.0)),
    "sack":       ((0.55, 0.36, 0.18), 0.0, 0.85, None, 0, {}),
    "gift":       ((0.05, 0.45, 0.12), 0.0, 0.3, None, 0, dict(coat=0.6)),
    "brick":      ((0.55, 0.16, 0.07), 0.0, 0.85, None, 0, {}),
    "stone":      ((0.72, 0.70, 0.66), 0.0, 0.6, None, 0, {}),
    "fire":       ((1.0, 0.5, 0.1), 0.0, 0.5, (1.0, 0.45, 0.08), 25, {}),
    "ember":      ((0.12, 0.05, 0.02), 0.0, 0.8, (1.0, 0.25, 0.02), 1.5, {}),
    "stocking":   ((0.75, 0.02, 0.04), 0.0, 0.75, None, 0, dict(sheen=0.8)),
    "eye_white":  ((0.95, 0.95, 0.93), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "candy":      ((0.95, 0.90, 0.90), 0.0, 0.15, None, 0, dict(coat=1.0)),
    "soot":       ((0.03, 0.025, 0.02), 0.0, 0.9, None, 0, {}),
    "candle":     ((0.95, 0.88, 0.75), 0.0, 0.4, None, 0, dict(sheen=0.4)),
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


# ------------------------------------------------------------------ 1. comic Santa
def build_santa(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    prof = [(0.0, 0.0), (0.54, 0.0), (0.64, 0.08), (0.71, 0.30), (0.71, 0.55), (0.63, 0.80), (0.50, 1.00), (0.34, 1.13), (0.0, 1.19)]
    zs = np.array([p[1] for p in prof]); rs = np.array([p[0] for p in prof])
    rz = lambda z: float(np.interp(z, zs[1:], rs[1:]))
    v, f = lathe(prof, 72); add(v, f, "suit")
    # fur hem, fur placket down the front, the black belt and its gold buckle
    v, f = torus(0.60, 0.075, 0.07, 72, 12, lambda u, w: 1 + 0.12 * np.sin(11 * u) * np.sin(3 * w)); v[:, 2] += 0.05; add(v, f, "fur")
    zz = np.linspace(0.08, 1.08, 24)
    path = np.stack([np.zeros_like(zz), [-(rz(z) + 0.012) for z in zz], zz], 1)
    v, f = tube(path, 0.06, 12); v[:, 0] *= 1.3; add(v, f, "fur")
    v, f = torus(0.715, 0.035, 0.075, 72, 10); v[:, 2] += 0.52; add(v, f, "belt")
    yb = -0.76
    for b in (box(-0.13, 0.13, yb - 0.03, yb + 0.02, 0.585, 0.62), box(-0.13, 0.13, yb - 0.03, yb + 0.02, 0.42, 0.455),
              box(-0.13, -0.09, yb - 0.03, yb + 0.02, 0.455, 0.585), box(0.09, 0.13, yb - 0.03, yb + 0.02, 0.455, 0.585)):
        add(b[0], b[1], "gold")
    # head and face
    HC, HR = np.array([0, 0, 1.42]), np.array([0.30, 0.29, 0.30])
    v, f = ell(HC, HR, 4); add(v, f, "skin")
    v, f = ell((0, -0.11, 1.15), (0.34, 0.22, 0.31), 4); v = fluff(v, (0, -0.11, 1.15), 0.025, 11); add(v, f, "fur")
    for s in (-1, 1):
        v, f = ell((0, 0, 0), (0.13, 0.055, 0.055), 3, rotm((0, 1, 0), s * 0.40)); add(v + np.array([s * 0.105, -0.285, 1.335]), f, "fur")
        xs = np.linspace(-0.055, 0.055, 9) + s * 0.11
        zs_ = 1.50 + 0.035 - 11.0 * (xs - s * 0.11) ** 2
        v, f = tube(np.stack([xs, face_on_head(xs, zs_, HC, HR), zs_], 1), 0.014, 8); add(v, f, "eye_dark")
        xs = np.linspace(-0.07, 0.07, 9) + s * 0.12
        zs_ = 1.60 - 5.0 * (xs - s * 0.12) ** 2 + 0.15 * s * (xs - s * 0.12)
        v, f = tube(np.stack([xs, face_on_head(xs, zs_, HC, HR, -0.005), zs_], 1), 0.026, 8); add(v, f, "fur")
        v, f = ell((0, 0, 0), (0.07, 0.015, 0.05), 3, rotm((0, 0, 1), s * 0.55)); add(v + np.array([s * 0.18, -0.245, 1.40]), f, "blush")
    v, f = ell((0, -0.315, 1.42), (0.075, 0.065, 0.065), 3); add(v, f, "nose")
    v, f = ell((0, -0.285, 1.265), (0.075, 0.03, 0.045), 3); add(v, f, "mouth")
    # floppy hat with a fur band and pompom
    v, f = torus(0.25, 0.065, 0.06, 64, 12, lambda u, w: 1 + 0.10 * np.sin(13 * u) * np.sin(3 * w)); v[:, 2] += 1.62; add(v, f, "fur")
    hp = np.array([[0, 0.02, 1.62], [0, 0.03, 1.86], [0.10, 0.07, 2.03], [0.28, 0.10, 2.06], [0.40, 0.08, 1.93]])
    tt = np.linspace(0, 1, 30)
    path = np.stack([np.interp(tt, np.linspace(0, 1, 5), hp[:, k]) for k in range(3)], 1)
    v, f = tube(path, np.interp(tt, [0, 0.25, 0.5, 0.75, 1], [0.25, 0.20, 0.13, 0.07, 0.04]), 24); add(v, f, "suit")
    v, f = ell((0.41, 0.08, 1.86), (0.095, 0.095, 0.095), 3); v = fluff(v, (0.41, 0.08, 1.86), 0.012, 9); add(v, f, "fur")
    # arms: left resting, right raised in a wave
    rest_arm(parts, np.array([-0.45, 0, 1.0]), np.array([-0.70, -0.06, 0.80]), np.array([-0.74, -0.12, 0.58]),
             np.array([-0.75, -0.14, 0.47]), "suit", "belt", "fur", 0.105, (0.10, 0.085, 0.11))
    wave_arm(parts, np.array([0.45, 0, 1.0]), np.array([0.74, -0.08, 1.08]), np.array([0.82, -0.14, 1.40]),
             np.array([0.84, -0.15, 1.52]), rotm((0, 1, 0), -0.40), "suit", "belt", "fur", 0.105, (0.10, 0.08, 0.11))
    for s in (-1, 1):
        v, f = ell((s * 0.25, -0.14, -0.02), (0.15, 0.23, 0.10), 3); add(v, f, "belt")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("santa", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 2. Christmas tree
TIERS = [(0.30, 0.85, 0.95), (0.72, 0.78, 0.77), (1.12, 0.66, 0.57), (1.48, 0.58, 0.37)]


def build_tree(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = lathe([(0.13, 0.05), (0.13, 0.45)], 24); add(v, f, "wood")
    v, f = lathe([(0.0, -0.22), (0.30, -0.22), (0.36, 0.06), (0.40, 0.09), (0.40, 0.12), (0.0, 0.12)], 48); add(v, f, "lacquer")
    v, f = torus(0.385, 0.02, 0.02, 48, 8); v[:, 2] += 0.02; add(v, f, "gold")
    for k, (z0, h, rb) in enumerate(TIERS):
        n = 14
        prof = [(rb * 0.45, z0 + 0.14)] + [(rb * (1 - t) + 0.004, z0 + h * t) for t in np.linspace(0, 1, n) ** 1.1]
        def mod(a, i, k=k):
            m = 1 + 0.03 * math.sin(37 * a + 5 * i + k)
            if i <= 2: return m * (1 + 0.05 * math.cos(11 * a + k)), -0.05 * (0.5 + 0.5 * math.cos(11 * a + k)) * (i > 0)
            return m, 0.0
        v, f = lathe(prof, 132, mod); add(v, f, "needle")
        # a tinsel garland swag round each tier
        a = np.linspace(0, 2 * np.pi, 161)
        zt = z0 + 0.36 * h - 0.06 * np.abs(np.sin(3 * a + k))
        rt = rb * (1 - (zt - z0) / h) + 0.035
        path = np.stack([rt * np.cos(a + k), rt * np.sin(a + k), zt], 1)
        v, f = tube(path, 0.028, 8, cap=False); add(v, f, "tinsel")
        # fairy lights round the scalloped edge and higher up
        for ring, (tf, cnt) in enumerate(((0.10, 13 - 2 * k), (0.62, 9 - 2 * k))):
            for j in range(max(cnt, 4)):
                aa = j / max(cnt, 4) * 2 * np.pi + 0.4 * k + ring
                zz = z0 + h * tf; rr = rb * (1 - tf) + 0.02
                c = (rr * math.cos(aa), rr * math.sin(aa), zz)
                v, f = ell(c, (0.035, 0.035, 0.045), 1); add(v, f, "bulb", centre_aux(v, c))
    # baubles hung over the tiers
    for j in range(34):
        k = int(rng.integers(0, 4)); z0, h, rb = TIERS[k]
        tf = rng.uniform(0.15, 0.55); aa = rng.uniform(0, 2 * np.pi)
        rr = rb * (1 - tf) + 0.05; zz = z0 + h * tf
        c = (rr * math.cos(aa), rr * math.sin(aa), zz)
        s = rng.uniform(0.055, 0.075)
        v, f = ell(c, (s, s, s), 2); add(v, f, "bauble", centre_aux(v, c))
    # the star on top, glowing
    v, f = star_gem(0.24, 0.10, 0.07); v += np.array([0, 0, 2.18]); add(v, f, "star")
    # two presents under the tree
    for (cx, cy, w, hgt, rot) in ((-0.62, -0.22, 0.26, 0.20, 0.4), (0.58, -0.30, 0.22, 0.26, -0.3)):
        R = rotm((0, 0, 1), rot); c = np.array([cx, cy, -0.22 + hgt / 2])
        v, f = box(-w / 2, w / 2, -w / 2, w / 2, -hgt / 2, hgt / 2); add(v @ R.T + c, f, "gift", centre_aux(v, c))
        for bx in (box(-0.025, 0.025, -w / 2 - 0.005, w / 2 + 0.005, -hgt / 2 - 0.005, hgt / 2 + 0.005),
                   box(-w / 2 - 0.005, w / 2 + 0.005, -0.025, 0.025, -hgt / 2 - 0.005, hgt / 2 + 0.005)):
            add(bx[0] @ R.T + c, bx[1], "gold")
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("tree", V_, F_, M_, coll, aux=A_)
    set_flat(ob, ["star", "gift", "gold"])
    return [ob]


# ------------------------------------------------------------------ 3. elf
ELF_BODY = [(0.0, 0.0), (0.44, 0.0), (0.46, 0.08), (0.41, 0.40), (0.35, 0.72), (0.30, 0.95), (0.29, 1.02), (0.21, 1.12), (0.11, 1.16), (0.0, 1.17)]


def build_elf(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = lathe(ELF_BODY, 64); add(v, f, "elf_green")
    # zig-zag red collar, belt with a buckle, gold buttons
    v, f = lathe([(0.12, 1.19), (0.43, 1.07)], 96, lambda a, i: (1.0, -0.10 * abs(math.sin(4 * a)) if i == 1 else 0.0)); add(v, f, "elf_red")
    v, f = lathe([(0.12, 1.185), (0.43, 1.065)], 96, lambda a, i: (1.0, -0.10 * abs(math.sin(4 * a)) - 0.012 if i == 1 else -0.012)); add(v, f, "elf_red")
    v, f = lathe([(0.345, 0.62), (0.375, 0.635), (0.37, 0.73), (0.34, 0.745)], 64, wrap_u=True); add(v, f, "belt")
    yb = -0.385
    for b in (box(-0.08, 0.08, yb - 0.02, yb + 0.02, 0.71, 0.74), box(-0.08, 0.08, yb - 0.02, yb + 0.02, 0.625, 0.655),
              box(-0.08, -0.055, yb - 0.02, yb + 0.02, 0.655, 0.71), box(0.055, 0.08, yb - 0.02, yb + 0.02, 0.655, 0.71)):
        add(b[0], b[1], "gold")
    for z in (0.86, 0.98):
        r = float(np.interp(z, [p[1] for p in ELF_BODY[1:]], [p[0] for p in ELF_BODY[1:]]))
        v, f = ell((0, -r - 0.005, z), (0.035, 0.02, 0.035), 2); add(v, f, "gold")
    # head, big comic eyes, rosy cheeks, smile, pointy ears
    HC, HR = np.array([0, 0, 1.47]), np.array([0.31, 0.29, 0.33])
    v, f = ell(HC, HR, 4); add(v, f, "skin")
    for s in (-1, 1):
        v, f = ell((s * 0.11, -0.255, 1.51), (0.065, 0.035, 0.08), 3); add(v, f, "eye_white")
        v, f = ell((s * 0.10, -0.285, 1.50), (0.038, 0.02, 0.05), 3); add(v, f, "eye_dark")
        v, f = ell((0, 0, 0), (0.05, 0.012, 0.035), 3, rotm((0, 0, 1), s * 0.55)); add(v + np.array([s * 0.19, -0.232, 1.40]), f, "blush")
        ev, ef = lathe([(0.075, 0.0), (0.05, 0.12), (0.0, 0.25)], 16, cap0=True)
        ev = ev * np.array([1.0, 0.45, 1.0])
        add(orient(ev, (s * 1.0, 0.15, 0.55), (s * 0.28, 0.02, 1.47)), ef, "skin")
    xs = np.linspace(-0.10, 0.10, 11); zs = 1.36 + 2.6 * xs ** 2
    v, f = tube(np.stack([xs, face_on_head(xs, zs, HC, HR), zs], 1), 0.014, 8); add(v, f, "mouth")
    v, f = ell((0, -0.30, 1.43), (0.045, 0.04, 0.04), 2); add(v, f, "nose")
    # tall red hat curling over with a gold bell, green fur band
    v, f = torus(0.27, 0.05, 0.05, 64, 10); v[:, 1] *= 0.94; v[:, 2] += 1.68; add(v, f, "elf_green")
    hp = np.array([[0, 0.03, 1.68], [0, 0.06, 1.98], [-0.08, 0.12, 2.22], [-0.25, 0.14, 2.33], [-0.39, 0.10, 2.25]])
    tt = np.linspace(0, 1, 30)
    path = np.stack([np.interp(tt, np.linspace(0, 1, 5), hp[:, k]) for k in range(3)], 1)
    v, f = tube(path, np.interp(tt, [0, 0.25, 0.5, 0.75, 1], [0.29, 0.21, 0.12, 0.06, 0.03]), 24); add(v, f, "elf_red")
    v, f = ell((-0.41, 0.10, 2.19), (0.06, 0.06, 0.06), 2); add(v, f, "gold")
    # arms: left resting, right waving; red cuffs
    rest_arm(parts, np.array([-0.25, 0, 1.03]), np.array([-0.35, -0.03, 0.82]), np.array([-0.38, -0.06, 0.57]),
             np.array([-0.38, -0.07, 0.47]), "elf_green", "skin", "elf_red")
    wave_arm(parts, np.array([0.25, 0, 1.03]), np.array([0.46, -0.06, 1.18]), np.array([0.56, -0.10, 1.50]),
             np.array([0.58, -0.11, 1.61]), rotm((0, 1, 0), -0.38), "elf_green", "skin", "elf_red")
    # curly-toed shoes with bells
    for s in (-1, 1):
        sp = np.array([[s * 0.17, -0.10, 0.04], [s * 0.18, -0.36, 0.04], [s * 0.19, -0.50, 0.10], [s * 0.19, -0.52, 0.20], [s * 0.19, -0.46, 0.24]])
        tt = np.linspace(0, 1, 20)
        path = np.stack([np.interp(tt, np.linspace(0, 1, 5), sp[:, k]) for k in range(3)], 1)
        v, f = tube(path, np.interp(tt, [0, 0.3, 1], [0.11, 0.08, 0.025]), 14); add(v, f, "elf_red")
        v, f = ell(path[-1] + np.array([0, 0.01, -0.03]), (0.04, 0.04, 0.04), 2); add(v, f, "gold")
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("elf", V_, F_, M_, coll, aux=A_)
    return [ob]


# ------------------------------------------------------------------ 4. glass ornament
def build_ornament(coll):
    parts = []
    n = 40
    prof = [(0.80 * math.sin(math.pi * i / (n - 1)) + 0.002, -0.80 * math.cos(math.pi * i / (n - 1))) for i in range(n)]
    v, f = lathe(prof, 96); parts.append((v, f, "glass"))
    v, f = lathe([(0.0, 0.70), (0.19, 0.70), (0.20, 0.76), (0.19, 0.90), (0.0, 0.92)], 48, lambda a, i: (1 + 0.07 * abs(math.cos(8 * a)), 0.0))
    parts.append((v, f, "silver"))
    v, f = torus(0.085, 0.018, 0.018, 32, 8)
    v = v @ rotm((1, 0, 0), math.pi / 2).T + np.array([0, 0, 0.99]); parts.append((v, f, "gold"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("ornament", V_, F_, M_, coll)]


# ------------------------------------------------------------------ 5. wreath with a red bow
def build_wreath(coll):
    parts = []
    def to_front(V): return V @ rotm((1, 0, 0), math.pi / 2).T        # x/y ring -> x/z plane, facing -y
    v, f = torus(0.72, 0.24, 0.20, 160, 22, lambda u, w: 1 + 0.16 * np.sin(41 * u + 3 * w) * np.sin(9 * w) + 0.10 * np.sin(67 * u - 5 * w + 1))
    parts.append((to_front(v), f, "needle"))
    # holly leaves, berry clusters and pinecones round the front
    for j in range(16):
        a = j / 16 * 2 * np.pi + 0.15
        if abs(math.sin(a) + 1) < 0.35: continue                        # leave the bottom for the bow
        c = np.array([0.72 * math.cos(a), 0.72 * math.sin(a), 0.0])
        for lk, da in ((0, -0.18), (1, 0.18)):
            R = rotm((0, 0, 1), a + math.pi / 2 + (0.9 if lk else -0.9))
            lv, lf = ell((0, 0, 0), (0.16, 0.06, 0.018), 2, R)
            lv[:, :2] *= 1 + 0.12 * np.cos(np.arctan2(lv[:, 1], lv[:, 0]) * 7)[:, None]
            lv = lv + c + np.array([0, 0, 0.19])
            parts.append((to_front(lv), lf, "holly"))
        if j % 2 == 0:
            for b in range(3):
                bc = c + np.array([0.04 * math.cos(b * 2.1), 0.04 * math.sin(b * 2.1), 0.24])
                bv, bf = ell(bc, (0.045, 0.045, 0.045), 2); parts.append((to_front(bv), bf, "berry"))
        else:
            pv, pf = lathe([(0.0, -0.11), (0.07, -0.07), (0.085, 0.0), (0.06, 0.07), (0.0, 0.10)], 24,
                           lambda aa, i: (1 + 0.15 * abs(math.sin(5 * aa + i)), 0.0))
            pv = pv @ rotm((0, 0, 1), 0).T
            pv = orient(pv, (math.cos(a + 1.2), math.sin(a + 1.2), 0.3), c + np.array([0, 0, 0.17]))
            parts.append((to_front(pv), pf, "pinecone"))
    # the bow at the bottom: two loops, a knot and two tails
    bc = np.array([0, -0.72, 0.24])
    for s in (-1, 1):
        lv, lf = torus(0.15, 0.045, 0.06, 48, 10)
        lv = lv * np.array([1.0, 0.55, 1.0]) @ rotm((0, 1, 0), math.pi / 2).T  # loop stands in the y/z plane
        lv = lv @ rotm((0, 0, 1), math.pi / 2).T @ rotm((0, 0, 1), s * 0.35).T
        lv = lv + bc + np.array([s * 0.17, 0.02, 0.0])
        parts.append((to_front(lv), lf, "ribbon"))
        tp = np.array([bc + [s * 0.02, -0.02, 0.0], bc + [s * 0.10, -0.22, -0.02], bc + [s * 0.15, -0.40, -0.04]])
        tv, tf = tube(tp, np.array([0.05, 0.055, 0.06]), 12); tv[:, 2] = bc[2] + (tv[:, 2] - bc[2]) * 0.35
        parts.append((to_front(tv), tf, "ribbon"))
    kv, kf = ell(bc + np.array([0, 0, 0.02]), (0.07, 0.06, 0.06), 3); parts.append((to_front(kv), kf, "ribbon"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("wreath", V_, F_, M_, coll)]


# ------------------------------------------------------------------ 6. reindeer (side on, facing +x)
def build_reindeer(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    v, f = ell((0, 0, 0.92), (0.62, 0.30, 0.32), 4); add(v, f, "deer")
    v, f = ell((0.06, 0, 0.80), (0.48, 0.25, 0.22), 3); add(v, f, "deer_light")
    v, f = tube(np.array([[0.40, 0, 1.00], [0.56, 0, 1.25], [0.68, 0, 1.45]]), np.array([0.18, 0.14, 0.12]), 16); add(v, f, "deer")
    v, f = ell((0.80, 0, 1.56), (0.22, 0.15, 0.16), 4, rotm((0, 1, 0), 0.25)); add(v, f, "deer")
    v, f = ell((0.98, 0, 1.50), (0.13, 0.11, 0.10), 3); add(v, f, "deer_light")
    v, f = ell((1.10, 0, 1.53), (0.05, 0.06, 0.045), 2); add(v, f, "nose_black")
    v, f = tube(np.array([[0.98, -0.095, 1.45], [1.03, -0.085, 1.44], [1.07, -0.07, 1.46]]), 0.010, 6); add(v, f, "mouth")
    for s in (-1, 1):
        v, f = ell((0.87, s * 0.105, 1.63), (0.065, 0.045, 0.075), 3); add(v, f, "eye_white")
        v, f = ell((0.905, s * 0.135, 1.625), (0.032, 0.02, 0.042), 2); add(v, f, "eye_dark")
        v, f = ell((0, 0, 0), (0.05, 0.03, 0.12), 2, rotm((1, 0, 0), -s * 0.9) @ rotm((0, 1, 0), -0.4)); add(v + np.array([0.68, s * 0.15, 1.70]), f, "deer")
        # antlers: a curved beam with two tines
        beam = np.array([[0.68, s * 0.08, 1.68], [0.64, s * 0.20, 1.93], [0.52, s * 0.29, 2.13], [0.40, s * 0.30, 2.26]])
        tt = np.linspace(0, 1, 16)
        bp = np.stack([np.interp(tt, np.linspace(0, 1, 4), beam[:, k]) for k in range(3)], 1)
        v, f = tube(bp, np.linspace(0.038, 0.02, 16), 10); add(v, f, "antler")
        for p0, p1 in (((0.645, s * 0.19, 1.90), (0.78, s * 0.24, 2.04)), ((0.53, s * 0.285, 2.11), (0.62, s * 0.34, 2.30))):
            v, f = tube(np.array([p0, (np.array(p0) + np.array(p1)) / 2 + np.array([0.01, 0, 0.02]), p1]), np.array([0.03, 0.025, 0.016]), 8); add(v, f, "antler")
    # legs; the prance swings the front pair one way and the back pair the other about the hips
    for hx, kx, sgn in ((0.40, 0.44, 1), (-0.40, -0.34, -1)):
        for s in (-1, 1):
            hip = np.array([hx, s * 0.15, 0.88])
            path = np.array([hip, [kx, s * 0.15, 0.45], [hx, s * 0.15, 0.10]])
            v, f = tube(path, np.array([0.10, 0.065, 0.055]), 12)
            R = rotm((0, 1, 0), -0.42 * sgn)
            add(v, f, "deer", (v - hip) @ R.T + hip - v)
            hv, hf = ell((hx + 0.01, s * 0.15, 0.06), (0.07, 0.065, 0.05), 2)
            add(hv, hf, "nose_black", (hv - hip) @ R.T + hip - hv)
    v, f = ell((-0.63, 0, 1.06), (0.08, 0.07, 0.10), 2, rotm((0, 1, 0), 0.5)); add(v, f, "deer_light")
    # red harness collar with gold sleigh bells, and a red girth strap with bells
    nc, nd = np.array([0.50, 0, 1.15]), np.array([0.16, 0, 0.25])
    cv, cf = torus(0.165, 0.025, 0.04, 48, 8); add(orient(cv, nd, nc), cf, "harness")
    for j, a in enumerate((-0.9, -0.3, 0.3, 0.9)):
        add(*ell(nc + np.array([0.10 * math.cos(a) - 0.06, 0.17 * math.sin(a), -0.12 + 0.05 * abs(a)]), (0.04, 0.04, 0.04), 2), "gold")
    a = np.linspace(0, 2 * np.pi, 65)
    gp = np.stack([np.full_like(a, 0.10), 0.315 * np.cos(a), 0.92 + 0.335 * np.sin(a)], 1)
    v, f = tube(gp, 0.04, 10, cap=False); add(v, f, "harness")
    for s in (-1, 1):
        add(*ell((0.10, s * 0.33, 0.92), (0.05, 0.03, 0.05), 2), "gold")
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("reindeer", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 7. Santa's sleigh with a sack of toys (side on, facing +x)
def build_sleigh(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    prof = chaikin([(-1.00, 0.20), (0.55, 0.20), (0.90, 0.32), (1.05, 0.60), (1.02, 0.88), (0.88, 0.98), (0.76, 0.90),
                    (0.80, 0.72), (0.62, 0.56), (0.20, 0.52), (-0.25, 0.58), (-0.62, 0.70), (-0.80, 1.02),
                    (-0.98, 1.12), (-1.08, 0.95), (-1.08, 0.40)], 3)
    n = len(prof); W = 0.42
    V = [(x, -W, z) for x, z in prof] + [(x, W, z) for x, z in prof]
    F = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    add(np.array(V), F, "lacquer")
    for y in (-W, W):
        add(np.array([(x, y, z) for x, z in prof]), [tuple(range(n))], "lacquer")
        tp = np.array([(x, y * 1.02, z) for x, z in prof] + [(prof[0][0], y * 1.02, prof[0][1])])
        v, f = tube(tp, 0.028, 8, cap=False); add(v, f, "gold")
        # a gold scroll on each side near the front
        th = np.linspace(0, 3.2 * np.pi, 60); rr = 0.13 * (1 - th / (3.4 * np.pi))
        sp = np.stack([0.80 + rr * np.cos(th), np.full_like(th, y * 1.03), 0.58 + rr * np.sin(th)], 1)
        v, f = tube(sp, 0.018, 8); add(v, f, "gold")
        sp = np.stack([-0.62 + 0.7 * rr * np.cos(-th), np.full_like(th, y * 1.03), 0.44 + 0.7 * rr * np.sin(-th)], 1)
        v, f = tube(sp, 0.016, 8); add(v, f, "gold")
    # green velvet seat cushion
    v, f = ell((-0.30, 0, 0.64), (0.42, 0.38, 0.08), 3); add(v, f, "elf_green")
    # gold runners curling up at the front, on struts
    for y in (-0.33, 0.33):
        rp = chaikin([(-1.18, y, 0.10), (-1.05, y, 0.0), (0.80, y, 0.0), (1.12, y, 0.10), (1.24, y, 0.33), (1.15, y, 0.47), (1.03, y, 0.38)], 3, closed=False)
        v, f = tube(rp, 0.035, 10); add(v, f, "gold")
        for x in (-0.70, 0.0, 0.60):
            v, f = tube(np.array([[x, y, 0.0], [x, y, 0.22]]), 0.025, 8); add(v, f, "gold")
    # the sack of toys, tied with gold cord, presents and a candy cane poking out
    sc = np.array([-0.50, 0.0, 1.05])
    v, f = ell(sc, (0.42, 0.36, 0.48), 4); v = fluff(v, sc, 0.03, 6); add(v, f, "sack")
    v, f = ell(sc + [0, 0, 0.53], (0.13, 0.13, 0.10), 3); add(v, f, "sack")
    v, f = torus(0.11, 0.025, 0.025, 32, 8); v += sc + [0, 0, 0.46]; add(v, f, "gold")
    for (c, w, h, rz, rx) in (((-0.02, -0.12, 0.86), 0.30, 0.24, 0.5, 0.15), ((0.30, 0.14, 0.78), 0.24, 0.30, -0.3, -0.1), ((-0.20, 0.0, 1.32), 0.22, 0.18, 0.9, 0.3)):
        R = rotm((0, 0, 1), rz) @ rotm((1, 0, 0), rx); c = np.array(c)
        v, f = box(-w / 2, w / 2, -w / 2, w / 2, -h / 2, h / 2); add(v @ R.T + c, f, "gift", centre_aux(v, c))
        for bx in (box(-0.025, 0.025, -w / 2 - 0.006, w / 2 + 0.006, -h / 2 - 0.006, h / 2 + 0.006),
                   box(-w / 2 - 0.006, w / 2 + 0.006, -0.025, 0.025, -h / 2 - 0.006, h / 2 + 0.006)):
            add(bx[0] @ R.T + c, bx[1], "gold")
        for s in (-1, 1):
            lv, lf = ell((s * 0.05, 0, h / 2 + 0.03), (0.06, 0.02, 0.035), 2, rotm((0, 1, 0), s * 0.5)); add(lv @ R.T + c, lf, "gold")
    hook = np.linspace(0, np.pi, 16)
    cp = np.vstack([np.stack([np.full(12, -0.05), np.full(12, 0.25), np.linspace(0.70, 1.45, 12)], 1),
                    np.stack([-0.05 + 0.10 - 0.10 * np.cos(hook), np.full(16, 0.25), 1.45 + 0.10 * np.sin(hook)], 1)])
    v, f = tube(cp, 0.035, 12); add(v, f, "candy")
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("sleigh", V_, F_, M_, coll, aux=A_)
    set_flat(ob, ["gift"])
    return [ob]


# ------------------------------------------------------------------ 8. decorated chimney hearth
def flame(c, h, r):
    n = 20
    prof = [(r * math.sin(math.pi * min(1.0, t * 1.6)) ** 0.6 * (1 - t) ** 0.8 + 0.003, h * t) for t in np.linspace(0, 1, n)]
    v, f = lathe(prof, 20, lambda a, i: (1 + 0.15 * math.sin(3 * a + i * 0.7), 0.0), cap0=True)
    w = np.clip(v[:, 2] / h, 0, 1)
    v = v + np.asarray(c, float)
    return v, f, np.stack([w, np.zeros_like(w), np.zeros_like(w)], 1)


def build_hearth(coll):
    parts = []
    def add(v, f, m, aux=None): parts.append((v, f, m, zeros(v) if aux is None else aux))
    for b in (box(-1.0, -0.55, 0.0, 0.55, 0.05, 1.10), box(0.55, 1.0, 0.0, 0.55, 0.05, 1.10), box(-0.55, 0.55, 0.0, 0.55, 0.95, 1.10),
              box(-0.85, 0.85, 0.05, 0.55, 1.22, 2.35)):
        add(b[0], b[1], "brick")
    v, f = box(-0.56, 0.56, 0.40, 0.56, 0.05, 0.96); add(v, f, "soot")
    v, f = box(-1.25, 1.25, -0.45, 0.55, -0.08, 0.05); add(v, f, "stone")
    v, f = box(-1.28, 1.28, -0.24, 0.56, 1.10, 1.22); add(v, f, "wood")
    v, f = box(-0.90, 0.90, 0.04, 0.56, 2.35, 2.45); add(v, f, "stone")
    # logs, a glowing ember bed and the flames
    for p0, p1 in (((-0.42, 0.00, 0.13), (0.40, 0.22, 0.15)), ((0.42, 0.02, 0.13), (-0.38, 0.24, 0.19))):
        v, f = tube(np.array([p0, p1]), 0.075, 14); add(v, f, "ember")
    v, f = ell((0, 0.14, 0.07), (0.46, 0.22, 0.05), 3); add(v, f, "ember")
    for (x, y, h, r) in ((-0.22, 0.10, 0.50, 0.13), (0.0, 0.08, 0.70, 0.16), (0.22, 0.12, 0.55, 0.13), (-0.10, 0.20, 0.42, 0.10),
                         (0.12, 0.22, 0.45, 0.10), (-0.34, 0.16, 0.30, 0.08), (0.34, 0.18, 0.32, 0.08)):
        v, f, a = flame((x, y, 0.12), h, r); add(v, f, "fire", a)
    # four knitted stockings with fur cuffs hanging from the mantel, red and green
    for j, (x, d) in enumerate(((-1.08, -1), (-0.70, -1), (0.70, 1), (1.08, 1))):
        sp = np.array([[x, -0.30, 1.08], [x, -0.30, 0.74], [x + d * 0.05, -0.30, 0.60], [x + d * 0.17, -0.30, 0.57]])
        tt = np.linspace(0, 1, 14)
        path = np.stack([np.interp(tt, np.linspace(0, 1, 4), sp[:, k]) for k in range(3)], 1)
        v, f = tube(path, np.interp(tt, [0, 0.6, 0.85, 1], [0.085, 0.09, 0.092, 0.07]), 16)
        v[:, 1] = -0.30 + (v[:, 1] + 0.30) * 0.55
        add(v, f, "stocking" if j % 2 == 0 else "elf_green")
        v, f = tube(np.array([[x, -0.30, 1.11], [x, -0.30, 0.97]]), 0.10, 16); v[:, 1] = -0.30 + (v[:, 1] + 0.30) * 0.6
        v = fluff(v, (x, -0.30, 1.04), 0.008, 14); add(v, f, "fur")
    # a pine garland with fairy lights swagged along the mantel, candles at each end
    u = np.linspace(0, 1, 140)
    gx = -1.26 + 2.52 * u; gz = 1.13 - 0.09 * np.abs(np.sin(2.5 * np.pi * u))
    v, f = tube(np.stack([gx, np.full_like(gx, -0.25), gz], 1), 0.055 * (1 + 0.3 * np.sin(u * 190)), 10); add(v, f, "needle")
    for j in range(15):
        uu = (j + 0.5) / 15
        c = (-1.26 + 2.52 * uu, -0.31, 1.13 - 0.09 * abs(math.sin(2.5 * math.pi * uu)) - 0.03)
        v, f = ell(c, (0.03, 0.03, 0.04), 1); add(v, f, "bulb", centre_aux(v, c))
    for x in (-1.12, 1.12):
        v, f = lathe([(0.0, 1.22), (0.055, 1.22), (0.055, 1.52), (0.0, 1.53)], 20); v += np.array([x, 0.18, 0]); add(v, f, "candle")
        v, f, a = flame((x, 0.18, 1.53), 0.13, 0.03); add(v, f, "fire", a)
    # a small wreath on the chimney breast
    v, f = torus(0.27, 0.085, 0.07, 72, 12, lambda uu, w: 1 + 0.18 * np.sin(31 * uu + 2 * w) * np.sin(7 * w))
    v = v @ rotm((1, 0, 0), math.pi / 2).T + np.array([0, -0.02, 1.82]); add(v, f, "needle")
    for j in range(8):
        a = j / 8 * 2 * np.pi + 0.3
        c = (0.27 * math.cos(a), -0.10, 1.82 + 0.27 * math.sin(a))
        v, f = ell(c, (0.035, 0.035, 0.035), 2); add(v, f, "berry")
    for s in (-1, 1):
        v, f = ell((s * 0.09, -0.10, 1.55), (0.09, 0.04, 0.06), 3, rotm((0, 1, 0), s * 0.4)); add(v, f, "ribbon")
    v, f = ell((0, -0.11, 1.55), (0.045, 0.04, 0.04), 2); add(v, f, "ribbon")
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("hearth", V_, F_, M_, coll, aux=A_)
    set_flat(ob, ["brick", "stone", "wood", "soot"])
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
    builders = [("santa", build_santa, "vector"), ("tree", build_tree, "raw"), ("elf", build_elf, "vector"),
                ("ornament", build_ornament, "none"), ("wreath", build_wreath, "none"), ("reindeer", build_reindeer, "vector"),
                ("sleigh", build_sleigh, "raw"), ("hearth", build_hearth, "raw")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    extra = {"santa_wave": offset_copy(made["santa"][0], "santa_wave", lambda me, co: morph(me, co, 1.0)),
             "reindeer_prance": offset_copy(made["reindeer"][0], "reindeer_prance", lambda me, co: morph(me, co, 1.0))}
    order = [made["santa"][0], extra["santa_wave"], made["tree"][0], made["elf"][0], made["ornament"][0], made["wreath"][0],
             made["reindeer"][0], extra["reindeer_prance"], made["sleigh"][0], made["hearth"][0]]
    sp = 2.7
    for i, ob in enumerate(order):
        zs = np.array([v.co.z for v in ob.data.vertices])
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, -(zs.max() + zs.min()) / 2)
        if ob.name.startswith(("santa", "elf")): ob.rotation_euler = (0, 0, math.radians(-12))
        if ob.name.startswith(("reindeer", "sleigh")): ob.rotation_euler = (0, 0, math.radians(-20))
    sc = setup_render(3400, 600, int(os.environ.get("JOLLY_SAMPLES", "48")))
    sc.world.node_tree.nodes["Background"].inputs[0].default_value = (0.01, 0.05, 0.02, 1)
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.95, 0.90), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (1.0, 0.25, 0.2), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 5000, (0.3, 1.0, 0.4), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.8, 0.8, 0.9), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "jolly_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        hero = made["santa"][0]
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not hero
        hero.location = (0, 0, -0.95); hero.rotation_euler = (0, 0, math.radians(-12))
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 2.35; sc.camera.location = (0, -20, 0.02)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
