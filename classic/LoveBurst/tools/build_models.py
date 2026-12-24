"""Builds the Love Burst models in Blender and packs them for the screensaver.

Run:  blender -b --factory-startup --python tools/build_models.py -- [--render] [--icon]

Every model is modelled procedurally here (bpy + bmesh + numpy), so the whole set can be rebuilt and tweaked.
Outputs
  saver/assets/<kind>.mesh   gzip( 'LOVM' | int32 nverts | float32 norm | float32[n*10] pos3 nrm3 aux3 mat1 )
                             screensaver axes: x right, y up, +z towards the viewer (Blender: x, z, -y)
  models/love_models.blend   the scene, with HDR (emissive / Cycles) materials
  models/preview.exr|png     a Cycles render of the line-up (EXR keeps the HDR highlights)
  models/icon.png            256 px heart for the app icon (--icon)

aux per kind: heart = centre of the shard the vertex belongs to (for the burst), lips = offset to the
kiss pucker pose, rose = (height along petal, petal index 0..1, 0), others = 0.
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
rng = np.random.default_rng(14)

# global material codes shared with the screensaver's shader
MAT = dict(shell=0, inner=1, lipstick=2, mouth=3, petal=4, green=5, gold=6, diamond=7,
           paper=8, wax=9, arrowhead=10, feather=11, foil=12, ribbon=13)
# Cycles look of each material: base colour, metallic, roughness, emission colour, emission strength, extras
LOOK = {
    "shell":     ((0.80, 0.015, 0.06), 0.0, 0.14, None, 0, dict(coat=1.0)),
    "inner":     ((1.0, 0.45, 0.6), 0.0, 0.5, (1.0, 0.35, 0.55), 14.0, {}),
    "lipstick":  ((0.62, 0.01, 0.05), 0.0, 0.22, None, 0, dict(coat=0.7)),
    "mouth":     ((0.04, 0.0, 0.01), 0.0, 0.6, None, 0, {}),
    "petal":     ((0.55, 0.008, 0.04), 0.0, 0.45, None, 0, dict(sheen=0.6)),
    "green":     ((0.04, 0.22, 0.05), 0.0, 0.45, None, 0, {}),
    "gold":      ((1.0, 0.72, 0.30), 1.0, 0.16, None, 0, {}),
    "diamond":   ((1.0, 1.0, 1.0), 0.0, 0.0, None, 0, dict(transmission=1.0, ior=2.42)),
    "paper":     ((0.90, 0.84, 0.74), 0.0, 0.75, None, 0, {}),
    "wax":       ((0.55, 0.015, 0.035), 0.0, 0.28, None, 0, dict(coat=0.5)),
    "arrowhead": ((1.0, 0.28, 0.48), 1.0, 0.14, None, 0, {}),
    "feather":   ((0.97, 0.86, 0.92), 0.0, 0.7, None, 0, dict(sheen=0.8)),
    "foil":      ((1.0, 0.42, 0.68), 1.0, 0.07, None, 0, {}),
    "ribbon":    ((1.0, 0.18, 0.48), 0.3, 0.32, None, 0, {}),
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


def heart2d(n=96, s=1.0):
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    x = 16 * np.sin(t) ** 3
    y = 13 * np.cos(t) - 5 * np.cos(2 * t) - 2 * np.cos(3 * t) - np.cos(4 * t)
    return np.stack([x, y + 2.5], 1) / 17.0 * s


# ------------------------------------------------------------------ the classic implicit 3D heart
def heart_f(x, y, z):
    a = x * x + 2.25 * y * y + z * z - 1
    return a ** 3 - x * x * z ** 3 - 0.1125 * y * y * z ** 3


def heart_bm(sub, depth=1.0):
    """icosphere whose vertices are pushed out along their rays onto the heart surface"""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    D = np.array([v.co[:] for v in bm.verts]); D /= np.linalg.norm(D, axis=1)[:, None]
    c = np.array([0, 0, 0.12])
    rs = np.linspace(0.01, 2.4, 300)
    P = c + rs[:, None, None] * D[None]
    f = heart_f(P[..., 0], P[..., 1] / depth, P[..., 2])
    idx = np.argmax(f > 0, axis=0)
    lo, hi = rs[idx - 1], rs[idx]
    for _ in range(40):
        mid = (lo + hi) / 2; Q = c + mid[:, None] * D
        ins = heart_f(Q[:, 0], Q[:, 1] / depth, Q[:, 2]) < 0
        lo = np.where(ins, mid, lo); hi = np.where(ins, hi, mid)
    P = c + lo[:, None] * D
    for v, p in zip(bm.verts, P): v.co = p
    return bm


def islands_bm(bm):
    seen, out = set(), []
    for f in bm.faces:
        if f.index in seen: continue
        stack, isl = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop(); isl.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen: seen.add(h.index); stack.append(h)
        out.append(isl)
    return out


# ------------------------------------------------------------------ 1. bursting heart
def build_heart(coll):
    bm = heart_bm(5)
    bm.faces.ensure_lookup_table(); bm.faces.index_update()
    # ~30 shards: Voronoi cells of jittered Fibonacci points on the sphere of directions
    K = 30
    i = np.arange(K) + 0.5
    phi = np.arccos(1 - 2 * i / K); th = np.pi * (1 + 5 ** 0.5) * i
    S = np.stack([np.cos(th) * np.sin(phi), np.sin(th) * np.sin(phi), np.cos(phi)], 1) + rng.normal(0, 0.12, (K, 3))
    S /= np.linalg.norm(S, axis=1)[:, None]
    cen = np.array([f.calc_center_median()[:] for f in bm.faces]) - np.array([0, 0, 0.12])
    cen /= np.linalg.norm(cen, axis=1)[:, None]
    cell = np.argmax(cen @ S.T, axis=1)
    edges = [e for e in bm.edges if len(e.link_faces) == 2 and cell[e.link_faces[0].index] != cell[e.link_faces[1].index]]
    bmesh.ops.split_edges(bm, edges=edges)
    bm.faces.index_update()
    for isl in islands_bm(bm):                     # leave hairline cracks between the shards
        vs = {v for f in isl for v in f.verts}
        c = sum((v.co for v in vs), vs.__iter__().__next__().co * 0) / len(vs)
        for v in vs: v.co = c + (v.co - c) * 0.99
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("heart"); bm.to_mesh(me); bm.free()
    me.materials.append(material("shell")); me.materials.append(material("inner"))
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    ob = bpy.data.objects.new("heart", me); coll.objects.link(ob)
    sol = ob.modifiers.new("shell", "SOLIDIFY")
    sol.thickness = 0.085; sol.offset = -1; sol.use_rim = True; sol.use_even_offset = True
    sol.material_offset = 1; sol.material_offset_rim = 1
    return [ob]


# ------------------------------------------------------------------ 2. exaggerated kissing lips
def build_lips(coll):
    U, V = 121, 56
    us = np.linspace(-1, 1, U) * 0.985
    vs = np.linspace(0, 2 * np.pi, V, endpoint=False)
    parts = []
    for upper in (True, False):
        uu, vv = np.meshgrid(us, vs, indexing="ij")
        base = 1 - uu * uu
        seam = 0.06 * uu * uu
        if upper:
            H = 0.44 * base ** 0.75 * (1 - 0.40 * np.exp(-(uu / 0.15) ** 2)); A = 0.30 * base ** 0.5
            z0, sg = seam + 0.016, 1
        else:
            H = 0.58 * base ** 0.7; A = 0.37 * base ** 0.5
            z0, sg = seam - 0.016, -1
        s = 0.5 - 0.5 * np.cos(vv); sv = np.sin(vv)
        x = uu * (1 + 0.04 * np.sin(np.pi * s))
        z = z0 + sg * H * s
        bulge = np.sin(np.pi * np.clip(s * 0.9 + 0.08, 0, 1)) ** 0.35        # fullest just off the seam
        y = np.where(sv > 0, -A * sv * bulge, -0.35 * A * sv)
        P = np.stack([x, y, z], -1).reshape(-1, 3)
        # kiss pucker: corners pull in, everything pushes forward, the middle rounds into an "o"
        b = base.ravel(); svr = sv.ravel(); sr = s.ravel()
        d = np.stack([-0.44 * P[:, 0],
                      -(0.40 * b + 0.06) - 0.10 * np.maximum(svr, 0) * b,
                      0.07 * P[:, 2] + sg * 0.05 * np.exp(-(uu.ravel() / 0.32) ** 2) * (1 - sr)], 1)
        F = grid_faces(U, V, wrap_v=True)
        Pl = list(P); Dl = list(d)
        for end in (0, U - 1):                       # close the tube ends at the corners
            c = len(Pl); Pl.append(P[end * V:(end + 1) * V].mean(0)); Dl.append(d[end * V:(end + 1) * V].mean(0))
            for j in range(V):
                a, bb = end * V + j, end * V + (j + 1) % V
                F.append((c, bb, a) if end == 0 else (c, a, bb))
        parts.append((np.array(Pl), F, "lipstick", np.array(Dl)))
    # dark mouth behind the parting
    t = np.linspace(0, 2 * np.pi, 48, endpoint=False)
    md = np.stack([0.88 * np.cos(t), np.full_like(t, 0.07), 0.06 * (0.88 * np.cos(t)) ** 2 + 0.12 * np.sin(t)], 1)
    md = np.vstack([md, [[0, 0.07, 0.0]]])
    mf = [(48, j, (j + 1) % 48) for j in range(48)]
    mdd = np.stack([-0.44 * md[:, 0], np.full(len(md), -0.30), np.zeros(len(md))], 1)
    parts.append((md, mf, "mouth", mdd))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("lips", V_, F_, M_, coll, aux=A_)]


# ------------------------------------------------------------------ 3. rose
def petal(k, phi, na=13, nb=12, green=False):
    if green:
        r0, h, alpha, tau, curl, z0 = 0.30, 0.42, 0.16, 2.05, 0.05, 0.02
    else:
        r0 = 0.05 + 0.26 * k ** 0.9
        h = 0.40 + 0.26 * k
        alpha = 1.45 - 0.62 * k
        tau = 0.06 + 1.10 * k ** 1.7
        curl = 0.04 + 0.30 * k ** 2
        z0 = 0.12 - 0.16 * k
    aa, bb = np.meshgrid(np.linspace(-1, 1, na), np.linspace(0, 1, nb), indexing="ij")
    w = np.sin(np.pi * (0.16 + 0.70 * bb)) ** 0.8
    if green: w = (1 - bb) ** 0.6 * 0.9 + 0.1
    th = phi + aa * alpha * w
    bh = bb * (1 - 0.10 * aa * aa)
    R = r0 + bh * h * np.sin(tau) + curl * bh ** 3 + 0.06 * aa * aa * bb ** 2 * k
    z = z0 + bh * h * np.cos(tau) - 0.3 * curl * bh ** 3
    P = np.stack([R * np.cos(th), R * np.sin(th), z], -1).reshape(-1, 3)
    aux = np.stack([bb.ravel(), np.full(bb.size, k), np.zeros(bb.size)], 1)
    return P, grid_faces(na, nb), aux


def build_rose(coll):
    parts = []
    N = 26
    for i in range(N):
        k = i / (N - 1)
        P, F, A = petal(k, i * 2.39996)
        parts.append((P, F, "petal", A))
    for i in range(5):
        P, F, A = petal(0, i * 1.2566 + 0.3, green=True)
        parts.append((P, F, "green", A))
    # head: shrink and tilt towards the viewer (-y) so you look into the bloom
    hv, hf, hm, ha = merge(parts)
    hv *= 0.62
    tilt = math.radians(32)
    Rx = np.array([[1, 0, 0], [0, math.cos(tilt), -math.sin(tilt)], [0, math.sin(tilt), math.cos(tilt)]])
    hv = hv @ Rx.T + np.array([0, 0, 0.55])
    # stem, thorns and a leaf
    zz = np.linspace(0.55, -1.25, 40)
    stem = np.stack([0.06 * np.sin((zz - 0.55) * 1.9), 0.04 * np.sin(zz * 1.3), zz], 1)
    sv, sf = tube(stem, 0.034, 10)
    parts2 = [(hv, hf, hm, ha), (sv, sf, "green")]
    for zt, ang in ((-0.05, 0.4), (-0.55, 2.6), (-0.95, 4.4)):
        j = np.argmin(abs(zz - zt)); p = stem[j]
        d = np.array([math.cos(ang), math.sin(ang), 0.35]); d /= np.linalg.norm(d)
        tv, tf = tube(np.array([p, p + d * 0.06, p + d * 0.12]), np.array([0.018, 0.009, 0.001]), 8)
        parts2.append((tv, tf, "green"))
    la, lb = np.meshgrid(np.linspace(0, 1, 16), np.linspace(-1, 1, 9), indexing="ij")
    width = 0.17 * np.sin(np.pi * la) ** 0.8
    p0 = stem[np.argmin(abs(zz + 0.45))]
    lx = p0[0] + la * 0.52; lz = p0[2] + la * 0.20 - 0.22 * la ** 2 + lb * width * 0.8
    ly = -lb * width * 0.55 + 0.5 * lb ** 2 * width - 0.03 * la
    parts2.append((np.stack([lx, ly, lz], -1).reshape(-1, 3), grid_faces(16, 9), "green"))
    V_, F_, M_, A_ = merge(parts2)
    return [make_obj("rose", V_, F_, M_, coll, aux=A_, recalc=False)]


# ------------------------------------------------------------------ 4. diamond ring
def build_ring(coll):
    R, rr, ry = 0.60, 0.07, 0.115
    ps = np.linspace(0, 2 * np.pi, 96, endpoint=False); ss = np.linspace(0, 2 * np.pi, 20, endpoint=False)
    pp, sg = np.meshgrid(ps, ss, indexing="ij")
    radial = np.where(np.cos(sg) > 0, rr * np.cos(sg), 0.45 * rr * np.cos(sg))   # comfort-fit, flatter inside
    d = np.stack([np.sin(pp), np.zeros_like(pp), np.cos(pp)], -1)
    band = (d * (R + radial)[..., None] + np.stack([0 * pp, ry * np.sin(sg), 0 * pp], -1)).reshape(-1, 3)
    parts = [(band, grid_faces(96, 20, wrap_v=True, wrap_u=True), "gold")]
    top = R + rr
    zg, rg = top + 0.30, 0.30
    # brilliant-ish cut: table octagon, crown, 2-row girdle, pavilion to the culet
    a16 = np.arange(16) * np.pi / 8; a8 = np.arange(8) * np.pi / 4
    T = np.stack([0.17 * np.cos(a8), 0.17 * np.sin(a8), np.full(8, zg + 0.115)], 1)
    G1 = np.stack([rg * np.cos(a16), rg * np.sin(a16), np.full(16, zg + 0.012)], 1)
    G0 = np.stack([rg * np.cos(a16), rg * np.sin(a16), np.full(16, zg - 0.012)], 1)
    Pm = np.stack([0.16 * np.cos(a8 + np.pi / 8), 0.16 * np.sin(a8 + np.pi / 8), np.full(8, zg - 0.15)], 1)
    C = np.array([[0, 0, top + 0.005]])
    Vd = np.vstack([T, G1, G0, Pm, C]); t0, g1, g0, pm, cu = 0, 8, 24, 40, 48
    Fd = [tuple(range(8))]
    for k in range(8):
        a, b, c = g1 + 2 * k, g1 + 2 * k + 1, g1 + (2 * k + 2) % 16
        Fd += [(a, b, t0 + k), (b, c, t0 + (k + 1) % 8), (t0 + k, b, t0 + (k + 1) % 8)]
    for j in range(16):
        Fd.append((g0 + j, g0 + (j + 1) % 16, g1 + (j + 1) % 16, g1 + j))
    for k in range(8):
        a, b, c = g0 + 2 * k, g0 + 2 * k + 1, g0 + (2 * k + 2) % 16
        Fd += [(a, b, pm + k), (b, c, pm + k), (pm + k, c, pm + (k + 1) % 8), (pm + k, pm + (k + 1) % 8, cu)]
    parts.append((Vd, Fd, "diamond"))
    # four claw prongs and a basket ring
    for k in range(4):
        a = np.pi / 4 + k * np.pi / 2
        c, s = math.cos(a), math.sin(a)
        path = np.array([[0.07 * c, 0.07 * s, top - 0.02], [0.17 * c, 0.17 * s, top + 0.12], [0.27 * c, 0.27 * s, zg - 0.06],
                         [0.315 * c, 0.315 * s, zg + 0.03], [0.27 * c, 0.27 * s, zg + 0.09]])
        tv, tf = tube(path, np.array([0.03, 0.026, 0.024, 0.022, 0.016]), 10)
        parts.append((tv, tf, "gold"))
    bt = np.linspace(0, 2 * np.pi, 33)
    basket = np.stack([0.19 * np.cos(bt), 0.19 * np.sin(bt), np.full_like(bt, top + 0.14)], 1)
    tv, tf = tube(basket[:-1].tolist() + [basket[0]], 0.016, 8, cap=False)
    parts.append((tv, tf, "gold"))
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("ring", V_, F_, M_, coll)
    me = ob.data
    dia = me.materials.find("diamond")
    me.polygons.foreach_set("use_smooth", [p.material_index != dia for p in me.polygons])
    return [ob]


# ------------------------------------------------------------------ 5. love letter with a wax seal
def build_letter(coll):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(1.62, 0.05, 1.06), verts=bm.verts)
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.018, segments=2, affect="EDGES", profile=0.5)
    me = bpy.data.meshes.new("env"); bm.to_mesh(me); bm.free()
    Vb = np.array([v.co[:] for v in me.vertices]); Fb = [tuple(p.vertices) for p in me.polygons]
    bpy.data.meshes.remove(me)
    parts = [(Vb, Fb, "paper")]
    W, Hh, fy = 0.80, 0.52, -0.025
    for poly, y1 in (([(-W, Hh), (-W, -Hh), (-0.04, -0.02)], fy - 0.006),
                     ([(W, -Hh), (W, Hh), (0.04, -0.02)], fy - 0.006),
                     ([(-W, -Hh), (W, -Hh), (0, 0.04)], fy - 0.011),
                     ([(W, Hh), (-W, Hh), (0, -0.13)], fy - 0.02)):
        v, f = prism(poly, fy, y1); parts.append((v, f, "paper"))
    # wax blob: wobbly disc, slightly domed, at the flap tip
    t = np.linspace(0, 2 * np.pi, 64, endpoint=False)
    rad = 0.205 * (1 + 0.05 * np.sin(7 * t) + 0.03 * np.sin(13 * t + 1))
    cz = -0.12
    rings = []
    for k, (rf, yy) in enumerate(((1.0, -0.046), (1.0, -0.075), (0.92, -0.092), (0.6, -0.1))):
        rings.append(np.stack([rad * rf * np.cos(t), np.full_like(t, yy), cz + rad * rf * np.sin(t)], 1))
    Vs = np.vstack(rings + [[[0, -0.1, cz]], [[0, -0.046, cz]]])
    Fs = grid_faces(4, 64, wrap_v=True)
    for j in range(64):
        Fs.append((4 * 64, 3 * 64 + j, 3 * 64 + (j + 1) % 64))
        Fs.append((4 * 64 + 1, (j + 1) % 64, j))
    parts.append((Vs, Fs, "wax"))
    hp = heart2d(64, 0.13) + np.array([0, cz])
    v, f = prism(hp[::-1], -0.098, -0.118); parts.append((v, f, "gold"))
    V_, F_, M_, A_ = merge(parts)
    ob = make_obj("letter", V_, F_, M_, coll, smooth=False)
    me = ob.data; wax = me.materials.find("wax")
    me.polygons.foreach_set("use_smooth", [p.material_index == wax for p in me.polygons])
    return [ob]


# ------------------------------------------------------------------ 6. Cupid's arrow
def build_arrow(coll):
    parts = []
    xs = np.linspace(-0.98, 0.66, 30)
    sv, sf = tube(np.stack([xs, 0 * xs, 0 * xs], 1), 0.028, 12)
    parts.append((sv, sf, "gold"))
    # puffy heart arrowhead, tip pointing along +x
    bm = heart_bm(4, depth=0.42)
    me = bpy.data.meshes.new("hh"); bm.to_mesh(me); bm.free()
    H = np.array([v.co[:] for v in me.vertices]); HF = [tuple(p.vertices) for p in me.polygons]
    bpy.data.meshes.remove(me)
    H = np.stack([-H[:, 2], H[:, 1], H[:, 0]], 1) * 0.30 + np.array([0.94, 0, 0])
    parts.append((H, HF, "arrowhead"))
    # three heart-shaped fletching vanes
    for k in range(3):
        a = k * 2 * np.pi / 3 + np.pi / 2
        ua, vb = np.meshgrid(np.linspace(0, 1, 14), np.linspace(0, 1, 6), indexing="ij")
        x = -0.98 + ua * 0.44
        hgt = 0.17 * np.sin(np.pi * ua) ** 0.7 * (1 + 0.35 * np.sin(np.pi * ua * 2) * (ua < 0.5)) + 0.02
        r = 0.028 + vb * hgt
        sweep = 0.06 * vb ** 2
        P = np.stack([x - sweep, r * np.cos(a), r * np.sin(a)], -1).reshape(-1, 3)
        parts.append((P, grid_faces(14, 6), "feather"))
    nv, nf = tube(np.array([[-1.02, 0, 0], [-0.98, 0, 0]]), 0.04, 12)
    parts.append((nv, nf, "gold"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("arrow", V_, F_, M_, coll, recalc=False)]


# ------------------------------------------------------------------ 7. heart balloon
def build_balloon(coll):
    bm = heart_bm(5, depth=0.5)
    me = bpy.data.meshes.new("bh"); bm.to_mesh(me); bm.free()
    H = np.array([v.co[:] for v in me.vertices]); HF = [tuple(p.vertices) for p in me.polygons]
    bpy.data.meshes.remove(me)
    H = H * 0.62 + np.array([0, 0, 0.42])
    tipz = 0.42 - 0.62
    parts = [(H, HF, "foil")]
    kt = np.array([[0, 0, tipz + 0.02], [0, 0, tipz - 0.03], [0, 0, tipz - 0.07]])
    kv, kf = tube(kt, np.array([0.03, 0.045, 0.02]), 12)
    parts.append((kv, kf, "foil"))
    zz = np.linspace(tipz - 0.06, -1.32, 160)
    f = (zz - zz[0]) / (zz[-1] - zz[0])
    cr = 0.05 + 0.03 * f
    path = np.stack([cr * np.cos(f * 26) + 0.10 * np.sin(f * 3.0), cr * np.sin(f * 26), zz], 1)
    rv, rf = tube(path, 0.012, 8)
    parts.append((rv, rf, "ribbon"))
    V_, F_, M_, A_ = merge(parts)
    return [make_obj("balloon", V_, F_, M_, coll)]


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
    bg = world.node_tree.nodes["Background"]; bg.inputs[0].default_value = (0.06, 0.012, 0.04, 1); bg.inputs[1].default_value = 1.5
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


def burst(me, co):
    nv = len(co); lab = np.arange(nv)
    E = np.array([e.vertices[:] for e in me.edges])
    for _ in range(200):
        m = np.minimum(lab[E[:, 0]], lab[E[:, 1]]); old = lab.copy()
        np.minimum.at(lab, E[:, 0], m); np.minimum.at(lab, E[:, 1], m); lab = lab[lab]
        if np.array_equal(old, lab): break
    u, inv = np.unique(lab, return_inverse=True)
    cent = np.zeros((len(u), 3)); np.add.at(cent, inv, co); cent /= np.bincount(inv)[:, None]
    d = cent - np.array([0, 0, 0.12])
    return co + d[inv] * 0.55


def pucker(me, co):
    a = np.zeros(len(co) * 3, np.float32); me.attributes["aux"].data.foreach_get("vector", a)
    return co + a.reshape(-1, 3) * 0.9


def main():
    reset()
    builders = [("heart", build_heart, "island"), ("lips", build_lips, "vector"), ("rose", build_rose, "raw"),
                ("ring", build_ring, "none"), ("letter", build_letter, "none"), ("arrow", build_arrow, "none"),
                ("balloon", build_balloon, "none")]
    made = {}
    for kind, fn, mode in builders:
        objs = fn(collection(kind))
        export(kind, objs, mode)
        made[kind] = objs
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.2f} MB")

    # line-up for the preview: heart, heart bursting, lips, lips kissing, rose, ring, letter, arrow, balloon
    extra = {"heart_burst": offset_copy(made["heart"][0], "heart_burst", burst),
             "lips_kiss": offset_copy(made["lips"][0], "lips_kiss", pucker)}
    order = [made["heart"][0], extra["heart_burst"], made["lips"][0], extra["lips_kiss"], made["rose"][0],
             made["ring"][0], made["letter"][0], made["arrow"][0], made["balloon"][0]]
    sp = 2.55
    for i, ob in enumerate(order):
        ob.location = ((i - (len(order) - 1) / 2) * sp, 0, 0)
        if ob.name.startswith("arrow"): ob.rotation_euler = (0, math.radians(35), 0); ob.scale = (0.9, 0.9, 0.9)
        if ob.name.startswith("heart"): ob.scale = (0.78, 0.78, 0.78)
        if ob.name.startswith("letter") or ob.name.startswith("lips"): ob.rotation_euler = (0, 0, math.radians(-12))
    sc = setup_render(3000, 560, int(os.environ.get("LOVE_SAMPLES", "48")))
    camera((0, -20, 0.05), len(order) * sp + 0.2)
    add_light("key", "AREA", (-4, -8, 7), (55, 0, -25), 9000, (1.0, 0.95, 0.92), 6)
    add_light("rimL", "AREA", (-12, 6, 3), (90, 0, -130), 6000, (1.0, 0.35, 0.65), 5)
    add_light("rimR", "AREA", (12, 6, 2), (90, 0, 130), 5000, (1.0, 0.75, 0.4), 5)
    add_light("fill", "AREA", (0, -10, -5), (115, 0, 0), 1500, (0.7, 0.6, 1.0), 10)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(MODELS, "love_models.blend"))
    if "--render" in ARGS:
        bpy.ops.render.render()
        img = bpy.data.images["Render Result"]
        sc.render.image_settings.file_format = "OPEN_EXR"; sc.render.image_settings.color_depth = "16"
        img.save_render(os.path.join(MODELS, "preview.exr"), scene=sc)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_depth = "8"
        img.save_render(os.path.join(MODELS, "preview.png"), scene=sc)
        print("rendered preview")
    if "--icon" in ARGS:
        for ob in bpy.context.scene.objects:
            if ob.type == "MESH": ob.hide_render = ob is not made["heart"][0]
        made["heart"][0].location = (0, 0, 0)
        sc.render.resolution_x = sc.render.resolution_y = 256
        sc.render.film_transparent = True
        sc.camera.data.ortho_scale = 2.6; sc.camera.location = (0, -20, 0.08)
        bpy.ops.render.render()
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        bpy.data.images["Render Result"].save_render(os.path.join(MODELS, "icon.png"), scene=sc)
        print("rendered icon")


main()
