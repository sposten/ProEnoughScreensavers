# Sea life and ships. blender -b -P Tools/bl/sea.py -- whale manta serpent ...
import sys, os; sys.path.insert(0, os.path.dirname(__file__))
from kit5 import *
import random
def foil(S, o, tip, chord, ch, th, m, bones, sweep=lambda u: 0., k=.05, op='+', cup=0.):
    """A fin or wing: from o to tip, chord direction, half chord ch(u), half thickness th(u); one shape per bone along the span"""
    o, tip = V(o), V(tip); e = tip - o; L = float(np.linalg.norm(e)); e = e / L; c = V(chord); c = c - e * float(np.dot(c, e)); c /= np.linalg.norm(c); n = np.cross(e, c); K = len(bones); mc = max(ch(u) + abs(sweep(u)) for u in np.linspace(0, 1, 21)); mt = max(th(u) for u in np.linspace(0, 1, 21)) + abs(cup)
    for i, b in enumerate(bones):
        u0, u1 = i / K - (.02 if i else 0), (i + 1) / K + (.02 if i < K - 1 else 0)
        def f(p, u0=u0, u1=u1):
            q = p - o; u = (q @ e) / L; uc = np.clip(u, 0, 1); C = ch(uc) + 1e-4; s = (q @ c - sweep(uc)) / C; t = th(uc) * np.sqrt(np.maximum(1 - np.minimum(np.abs(s), 1) ** 2, 0)) * (1 - .35 * s); return np.maximum(np.maximum(np.abs(q @ n - cup * uc * uc) - t, (np.abs(s) - 1) * C * .6) * .85, np.maximum(u0 - u, u - u1) * L)
        a, d = o + e * L * u0, o + e * L * u1; r = np.abs(c) * mc + np.abs(n) * mt + .02; S._add(f, np.minimum(a, d) - r, np.maximum(a, d) + r, m, b, k, op)
def whale():                                                                    # humpback, 14 m, nose -z
    J = [('root', None, (0, 0, -1)), ('neck', 'root', (0, 0, -2.6)), ('head', 'neck', (0, 0, -3.9)), ('jaw', 'head', (0, -.55, -3.7)), ('t1', 'root', (0, 0, .9)), ('t2', 't1', (0, 0, 2.6)), ('t3', 't2', (0, 0, 4.1)), ('t4', 't3', (0, .02, 5.4)), ('fluke', 't4', (0, .04, 6.5))]
    for s, n in ((-1, 'L'), (1, 'R')): J += [('f%s1' % n, 'root', (s * 1.25, -.55, -2.3)), ('f%s2' % n, 'f%s1' % n, (s * 2.55, -.85, -1.9)), ('f%s3' % n, 'f%s2' % n, (s * 3.8, -1.05, -1.35)), ('k%s' % n, 'fluke', (s * .75, .05, 6.95))]
    B = Mat((.040, .050, .062), 110, 1, .2); W = Mat((.62, .64, .63), 110, 1, .5); S = Sculpt(.050, k=.35, blend=.30)
    pts = [(0, .02, -2.2), (0, .02, -.6), (0, .02, 1.2), (0, .06, 2.9), (0, .08, 4.2), (0, .07, 5.4), (0, .05, 6.6)]; S.run(pts, [1.42, 1.50, 1.30, .92, .60, .36, .20], B, ['root', 'root', 't1', 't2', 't3', 't4'], .3)
    S.run([(0, .12, -2.6), (0, .10, -4.4), (0, .02, -6.1), (0, -.04, -6.9)], [1.15, .95, .52, .24], B, ['neck', 'head', 'head'], .3); S.ball((0, .16, -5.0), (.92, .42, 1.95), B, 'head', .3)
    S.run([(0, -.62, -2.4), (0, -.60, -4.2), (0, -.42, -6.0), (0, -.26, -6.95)], [1.02, .98, .60, .26], W, ['neck', 'jaw', 'jaw'], .06)
    for s, n in ((-1, 'L'), (1, 'R')):
        foil(S, (s * 1.0, -.5, -2.35), (s * 5.0, -1.25, -.75), (0, 0, -1), lambda u: .55 * (1 - u) ** .5 * (1 + .10 * np.sin(u * 40)) + .12 * (1 - u), lambda u: .16 * (1 - u) + .03, W, ['f%s1' % n, 'f%s2' % n, 'f%s3' % n], lambda u: -.25 * u * u, .14)
        foil(S, (s * .05, .05, 6.65), (s * 2.35, .05, 7.55), (0, 0, -1), lambda u: .72 * (1 - u ** 1.6) + .05, lambda u: .10 * (1 - u) + .022, B, ['fluke', 'k' + n], lambda u: .30 * np.sin(u * 3.1), .10)
        S.ball((s * .98, -.12, -3.85), (.10, .13, .20), B, 'head', .08); S.ball((s * 1.04, -.14, -3.88), .062, Mat((.01, .01, .012), 10), 'head', .004)
    S.ball((0, 1.10, 2.35), (.09, .36, .62), B, 't1', .30); [S.ball((x, .60 - abs(x) * .12, z), .055, B, 'head', .05) for x, z in [(0, -6.1), (0, -5.6), (0, -5.1), (0, -4.6), (-.35, -5.8), (.35, -5.8), (-.42, -5.2), (.42, -5.2), (-.5, -4.6), (.5, -4.6)]]
    def d(P, N, near): a = np.arctan2(P[:, 0], -(P[:, 1] + .1)); k = sstep(1.15, .75, np.abs(a)) * sstep(1.3, .2, P[:, 2]) * sstep(-7, -6.2, P[:, 2]) * (np.abs(P[:, 0]) < 1.6); return -.030 * k * (.5 + .5 * np.cos(a * 30)) ** 3
    S.displace(d)
    def tone(P, N, C, w): f = fbm(P * 1.3, 4)[:, None]; b = np.clip(sstep(-.35, -.95, P[:, 1] + .5 * (f[:, 0] - .5)) * (P[:, 2] < 3.5) * (np.abs(P[:, 0]) < 1.55), 0, 1)[:, None]; C = C * (1 - b) + np.array([.60, .62, .60]) * b; u = ((np.abs(P[:, 0]) > 1.7) & (P[:, 2] < 1) & (N[:, 1] > .2))[:, None]; C = np.where(u, C * .25 + .02, C); fl = ((P[:, 2] > 6.4) & (N[:, 1] < -.2))[:, None]; C = np.where(fl, C * .3 + .42 * sstep(.35, .6, f), C); return C * (.75 + .5 * f)
    S.tone = tone; bake('whale', [S.mesh('w')], J, lods=(.6, .16, .04), ao=24)
