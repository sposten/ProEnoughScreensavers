# People: one anatomy, several outfits. blender -b -P Tools/bl/human.py -- rider marine raider
import sys, os; sys.path.insert(0, os.path.dirname(__file__))
from kit5 import *
def joints(hw=.092, thigh=.92, knee=.50, ankle=.085, sh=.178, shY=1.425, ua=.285, fa=.255, out=22):
    o = math.radians(out); J = [('hips', None, (0, .98, 0)), ('spine', 'hips', (0, 1.09, .005)), ('chest', 'spine', (0, 1.25, .012)), ('neck', 'chest', (0, 1.475, .018)), ('head', 'neck', (0, 1.565, .005))]
    for s, n in ((-1, 'L'), (1, 'R')):
        S = V(s * sh, shY, .012); E = S + ua * V(s * math.sin(o), -math.cos(o), .02); W = E + fa * V(s * math.sin(o * .8), -math.cos(o * .8), -.10)
        J += [('arm' + n, 'chest', S), ('fore' + n, 'arm' + n, E), ('hand' + n, 'fore' + n, W), ('thigh' + n, 'hips', V(s * hw, thigh, 0)), ('shin' + n, 'thigh' + n, V(s * hw * 1.04, knee, -.012)), ('foot' + n, 'shin' + n, V(s * hw * 1.06, ankle, .022)), ('toe' + n, 'foot' + n, V(s * hw * 1.12, .025, -.115))]
    return J
def folds(J, amp=.006, joints_=('fore', 'shin', 'thigh', 'spine'), rad=.13, freq=17, cls=(6,)):
    C = [V(p) for n, _, p in J if n.startswith(joints_)]
    def f(P, N, near): m = np.full(len(P), .25); 
    def f(P, N, near):
        m = np.full(len(P), .22)
        for c in C: m = np.maximum(m, np.exp(-(np.linalg.norm(P - c, axis=1) / rad) ** 2))
        q = P * V(freq * .55, freq * 1.5, freq * .55); w = fbm(q * .5 + 3, 3) * 2.2; r = 1 - np.abs(2 * fbm(q + w[:, None], 3) - .95) * 2.0; return amp * m * np.clip(r, -1, 1) * getattr(f, 'mask', lambda P, n: 1)(P, near)
    return f
