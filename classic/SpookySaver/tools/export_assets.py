"""Packs the Jambooree models into compact gzip'd binaries for the screensaver.

Per kind: assets/<kind>.mesh  = gzip( 'SPKM' | int32 nverts | float32 norm | float32[n*9] pos3 nrm3 uv2 mat1 )
Textured (Meshy) kinds also get assets/<kind>_base.jpg and assets/<kind>_rm.jpg (R=rough, G=metal).
Positions stay in the model's own units (the shader's eye/urchin looks depend on them); `norm` scales
the largest extent to 1.
"""
import os, gzip, struct
import numpy as np
import trimesh
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
# source models: the Jambooree video project (models/*.glb + assets.npz); override with JAMBOOREE_DIR
JAM = os.environ.get("JAMBOOREE_DIR", "jamboree")  # the original models are not in this repository
OUT = os.path.join(os.path.dirname(HERE), "saver", "assets")
os.makedirs(OUT, exist_ok=True)
TEX = 1024


def write_mesh(kind, P, N, UV, M, norm):
    data = np.concatenate([P, N, UV, M[:, None]], 1).astype("<f4")
    with gzip.open(os.path.join(OUT, kind + ".mesh"), "wb", compresslevel=9) as f:
        f.write(b"SPKM" + struct.pack("<if", len(data), norm) + data.tobytes())
    print(f"{kind:8s} {len(data)//3:6d} tris  norm={norm:.3f}")


def meshy(kind):
    s = trimesh.load(os.path.join(JAM, "models", kind + ".glb"))
    m = list(s.geometry.values())[0] if hasattr(s, "geometry") else s
    v = np.asarray(m.vertices, np.float32)
    f = np.asarray(m.faces, np.int64)
    n = np.asarray(m.vertex_normals, np.float32)
    uv = np.asarray(m.visual.uv, np.float32)
    v = v - (v.max(0) + v.min(0)) / 2
    norm = 1.0 / float(np.abs(v).max())
    P = v[f].reshape(-1, 3); N = n[f].reshape(-1, 3); UV = uv[f].reshape(-1, 2)
    write_mesh(kind, P, N, UV, np.zeros(len(P), np.float32), norm)
    mat = m.visual.material
    base = getattr(mat, "baseColorTexture", None)
    base = base.convert("RGB") if base is not None else Image.new("RGB", (4, 4), (200, 200, 200))
    base.resize((TEX, TEX), Image.LANCZOS).save(os.path.join(OUT, kind + "_base.jpg"), quality=90)
    tdir = os.path.join(JAM, "models", kind + "_textures")
    def ch(name, fb):
        p = os.path.join(tdir, name + ".png")
        im = Image.open(p).convert("L") if os.path.exists(p) else Image.new("L", (4, 4), fb)
        return im.resize((TEX // 2, TEX // 2), Image.LANCZOS)
    rm = Image.merge("RGB", [ch("roughness", 128), ch("metallic", 0), Image.new("L", (TEX // 2, TEX // 2), 0)])
    rm.save(os.path.join(OUT, kind + "_rm.jpg"), quality=92)


def procedural(kind, src):
    A = np.load(os.path.join(JAM, "assets.npz"))
    P = A[src + "_pos"]; N = A[src + "_nrm"]; M = A[src + "_mat"]
    norm = 1.0 / float(np.abs(P).max())
    write_mesh(kind, P, N, np.zeros((len(P), 2), np.float32), M, norm)


if __name__ == "__main__":
    procedural("skull", "skull_swarm")
    procedural("demon", "demon_swarm")
    procedural("eye", "eye")
    procedural("urchin", "urchin")
    for k in ["guitar", "bat", "pumpkin", "hand"]:
        meshy(k)
    tot = sum(os.path.getsize(os.path.join(OUT, x)) for x in os.listdir(OUT))
    print(f"assets total {tot/1e6:.1f} MB")