def manta():                                                                    # 7 m across, nose -z
    J = [('root', None, (0, 0, 0))] + [(n + str(i), 'root' if i == 1 else n + str(i - 1), (s * (.55 + .95 * (i - 1)), 0, -.1 + .10 * i)) for s, n in ((-1, 'L'), (1, 'R')) for i in (1, 2, 3)] + [('t%d' % i, 'root' if i == 1 else 't%d' % (i - 1), (0, .04, 1.1 + .62 * (i - 1))) for i in range(1, 6)]
    B = Mat((.030, .040, .060), 111, 1, .3); S = Sculpt(.026, k=.14, blend=.16); S.ball((0, 0, -.1), (.80, .26, 1.35), B, 'root', .2); S.ball((0, .05, -.55), (.62, .24, .80), B, 'root', .2)
    for s, n in ((-1, 'L'), (1, 'R')):
        foil(S, (s * .2, 0, -.15), (s * 3.45, .02, .70), (0, 0, -1), lambda u: 1.12 * (1 - u) ** .82 + .06, lambda u: .19 * (1 - u) ** 1.3 + .014, B, [n + '1', n + '2', n + '3'], lambda u: .42 * u - .5 * u * u, .16); S.run([(s * .50, -.02, -1.15), (s * .58, -.05, -1.50), (s * .48, -.09, -1.78)], [.13, .10, .045], B, 'root', .08); S.ball((s * .70, .03, -1.02), (.09, .09, .12), B, 'root', .05); S.ball((s * .77, .03, -1.04), .045, Mat((.01, .01, .012), 10), 'root', .003)
    S.box((0, -.03, -1.36), (.44, .035, .10), Mat((.01, .012, .015), 8), 'root', .03, '-'); S.run([(0, .04, .95), (0, .04, 1.6), (0, .04, 2.4), (0, .04, 3.3), (0, .04, 4.1)], [.10, .045, .028, .018, .008], B, ['t1', 't2', 't3', 't4'], .08); S.ball((0, .18, 1.05), (.03, .14, .18), B, 'root', .05)
    S.displace(lambda P, N, near: -.014 * (np.cos(P[:, 2] * 42 + np.abs(P[:, 0]) * 9) > .55) * (N[:, 1] < -.5) * (np.abs(np.abs(P[:, 0]) - .30) < .15) * (np.abs(P[:, 2] + .35) < .42))
    def tone(P, N, C, w): f = fbm(P * 2.6 + 3, 4); b = sstep(.1, -.35, N[:, 1])[:, None]; sp = sstep(.76, .82, noise(np.stack([P[:, 0] * 5, P[:, 2] * 5, P[:, 0] * 0 + 2], 1)))[:, None]; C = C * (1 - b) + (np.array([.74, .76, .76]) * (1 - .8 * sp)) * b; sh = (sstep(.22, .0, np.abs(P[:, 2] + .62 - np.abs(P[:, 0]) * .35)) * sstep(1.5, .9, np.abs(P[:, 0])) * sstep(.12, .3, np.abs(P[:, 0])) * (N[:, 1] > .3))[:, None]; return (C * (1 - sh) + .62 * sh) * (.8 + .4 * f[:, None])
    S.tone = tone; bake('manta', [S.mesh('m')], J, lods=(.6, .16, .04), ao=24)
NC = 26; ST = 2.3
def serpent():                                                                  # sea dragon, 62 m, nose -z; chain c0.. runs back from the skull
    J = [('head', 'c0', (0, 0, -.4)), ('jaw', 'head', (0, -.42, -.9))]; C = [('root', None, (0, 0, 0)), ('c0', 'root', (0, 0, .4))] + [('c%d' % i, 'c%d' % (i - 1), (0, 0, .4 + ST * i)) for i in range(1, NC)]; J = C + J
    B = Mat((.030, .115, .120), 112, 1, .3); U = Mat((.46, .42, .27), 112, 1, .8); D = Mat((.020, .050, .060), 9, 1); H = Mat((.50, .44, .32), 23, .8); F = Mat((.30, .085, .035), 114, 1, .3); rad = lambda z: 1.22 * sstep(-3, 13, z) * (1 - sstep(24, 61, z) * .93) + .22 * (1 - sstep(24, 61, z)) + .03
    S = Sculpt(.078, k=.12, blend=.7); Z = np.linspace(.2, .4 + ST * (NC - .2), NC * 2)
    for i in range(len(Z) - 1): b = 'c%d' % min(NC - 1, max(0, int((Z[i] - .4) / ST + .25))); S.cap((0, 0, Z[i]), (0, 0, Z[i + 1]), rad(Z[i]), rad(Z[i + 1]), B, b, .1)
    def sc(P, N, near): a = np.arctan2(P[:, 0], P[:, 1]); r = np.hypot(P[:, 0], P[:, 1]) + .01; be = sstep(2.15, 2.4, np.abs(a)); pl = .10 * np.minimum(r, 1) * (1 - ((P[:, 2] / .62) % 1)) ** .7; u = a * 7.2; v = P[:, 2] / .40; x = (u + .5 * (np.floor(v) % 2)) % 1 - .5; s = .075 * np.minimum(r, 1) * np.clip(1 - 2 * np.abs(x), 0, 1) ** .5 * (1 - (v % 1)); return be * pl + (1 - be) * s
    S.displace(sc); S.tone = lambda P, N, C, w: (lambda b, f: (C * (1 - b) + np.array([.42, .38, .24]) * b) * (.55 + .9 * f))(sstep(2.05, 2.4, np.abs(np.arctan2(P[:, 0], P[:, 1])))[:, None], fbm(P * 1.6, 4)[:, None]); body = S.mesh('body')
    K = Sculpt(.032, k=.16, blend=.25); up = 'head'; K.run([(0, 0, 1.0), (0, .05, -.2), (0, .12, -1.2)], [.55, .72, .70], B, ['c0', up], .2); K.run([(0, .15, -1.0), (0, .02, -2.4), (0, -.06, -3.5)], [.62, .42, .30], B, up, .2); K.ball((0, .10, -3.55), (.38, .24, .30), B, up, .15); K.ball((0, .10, -1.9), (.62, .20, 1.3), B, up, .2)
    K.run([(0, -.45, .1), (0, -.55, -1.2), (0, -.52, -2.5), (0, -.44, -3.45)], [.46, .40, .28, .20], U, 'jaw', .1); K.box((0, -.24, -2.35), (.34, .09, 1.35), D, up, .06, '-')
    for s in (-1, 1):
        K.run([(s * .30, .42, -.9), (s * .44, .46, -1.45), (s * .34, .30, -2.1)], [.16, .20, .07], B, up, .10); K.ball((s * .52, .27, -1.42), .165, Mat((1., .55, .08), 116, 1, .8), up, .006); K.ball((s * .60, .13, -1.45), (.10, .05, .24), B, up, .06); K.ball((s * .20, .24, -3.62), (.10, .09, .13), B, up, .08); K.ball((s * .22, .24, -3.78), (.05, .05, .08), D, up, .03, '-')
        K.run([(s * .36, .55, -.6), (s * .60, 1.05, .3), (s * .74, 1.35, 1.4), (s * .60, 1.75, 2.4)], [.17, .14, .09, .025], H, up, .05); K.run([(s * .52, .10, -.4), (s * .95, .22, .4), (s * 1.10, .30, 1.1)], [.13, .08, .02], H, up, .05); K.run([(s * .58, .95, .1), (s * .95, 1.25, .5), (s * 1.0, 1.55, 1.0)], [.08, .05, .015], H, up, .04)
        for i in range(11): z = -3.55 + .24 * i; w = .30 + .030 * i; b = .12 + .10 * (i in (1, 5)) + .02 * (i % 2); K.cap((s * w, -.16, z), (s * w * .97, -.20 - b * 1.5, z - .03), .050, .008, H, up, .015); K.cap((s * (w - .06), -.36, z + .10), (s * (w - .05), -.24 + b * .9, z + .08), .042, .008, H, 'jaw', .015)
    K.ball((0, -.34, -2.2), (.18, .05, 1.0), Mat((.45, .08, .07), 9), 'jaw', .04); K.displace(lambda P, N, near: .022 * (1 - np.abs(2 * fbm(P * 5, 3) - .95) * 2) * (P[:, 2] > -3.3)); K.tone = lambda P, N, C, w: C * (.55 + .9 * fbm(P * 2.4, 4)[:, None]); head = K.mesh('hd'); p = Part()
    G = Sculpt(.040, k=.02, blend=.1)
    for i in range(1, NC - 1):
        for q in (0, .5): z = .4 + ST * (i + q); r = rad(z); hh = (1.25 * math.sin(min(1, i / 5) * 1.57) * (1 - .55 * i / NC)) * (1 if q == 0 else .72); foil(G, (0, r * .8, z), (0, r + hh, z + .75 * hh), (0, 0, 1), lambda u, h=hh: (.52 * (1 - u) + .03) * (.55 + .5 * h), lambda u: .055 * (1 - u) + .014, F, ['c%d' % i])
    for s in (-1, 1):
        for j, (y, a) in enumerate(((.55, .25), (.15, -.05), (-.3, -.35))): foil(G, (s * .45, y * .7, .1), (s * (1.75 - .2 * j), y + a * 2 + .35, 1.5), (0, 1, -.4), lambda u: .26 * (1 - u) + .20 * np.sin(u * 3.1) + .02, lambda u: .035 * (1 - u) + .012, F, ['head'], k=.02)
        foil(G, (s * .9, -.4, 9.6), (s * 5.2, -1.2, 13.4), (0, .15, -1), lambda u: .95 * (1 - u) + .55 * np.sin(u * 3.1) + .05, lambda u: .12 * (1 - u) + .02, F, ['c4'], k=.02)
        p.on('head').tube([(s * .24, .05, -3.6), (s * .85, -.25, -3.9), (s * 1.5, -.7, -2.8), (s * 1.9, -.6, -1.0), (s * 2.3, -.9, 1.0)], .05, U, n=8, rs=[.055, .05, .04, .028, .008])
    foil(G, (0, 0, 57), (0, 3.2, 62.5), (0, -.3, 1), lambda u: 1.1 * (1 - u) + .7 * np.sin(u * 3.1) + .04, lambda u: .07 * (1 - u) + .015, F, ['c%d' % (NC - 1)]); foil(G, (0, 0, 57), (0, -2.4, 61.5), (0, .3, 1), lambda u: .9 * (1 - u) + .5 * np.sin(u * 3.1) + .04, lambda u: .07 * (1 - u) + .015, F, ['c%d' % (NC - 1)])
    G.displace(lambda P, N, near: .016 * np.cos((P[:, 2] - P[:, 1] * .75) * 26)); bake('serpent', [body, head, G.mesh('fins')] + p.obs, J, lods=(.55, .16, .05), ao=20, reach=1.2)