def body(S, J, M, bulk=1.0, waist=1.0, skinarms=False, bare=False, loose=1.0):
    """M: dict with torso, arm, fore, glove, leg, shin, boot, skin"""
    d = {n: V(p) for n, _, p in J}; b = bulk; T = M['torso']; lg = M['leg']; q = loose
    S.ball((0, .965, .012), V(.148, .105, .108) * V(b, 1, b), lg, 'hips', .05); S.ball((0, .93, .055), V(.125, .085, .075) * b, lg, 'hips', .04)
    S.cap((0, 1.0, .0), (0, 1.12, .0), .118 * waist * b, .118 * waist * b, M.get('belly', T), 'spine', .06, flat=(1.12, 1, .82)); S.cap((-.05, 1.22, .004), (.05, 1.22, .004), .125 * b, .125 * b, T, 'chest', .06, flat=(1, 1.1, .85)); S.cap((-.075, 1.335, .008), (.075, 1.335, .008), .112 * b, .112 * b, T, 'chest', .06, flat=(1, 1, .92))
    S.cap((-.10, 1.425, .018), (.10, 1.425, .018), .058, .058, T, 'chest', .05); S.cap((0, 1.50, .022), (0, 1.60, .010), .055, .055, M.get('neck', M['skin']), 'neck', .03); S.cap((0, 1.40, .03), (0, 1.49, .022), .075, .056, M.get('neck', M['skin']), 'neck', .04)
    if bare:
        for s in (-1, 1): S.ball((s * .072, 1.335, -.072), (.078, .058, .035), T, 'chest', .025); S.ball((s * .085, 1.28, .09), (.07, .10, .03), T, 'chest', .04); [S.ball((s * .034, 1.20 - i * .058, -.098 * waist), (.032, .026, .016), T, 'spine', .018) for i in range(3)]; S.cap((s * .02, 1.42, -.055), (s * .15, 1.435, -.02), .013, .012, T, 'chest', .02)
    for s, n in ((-1, 'L'), (1, 'R')):
        A, E, W = d['arm' + n], d['fore' + n], d['hand' + n]; H, K, F, O = d['thigh' + n], d['shin' + n], d['foot' + n], d['toe' + n]; ax = (E - A) / np.linalg.norm(E - A); fx = (W - E) / np.linalg.norm(W - E)
        S.ball(A + V(s * .012, -.012, 0), V(.066, .072, .066) * b, M['arm'], 'arm' + n, .035); S.cap(A, E, .050 * b * q, .041 * b * q, M['arm'], 'arm' + n, .03); S.ball(A + ax * .13 + V(0, 0, -.018), V(.040, .075, .040) * b, M['arm'], 'arm' + n, .03); S.ball(A + ax * .15 + V(0, 0, .022), V(.036, .085, .036) * b, M['arm'], 'arm' + n, .03)
        S.cap(E, W, .042 * b * q, .029 * b * q, M['fore'], 'fore' + n, .025); S.ball(E + fx * .075 + V(s * .008, 0, .0), V(.042, .075, .044) * b, M['fore'], 'fore' + n, .03)
        # a loosely closed hand
        g = M['glove']; z = V(0, 0, -1); S.ball(W + fx * .045, (.027, .048, .042), g, 'hand' + n, .02, rot=rz(-s * .25)); 
        for i in range(4): p0 = W + fx * .085 + V(0, .004 * abs(i - 1.5), -.030 + .020 * i); p1 = p0 + fx * .034 + V(-s * .012, 0, -.004); p2 = p1 + V(-s * .030, -.010, -.004); p3 = p2 + V(-s * .010, .024, 0); S.run([p0, p1, p2, p3], [.0115, .0108, .010, .009], g, 'hand' + n, .006)
        S.run([W + fx * .03 + V(-s * .012, 0, -.032), W + fx * .062 + V(-s * .034, 0, -.050), W + fx * .092 + V(-s * .044, 0, -.036)], [.0135, .0120, .010], g, 'hand' + n, .010)
        S.cap(H + V(0, .02, 0), K, .083 * b * q, .056 * q, lg, 'thigh' + n, .05); S.ball(H + (K - H) * .35 + V(s * .008, 0, -.018), V(.074, .15, .068) * b, lg, 'thigh' + n, .04); S.ball(H + (K - H) * .4 + V(0, 0, .028), V(.066, .15, .055) * b, lg, 'thigh' + n, .04); S.ball(K + V(0, .005, -.022), V(.045, .052, .038) * q, lg, 'shin' + n, .03)
        S.cap(K, F, .052 * q, .036 * q, M['shin'], 'shin' + n, .03); S.ball(K + (F - K) * .28 + V(0, 0, .026), V(.048, .095, .046) * b, M['shin'], 'shin' + n, .035)
        B = M['boot']; S.ball(F + V(0, -.01, .006), (.042, .05, .052), B, 'foot' + n, .025); S.cap(F + V(0, -.045, .030), F + V(0, -.050, -.05), .036, .038, B, 'foot' + n, .025); S.cap(F + V(0, -.046, -.06), O + V(0, .006, -.012), .042, .034, B, 'foot' + n, .03, flat=(1.1, .85, 1)); S.cap(O + V(-.012, .006, -.03), O + V(.012, .006, -.03), .031, .031, B, 'toe' + n, .02, flat=(1.1, .9, 1)); S.box(V(F[0], .010, -.030), (.043, .010, .125), M.get('sole', B), 'foot' + n, .006, rd=.008)
