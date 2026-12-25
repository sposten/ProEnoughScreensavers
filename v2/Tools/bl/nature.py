# Trees, grass, rocks, hay, spectators. blender -b -P Tools/bl/nature.py -- oak pine ...
import sys, os; sys.path.insert(0, os.path.dirname(__file__))
from kit5 import *
import human as H
def leafcards(b, pts, size, rng, n=3, long=1.6, up=.4):
    for p in pts:
        for _ in range(n):
            d = rng.normal(size=3); d[1] = abs(d[1]) * .6 + up * .3; d /= np.linalg.norm(d); s = np.cross(d, rng.normal(size=3)); s /= np.linalg.norm(s); k = size * rng.uniform(.7, 1.3); q = p + rng.normal(size=3) * size * .7; nrm = np.cross(d, s); bend = nrm * k * .25
            a, m, t = q, q + d * k * long * .5 + bend, q + d * k * long; f = [b.verts.new(tuple(map(float, x))) for x in (a, m - s * k * .42, t, m + s * k * .42)]; b.faces.new(f)
def tree(name, seed, H0=7.5, spread=1., leaf=(.13, .24, .045), sz=.20, bark=(.20, .15, .11)):
    rng = np.random.default_rng(seed); p = Part(); B = Mat(bark, 15, 1, .2); tips = []
    def grow(a, d, L, r, k):
        pts = [a]; dd = d.copy()
        for i in range(4): dd = dd + rng.normal(size=3) * (.05 if k == 0 else .15) + V(0, .10 if k else .02, 0); dd /= np.linalg.norm(dd); pts.append(pts[-1] + dd * L / 4)
        p.tube(pts, r, B, n=[12, 8, 6, 5, 4][k], res=3 if k < 2 else 1, rs=[r * (1 - .13 * i) for i in range(5)])
        if k >= 3: tips.extend([pts[-1], pts[-2], pts[2]]); return
        for i in range([5, 4, 4][k]):
            t = rng.uniform(.45, 1.) if i else 1.; q = pts[0] + (pts[-1] - pts[0]) * t if False else pts[min(4, int(t * 4))]; o = rng.normal(size=3); o -= dd * np.dot(o, dd); o /= np.linalg.norm(o); grow(q, (dd * .75 + o * spread * .85), L * rng.uniform(.62, .80), r * .55, k + 1)
    grow(V(0, -.2, 0), V(0, 1, 0), H0 * .42, H0 * .028, 0); b = bmesh.new(); leafcards(b, tips, sz * 1.25 * H0 / 7.5, rng, 11); L = p.bm(b, Mat(leaf, 17), 0); L['leaf'] = 1
    bake(name, p.obs, None, lods=(1, .40, .16), ao=10, reach=1.6)
def pine():
    rng = np.random.default_rng(4); p = Part(); B = Mat((.17, .12, .09), 15, 1, .1); p.tube([(0, -.3, 0), (.05, 4, 0), (0, 8.5, .05), (0, 11.5, 0)], .2, B, n=10, rs=[.24, .17, .09, .02]); b = bmesh.new(); y = 1.6
    while y < 11.3:
        R = (11.8 - y) * .27 + .15; n = 7
        for i in range(n): a = 2 * math.pi * (i / n + rng.uniform(-.06, .06)) + y * 1.7; d = V(math.cos(a), -.18, math.sin(a)); L = R * rng.uniform(.75, 1.1); P = [V(0, y, 0) + d * L * t + V(0, L * .22 * t * t, 0) for t in (0, .35, .7, 1)]; p.tube(P, .02, B, n=4, res=1, rs=[.030, .022, .014, .006]); leafcards(b, [P[1], P[2], (P[2] + P[1]) / 2, (P[2] + P[3]) / 2, P[3]], .22, rng, 6, 2.2, -.2)
        y += .42 + .02 * R
    p.bm(b, Mat((.045, .115, .050), 17), 0); bake('pine', p.obs, None, lods=(1, .3, .10), ao=12, reach=1.2)
def grass(name, col, n=60, h=.42, r=.32, flowers=()):
    rng = np.random.default_rng(9); b = bmesh.new(); p = Part()
    for i in range(n):
        a, q = rng.uniform(0, 6.28), r * math.sqrt(rng.uniform()); o = V(q * math.cos(a), 0, q * math.sin(a)); L = V(rng.normal() * .4, 0, rng.normal() * .4) * h; H1 = h * rng.uniform(.55, 1.15); s = V(math.cos(a * 3), 0, math.sin(a * 3)) * .008 * (h / .42) ** .5; rows = []
        for t, w in ((0, 1), (.45, .85), (.8, .5)): c = o + V(0, H1 * t, 0) + L * t * t; rows.append((b.verts.new(tuple(map(float, c - s * w))), b.verts.new(tuple(map(float, c + s * w)))))
        tip = b.verts.new(tuple(map(float, o + V(0, H1 * .95, 0) + L))); [b.faces.new((rows[k][0], rows[k][1], rows[k + 1][1], rows[k + 1][0])) for k in range(2)]; b.faces.new((rows[2][0], rows[2][1], tip))
    p.bm(b, Mat(col, 17, 1.4), 0); bake(name, p.obs, None, lods=(1, .4), ao=0)