def phoenix():                                                                  # firebird: 3 m body, 9 m across, tail plumes; nose -z
    J = [('root', None, (0, 0, 0)), ('n1', 'root', (0, .12, -.55)), ('n2', 'n1', (0, .35, -.90)), ('n3', 'n2', (0, .62, -1.15)), ('head', 'n3', (0, .80, -1.40))] + [('p%d' % i, 'root' if i == 1 else 'p%d' % (i - 1), (0, .02, .85 + .75 * (i - 1))) for i in range(1, 9)]
    for s, n in ((-1, 'L'), (1, 'R')): J += [('%s1' % n, 'root', (s * .28, .16, -.30)), ('%s2' % n, '%s1' % n, (s * 1.35, .16, -.55)), ('%s3' % n, '%s2' % n, (s * 2.75, .16, -.30))]
    R, O, Y = Mat((.85, .10, .015), 113, 1, .35), Mat((1., .33, .03), 113, 1, .55), Mat((1., .70, .20), 113, 1, .85); S = Sculpt(.022, k=.10, blend=.12)
    S.run([(0, 0, .75), (0, 0, .2), (0, .04, -.35), (0, .16, -.60), (0, .38, -.92), (0, .64, -1.18), (0, .82, -1.42)], [.13, .33, .36, .25, .16, .12, .14], R, ['root', 'root', 'root', 'n1', 'n2', 'n3'], .1); S.run([(0, .82, -1.50), (0, .76, -1.72), (0, .66, -1.80)], [.07, .04, .010], Mat((.9, .6, .2), 27), 'head', .03); [S.ball((s * .105, .86, -1.50), .026, Mat((1., .9, .5), 11, 1, .8), 'head', .003) for s in (-1, 1)]
    for s, n in ((-1, 'L'), (1, 'R')): S.run([(s * .2, .14, -.28), (s * 1.35, .16, -.55), (s * 2.75, .16, -.30), (s * 3.3, .16, -.05)], [.17, .10, .06, .03], R, [n + '1', n + '2', n + '3'], .08)
    S.displace(lambda P, N, near: .012 * np.cos(P[:, 2] * 46 + np.cos(np.arctan2(P[:, 0], P[:, 1]) * 14) * 1.6)); body = S.mesh('b'); p = Part()
    def feather(b, o, d, L, w, m, dy=0., curl=0.):
        o = V(o); d = V(d); d /= np.linalg.norm(d); sd = np.cross(d, V(0, 1, 0)); sd /= np.linalg.norm(sd); q = bmesh.new(); rows = []
        for i in range(9): t = i / 8; ww = w * (math.sin(min(1, t * 1.25 + .16) * math.pi * .92) ** .6 if t < .98 else .02); c = o + d * L * t + V(0, dy * t + curl * t * t, 0); rows.append([q.verts.new([float(x) for x in c + sd * ww * k + V(0, -.05 * w * abs(k) * 4 * t, 0)]) for k in (-1, -.5, 0, .5, 1)])
        for i in range(8):
            for j in range(4): q.faces.new((rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]))
        p.on(b).bm(q, m, 0, solid=.008, smooth=80)
    for s, n in ((-1, 'L'), (1, 'R')):
        for i in range(10): t = i / 9; a = -.35 + 1.35 * (1 - t); feather(n + '3', (s * (2.55 + .75 * t), .15 - .012 * i, -.30 + .30 * t), (s * math.cos(a * 1.0), 0, .12 + math.sin(max(a, .02))), 1.95 - .5 * (1 - t), .15, O if i % 2 else Y, .05, .10)
        for i in range(12): t = i / 11; feather(n + '2', (s * (1.35 + 1.35 * t), .14 - .008 * i, -.50 + .25 * t), (s * (.10 + .25 * t), 0, 1), 1.35, .15, O if i % 3 else R, -.02, .05)
        for i in range(9): t = i / 8; feather(n + '1', (s * (.35 + 1.0 * t), .13 - .008 * i, -.28 - .22 * t), (s * .10, 0, 1), 1.15, .15, R if i % 2 else O, -.04)
        for r in range(2):
            for i in range(26): t = i / 25; x = .35 + 2.6 * t; feather(n + ('1' if x < 1.35 else '2' if x < 2.75 else '3'), (s * x, .20 - .02 * r, -.52 + .10 * r + .22 * max(0, t - .5)), (s * (.12 + .4 * t), 0, 1), .62 + .25 * r, .085, R if (i + r) % 3 else O, -.03)
    for k in range(7):
        x = (k - 3) / 3; m = (O, Y, R)[k % 3]; L = 5.6 - 1.6 * abs(x)
        for i in range(1, 8): z0 = .8 + .75 * (i - 1); [feather('p%d' % i, (x * (.10 + .16 * i) + sg * .02, -.02 * abs(x) * i, z0 + .25 * j), (x * .20 + sg * .45, 0, 1), .42, .045, m, 0) for j in range(3) for sg in (-1, 1) if z0 < L]
        p.on('p%d' % (7 if abs(x) < .5 else 5)).ball((x * (.10 + .16 * L / .75), -.02 * abs(x) * 6, L + .5), (.16, .02, .24), Y, n=12)
    for i in range(5): feather('head', (0, .90 + .01 * i, -1.42), ((i - 2) * .18, 0, 1), .55, .035, Y, .30 + .04 * i, -.05)
    bake('phoenix', [body] + p.obs, J, lods=(.7, .25, .08), ao=12)