def head(S, d, skin, hair=None, y=0, beard=None, z=0.0, eyes=True, rough=1):
    H = V(0, 1.66 + y, -.012 + z); S.ball(H + V(0, .028, .018), (.076, .092, .094), skin, 'head', .02); S.ball(H + V(0, -.045, -.020), (.058, .066, .068), skin, 'head', .03); S.cap(H + V(-.022, -.092, -.054), H + V(.022, -.092, -.054), .021, .021, skin, 'head', .03); S.cap(H + V(-.045, .034, -.066), H + V(.045, .034, -.066), .017, .017, skin, 'head', .02)
    S.run([H + V(0, .028, -.082), H + V(0, -.014, -.106), H + V(0, -.026, -.098)], [.010, .0135, .012], skin, 'head', .012)
    for s in (-1, 1): S.ball(H + V(s * .016, -.026, -.092), (.010, .009, .012), skin, 'head', .008); S.ball(H + V(s * .044, -.012, -.062), (.026, .020, .022), skin, 'head', .02); S.ball(H + V(s * .078, -.004, .012), (.011, .030, .019), skin, 'head', .008, rot=ry(s * .35)); S.ball(H + V(s * .031, .010, -.088), (.021, .013, .014), skin, 'head', .012, op='-'); S.cap(H + V(s * .052, -.045, -.03), H + V(s * .03, -.095, -.045), .020, .018, skin, 'head', .03)
    S.cap(H + V(-.018, -.058, -.088), H + V(.018, -.058, -.088), .0085, .0085, Mat((.44, .24, .19), 8, .9), 'head', .012)
    if eyes:
        for s in (-1, 1): S.ball(H + V(s * .031, .009, -.074), .0138, Mat((.75, .73, .70), 3 if False else 10, .4), 'head', .001); S.ball(H + V(s * .031, .009, -.0835), (.0068, .0068, .0058), Mat((.05, .035, .02), 10), 'head', .0005)
def tone(P, N, C, who): return C * (.86 + .26 * fbm(P * 9, 3))[:, None]

def mxhelmet(S, shell, trim, lens, y=0):                                  # off-road helmet with peak, chin bar and goggles
    H = V(0, 1.672 + y, .0); k = 'head'; S.ball(H + V(0, .030, .020), (.118, .125, .142), shell, k, .01); S.run([H + V(-.102, -.045, .02), H + V(-.080, -.085, -.090), H + V(0, -.090, -.158), H + V(.080, -.085, -.090), H + V(.102, -.045, .02)], [.044, .034, .036, .034, .044], shell, k, .03)
    S.ball(H + V(0, .000, -.115), (.084, .046, .085), shell, k, .012, op='-'); S.box(H + V(0, -.088, -.172), (.034, .012, .03), Mat((.02, .02, .022), 0), k, .004, op='paint'); 
    S.box(H + V(0, .128, -.128), (.092, .009, .092), trim, k, .012, rot=rx(-.16), rd=.006); S.box(H + V(0, .150, -.05), (.020, .012, .10), trim, k, .02, rot=rx(-.10)); 
    for s in (-1, 1): S.cap(H + V(s * .06, .138, .06), H + V(s * .078, .120, -.06), .012, .010, trim, k, .02); S.ball(H + V(s * .115, -.005, .02), (.012, .02, .02), Mat((.05, .05, .055), 0), k, .008); S.box(H + V(s * .108, .015, .045), (.012, .055, .08), trim, k, 0, op='paint')
    f = Mat((.03, .03, .033), 5); S.run([H + V(-.082, .012, -.070), H + V(-.050, .030, -.112), H + V(.050, .030, -.112), H + V(.082, .012, -.070)], [.015] * 4, f, k, .004); S.run([H + V(-.082, .000, -.070), H + V(-.052, -.030, -.108), H + V(-.014, -.016, -.120), H + V(.014, -.016, -.120), H + V(.052, -.030, -.108), H + V(.082, .000, -.070)], [.013] * 6, f, k, .004)
    S.ball(H + V(0, .003, -.068), (.074, .032, .046), lens, k, .001); S.tor(H + V(0, .010, .022), .122, .009, f, k, .003, rot=rx(.1), sq=(.985, 1.15)); S.ball(H + V(0, -.05, -.02), (.07, .07, .07), Mat((.03, .03, .03), 6), 'head', .01)