def rock(name, seed, sq=(1, .72, .85)):
    rng = np.random.default_rng(seed); S = Sculpt(.045, k=.16); m = Mat((.40, .36, .31), 12); [S.box(rng.normal(size=3) * .28 * V(sq), V(rng.uniform(.3, .62), rng.uniform(.25, .5), rng.uniform(.3, .6)) * V(sq), m, rot=ry(rng.uniform(0, 6)) @ rx(rng.normal() * .4) @ rz(rng.normal() * .4), rd=.03) for _ in range(6)]; S.disp.append(lambda P, N, n: .10 * (fbm(P * 2.2 + seed, 5) - .5) + .03 * (np.abs(fbm(P * 6, 3) - .5) * -4 + .5)); bake(name, [S.mesh(name)], None, lods=(.6, .15, .04))
def hay():
    p = Part(); rng = np.random.default_rng(2); m = Mat((.62, .47, .19), 24); p.box((0, .24, 0), (1.05, .46, .48), m, .05, 3); b = bmesh.new()
    for i in range(420): f = rng.integers(0, 3); q = V(rng.uniform(-.52, .52), rng.uniform(.03, .46), rng.uniform(-.24, .24)); q[f] = [(.525, -.525), (.475, .475), (.24, -.24)][f][rng.integers(0, 2)]; d = rng.normal(size=3); d /= np.linalg.norm(d); d *= rng.uniform(.04, .11); s = np.cross(d, rng.normal(size=3)); s = s / np.linalg.norm(s) * .003; b.faces.new([b.verts.new(tuple(map(float, x))) for x in (q - s, q + s, q + d + s, q + d - s)])
    p.bm(b, Mat((.70, .56, .26), 17), 0); [p.box((x, .24, 0), (.014, .475, .495), Mat((.55, .10, .06), 6), .004) for x in (-.24, .24)]; bake('hay', p.obs, None, lods=(1, .3), ao=20)
def fan(name='fan', out=16):
    J = H.joints(out=out); d = {n: V(p) for n, _, p in J}; sk = Mat((.62, .43, .33), 8); sh = Mat((.92, .92, .92), 6, tint=True); jean = Mat((.085, .12, .20), 6); shoe = Mat((.55, .55, .55), 0); S = Sculpt(.0085, k=.03, blend=.022); H.body(S, J, dict(torso=sh, arm=sh, fore=sk, glove=sk, leg=jean, shin=jean, boot=shoe, skin=sk, neck=sk), 1.02, 1.06, loose=1.12); S.disp.append(H.folds(J, .006)); S.tone = H.tone; o = S.mesh('f'); h = Sculpt(.0062, k=.012, blend=.01); H.head(h, d, sk); q = V(0, 1.665, 0); h.ball(q + V(0, .045, .022), (.088, .088, .102), Mat((.05, .035, .025), 24), 'head', .01); h.ball(q + V(0, .062, .010), (.093, .078, .108), sh, 'head', .004); h.box(q + V(0, .048, -.125), (.068, .008, .055), sh, 'head', .01, rd=.008, rot=rx(-.12)); bake(name, [o, h.mesh('fh')], None, lods=(.22, .05, .016, .004), ao=16)
def flag():
    p = Part(); q = bmesh.new(); n = 14; R = [[q.verts.new((.03 + 1.5 * i / n, 3.0 - .95 * j / 4, 0)) for j in range(5)] for i in range(n + 1)]
    for a in range(4):
        for i in range(n): q.faces.new((R[i][a], R[i + 1][a], R[i + 1][a + 1], R[i][a + 1]))
    p.bm(q, Mat((.9, .9, .9), 6, tint=True), 0); p.cyl((0, 0, 0), (0, 3.1, 0), .022, Mat((.6, .6, .62), 2), n=10); p.ball((0, 3.12, 0), .04, Mat((.6, .45, .15), 27), 10); bake('flag', p.obs, None, lods=(1, .3), ao=0)
if __name__ == '__main__': main(dict(oak=lambda: tree('oak', 3), birch=lambda: tree('birch', 8, 9, .72, (.22, .30, .06), .17, (.62, .60, .55)), autumn=lambda: tree('autumn', 5, 8, .9, (.52, .20, .035), .19), pine=pine, grassA=lambda: grass('grassA', (.20, .28, .065)), dryA=lambda: grass('dryA', (.46, .36, .17), 44, .5, .3), rockA=lambda: rock('rockA', 3), rockB=lambda: rock('rockB', 11, (.8, 1.1, .8)), rockC=lambda: rock('rockC', 21, (1.3, .45, 1.)), hay=hay, fan=fan, fanB=lambda: fan('fanB', 158), flag=flag))