def galleon():                                                                  # 46 m, bow -z
    p = Part(); W = Mat((.20, .115, .055), 16, .9); D = Mat((.085, .050, .030), 16, .9); G = Mat((.62, .40, .12), 27); SA = Mat((.62, .55, .42), 6, 1); RO = Mat((.10, .075, .05), 6); LA = Mat((1., .62, .25), 11, 1, .5); BL = Mat((.03, .03, .035), 2)
    def sec(z): t = (z + 20) / 40; w = 5.2 * math.sin(min(1, max(.03, t * 1.9 + .02)) * math.pi / 2) ** .8 * (1 - .22 * sstep(.7, 1, t)); top = 3.4 + 2.2 * sstep(.30, .0, t) + 4.0 * float(sstep(.60, .98, t)); kl = -3.2 + 2.6 * float(sstep(.18, 0, t)) + 1.0 * float(sstep(.8, 1, t)); return [V(0, kl, z), V(w * .45, kl + .7, z), V(w * .88, -.6, z), V(w * 1.02, 1.0, z), V(w * .94, 2.6, z), V(w * .84, top, z), V(w * .78, top, z), V(w * .78, top - 1.1, z), V(0, top - 1.0, z), V(-w * .78, top - 1.1, z), V(-w * .78, top, z), V(-w * .84, top, z), V(-w * .94, 2.6, z), V(-w * 1.02, 1.0, z), V(-w * .88, -.6, z), V(-w * .45, kl + .7, z)]
    Z = np.linspace(-20, 20, 33); p.loft([sec(z) for z in Z], W, sub=1, bevel=0)
    for y0, k in ((.4, .04), (2.0, .05), (2.9, .05)):
        for s in (-1, 1): p.tube([(s * abs((lambda S: np.interp(y0, [S[2][1], S[3][1], S[4][1], S[5][1]], [S[2][0], S[3][0], S[4][0], S[5][0]]))(sec(z))) + s * .06, y0 + 1.6 * float(sstep(5, 20, z)) * .5 + 1.0 * float(sstep(-8, -20, z)) * .5, z) for z in Z[1:]], .13, G if y0 == 2.9 else D, n=6, res=1)
    for s in (-1, 1):
        for i in range(13): z = -12 + 2.15 * i; S0 = sec(z); x = float(np.interp(1.45, [S0[3][1], S0[4][1]], [S0[3][0], S0[4][0]])); p.box((s * x, 1.45, z), (.16, .85, .85), D, .03); p.cyl((s * (x - .2), 1.45, z), (s * (x + .75), 1.50, z), .17, BL, n=12)
        for z in np.arange(-18, 19.5, .9): S0 = sec(z); p.cyl((s * S0[5][0] * .97, S0[5][1] - .1, z), (s * S0[5][0] * .97, S0[5][1] + .75, z), .055, D, n=6)
        p.tube([(s * sec(z)[5][0] * .97, sec(z)[5][1] + .78, z) for z in np.arange(-18, 19.6, 1.5)], .08, G, n=6, res=2)
    for r in range(3): [p.box((x * 1.12, 2.4 + 1.55 * r, 20.12), (.78, 1.0, .10), LA, .04) for x in range(-3, 4)]; p.box((0, 1.65 + 1.55 * r, 20.2), (8.2 - .4 * r, .22, .5), G, .06)
    p.lathe([(.02, 0), (.42, .1), (.48, .7), (.36, 1.1), (.02, 1.35)], LA, 10, c=(0, 8.6, 20.4)); p.tube([(0, 2.5, -18), (0, 5.2, -23), (0, 7.8, -29)], .34, D, n=10, rs=[.4, .32, .16]); p.ball((0, 3.2, -20.6), (.5, .9, .7), G)
    def sail(z, y, w, h, belly, m=SA):
        q = bmesh.new(); N = 14; R = [[q.verts.new((w * (u - .5) * (1 + .10 * (1 - v)) , y + h * (v - .5) + .35 * (1 - v) * (2 * abs(u - .5)) ** 2, z - belly * math.sin(math.pi * min(1, .12 + u * .76 + .06)) ** .8 * math.sin(math.pi * (.10 + .84 * (1 - v)) ) ** .8)) for u in np.linspace(0, 1, N)] for v in np.linspace(0, 1, N)]
        for i in range(N - 1): [q.faces.new((R[i][j], R[i][j + 1], R[i + 1][j + 1], R[i + 1][j])) for j in range(N - 1)]
        p.bm(q, m, 0, solid=.05, smooth=80); p.cyl((-w * .55, y + h * .5, z + .1), (w * .55, y + h * .5, z + .1), .17, D, r2=.17, n=10); p.cyl((-w * .57, y - h * .5 + .1, z + .1), (w * .57, y - h * .5 + .1, z + .1), .12, D, n=8)
    for z, H, k in ((-11.5, 26, .92), (0, 31, 1.08), (12.5, 25, .80)):
        b = 2.5 if z < 10 else 5.; p.tube([(0, b - 3, z), (0, H * .55, z), (0, H, z)], .4, D, n=12, rs=[.46, .36, .12]); sail(z - .5, b + 6.0, 13.5 * k, 7.4, 2.1); sail(z - .5, b + 13.6, 10.8 * k, 6.2, 1.8); sail(z - .5, b + 19.6, 7.8 * k, 4.4, 1.2); p.lathe([(.4, 0), (1.05, .15), (1.15, 1.0), (1.05, 1.0), (.95, .25), (.3, .2)], D, 14, c=(0, b + 16.6, z))
        for s in (-1, 1):
            x = sec(max(-18, min(18, z + 1.2)))[5]
            for i in range(6): p.tube([(s * abs(x[0]), x[1] + .3, z - .4 + .75 * i), (s * .25, b + 16.4, z + .1)], .035, RO, n=4, res=1)
            for j in range(12): t = (j + 1) / 13; a, c = [V(s * abs(x[0]), x[1] + .3, z - .4 + .75 * i) * (1 - t) + V(s * .25, b + 16.4, z + .1) * t for i in (0, 5)]; p.tube([a, c], .022, RO, n=4, res=1)
        p.tube([(0, H - 1, z), (0, (H + 9) * .5 + (3 if z > 0 else 0), z - 7), (0, 7.5 if z < -10 else 20, z - (17 if z < -10 else 11.5))], .04, RO, n=4, res=2)
    q = bmesh.new(); R = [[q.verts.new((.03 * math.sin(i), 31.2 + .9 * v, .2 - .5 * i)) for v in (0, 1)] for i in range(9)]; [q.faces.new((R[i][0], R[i][1], R[i + 1][1], R[i + 1][0])) for i in range(8)]; p.bm(q, Mat((.35, .03, .02), 6), 0, solid=.03)
    p.at((0, 4.7, 9.5)).box((0, 0, 0), (6.4, 2.4, .2), D, .04); [p.box((x, 4.8, 9.36), (.7, .9, .08), LA, .02) for x in (-1.9, 1.9)]; [p.box((0, 2.62, z), (2.2, .18, 2.2), D, .05) for z in (-6, 5)]; bake('galleon', p.obs, None, lods=(1, .35, .10), ao=20, reach=3)