def rider():
    J = joints(); d = {n: V(p) for n, _, p in J}; jersey = Mat((.92, .92, .92), 6, tint=True); pants = Mat((.80, .80, .82), 6, tint=True); blk = Mat((.025, .025, .028), 6); boot = Mat((.045, .045, .05), 7, .9); wht = Mat((.75, .75, .73), 0, .8)
    S = Sculpt(.0060, k=.03, blend=.022); body(S, J, dict(torso=jersey, arm=jersey, fore=jersey, glove=Mat((.05, .05, .055), 6), leg=pants, shin=pants, boot=boot, sole=Mat((.02, .02, .02), 5), skin=blk, neck=blk), 1.04, .98, loose=1.14)
    for s, n in ((-1, 'L'), (1, 'R')):
        K, F, W, E = d['shin' + n], d['foot' + n], d['hand' + n], d['fore' + n]
        S.cap(F + V(0, .26, .012), F + V(0, .02, .004), .066, .054, boot, 'shin' + n, .012, flat=(.92, 1, 1.08)); S.box(F + V(0, .15, -.052), (.034, .10, .014), wht, 'shin' + n, .012, rd=.012); S.box(F + V(0, -.018, -.095), (.036, .014, .05), wht, 'foot' + n, .01, rd=.01, rot=rx(-.35)); S.ball(K + V(0, .0, -.046), (.05, .075, .028), blk, 'shin' + n, .02)
        for i in range(3): S.box(F + V(s * .058, .07 + i * .065, -.004), (.008, .010, .034), Mat((.55, .55, .57), 2), 'shin' + n, .003, rd=.004)
        S.cap(E + (W - E) * .93, E + (W - E) * 1.02, .038, .036, Mat((.05, .05, .055), 6), 'fore' + n, .005); S.box(d['hand' + n] + V(s * .026, -.045, 0), (.008, .028, .030), wht, 'hand' + n, .006, rd=.006, rot=rz(s * .25))
    # chest protector and number
    plast = Mat((.05, .05, .055), 0, .8); S.ball((0, 1.31, -.080), (.135, .125, .045), plast, 'chest', .008); S.ball((0, 1.30, .105), (.125, .150, .038), plast, 'chest', .008); S.box((0, 1.31, -.128), (.045, .055, .012), Mat((.85, .85, .85), 0, tint=True), 'chest', .01, rd=.01)
    for s in (-1, 1): S.ball((s * .185, 1.462, .012), (.07, .035, .075), plast, 'chest', .01, rot=rz(-s * .35)); S.cap((s * .10, 1.45, -.07), (s * .10, 1.45, .09), .022, .022, plast, 'chest', .01)
    S.cap((-.13, 1.005, 0), (.13, 1.005, 0), .024, .024, blk, 'hips', .01, flat=(1.02, .8, 4.6)); S.disp.append(folds(J, .0065)); S.tone = tone; o = S.mesh('rider')
    S2 = Sculpt(.0044, k=.02, blend=.01); mxhelmet(S2, Mat((.95, .95, .95), 1, tint=True), Mat((.80, .80, .80), 1, .9, tint=False), Mat((.9, .35, .05), 3, 1.2)); h = S2.mesh('rhelm'); bake('rider', [o, h], J, lods=(.34, .10, .028))

