"""Bake a GLB into a small smooth-shaded triangle mesh for a Stage saver (loaded with Mesh.load).
blender -b -P Tools/bake_mesh.py -- in.glb out.bin triangles
Output: uint32 vertex count, uint32 index count, float32 low[3], float32 size[3]; vertices (uint16 x,y,z, int8 normal x,y,z, pad); uint32 indices.
Blender's z-up becomes y-up, and a model whose front faces -y in Blender faces -z in the saver."""
import bpy, sys, numpy as np
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=a[0])
o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]; bpy.context.view_layer.objects.active = o; o.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.remove_doubles(threshold=1e-5); bpy.ops.object.mode_set(mode="OBJECT")
d = o.modifiers.new("d", "DECIMATE"); d.ratio = int(a[2]) / len(o.data.polygons); bpy.ops.object.modifier_apply(modifier="d")
m = o.data; m.calc_loop_triangles()
v = np.empty(len(m.vertices) * 3, "f4"); m.vertices.foreach_get("co", v); v = v.reshape(-1, 3)
n = np.empty(len(m.vertices) * 3, "f4"); m.vertices.foreach_get("normal", n); n = n.reshape(-1, 3)
t = np.empty(len(m.loop_triangles) * 3, "i4"); m.loop_triangles.foreach_get("vertices", t)
# (x, y, z) -> (-x, z, y) keeps handedness: the front (-y) becomes -z
v = np.stack([-v[:, 0], v[:, 2], v[:, 1]], 1); n = np.stack([-n[:, 0], n[:, 2], n[:, 1]], 1)
lo, sz = v.min(0), np.ptp(v, 0); r = np.zeros(len(v), dtype=[("p", "<u2", 3), ("n", "i1", 3), ("q", "i1")])
r["p"] = np.round((v - lo) / sz * 65535); r["n"] = np.round(n * 127)
with open(a[1], "wb") as f: f.write(np.array([len(v), len(t)], "<u4").tobytes() + lo.astype("<f4").tobytes() + sz.astype("<f4").tobytes() + r.tobytes() + t.astype("<u4").tobytes())
print("BAKED", a[1], "verts", len(v), "tris", len(t) // 3, "low", lo, "size", sz)
top = v[v[:, 1] > lo[1] + sz[1] * .925]; print("FLAME centre", top.mean(0), top.min(0), top.max(0))