def lighthouse():                                                               # 46 m on its rock; light at y 40
    p = Part(); W = Mat((.62, .60, .55), 21, 1); R = Mat((.10, .16, .36), 21, .8); D = Mat((.05, .055, .06), 2, 1.2); L = Mat((1., .8, .45), 11, 1, .5); f = lambda y: 4.6 - 1.9 * ((y - 8) / 28) ** .8
    for i in range(7): y0 = 8 + 4 * i; p.lathe([(f(y0 + t * 4) if y0 + t * 4 > 8 else 4.6, y0 + t * 4) for t in np.linspace(0, 1, 5)], R if i % 2 else W, 40)
    p.lathe([(2.6, 35.8), (4.0, 36.8), (4.0, 37.2), (.05, 37.2)], D, 40); p.lathe([(1.9, 37.2), (1.9, 38.1), (.05, 38.1)], W, 24); [p.cyl((1.9 * math.cos(a), 38, 1.9 * math.sin(a)), (1.9 * math.cos(a), 41.2, 1.9 * math.sin(a)), .07, D, n=6) for a in np.linspace(0, 6.283, 13)[:-1]]; p.lathe([(2.4, 41.2), (2.2, 41.6), (.9, 43.0), (.25, 43.4), (.3, 43.9), (.02, 44.3)], D, 24); p.lathe([(.05, 38.4), (.7, 38.9), (.9, 39.8), (.7, 40.7), (.05, 41.1)], L, 16)
    for r0, y in ((3.9, 37.9), (3.9, 37.55)): p.tube([(r0 * math.cos(a), y, r0 * math.sin(a)) for a in np.linspace(0, 6.283, 33)[:-1]], .05, D, n=6, closed=True, res=1)
    [p.cyl((3.9 * math.cos(a), 37.2, 3.9 * math.sin(a)), (3.9 * math.cos(a), 37.95, 3.9 * math.sin(a)), .05, D, n=6) for a in np.linspace(0, 6.283, 25)[:-1]]; [p.at((0, 12 + 6 * i, 0), ry(i * 1.9)).box((0, 0, -f(12 + 6 * i) - .0), (.8, 1.3, .5), L, .04) for i in range(4)]
    S = Sculpt(.42, k=2.4); G = Mat((.12, .115, .11), 12, .8); r = random.Random(3); S.ball((0, -1, 0), (13, 9.8, 12), G)
    for i in range(16): a = i * .393 + r.uniform(-.2, .2); q = r.uniform(8, 17); S.ball((q * math.cos(a), r.uniform(-4, 2.5), q * math.sin(a)), (r.uniform(3, 6), r.uniform(3, 7), r.uniform(3, 6)), G)
    S.displace(lambda P, N, near: 2.6 * (fbm(P * .22, 5) - .5) + .9 * (1 - 2 * np.abs(fbm(P * .5 + 7, 4) - .47) * 2) * .5); bake('lighthouse', [S.mesh('rock')] + p.obs, None, lods=(1, .3, .1), ao=20, reach=6)
def fish(name, col, belly, L=.6, deep=.5, stripe=None):
    S = Sculpt(L * .020, k=L * .06, blend=1); A = Mat(col, 117, 1, .3); B = Mat(belly, 117, 1, .5); h = L * deep * .5; S.ball((0, 0, -L * .06), (h * .42, h, L * .40), A); S.ball((0, -h * .22, -L * .08), (h * .38, h * .72, L * .34), B, k=L * .02); S.run([(0, 0, L * .2), (0, 0, L * .42)], [h * .35, h * .16], A, k=L * .06)
    for s in (-1, 1): foil(S, (0, 0, L * .40), (0, s * h * 1.05, L * .60), (0, 0, 1), lambda u: L * .05 * (1.2 - .4 * u), lambda u: L * .008, A, ['root'], k=L * .02); foil(S, (s * h * .30, -h * .2, -L * .12), (s * h * .9, -h * .5, L * .06), (0, .4, 1), lambda u: L * .05 * (1.2 - u * .6), lambda u: L * .005, B, ['root'], k=L * .01); S.ball((s * h * .30, h * .18, -L * .32), L * .030, Mat((.01, .01, .01), 10), k=.001)
    foil(S, (0, h * .6, -L * .05), (0, h * 1.45, L * .16), (0, 0, 1), lambda u: L * .16 * (1 - u * .7), lambda u: L * .006, A, ['root'], k=L * .02); foil(S, (0, -h * .6, L * .08), (0, -h * 1.2, L * .22), (0, 0, 1), lambda u: L * .08 * (1 - u * .6), lambda u: L * .006, A, ['root'], k=L * .02)
    if stripe is not None: S.tone = lambda P, N, C, w: np.where((np.abs(((P[:, 2] / L + .5) * 3.2) % 1 - .5) < .15)[:, None], np.array(stripe), C)
    bake(name, [S.mesh('f')], None, lods=(.5, .12, .03), ao=8)
def jelly():                                                                    # 1.2 m bell, tentacles 4 m; shader pulses it
    p = Part(); A = Mat((.55, .40, .95), 118, 1, .5); B = Mat((.95, .55, .75), 118, 1, .8); p.lathe([(.02, .42), (.20, .40), (.38, .30), (.52, .12), (.58, -.06), (.56, -.10), (.48, .06), (.34, .20), (.16, .28), (.02, .30)], A, 36, smooth=80); r = random.Random(2)
    for i in range(20): a = i / 20 * 6.283; p.tube([(math.cos(a) * (.55 - .02 * j) + r.uniform(-.1, .1) * j * .4, -.08 - .42 * j, math.sin(a) * (.55 - .02 * j) + r.uniform(-.1, .1) * j * .4) for j in range(9)], .008, A, n=4, res=2, rs=[.010] * 8 + [.002])
    for i in range(6): a = i * 1.047; p.tube([(math.cos(a + j * .5) * (.12 + .05 * (j % 2)), .22 - .28 * j, math.sin(a + j * .5) * (.12 + .05 * (j % 2))) for j in range(8)], .04, B, n=6, res=3, rs=[.05, .07, .055, .06, .045, .04, .025, .006])
    bake('jelly', p.obs, None, ao=0)
