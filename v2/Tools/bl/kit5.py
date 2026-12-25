# Shared modelling tools, run inside Blender (blender -b -P Tools/bl/<file>.py -- names...).
# Everything is authored in the savers' own axes: x right, y up, -z ahead, metres.
import bpy, bmesh, numpy as np, json, zlib, struct, math, os, sys, time
import openvdb
from mathutils import Vector, Matrix, Quaternion
from mathutils.bvhtree import BVHTree
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
V = lambda *a: np.array(a if len(a) > 1 else a[0], dtype=np.float32)
def rx(a): c, s = math.cos(a), math.sin(a); return np.array([[1, 0, 0], [0, c, -s], [0, s, c]], np.float32)
def ry(a): c, s = math.cos(a), math.sin(a); return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]], np.float32)
def rz(a): c, s = math.cos(a), math.sin(a); return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]], np.float32)
def mirror(p): return V(-p[0], p[1], p[2])
def _h(i): i = i.astype(np.int64); n = (i[..., 0] * 374761393 + i[..., 1] * 668265263 + i[..., 2] * 2147483647 * 3) & 0xffffffff; n = ((n ^ (n >> 13)) * 1274126177) & 0xffffffff; return ((n ^ (n >> 16)) & 0xffff) / 65535.0
def noise(p):
    i = np.floor(p); f = p - i; f = f * f * (3 - 2 * f); r = 0
    for k in range(8): g = np.array([k & 1, (k >> 1) & 1, k >> 2]); w = np.where(g == 1, f, 1 - f).prod(-1); r = r + w * _h(i + g)
    return r
if True:
    def fbm(p, n=4):
        s = 0; a = .5
        for _ in range(n): s = s + a * noise(p); p = p * 2.03 + 11.7; a *= .5
        return s
