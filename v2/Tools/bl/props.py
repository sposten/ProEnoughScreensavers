# Race and arena furniture
import sys, os; sys.path.insert(0, os.path.dirname(__file__))
from kit5 import *
AL = Mat((.55, .56, .58), 2); BK = Mat((.03, .03, .033), 0)
def truss(p, a, b, w=.42, r=.032, m=AL):
    a, b = V(a), V(b); L = np.linalg.norm(b - a); d = (b - a) / L; u = np.cross(d, V(0, 0, 1) if abs(d[2]) < .9 else V(0, 1, 0)); u /= np.linalg.norm(u); v = np.cross(d, u); C = [(u * i + v * j) * w / 2 for i, j in ((1, 1), (1, -1), (-1, -1), (-1, 1))]; n = max(1, int(L / w / 1.2))
    for c in C: p.cyl(a + c, b + c, r, m, n=8, bevel=0)
    for k in range(n):
        q0, q1 = a + d * L * k / n, a + d * L * (k + 1) / n
        for i in range(4): p.cyl(q0 + C[i], q1 + C[(i + 1) % 4], r * .55, m, n=6, bevel=0)
def arch():
    p = Part(); T = Mat((.9, .9, .9), 6, tint=True); [truss(p, (x, 0, 0), (x, 6.4, 0), .5) for x in (-8, 8)]; truss(p, (-8.25, 6.4, 0), (8.25, 6.4, 0), .5); p.box((0, 5.6, -.34), (15.2, 1.7, .10), T, .04); p.box((0, 5.6, .34), (15.2, 1.7, .10), T, .04)
    for x in (-8, 8): p.box((x, .25, 0), (1.5, .5, 1.5), Mat((.35, .35, .34), 21), .06); p.box((x, 2.6, -.32), (.9, 3.6, .08), T, .03)
    for i in range(26):
        for s in (-1, 1):
            for j in range(2): p.box((-7.3 + i * .584 + (.292 if j else 0), 4.95 + j * .2, s * .395), (.292, .2, .012), BK if (i + j) % 1 == 0 else T, 0)
    for i in range(9): p.box((-6 + i * 1.5, 6.95, 0), (.42, .30, .34), BK, .03); p.box((-6 + i * 1.5, 6.95, -.18), (.34, .22, .02), Mat((1, .93, .8), 11, 1, .45), .01)
    bake('arch', p.obs, None, lods=(1, .3), ao=16)
def gate():
    p = Part(); [p.box((x, .02, 0), (1.2, .06, .35), AL, .01) for x in np.linspace(-6.4, 6.4, 9)]; [(p.cyl((x + s * .42, .05, 0), (x + s * .42, .62, .22), .022, Mat((.95, .45, .05), 0), n=8), p.cyl((x - .42, .62, .22), (x + .42, .62, .22), .022, Mat((.95, .45, .05), 0), n=8)) for x in np.linspace(-6.4, 6.4, 9) for s in (-1, 1)]; bake('gate', p.obs, None, lods=(1,), ao=8)
def tower():
    p = Part(); truss(p, (0, 0, 0), (0, 15, 0), .7, .045); p.box((0, .3, 0), (2, .6, 2), Mat((.4, .4, .38), 21), .08); p.box((0, 15.1, 0), (4.2, .12, .5), AL, .02); p.box((0, 16.5, 0), (4.2, .1, .3), AL, .02)
    for i in range(5):
        for j in range(2): c = V(-1.7 + i * .85, 15.65 + j * 1.0, -.30); p.box(c + V(0, 0, .10), (.62, .56, .30), BK, .06); p.box(c + V(0, 0, -.07), (.52, .46, .03), Mat((1, .95, .86), 11, 1, .85), .02)
    bake('tower', p.obs, None, lods=(1, .25), ao=12)
def fence():
    p = Part(); w = Mat((.62, .60, .56), 16); [p.box((x, .55, 0), (.09, 1.1, .09), w, .012) for x in (-1.5, 0, 1.5)]; [p.box((0, y, -.055), (3.02, .13, .03), w, .008) for y in (.38, .92)]; p.box((0, .64, -.08), (2.96, .40, .02), Mat((.9, .9, .9), 6, tint=True), .004); bake('fence', p.obs, None, lods=(1, .4), ao=10)
def tent():
    p = Part(); T = Mat((.9, .9, .9), 6, tint=True); [p.cyl((x, 0, z), (x, 2.3, z), .03, AL, n=8) for x in (-1.5, 1.5) for z in (-1.5, 1.5)]; q = bmesh.new(); t = q.verts.new((0, 3.5, 0)); n = 8; R = []
    for k, (r, y) in enumerate(((.55, 3.02), (1.05, 2.62), (1.6, 2.32), (1.6, 2.05))): R.append([q.verts.new((x * r, y - (.05 if (k == 2 and abs(x) != abs(z)) else 0), z * r)) for x, z in ((-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0))])
    [q.faces.new((t, R[0][i], R[0][(i + 1) % n])) for i in range(n)]; [q.faces.new((R[k][i], R[k + 1][i], R[k + 1][(i + 1) % n], R[k][(i + 1) % n])) for k in range(3) for i in range(n)]; bmesh.ops.recalc_face_normals(q, faces=q.faces); p.bm(q, T, 0, smooth=20, solid=.01); p.box((0, .75, .9), (2.6, .05, .7), Mat((.8, .8, .78), 0), .01); [p.box((x, .37, .9), (.05, .74, .6), AL, .005) for x in (-1.1, 1.1)]; [p.box((x, .88, .9), (.35, .22, .3), Mat(c, 0), .02) for x, c in ((-.8, (.08, .2, .5)), (0, (.7, .3, .05)), (.7, (.1, .1, .12)))]; bake('tent', p.obs, None, lods=(1, .4), ao=16)
def tyres():
    p = Part(); rng = np.random.default_rng(1)
    for i in range(3):
        for j in range(3): c = (-.62 + i * .62 + rng.normal() * .02, .11 + j * .21, rng.normal() * .03); p.lathe([(.17, -.09), (.26, -.105), (.305, -.07), (.31, 0), (.305, .07), (.26, .105), (.17, .09), (.15, 0), (.17, -.09)], Mat((.028, .028, .03) if (i + j) % 2 else (.75, .75, .73), 5), 22, c=c)
    bake('tyres', p.obs, None, lods=(1, .3), ao=16)
if __name__ == '__main__': main(dict(arch=arch, gate=gate, tower=tower, fence=fence, tent=tent, tyres=tyres))