def kelp():                                                                     # one plant, 14 m; sways as leaves do
    p = Part(); S = Mat((.17, .14, .035), 17, .8); r = random.Random(5); st = []
    for k in range(5):
        a = k * 1.26; pts = [(math.cos(a) * (.15 + .05 * j) + .25 * math.sin(j * 1.1 + k), 14 * (.75 + .06 * k) * j / 12, math.sin(a) * (.15 + .05 * j) + .25 * math.cos(j * .9 + k * 2)) for j in range(13)]; p.tube(pts, .035, S, n=5, res=2)
        for j in range(1, 13):
            for m in range(3):
                q = V(pts[j]) + V(0, r.uniform(-.5, .5), 0); b = r.uniform(0, 6.283); d = V(math.cos(b), r.uniform(.15, .6), math.sin(b)); L = r.uniform(.9, 1.7); sd = np.cross(d, V(0, 1, 0)); sd /= np.linalg.norm(sd); g = bmesh.new(); R = [[g.verts.new([float(x) for x in q + d * L * t + sd * .11 * math.sin(math.pi * (.08 + .9 * t)) * u + V(0, -.35 * t * t * L + .03 * math.sin(t * 18) * u, 0)]) for u in (-1, 1)] for t in np.linspace(0, 1, 7)]; [g.faces.new((R[i][0], R[i][1], R[i + 1][1], R[i + 1][0])) for i in range(6)]; p.bm(g, Mat((.20, .21, .035) if m else (.30, .22, .04), 17), 0, smooth=80); m or p.ball(q + d * .05, .05, S, n=6)
    bake('kelp', p.obs, None, ao=0, lods=(1, .45, .15))
def coralA():
    r = random.Random(8); S = Sculpt(.014, k=.05); M = Mat((.95, .32, .22), 119, 1, .5, True)
    def grow(a, d, L, w, k):
        b = a + d * L; S.cap(a, b, w, w * .82, M)
        if k == 0: S.ball(b, w * 1.0, M); return
        for _ in range(3 if k > 2 else 2): e = d + V(r.uniform(-.75, .75), r.uniform(-.1, .5), r.uniform(-.75, .75)); grow(b, e / np.linalg.norm(e), L * .8, w * .80, k - 1)
    for i in range(5): a = i * 1.257; d = V(math.cos(a) * .55, 1, math.sin(a) * .55); grow(V(0, 0, 0), d / np.linalg.norm(d), .30, .075, 4)
    S.displace(lambda P, N, n: .010 * (fbm(P * 24, 2) - .4)); bake('coralA', [S.mesh('c')], None, lods=(.5, .15, .04), ao=16)
def coralB():                                                                   # sea fan
    r = random.Random(4); p = Part(); M = Mat((.75, .18, .60), 119, 1, .5, True)
    def grow(a, an, L, w, k):
        b = a + V(math.sin(an) * L, math.cos(an) * L, .04 * math.sin(a[0] * 7)); p.tube([a, (a + b) / 2 + V(0, 0, r.uniform(-.02, .02)), b], w, M, n=5, res=2, rs=[w, w * .9, w * .75])
        if k: [grow(b, an + s * r.uniform(.22, .48), L * .84, w * .70, k - 1) for s in (-1, 1)]
    grow(V(0, 0, 0), 0, .34, .040, 7); bake('coralB', p.obs, None, lods=(1, .4, .12), ao=0)
def coralC():                                                                   # brain coral, tubes and plates
    S = Sculpt(.022, k=.04); A = Mat((.62, .58, .22), 119, 1, .5, True); r = random.Random(6); S.ball((0, .28, 0), (.72, .58, .66), A); [S.ball((r.uniform(-.9, .9), r.uniform(0, .25), r.uniform(-.9, .9)), r.uniform(.2, .38), A) for _ in range(6)]
    S.displace(lambda P, N, n: .035 * np.cos(fbm(P * 2.3, 3) * 60)); T = Sculpt(.02, k=.03); B = Mat((.20, .35, .80), 119, 1, .5)
    for i in range(7): x, z, h = .95 + r.uniform(-.25, .25), .3 + r.uniform(-.35, .35), r.uniform(.5, 1.2); T.cap((x, 0, z), (x + r.uniform(-.15, .15), h, z + r.uniform(-.1, .1)), .08, .13, B); q = T.P[-1]; T.cap((x, h * .5, z), (x + .0, h + .3, z), .02, .085, B, op='-')
    P2 = Mat((.75, .45, .30), 119, 1, .5)
    for i in range(4): T.ball((-.95 + .1 * i, .25 + .20 * i, -.3 + .12 * i), (.55 - .06 * i, .045, .50 - .06 * i), P2); T.cap((-.95, 0, -.2), (-.9 + .1 * i, .25 + .2 * i, -.25), .08, .06, P2)
    bake('coralC', [S.mesh('a'), T.mesh('b')], None, lods=(.5, .15, .04), ao=16)
# ---- the city
HU, DK, LT, GR = lambda: Mat((.42, .47, .50), 22, .9), lambda: Mat((.10, .13, .16), 22, 1), lambda: Mat((.45, .85, 1.), 11, 1, .6), lambda: Mat((.10, .22, .05), 25)
FA = lambda c=(.16, .20, .24): Mat(c, 115, 1, .5)
def dome():                                                                     # 60 m across the floor's radius 60: ring, ribs and the town inside
    p = Part(); H, D, L, G = HU(), DK(), LT(), GR(); R0 = 60; p.lathe([(50, -10), (66, -9), (70, -5), (70, -1), (66, 2.0), (61.5, 2.6), (59.5, 2.4), (59, .4), (.1, .4)], H, 96, smooth=30); p.lathe([(70.1, -3.4), (70.35, -3.2), (70.35, -2.6), (70.1, -2.4)], L, 96); p.lathe([(63.6, 2.42), (63.6, 2.62), (64.4, 2.52), (64.4, 2.32)], L, 96)
    for i in range(24):
        a = i / 24 * 6.283; q = p.at((0, 0, 0), ry(a)); q.box((0, -4.5, -68), (5, 9, 6), D, .5); q.box((0, -2, -71.2), (2.6, 3.0, 1.0), H, .3); i % 3 or q.cyl((0, -40, -62), (0, -5, -62), 2.4, D, n=16)
    S = R0 + .6
    for i in range(16):
        for s in (-1, 1): a0 = i / 16 * 6.283; p.tube([(S * math.cos(e) * math.cos(a0 + s * e * .5), 1.5 + S * .82 * math.sin(e), S * math.cos(e) * math.sin(a0 + s * e * .5)) for e in np.linspace(0, 1.42, 15)], .42, H, n=6, res=1)
    p.lathe([(7.5, 1.5 + S * .815), (9.8, 1.5 + S * .815), (9.5, 3.5 + S * .82), (3, 6 + S * .82), (2.4, 14 + S * .82), (.2, 24 + S * .82)], H, 32); p.lathe([(2.6, 13 + S * .82), (2.9, 13.2 + S * .82), (2.9, 14.2 + S * .82), (2.6, 14.4 + S * .82)], L, 24); r = random.Random(11)
    for rr, n in ((44, 30), (33, 20), (21, 12)):
        for i in range(n):
            a = (i + r.uniform(-.2, .2)) / n * 6.283; h = r.uniform(6, 14) * (1.6 - rr / 60) * (1.8 if rr < 25 else 1.2); w = r.uniform(4.0, 6.5); q = p.at((rr * math.cos(a), .4, rr * math.sin(a)), ry(-a)); k = r.random()
            if k < .22: q.ball((0, 0, 0), (w * .7, 2.2, w * .8), G, n=12); [q.ball((r.uniform(-2, 2), 2.6, r.uniform(-2, 2)), r.uniform(1.0, 1.8), G, n=8) for _ in range(4)]
            elif k < .6: q.lathe([(w * .5, 0), (w * .5, h), (w * .42, h + .5), (.1, h + .8)], FA(), 18)
            else: q.box((0, h / 2, 0), (w, h, w * .9), FA((.20, .22, .25)), .25, taper=(.8, .8)); q.box((0, h + .5, 0), (w * .5, 1.2, w * .5), H, .15)
    p.lathe([(7.5, .4), (6.4, 12), (5.2, 24), (4.6, 34), (6.8, 37), (6.8, 39), (2, 41), (.3, 49)], FA((.24, .26, .28)), 32); [p.lathe([(x, y), (x + 1.4, y + .3), (x + 1.4, y + .7), (x, y + 1)], L, 32) for x, y in ((6.2, 13), (5.1, 25), (6.7, 38))]; bake('dome', p.obs, None, lods=(1, .35, .10), ao=20, reach=10)