def sstep(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

class Mat:
    """mat: shader class, rough: 1 = as designed, ex: 0..1 extra, tint: recoloured per instance"""
    all = {}
    def __new__(c, col, mat=0, rough=1.0, ex=0.0, tint=False):
        key = (tuple(round(float(x), 3) for x in col), mat, round(rough, 2), round(ex, 3), tint)
        if key not in c.all: o = object.__new__(c); o.col = np.array(col, np.float32); o.mat = mat; o.rough = rough; o.ex = ex; o.tint = tint; o.key = key; c.all[key] = o
        return c.all[key]
    def slot(s, glassA=None):
        n = 'm%d_%s' % (s.mat, '_'.join('%.2f' % x for x in s.key[0])) + '_%.2f_%.2f_%d' % (s.rough, s.ex, s.tint); m = bpy.data.materials.get(n)
        if not m:
            m = bpy.data.materials.new(n); m.use_nodes = True; b = next(x for x in m.node_tree.nodes if x.type == 'BSDF_PRINCIPLED'); b.inputs['Base Color'].default_value = (*s.col, 1); b.inputs['Roughness'].default_value = min(1, .5 * s.rough); b.inputs['Metallic'].default_value = 1. if s.mat in (2, 3, 27) else 0.; m['k'] = [s.mat, s.rough, s.ex, 1 if s.tint else 0]
            if s.mat == 11: b.inputs['Emission Color'].default_value = (*s.col, 1); b.inputs['Emission Strength'].default_value = s.ex * 10
        return m

class Sculpt:
    """Shapes melted together into one skin. Every shape brings its colour, surface and bone; bones blend where shapes meet."""
    def __init__(s, h, bone='root', k=.02, blend=.02): s.h = h; s.P = []; s.bone = bone; s.k = k; s.blend = blend; s.disp = []
    def _add(s, f, lo, hi, m, bone, k, op): s.P.append(dict(f=f, lo=np.minimum(lo, hi), hi=np.maximum(lo, hi), m=m, b=bone or s.bone, k=s.k if k is None else k, op=op)); return s
    def cap(s, a, b, r1, r2, m, bone=None, k=None, op='+', flat=None):           # round cone; flat: (x, y, z) squash about its middle
        a, b = V(a), V(b); ba = b - a; L = float(np.dot(ba, ba)) + 1e-12; mid = (a + b) / 2; fl = V(flat) if flat is not None else None
        def f(p):
            if fl is not None: p = (p - mid) / fl + mid
            t = np.clip(((p - a) @ ba) / L, 0, 1); d = np.linalg.norm(p - a - t[..., None] * ba, axis=-1) - (r1 + (r2 - r1) * t); return d if fl is None else d * float(min(fl))
        r = max(r1, r2) * (1 if fl is None else float(max(1, max(fl)))); q = 0 if fl is None else (np.abs(b - a) * np.maximum(fl - 1, 0) / 2); return s._add(f, np.minimum(a, b) - r - q, np.maximum(a, b) + r + q, m, bone, k, op)
    def ball(s, c, r, m, bone=None, k=None, op='+', rot=None):
        c = V(c); r = V(r) if np.ndim(r) else V(r, r, r); R = np.eye(3, dtype=np.float32) if rot is None else rot; mr = float(min(r))
        def f(p): q = (p - c) @ R; k0 = np.linalg.norm(q / r, axis=-1); k1 = np.linalg.norm(q / (r * r), axis=-1); return k0 * (k0 - 1) / np.maximum(k1, 1e-6)
        e = np.abs(R) @ r; return s._add(f, c - e, c + e, m, bone, k, op)
    def box(s, c, hs, m, bone=None, k=None, op='+', rot=None, rd=.01):
        c = V(c); hs = V(hs); R = np.eye(3, dtype=np.float32) if rot is None else rot; rd = min(rd, float(min(hs)))
        def f(p): q = np.abs((p - c) @ R) - (hs - rd); return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - rd
        e = np.abs(R) @ hs; return s._add(f, c - e, c + e, m, bone, k, op)
    def tor(s, c, R0, r, m, bone=None, k=None, op='+', rot=None, sq=(1, 1)):     # ring about local y
        c = V(c); R = np.eye(3, dtype=np.float32) if rot is None else rot
        def f(p): q = (p - c) @ R; a = np.sqrt((q[..., 0] / sq[0]) ** 2 + (q[..., 2] / sq[1]) ** 2) - R0; return np.sqrt(a * a + q[..., 1] ** 2) - r
        e = np.abs(R) @ V((R0 + r) * max(1, sq[0]), r, (R0 + r) * max(1, sq[1])); return s._add(f, c - e, c + e, m, bone, k, op)
    def run(s, pts, rs, m, bone=None, k=None, op='+'):                            # a limb or tail through points; bone may be a list
        for i in range(len(pts) - 1): s.cap(pts[i], pts[i + 1], rs[i], rs[i + 1], m, bone[i] if isinstance(bone, (list, tuple)) else bone, k, op)
        return s
    def two(s, fn):
        n = len(s.P); fn(1, 'R'); return s
    def displace(s, fn): s.disp.append(fn); return s                             # fn(points, normals, nearest shape index array) -> metres along the normal
    def mesh(s, name, collar=None):
        h = s.h; lo = np.min([p['lo'] for p in s.P if p['op'] == '+'], 0) - 4 * h; hi = np.max([p['hi'] for p in s.P if p['op'] == '+'], 0) + 4 * h; n = np.ceil((hi - lo) / h).astype(int) + 1
        G = np.full(n, 10., np.float32)
        for p in s.P:
            if p['op'] == 'paint': continue
            m = max(p['k'], 0) + 3 * h; a = np.clip(((p['lo'] - m - lo) / h).astype(int), 0, n - 1); b = np.clip(np.ceil((p['hi'] + m - lo) / h).astype(int) + 1, 1, n)
            if np.any(b <= a): continue
            ax = [np.arange(a[i], b[i], dtype=np.float32) * h + lo[i] for i in range(3)]; X = np.stack(np.meshgrid(*ax, indexing='ij'), -1); d = p['f'](X).astype(np.float32); sl = tuple(slice(a[i], b[i]) for i in range(3)); g = G[sl]; k = max(p['k'], 1e-5)
            if p['op'] == '+': e = np.maximum(k - np.abs(g - d), 0) / k; G[sl] = np.minimum(g, d) - e * e * k * .25
            else: e = np.maximum(k - np.abs(g + d), 0) / k; G[sl] = np.maximum(g, -d) + e * e * k * .25
        G = np.clip(G, -3 * h, 3 * h); gr = openvdb.FloatGrid(3 * h); gr.copyFromArray(G, tolerance=0); gr.gridClass = openvdb.GridClass.LEVEL_SET; P, T, Qd = gr.convertToPolygons(0, 0); P = np.asarray(P, np.float32) * h + lo
        me = bpy.data.meshes.new(name); F = [tuple(int(x) for x in q[::-1]) for q in Qd] + [tuple(int(x) for x in q[::-1]) for q in T]; me.from_pydata([tuple(map(float, x)) for x in P], [], F); me.update()
        bm = bmesh.new(); bm.from_mesh(me); isl = [f for f in bm.faces if False]; bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        for _ in range(2): bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=.35, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        bm.to_mesh(me); bm.free(); nv = len(me.vertices); P = np.empty(nv * 3, np.float32); me.vertices.foreach_get('co', P); P = P.reshape(-1, 3); N = np.empty(nv * 3, np.float32); me.vertices.foreach_get('normal', N); N = N.reshape(-1, 3)
        solid = [p for p in s.P if p['op'] == '+']; D = np.stack([p['f'](P) for p in solid]); near = D.argmin(0)
        for fn in s.disp: P = P + N * fn(P, N, near)[:, None].astype(np.float32)
        if s.disp: me.vertices.foreach_set('co', P.ravel()); me.update()
        W = np.exp(-(D - D.min(0)) / max(.55 * h, 1e-4)); W[W < .02] = 0; W /= W.sum(0); C = (W[:, :, None] * np.stack([p['m'].col for p in solid])[:, None, :]).sum(0); AL = (W * np.array([.5 if p['m'].tint else 1. for p in solid])[:, None]).sum(0); who = near.copy(); mats = [p['m'] for p in solid]
        for p in s.P:
            if p['op'] == 'paint': d = p['f'](P); e = sstep(h * .8, -h * .8, d)[:, None]; C = C * (1 - e) + p['m'].col * e; AL = AL * (1 - e[:, 0]) + (.5 if p['m'].tint else 1.) * e[:, 0]; mats.append(p['m']); who[d < 0] = len(mats) - 1
        cu = getattr(s, 'tone', None)
        if cu: C = np.clip(cu(P, N, C, who), 0, 1)
        nf = len(me.polygons); order = {}; mi = np.empty(nf, np.int32); lv = np.empty(len(me.loops), np.int32); me.loops.foreach_get('vertex_index', lv); ls = np.empty(nf, np.int32); me.polygons.foreach_get('loop_start', ls); w0 = who[lv[ls]]
        for i, m in enumerate(mats): order.setdefault(m.key[1:] , len(order)); 
        lut = np.array([order[m.key[1:]] for m in mats]); mi = lut[w0].astype(np.int32)
        for key in order: m = next(m for m in mats if m.key[1:] == key); me.materials.append(m.slot())
        me.polygons.foreach_set('material_index', mi); ca = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT'); ca.data.foreach_set('color', np.concatenate([C, AL[:, None]], 1).astype(np.float32).ravel())
        ob = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob); me.polygons.foreach_set('use_smooth', np.ones(nf, bool))
        B = np.exp(-(D - D.min(0)) / s.blend); names = sorted({p['b'] for p in solid}); ag = np.stack([sum(B[i] for i, p in enumerate(solid) if p['b'] == b) for b in names], 1); ag = ag / ag.sum(1, keepdims=True); ag = np.maximum(ag - .03, 0); ag /= ag.sum(1, keepdims=True); setw(ob, names, ag); return ob