def marine():
    J = joints(sh=.186); d = {n: V(p) for n, _, p in J}; cloth = Mat((.085, .095, .080), 6); arm = Mat((.17, .19, .155), 26, .95, .25); dk = Mat((.03, .032, .035), 0, 1.1); boot = Mat((.035, .032, .03), 7); skin = Mat((.50, .33, .25), 8)
    S = Sculpt(.0060, k=.025, blend=.022); body(S, J, dict(torso=cloth, arm=cloth, fore=cloth, glove=dk, leg=cloth, shin=cloth, boot=boot, sole=Mat((.02, .02, .02), 5), skin=cloth, neck=cloth), 1.05, 1.0, loose=1.10)
    S.ball((0, 1.325, -.070), (.158, .118, .072), arm, 'chest', .01); S.box((0, 1.205, -.098), (.105, .045, .026), arm, 'chest', .012, rd=.018); S.box((0, 1.115, -.100), (.095, .034, .024), arm, 'spine', .01, rd=.015); S.ball((0, 1.315, .095), (.152, .150, .055), arm, 'chest', .01); S.box((0, 1.34, .165), (.115, .135, .055), Mat((.11, .12, .10), 26, 1, .3), 'chest', .01, rd=.02); S.box((0, 1.33, .222), (.045, .10, .016), dk, 'chest', .006, rd=.008)
    for s in (-1, 1): S.cap((s * .072, 1.23, .228), (s * .072, 1.42, .228), .026, .026, Mat((.22, .22, .2), 26, 1, .4), 'chest', .004); S.box((s * .045, 1.37, -.145), (.030, .026, .010), dk, 'chest', .005, rd=.005); S.box((s * .10, 1.005, -.095), (.030, .045, .022), dk, 'hips', .006, rd=.008); S.box((s * .150, 1.0, .0), (.022, .05, .045), dk, 'hips', .006, rd=.008)
    S.ball((.115, 1.415, -.105), (.018, .018, .010), Mat((1, .85, .55), 11, 1, .55), 'chest', .002); S.cap((-.14, 1.0, 0), (.14, 1.0, 0), .027, .027, dk, 'hips', .008, flat=(1, .9, 4.3))
    for s, n in ((-1, 'L'), (1, 'R')):
        A, E, W, K, F, H = d['arm' + n], d['fore' + n], d['hand' + n], d['shin' + n], d['foot' + n], d['thigh' + n]
        S.ball(A + V(s * .026, .012, 0), (.082, .070, .084), arm, 'arm' + n, .008, rot=rz(-s * .3)); S.ball(A + V(s * .046, -.052, 0), (.062, .046, .072), arm, 'arm' + n, .008, rot=rz(-s * .35)); S.cap(E + (W - E) * .2 + V(s * .008, 0, .008), E + (W - E) * .85, .052, .042, arm, 'fore' + n, .008); S.ball(E + V(0, 0, .035), (.040, .046, .028), arm, 'fore' + n, .008)
        S.ball(K + V(0, .008, -.046), (.053, .064, .032), arm, 'shin' + n, .008); S.cap(K + V(0, -.09, -.022), F + V(0, .085, -.010), .055, .046, arm, 'shin' + n, .01); S.ball(H + (K - H) * .45 + V(s * .035, 0, -.022), (.058, .125, .070), arm, 'thigh' + n, .01); S.cap(F + V(0, .10, 0), F, .054, .050, boot, 'shin' + n, .012)
    S.disp.append(folds(J, .006)); S.tone = tone; o = S.mesh('marine'); Hh = Sculpt(.0044, k=.012, blend=.01); H = V(0, 1.665, .0); head(Hh, d, skin, eyes=False); hs = Mat((.15, .17, .135), 26, .95, .3)
    Hh.ball(H + V(0, .040, .016), (.122, .118, .140), hs, 'head', .006); Hh.ball(H + V(0, -.06, -.12), (.088, .095, .085), hs, 'head', .01, op='-'); Hh.cap(H + V(-.085, .040, -.095), H + V(.085, .040, -.095), .016, .016, hs, 'head', .02)
    for s in (-1, 1): Hh.box(H + V(s * .108, -.028, .018), (.016, .055, .050), hs, 'head', .012, rd=.012); Hh.ball(H + V(s * .122, -.03, .018), (.012, .026, .026), dk, 'head', .004)
    Hh.box(H + V(.10, .055, -.105), (.018, .016, .035), dk, 'head', .004, rd=.006); Hh.ball(H + V(.10, .055, -.142), (.013, .013, .007), Mat((1, .95, .85), 11, 1, .9), 'head', .001); Hh.run([H + V(-.075, -.008, -.075), H + V(-.05, -.006, -.108), H + V(.05, -.006, -.108), H + V(.075, -.008, -.075)], [.020] * 4, Mat((.03, .25, .30), 3, 1.5), 'head', .003); Hh.run([H + V(-.105, -.05, .0), H + V(-.06, -.105, -.045), H + V(.06, -.105, -.045), H + V(.105, -.05, .0)], [.007] * 4, dk, 'head', .003); Hh.tone = tone
    bake('marine', [o, Hh.mesh('mh')], J, lods=(.34, .10, .028))