def domeglass(): p = Part(); p.lathe([(60 * math.cos(e), 1.5 + 60 * .82 * math.sin(e)) for e in np.linspace(0, 1.46, 20)], Mat((.35, .75, .95), 120, 1, .5), 96, smooth=80); bake('domeglass', p.obs, None, ao=0, lods=(1, .4, .2))
def spire():                                                                    # 190 m tower of shells and rings
    p = Part(); H, D, L = HU(), DK(), LT(); f = lambda y: 17 * (1 - y / 200) ** 1.15 + 3.0 + 9 * math.exp(-((y - 118) / 13) ** 2); p.lathe([(f(y), y) for y in np.linspace(-6, 172, 60)] + [(1.2, 176), (.5, 205), (.05, 212)], FA((.20, .25, .29)), 48, smooth=50); p.lathe([(38, -14), (34, -4), (24, 0), (f(1), 3)], H, 48)
    for i in range(6): a0 = i * 1.047; p.tube([((f(y) + 1.3) * math.cos(a0 + y * .012), y, (f(y) + 1.3) * math.sin(a0 + y * .012)) for y in np.linspace(-4, 168, 26)], 1.1, H, n=8, res=2, rs=[1.7 - 1.2 * i / 25 for i in range(26)])
    for y, w in ((22, 15), (52, 11), (88, 9)): r = f(y); p.lathe([(r, y - 1.5), (r + w, y), (r + w + .8, y + 1), (r + w, y + 2.2), (r + 2, y + 4.4), (r, y + 4.8)], H, 48, smooth=30); p.lathe([(r + w + .7, y + .7), (r + w + 1.0, y + .9), (r + w + 1.0, y + 1.3), (r + w + .7, y + 1.5)], L, 48); [p.at((0, y - 1, 0), ry(k * 1.047)).tube([(r, -9, 0), (r + w * .7, -1.5, 0)], .5, D, n=8, res=1) for k in range(6)]
    p.lathe([(2.4, 180), (2.9, 180.4), (2.9, 181.6), (2.4, 182)], L, 20); bake('spire', p.obs, None, lods=(1, .4, .12), ao=20, reach=10)
def shells():                                                                   # cluster of nautilus-like habitats on legs
    p = Part(); H, D, L = HU(), DK(), LT(); r = random.Random(7)
    for i in range(7):
        a = i * 2.4; q0 = 9 + 5.2 * i ** .8; x, z = q0 * math.cos(a), q0 * math.sin(a); R0 = r.uniform(7, 12); y = 10 + r.uniform(0, 26); q = p.at((x, y, z)); q.lathe([(.05, -R0 * .55)] + [(R0 * math.cos(e), R0 * .55 * math.sin(e)) for e in np.linspace(-1.2, -.12, 8)] + [(R0 * 1.06, -.5), (R0 * 1.06, .5)] + [(R0 * math.cos(e), R0 * .62 * math.sin(e)) for e in np.linspace(.12, 1.3, 9)] + [(.05, R0 * .62)], FA((.24, .28, .31)), 40, smooth=40); q.lathe([(R0 * 1.05, -.25), (R0 * 1.09, -.2), (R0 * 1.09, .2), (R0 * 1.05, .25)], L, 40); [q.tube([(R0 * 1.02 * math.cos(e) * math.cos(b), R0 * .64 * math.sin(e), R0 * 1.02 * math.cos(e) * math.sin(b)) for e in np.linspace(.12, 1.45, 8)], .28, H, n=6, res=2) for b in np.linspace(0, 6.283, 11)[:-1]]
        p.cyl((x, -30, z), (x, y - R0 * .4, z), 2.0, D, r2=1.5, n=16); p.tube([(x, y, z), (x * .5, y * .6 + 6, z * .5), (0, 14, 0)], 1.5, H, n=12, res=5)
    p.lathe([(11, -30), (7, -6), (6, 14), (8, 20), (8, 26), (4, 32), (.5, 46), (.05, 52)], FA(), 32); bake('shells', p.obs, None, lods=(1, .35, .10), ao=20, reach=8)
def tube():                                                                     # 40 m of track along z, centre at 0
    p = Part(); H, D, L = HU(), DK(), LT()
    for z in (-20, 0): p.lathe([(3.5, z - .7), (4.2, z - .6), (4.2, z + .6), (3.5, z + .7), (3.5, z - .7)], H, 32, axis='z'); p.lathe([(4.2, z - .14), (4.28, z - .12), (4.28, z + .12), (4.2, z + .14)], L, 32, axis='z')
    for z in (-15, -10, -5, 5, 10, 15): p.lathe([(3.55, z - .15), (3.75, z - .15), (3.75, z + .15), (3.55, z + .15), (3.55, z - .15)], D, 32, axis='z')
    [p.box((s * .9, -2.7, 0), (.35, .5, 40), D, .06) for s in (-1, 1)]; p.box((0, -3.2, 0), (4.0, .6, 40), D, .1); [p.box((s * 3.62, 0, 0), (.16, .4, 40), H, .04) for s in (-1, 1)]; p.lathe([(3.4, -60), (1.6, -40), (1.3, -6), (2.4, -3.6)], D, 16, c=(0, 0, -20)); bake('tube', p.obs, None, lods=(1, .4, .12), ao=12)
def tubeglass(): p = Part(); p.lathe([(3.58, z) for z in np.linspace(-20, 20, 5)], Mat((.35, .75, .95), 120, 1, .5), 32, axis='z', smooth=80); bake('tubeglass', p.obs, None, ao=0, lods=(1, .5))
def tram():                                                                     # one car, 12 m, nose -z
    p = Part(); W = Mat((.66, .69, .70), 1, .8); G = Mat((1., .82, .52), 11, 1, .33); D = Mat((.04, .05, .06), 10); f = lambda z, w: [V(w * 1.9 * math.copysign(abs(math.cos(a)) ** .7, math.cos(a)), w * 1.95 * math.copysign(abs(math.sin(a)) ** .75, math.sin(a)) - .3, z) for a in np.linspace(0, 6.283, 25)[:-1]]
    p.loft([f(-6.2, .35), f(-5.8, .62), f(-4.8, .88), f(-3.6, 1), f(3.6, 1), f(4.8, .88), f(5.8, .62), f(6.2, .35)], W, sub=1); [p.box((s * 1.86, .35, z), (.16, 1.0, 1.35), G, .10) for s in (-1, 1) for z in (-3.0, -1.5, 0, 1.5, 3.0)]; [p.box((s * 1.88, -.75, 0), (.10, .20, 8.4), Mat((.10, .35, .85), 1), .04) for s in (-1, 1)]; p.ball((0, .25, -5.05), (1.15, .75, .85), D); [p.ball((s * .7, -.9, -5.6), .2, LT(), n=10) for s in (-1, 1)]; bake('tram', p.obs, None, ao=16)