def setw(ob, names, W):
    for j, b in enumerate(names):
        g = ob.vertex_groups.new(name=b); w = W[:, j]; q = np.round(w * 40).astype(int)
        for v in np.unique(q):
            if v > 0: g.add(np.nonzero(q == v)[0].tolist(), float(v) / 40, 'REPLACE')

# ---------------------------------------------------------------- hard surfaces
class Part:
    """Collects bevelled parts. x: current transform (4x4), bone: current bone."""
    def __init__(s, bone='root'): s.obs = []; s.x = Matrix.Identity(4); s.bone = bone
    def at(s, p=(0, 0, 0), r=None, sc=None): q = Part(s.bone); q.obs = s.obs; q.x = s.x @ Matrix.Translation(Vector([float(v) for v in p])) @ (Matrix([[float(v) for v in w] for w in r]).to_4x4() if r is not None else Matrix.Identity(4)) @ (Matrix.Diagonal((*[float(v) for v in (sc if np.ndim(sc) else (sc,) * 3)], 1)) if sc is not None else Matrix.Identity(4)); return q
    def on(s, bone): q = Part(bone); q.obs = s.obs; q.x = s.x.copy(); return q
    def bm(s, bm, m, bevel=0, seg=2, smooth=40, mats=None, sub=0, cuts=(), solid=0, name='p'):
        me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); ob = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(ob); ob.matrix_world = s.x
        for q in (mats or [m]): me.materials.append(q.slot())
        if solid: k = ob.modifiers.new('s', 'SOLIDIFY'); k.thickness = solid; k.offset = -1
        if sub: k = ob.modifiers.new('u', 'SUBSURF'); k.levels = sub; k.render_levels = sub
        for c in cuts: k = ob.modifiers.new('b', 'BOOLEAN'); k.operation = 'DIFFERENCE'; k.object = c; k.solver = 'EXACT'; c['tool'] = 1; c.hide_render = True
        if bevel: k = ob.modifiers.new('v', 'BEVEL'); k.width = bevel; k.segments = seg; k.limit_method = 'ANGLE'; k.angle_limit = .6; k.harden_normals = False
        ob['smooth'] = smooth; ob['bone'] = s.bone; s.obs.append(ob); return ob
    def box(s, c, size, m, bevel=.01, seg=2, taper=None, **k):          # taper: (x, z) scale of the top
        b = bmesh.new(); bmesh.ops.create_cube(b, size=1)
        for v in b.verts:
            t = (taper if v.co.y > 0 and taper else (1, 1)); v.co = Vector((v.co.x * size[0] * t[0] + c[0], v.co.y * size[1] + c[1], v.co.z * size[2] * t[1] + c[2]))
        return s.bm(b, m, min(bevel, min(size) * .45), seg, **k)
    def cyl(s, a, b, r, m, r2=None, n=20, bevel=.004, cap=True, **k):
        a, d = Vector([float(x) for x in a]), Vector([float(x) for x in b]) - Vector([float(x) for x in a]); q = bmesh.new(); bmesh.ops.create_cone(q, cap_ends=cap, segments=n, radius1=r, radius2=r if r2 is None else r2, depth=d.length); M = Matrix.Translation(a + d / 2) @ d.to_track_quat('Z', 'Y').to_matrix().to_4x4(); q.transform(M); return s.bm(q, m, min(bevel, r * .4), 2, **k)
    def ball(s, c, r, m, n=20, **k): q = bmesh.new(); bmesh.ops.create_uvsphere(q, u_segments=n, v_segments=max(6, n // 2), radius=1); r = r if np.ndim(r) else (r, r, r); q.transform(Matrix.Translation(Vector([float(x) for x in c])) @ Matrix.Diagonal((*map(float, r), 1))); return s.bm(q, m, 0, **k)
    def lathe(s, prof, m, n=32, axis='y', c=(0, 0, 0), mats=None, bands=None, **k):    # prof: (radius, along); closed rings
        q = bmesh.new(); R = []
        for r, y in prof:
            ring = []
            for i in range(n): a = 2 * math.pi * i / n; u, w = math.cos(a) * max(r, 1e-4), math.sin(a) * max(r, 1e-4); p = {'y': (u, y, -w), 'x': (y, u, w), 'z': (u, w, y)}[axis]; ring.append(q.verts.new((p[0] + c[0], p[1] + c[1], p[2] + c[2])))
            R.append(ring)
        for j in range(len(R) - 1):
            for i in range(n): f = q.faces.new((R[j][i], R[j][(i + 1) % n], R[j + 1][(i + 1) % n], R[j + 1][i])); f.material_index = bands[j] if bands else 0
        for ring, (cr, _) in ((R[0], prof[0]), (R[-1], prof[-1])):
            if cr > .06: continue
            f = q.faces.new(ring); f.material_index = 0
        bmesh.ops.recalc_face_normals(q, faces=q.faces); return s.bm(q, m, 0, mats=mats, **k)
    def tube(s, pts, r, m, n=10, closed=False, res=6, rs=None, **k):    # smooth pipe through points
        P = [Vector([float(x) for x in p]) for p in pts]; C = []; K = len(P); rng = K if closed else K - 1; RR = []
        for i in range(rng):
            g = lambda j: P[j % K] if closed else P[min(max(j, 0), K - 1)]
            for t in [x / res for x in range(res)]: a, b, c, d = g(i - 1), g(i), g(i + 1), g(i + 2); C.append(.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3)); RR.append(r if rs is None else rs[i % K] + (rs[(i + 1) % K] - rs[i % K]) * t)
        if not closed: C.append(P[-1]); RR.append(r if rs is None else rs[-1])
        q = bmesh.new(); up = Vector((0, 1, 0)); rings = []; N = len(C)
        for i, p in enumerate(C):
            t = (C[(i + 1) % N] - C[i - 1]) if closed else (C[min(i + 1, N - 1)] - C[max(i - 1, 0)]); t.normalize(); x = t.cross(up); x = x if x.length > 1e-3 else t.cross(Vector((1, 0, 0))); x.normalize(); up = x.cross(t); rings.append([q.verts.new(p + (x * math.cos(2 * math.pi * j / n) + up * math.sin(2 * math.pi * j / n)) * RR[i]) for j in range(n)])
        for i in range(N if closed else N - 1):
            for j in range(n): q.faces.new((rings[i][j], rings[i][(j + 1) % n], rings[(i + 1) % N][(j + 1) % n], rings[(i + 1) % N][j]))
        if not closed: q.faces.new(rings[0][::-1]); q.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(q, faces=q.faces); return s.bm(q, m, 0, smooth=60, **k)
    def loft(s, secs, m, sub=2, cap=True, mats=None, pick=None, **k):    # sections: lists of points with equal counts, closed around
        q = bmesh.new(); R = [[q.verts.new([float(x) for x in p]) for p in sec] for sec in secs]; n = len(R[0])
        for i in range(len(R) - 1):
            for j in range(n): f = q.faces.new((R[i][j], R[i][(j + 1) % n], R[i + 1][(j + 1) % n], R[i + 1][j])); f.material_index = pick(i, j) if pick else 0
        if cap:
            for r in (R[0], R[-1]): f = q.faces.new(r); f.material_index = pick(-1, 0) if pick else 0
        bmesh.ops.recalc_face_normals(q, faces=q.faces); return s.bm(q, m, k.pop('bevel', 0), sub=sub, mats=mats, smooth=35, **k)
    def plate(s, poly, t, m, axis='x', at=0, bevel=.004, **k):           # flat outline with thickness; poly in the other two axes
        q = bmesh.new(); f = lambda u, v, w: {'x': (w, u, v), 'y': (u, w, v), 'z': (u, v, w)}[axis]; A = [q.verts.new(f(float(u), float(v), at - t / 2)) for u, v in poly]; B = [q.verts.new(f(float(u), float(v), at + t / 2)) for u, v in poly]; n = len(A); q.faces.new(A); q.faces.new(B[::-1])
        for i in range(n): q.faces.new((A[i], B[i], B[(i + 1) % n], A[(i + 1) % n]))
        bmesh.ops.recalc_face_normals(q, faces=q.faces); return s.bm(q, m, bevel, 2, **k)
    def spring(s, a, b, r, w, turns, m, n=7): a, b = V(a), V(b); d = b - a; L = np.linalg.norm(d); d = d / L; x = np.cross(d, V(0, 0, 1) if abs(d[2]) < .9 else V(1, 0, 0)); x /= np.linalg.norm(x); y = np.cross(d, x); N = int(turns * 14); return s.tube([a + d * L * i / N + (x * math.cos(i / 14 * 2 * math.pi) + y * math.sin(i / 14 * 2 * math.pi)) * r for i in range(N + 1)], w, m, n=n, res=1)
    def tool_box(s, c, size, r=None): q = bmesh.new(); bmesh.ops.create_cube(q, size=1); q.transform(Matrix.Translation(Vector(c)) @ (Matrix(r.tolist()).to_4x4() if r is not None else Matrix.Identity(4)) @ Matrix.Diagonal((*size, 1))); me = bpy.data.meshes.new('cut'); q.to_mesh(me); o = bpy.data.objects.new('cut', me); bpy.context.collection.objects.link(o); o.matrix_world = s.x; o['tool'] = 1; return o
    def tool_cyl(s, a, b, r, n=36): a, d = Vector(a), Vector(b) - Vector(a); q = bmesh.new(); bmesh.ops.create_cone(q, cap_ends=True, segments=n, radius1=r, radius2=r, depth=d.length); q.transform(Matrix.Translation(a + d / 2) @ d.to_track_quat('Z', 'Y').to_matrix().to_4x4()); me = bpy.data.meshes.new('cut'); q.to_mesh(me); o = bpy.data.objects.new('cut', me); bpy.context.collection.objects.link(o); o.matrix_world = s.x; o['tool'] = 1; return o

def wipe(): bpy.ops.wm.read_factory_settings(use_empty=True); Mat.all.clear()

def bake(name, obs, bones=None, lods=(1, .3, .08), ao=36, reach=None, glass=False, keep=True):
    """Applies modifiers, joins, bakes occlusion, writes Models5/<name>.mdl and the rigged .blend. bones: [(name, parent or None, (x, y, z))]"""
    t0 = time.time(); bones = bones or []; bi = {b[0]: i for i, b in enumerate(bones)}; dg = bpy.context.evaluated_depsgraph_get(); outs = []
    for ob in obs:
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg); me.transform(ob.matrix_world)
        if ob.matrix_world.determinant() < 0: me.flip_normals()
        n = bpy.data.objects.new(ob.name, me); bpy.context.collection.objects.link(n)
        if 'smooth' in ob: me.polygons.foreach_set('use_smooth', np.ones(len(me.polygons), bool)); me.set_sharp_from_angle(angle=math.radians(ob['smooth']))
        if any(m is None for m in me.materials):
            keep = [m for m in me.materials if m] or [Mat((.1, .1, .1)).slot()]; ix = [min(p.material_index, len(keep) - 1) for p in me.polygons]; me.materials.clear(); [me.materials.append(m) for m in keep]; me.polygons.foreach_set('material_index', ix)
        if 'Col' not in me.color_attributes:
            ca = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT'); cols = [next(x for x in m.node_tree.nodes if x.type == 'BSDF_PRINCIPLED').inputs['Base Color'].default_value[:3] for m in me.materials]; C = np.ones((len(me.vertices), 4), np.float32); tn = [.5 if m['k'][3] else 1. for m in me.materials]
            for p in me.polygons:
                for v in p.vertices: C[v, :3] = cols[min(p.material_index, len(cols) - 1)]; C[v, 3] = tn[min(p.material_index, len(cols) - 1)]
            ca.data.foreach_set('color', C.ravel())
        if bones and not ob.vertex_groups: n.vertex_groups.new(name=ob.get('bone', bones[0][0])).add(list(range(len(me.vertices))), 1, 'REPLACE')
        elif bones:
            for g in ob.vertex_groups: n.vertex_groups.get(g.name) or n.vertex_groups.new(name=g.name)
        outs.append(n)
    for o in list(bpy.context.scene.collection.all_objects):
        if o not in outs: bpy.data.objects.remove(o)
    bpy.ops.object.select_all(action='DESELECT')
    for o in outs: o.select_set(True)
    bpy.context.view_layer.objects.active = outs[0]
    if len(outs) > 1: bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active; ob.name = name; ob.data.name = name; blobs = []; info = []
    lo = hi = None; r = 0; bvh = None
    for li, ratio in enumerate(lods):
        if ratio < 1: k = ob.modifiers.new('d', 'DECIMATE'); k.ratio = ratio
        k = ob.modifiers.new('t', 'TRIANGULATE'); dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg); ob.modifiers.clear()
        nv, nl, nf = len(me.vertices), len(me.loops), len(me.polygons); P = np.empty(nv * 3, np.float32); me.vertices.foreach_get('co', P); P = P.reshape(-1, 3); lv = np.empty(nl, np.int32); me.loops.foreach_get('vertex_index', lv); CN = np.empty(nl * 3, np.float32); me.corner_normals.foreach_get('vector', CN); CN = CN.reshape(-1, 3); bad = np.abs(CN).sum(1) < 1e-4; CN[bad] = (0, 1, 0); CN[~np.isfinite(CN)] = 0; mi = np.empty(nf, np.int32); me.polygons.foreach_get('material_index', mi)
        C = np.empty(nv * 4, np.float32); me.color_attributes['Col'].data.foreach_get('color', C); C = C.reshape(-1, 4); K = np.array([list(m['k']) if m else [0, 1, 0, 0] for m in me.materials] or [[0, 1, 0, 0]], np.float32); lm = np.repeat(mi, 3)
        if li == 0: lo, hi = P.min(0), P.max(0); r = float(np.linalg.norm(P, axis=1).max()); size = float((hi - lo).max())
        A = np.ones(nl, np.float32)
        if ao:
            if bvh is None: bvh = BVHTree.FromPolygons([Vector(x) for x in P.tolist()], lv.reshape(-1, 3).tolist())
            key = np.round(np.concatenate([P[lv], CN * .2], 1) * 200).astype(np.int32); _, ui, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); rng = np.random.default_rng(3); na = ao if li == 0 else 16; dist = reach or size * .22; res = np.empty(len(ui), np.float32); dirs = rng.normal(size=(na * 4, 3)); dirs /= np.linalg.norm(dirs, axis=1, keepdims=True); rc = bvh.ray_cast; eps = size * 2e-3
            for j, l in enumerate(ui):
                n = CN[l]; o = Vector((P[lv[l]] + n * eps).tolist()); D = dirs[(j * 7) % (na * 3):][:na] + n * 1.02; h = 0.
                for d in D.tolist():
                    q = rc(o, d, dist)[3]
                    if q is not None: h += 1 - (q / dist) ** 1 * .8
                res[j] = 1 - h / na
            A = np.clip(res[inv.ravel()] * 1.12 + .04, 0, 1)
        s = np.abs(CN).sum(1, keepdims=True); o = CN[:, :2] / s; neg = CN[:, 2] < 0; o2 = (1 - np.abs(o[:, ::-1])) * np.where(o >= 0, 1, -1); o[neg] = o2[neg]; ou = np.clip((o * .5 + .5) * 65535 + .5, 0, 65535).astype(np.uint32)
        rec = np.zeros(nl, np.dtype([('p', '<f4', 3), ('n', '<u4'), ('c', 'u1', 4), ('m', 'u1', 4), ('b', 'u1', 4), ('w', 'u1', 4)])); rec['p'] = P[lv]; rec['n'] = ou[:, 0] | (ou[:, 1] << 16); c = np.clip(C[lv], 0, 1); sr = np.where(c[:, :3] <= .0031308, c[:, :3] * 12.92, 1.055 * np.maximum(c[:, :3], 1e-6) ** (1 / 2.4) - .055); rec['c'][:, :3] = (sr * 255 + .5).astype(np.uint8); rec['c'][:, 3] = np.clip(c[:, 3] * 255 + .5, 0, 255).astype(np.uint8) if not glass else (K[lm, 2] * 255).astype(np.uint8)
        rec['m'][:, 0] = K[lm, 0]; rec['m'][:, 1] = np.clip(K[lm, 1] * 128, 0, 255); rec['m'][:, 2] = (A * 255).astype(np.uint8); rec['m'][:, 3] = np.clip(K[lm, 2] * 255, 0, 255)
        if bones:
            gn = [bi.get(g.name, 0) for g in ob.vertex_groups]; VB = np.zeros((nv, 4), np.uint8); VW = np.zeros((nv, 4), np.uint8)
            for v in me.vertices:
                q = sorted(((g.weight, gn[g.group]) for g in v.groups), reverse=True)[:4]; t = sum(x[0] for x in q) or 1; ws = [int(round(x[0] / t * 255)) for x in q] or [255]; ws[0] += 255 - sum(ws)
                for j, x in enumerate(q): VB[v.index, j] = x[1]; VW[v.index, j] = ws[j]
                if not q: VW[v.index, 0] = 255
            rec['b'] = VB[lv]; rec['w'] = VW[lv]
        U, inv = np.unique(rec, return_inverse=True); ix = inv.astype(np.uint32).ravel().reshape(-1, 3); ix = ix[(ix[:, 0] != ix[:, 1]) & (ix[:, 1] != ix[:, 2]) & (ix[:, 0] != ix[:, 2])]; order = np.argsort(ix.min(1), kind='stable'); ix = ix[order]; _, first = np.unique(ix.ravel(), return_index=True); seq = ix.ravel()[np.sort(first)]; rm = np.empty(len(U), np.uint32); rm[seq] = np.arange(len(seq), dtype=np.uint32); U = U[seq]; ix = rm[ix]; blobs.append(U.tobytes() + ix.astype('<u4').tobytes()); info.append([len(U), int(ix.size)])
    if len(info) > 1 and info[-1][1] == info[0][1]: pass
    j = json.dumps(dict(bones=[[b[0], bi[b[1]] if b[1] else -1, [float(x) for x in b[2]]] for b in bones], lods=info, r=r, lo=lo.tolist(), hi=hi.tolist())).encode(); z = zlib.compressobj(9, zlib.DEFLATED, -15); body = z.compress(b''.join(blobs)) + z.flush()
    open(f'{ROOT}/Models5/{name}.mdl', 'wb').write(struct.pack('<I', len(j)) + j + body)
    if bones:
        ar = bpy.data.armatures.new(name + '_rig'); ao_ = bpy.data.objects.new(name + '_rig', ar); bpy.context.collection.objects.link(ao_); bpy.context.view_layer.objects.active = ao_; bpy.ops.object.mode_set(mode='EDIT'); E = {}
        for b in bones: e = ar.edit_bones.new(b[0]); e.head = Vector([float(x) for x in b[2]]); ch = [c for c in bones if c[1] == b[0]]; e.tail = Vector([float(x) for x in ch[0][2]]) if ch and np.linalg.norm(V(ch[0][2]) - V(b[2])) > .01 else e.head + Vector((0, 0, -.06 * max(.3, size * .4))); e.parent = E.get(b[1]); E[b[0]] = e
        bpy.ops.object.mode_set(mode='OBJECT'); m = ob.modifiers.new('Armature', 'ARMATURE'); m.object = ao_; ob.parent = ao_; ao_.rotation_euler = (math.pi / 2, 0, 0)
    if keep: bpy.ops.wm.save_as_mainfile(filepath=f'{ROOT}/Models5/blend/{name}.blend', compress=True)
    print('MODEL %-14s tris %s  size %s  %.1f MB  %.0fs' % (name, [i[1] // 3 for i in info], np.round(hi - lo, 2), (len(body)) / 1e6, time.time() - t0), flush=True)
def main(table):
    a = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    for n in (a or table):
        wipe(); table[n]()