def raider():
    J = joints(out=24); d = {n: V(p) for n, _, p in J}; skin = Mat((.62, .47, .37), 8, 1.25); lea = Mat((.075, .048, .030), 7); rag = Mat((.27, .215, .15), 6); dk = Mat((.055, .045, .036), 6); met = Mat((.30, .27, .24), 4, 1, .35)
    S = Sculpt(.0060, k=.03, blend=.022); body(S, J, dict(torso=skin, arm=skin, fore=skin, glove=lea, leg=dk, shin=dk, boot=lea, sole=Mat((.02, .02, .02), 5), skin=skin, neck=skin), .97, .90, bare=True)
    S.run([(-.12, 1.47, .02), (-.05, 1.455, -.075), (.05, 1.45, -.080), (.125, 1.47, .0), (.06, 1.475, .085), (-.06, 1.475, .085), (-.12, 1.47, .02)], [.038, .040, .042, .038, .036, .036, .038], rag, 'chest', .02); S.run([(.05, 1.44, .10), (.075, 1.28, .135), (.09, 1.12, .15), (.10, 1.0, .19)], [.032, .036, .032, .016], rag, ['chest', 'chest', 'spine'], .01)
    for p, q in (((-.155, 1.42, -.03), (.135, 1.06, -.10)), ((-.155, 1.42, .06), (.135, 1.06, .09))): S.run([p, (V(p) + V(q)) / 2 + V(0, 0, -.045 if p[2] < 0 else .045), q], [.017, .019, .017], lea, 'chest', .004)
    for i in range(6): t = i / 5; S.cap(V(-.11, 1.37, -.115) * (1 - t) + V(.095, 1.115, -.137) * t, V(-.095, 1.38, -.115) * (1 - t) + V(.11, 1.125, -.137) * t, .0095, .0095, Mat((.55, .40, .16), 27), 'chest', .001)
    S.cap((-.135, 1.0, 0), (.135, 1.0, 0), .030, .030, lea, 'hips', .008, flat=(1, 1, 3.8)); S.ball((0, 1.0, -.118), (.036, .030, .012), met, 'hips', .003)
    for s, n in ((-1, 'L'), (1, 'R')):
        A, E, W, K, F = d['arm' + n], d['fore' + n], d['hand' + n], d['shin' + n], d['foot' + n]; fx = (W - E)
        for i in range(7): c = E + fx * (.30 + .10 * i); S.tor(c, .034 - .0012 * i, .0085, rag if i % 3 else lea, 'fore' + n, .006, rot=rz(-s * .3 + .1 * (i % 2)) @ rx(.35))
        S.cap(F + V(0, .19, 0), F, .056, .050, lea, 'shin' + n, .012); [S.tor(F + V(0, .05 + .05 * i, .002), .052 + .002 * i, .008, dk, 'shin' + n, .004) for i in range(4)]; S.ball(K + V(0, .01, -.046), (.05, .062, .024), met, 'shin' + n, .006)
    S.ball(d['armR'] + V(.03, .018, 0), (.088, .066, .088), met, 'armR', .006, rot=rz(-.35)); [S.cap(d['armR'] + V(.045 + .02 * i, .065 - .02 * i, -.04 + .04 * i), d['armR'] + V(.075 + .03 * i, .135 - .03 * i, -.05 + .05 * i), .012, .002, met, 'armR', .004) for i in range(3)]
    def dirt(P, N, C, who): g = fbm(P * 5, 4); C = C * (.70 + .55 * g)[:, None]; w = sstep(.52, .66, fbm(P * 3.3 + 5, 4))[:, None]; return C * (1 - .45 * w) + V(.17, .11, .06) * .45 * w
    S.disp.append(lambda P, N, near: folds(J, .006)(P, N, near) * (np.array([p['m'].mat == 6 for p in S.P if p['op'] == '+'])[near])); S.tone = dirt; o = S.mesh('raider'); h = Sculpt(.0042, k=.012, blend=.01); head(h, d, skin, eyes=False); H = V(0, 1.665, 0)
    h.run([H + V(-.082, .012, -.030), H + V(-.045, .012, -.092), H + V(.045, .012, -.092), H + V(.082, .012, -.030)], [.012] * 4, lea, 'head', .004)
    for s in (-1, 1): h.cap(H + V(s * .034, .012, -.075), H + V(s * .036, .012, -.112), .027, .025, met, 'head', .003); h.ball(H + V(s * .036, .012, -.112), (.021, .021, .008), Mat((.30, .16, .04), 3, 1.6), 'head', .001)
    h.tor(H + V(0, .014, .010), .083, .010, lea, 'head', .002, sq=(.94, 1.12)); h.run([H + V(-.074, -.045, .0), H + V(-.045, -.062, -.085), H + V(0, -.050, -.118), H + V(.045, -.062, -.085), H + V(.074, -.045, .0)], [.030, .032, .030, .032, .030], rag, 'head', .015); h.cap(H + V(0, -.07, -.05), H + V(0, -.12, -.03), .055, .06, rag, 'head', .02)
    h.tone = dirt; bake('raider', [o, h.mesh('rh')], J, lods=(.34, .10, .028))
if __name__ == '__main__': main(dict(rider=rider, marine=marine, raider=raider))