def sub():                                                                      # two-seat explorer, 7 m, nose -z
    p = Part(); Y = Mat((.90, .50, .05), 1, .7); D = Mat((.05, .06, .07), 2, 1.2); H = Mat((.55, .58, .60), 2, 1); S = Sculpt(.035, k=.25); S.run([(0, 0, -.9), (0, 0, 1.2), (0, .05, 2.8)], [1.08, 1.0, .45], Y); S.ball((0, .85, .4), (.55, .5, 1.3), Y); [S.cap((s * 1.35, -.75, -1.2), (s * 1.35, -.75, 2.2), .38, .34, Y, k=.05) for s in (-1, 1)]; S.ball((0, 0, -1.55), 1.0, Y, k=.02, op='-')
    q = p; q.lathe([(1.0, -1.05), (1.13, -1.0), (1.13, -.8), (1.0, -.75)], H, 40, axis='z')
    for s in (-1, 1):
        [q.tube([(s * .8, -.4, z), (s * 1.3, -.7, z)], .11, D, n=8) for z in (-.6, 1.4)]; t = q.at((s * 1.25, .35, 2.3)); t.lathe([(.46, -.35), (.52, -.2), (.50, .3), (.44, .35), (.42, 0), (.46, -.35)], D, 24, axis='z'); [t.at((0, 0, 0), rz(k * 1.57)).box((0, .21, .02), (.12, .40, .03), H, .01) for k in range(4)]; q.box((s * .9, .3, 2.2), (.7, .10, .5), D, .03); q.cyl((s * .8, 1.05, -1.0), (s * .8, 1.05, -1.28), .17, D, n=14); q.cyl((s * .8, 1.05, -1.28), (s * .8, 1.05, -1.31), .15, Mat((.9, .95, 1.), 11, 1, .9), n=14); q.box((s * .55, .95, -.8), (.5, .08, .12), D, .02)
        q.tube([(s * .75, -.85, -1.0), (s * .95, -1.05, -1.9), (s * .55, -.95, -2.6)], .07, H, n=8); [q.tube([(s * .55, -.95, -2.6), (s * .55 + k * .12, -.95, -2.75), (s * .55 + k * .05, -.95, -2.95)], .03, H, n=6) for k in (-1, 1)]
    q.plate([(1.5, 2.2), (1.7, 3.3), (.4, 3.5), (.3, 2.4)][::-1], .08, Y, 'x', 0, .02); q.tube([(0, 1.3, .8), (0, 1.9, .9)], .03, D, n=6); q.box((0, -.25, -1.05), (.7, .5, .3), D, .05); [q.box((s * .3, -.2, -1.0), (.36, .8, .35), Mat((.12, .13, .15), 7), .08) for s in (-1, 1)]; bake('sub', [S.mesh('h')] + p.obs, None, lods=(1, .4, .1), ao=20)
def subglass(): p = Part(); p.ball((0, 0, -1.25), .99, Mat((.5, .8, .95), 120, 1, .3), n=36); bake('subglass', p.obs, None, ao=0, lods=(1, .4))
def liner():                                                                    # 150 m cargo submarine, nose -z
    p = Part(); H, D, L = HU(), DK(), LT(); f = lambda z, w, h, y=0: [V(w * math.copysign(abs(math.cos(a)) ** .8, math.cos(a)), y + h * math.copysign(abs(math.sin(a)) ** .8, math.sin(a)), z) for a in np.linspace(0, 6.283, 25)[:-1]]
    p.loft([f(-75, 1.5, 1), f(-73, 5, 3.5), f(-66, 9.5, 6.5), f(-52, 12.5, 8.6), f(20, 13, 9), f(48, 10, 7.4), f(66, 5, 4.2), f(75, 2.4, 2.2)], H, sub=1); p.loft([f(-44, 2.5, 3, 9), f(-40, 4, 7, 9.5), f(-24, 4, 7, 9.5), f(-14, 1.5, 4, 9)], H, sub=1); [p.box((s * 12.6, 1.5 + 2.1 * r, z), (.6, .7, 1.5), Mat((1., .78, .45), 11, 1, .45), .1) for s in (-1, 1) for r in range(2) for z in np.arange(-48, 18, 3.1)]; p.ball((0, 1.2, -68), (6.8, 3.2, 6.5), Mat((.02, .03, .04), 10))
    for s in (-1, 1):
        p.lathe([(2.6, 52), (3.6, 53), (3.8, 60), (3.0, 66), (2.7, 66), (2.6, 60), (.05, 58)], D, 28, axis='z', c=(s * 11, 0, 0)); p.lathe([(.05, 63), (2.6, 63), (2.6, 62.8), (.05, 62.8)], LT(), 28, axis='z', c=(s * 11, 0, 0)); p.box((s * 8, 0, 57), (6, 1.2, 7), H, .3); p.box((s * 13.2, -2.6, -14), (.5, .5, 70), L, .1); p.plate([(-1, 58), (-1, 72), (12, 76), (12, 68)], .7, H, 'x', s * 3, .15); p.box((s * 6.5, 13.0, -33), (7, .6, 4), H, .2)
    for i in range(90): r = random.Random(i); z = r.uniform(-50, 45); a = r.uniform(.25, 2.9); q = p.at((12.6 * math.cos(a), 8.6 * math.sin(a) * .98, z), rz(a)); q.box((0, 0, 0), (r.uniform(.4, 1.2), r.uniform(1, 3.4), r.uniform(1.5, 6)), D if i % 3 else H, .1, 1)
    bake('liner', p.obs, None, lods=(1, .4, .12), ao=16, reach=6)
def seabed():
    S = Sculpt(.34, k=2.0); G = Mat((.20, .21, .20), 12, 1); r = random.Random(9); S.ball((0, -2, 0), (9, 7, 8), G)
    for i in range(12): a = i * .52; q = r.uniform(4, 9); S.ball((q * math.cos(a), r.uniform(-3, 5), q * math.sin(a)), (r.uniform(2, 5), r.uniform(3, 9), r.uniform(2, 5)), G)
    S.displace(lambda P, N, near: 2.6 * (fbm(P * .20, 5) - .5) + .8 * (1 - 4 * np.abs(fbm(P * .45 + 7, 4) - .47))); bake('crag', [S.mesh('r')], None, lods=(1, .3, .08), ao=20, reach=5)
main(dict(whale=whale, manta=manta, serpent=serpent, phoenix=phoenix, galleon=galleon, lighthouse=lighthouse, fishA=lambda: fish('fishA', (.75, .78, .80), (.85, .86, .84), .5, .42), fishB=lambda: fish('fishB', (1., .45, .04), (1., .62, .15), .36, .85, (.92, .93, .95)), fishC=lambda: fish('fishC', (.04, .16, .75), (.95, .80, .10), .34, .8), jelly=jelly, kelp=kelp, coralA=coralA, coralB=coralB, coralC=coralC, dome=dome, domeglass=domeglass, spire=spire, shells=shells, tube=tube, tubeglass=tubeglass, tram=tram, sub=sub, subglass=subglass, liner=liner, crag=seabed))
