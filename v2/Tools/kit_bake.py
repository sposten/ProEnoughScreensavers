"""Second-generation models: takes the first savers' packed meshes (or a GLB sculpt) and re-details them for the Stage kit.
blender -b --factory-startup -P Tools/kit_bake.py -- [name-prefix ...]     writes Models/<name>.kit and Models/<name>.far.kit
Every model comes out standing on y = 0 (flyers centred), FRONT = -z, so facing(position, velocity) always travels nose first.
File: raw deflate of: 'KIT1', u32 vertices, u32 triangles, f32 auxScale, f32 low[3], f32 size[3];
      vertices {u16 pos[3], i8 normal[3], u8 class, u8 rgb[3] (sqrt), u8 flag, i16 aux[3]}; indices u16 or u32.
flag: 0 aux is a morph offset (x A), 1/2 a leg swinging in one or the other phase, 3 raw data."""
import bpy, bmesh, sys, os, ast, gzip, struct, zlib, math, numpy as np
from mathutils import Vector, noise
from mathutils.bvhtree import BVHTree
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); HOME = os.path.join(os.path.dirname(ROOT), "classic"); OUT = ROOT + "/Models"
SATIN, METAL, SCALES, FUR, FEATHER, GLOW, WOOD, STONE, CLOTH, LEAF, SNOW, GEM, MEMBRANE, FOOD, FLAME, PETAL, EYE, PAPER, FELT, SKIN = range(100, 120)
C = {}
for k, v in {SATIN: "belt blush mouth nose carrot beetle dark elytra lid maskpaint jester drumhead label pearl bead ceramic blue rubber steel_dark_ foil_ snout beak wattle eggscale shell egg candy jelly stick bow_ paint claw nose_black coal terra white_ lacquer hatband bauble drumshell candle wax cricket cap socket teeth",
  METAL: "gold silver brass copper iron steel steel_dark chrome coin coin_pile metal goldglaze foil tinsel lights_ hands gauge rune accent mirror kettle string",
  SCALES: "scales koi frog frogbelly eggglow_", FUR: "fur pale deer deer_light mask_ chick", FEATHER: "feather feather_t tk_body tail_a tail_b tail_c tk_tip red throat cardinal",
  GLOW: "star bulb glow lightorgan glowbug ember energy lava window eggglow lamp orb warm cabin brew lights halo tesla", WOOD: "wood bark stem twig antler horn wicker reed door stock acorn acorn_cap cork cone pinecone deerskin deerskin2 gourd",
  STONE: "stone rock castlestone brick clay moon pebble soot volcano fossil", CLOTH: "suit knit cuff elf_green elf_red stocking coat breeches pil_cloth linen velvet banner hatcloth leather sack ribbon red_ harness bow wampum_belt band rope cord tassel laces canvas silk fluff_ hat_green hat_band hat_ boots",
  LEAF: "leaf needle needles green pad moss grass holly husk bamboo pine fern lilyleaf", SNOW: "snow ice_ flake sugar marsh", GEM: "gem glass lens jewel emerald amber ice glasspane champagne wine bubble nacre porthole berry grape cran olive glass_", MEMBRANE: "membrane wing fin plates mothwing wingdark",
  FOOD: "crust filling cream cake icing bread dough chocolate choc_dark cocoa kernel pumpkin apple orange melon rind rindwhite", FLAME: "flame fire", PETAL: "petal lilypetal lotus stamen pollen seed fluff center cattail", EYE: "eye eye_dark eye_white dragoneye eyespot", PAPER: "paper paper2 envelope fanpaper page lantern bookcover papel", FELT: "felt cloth", SKIN: "skin skin_a skin_b nose_ orca orcawhite belly"}.items():
    for n in v.split(): C[n] = k
RC = {"DinoStomp": {"skin": SCALES, "belly": SCALES, "shell": STONE, "horn": SATIN, "plates": MEMBRANE, "wing": MEMBRANE}, "DragonRealm": {"horn": SATIN, "belly": SCALES}, "HoppyEaster": {"white": FUR, "pink": SKIN, "body": FUR, "shell": SATIN, "wing": PETAL, "egg": SATIN},
      "ShamrockShine": {"white": CLOTH, "beard": FUR, "cloud": SNOW, "rainbow": GLOW, "sign": FELT}, "WinterWonderland": {"mask": FEATHER, "cone": WOOD, "lantern": METAL, "red": FEATHER}, "AuroraNights": {"horn": WOOD}, "YearOfTheGoat": {"horn": METAL, "red": PAPER}, "CosmicVoyage": {"planet": STONE, "ring": PAPER, "panel": GEM, "blue": METAL},
      "FireflySummerNight": {"wing": MEMBRANE, "pronotum": SATIN, "glass": GEM}, "JollyChristmas": {"glass": GEM, "candy": SATIN}, "HarvestGathering": {"beak": SATIN, "wattle": SKIN, "wampum_p": SATIN}, "NocheDeOfrenda": {"wing": MEMBRANE, "feather": FEATHER, "bone": SATIN, "metal": METAL}, "MidnightCountdown": {"dark": METAL, "face": PAPER, "glass": GEM}}
# name: (repo, mesh, front, flags, tints)   front: the V1 axis the nose points along. y: centre vertically (flyers). s: subdivide. mode: v vector, w walker, r raw
M = {}
def add(repo, rows):
    for r in rows.strip().split("\n"):
        f = r.split(); name, mesh, front, opt = f[0], f[1], f[2], f[3] if len(f) > 3 else ""; t = {}
        for q in f[4:]: a, b = q.split("="); t[a] = tuple(float(x) for x in b.split(","))
        M[name] = (repo, mesh, front, opt, t)
add("DinoStomp", """trex trex +x w skin=.20,.075,.03 belly=.50,.30,.16
brachio brachio +x w skin=.075,.13,.17 belly=.34,.36,.33
trike trike +x w skin=.085,.15,.085 belly=.42,.34,.20 plates=.65,.16,.05
stego stego +x w skin=.11,.12,.045 belly=.40,.32,.16
ptero ptero +x vy skin=.16,.11,.09 wing=.42,.17,.08
dinoegg egg +z rs
ammonite ammonite +z rs
fern fern +z v""")
add("AuroraNights", """bear bear +x w fur=.80,.74,.60 pale=.92,.90,.84
fox fox +x w fur=.80,.78,.76
caribou reindeer +x w fur=.20,.125,.075 pale=.62,.52,.42
wolf wolf +x w fur=.16,.17,.20 pale=.62,.60,.57
snowowl owl +z vy feather=.86,.85,.84
orca orca +x vy
spruce pine +z v
icecrystal crystal +z r""")
add("DragonRealm", """dragon dragon +x vy scales=.05,.15,.10 belly=.42,.30,.12 membrane=.36,.06,.05
wizhat hat +z rs
potion potion +z rs
orb orb +z rs
sword sword +z r
shield shield +z r
chest chest +z r
spellbook book +z r
dragonegg egg +z r""")
add("SakuraZen", """koi koi +x vys koi=.85,.80,.74
crane crane +x vy
toro toro +z r
bonsai bonsai +z rs
bamboo bamboo +z v
teapot teapot +z rs
lotus lotus +z rs
cairn cairn +z rs
sakurabranch branch +z r""")
add("FireflySummerNight", """firefly firefly +x vys
jar jar +z rsg
frog frog +x vs frog=.12,.30,.05
cattail cattail +z v
dandelion dandelion +z r
moth moth +y vys
cricket cricket +x rs
mushroom mushroom +z rs cap=.55,.10,.05
melon melon +z r""")
add("LaissezLesBonsTemps", """mask mask +z rys
beads beads +z ry
kingcake cake +z rs
jesterhat jester +z rs
trumpet trumpet +x rys
fleur fleur +z rys
doubloon doubloon +z ry
plume plume +z v
mgcrown crown +z rs
bassdrum drum +z rs""")
add("YearOfTheGoat", """silklantern lantern +z vys
goat goat +x w goldglaze=.75,.68,.58
cracker cracker +z ry
envelope envelope +z ry
mandarin mandarin +z rs
ingot ingot +z rs
luckycoin coin +z ry
silkfan fan +z ry
plumbranch plum +z r
knot knot +z vy""")
add("WinterWonderland", """snowman snowman +z vs
skate skate +x rs
sled sled +x r
mitten mitten +z ry
snowglobe globe +z rsg
cocoa mug +z rs
cardinal cardinal +x vs
pinecone cone +z r
beanie beanie +z rs
hurricane lantern +z rsg""")
add("FestivalOfLights", """menorah menorah +z rs
dreidel dreidel +z rs
magendavid star +z ry
gelt gelt +z ry
sufganiyah donut +z rs
oillamp lamp +x rs
hcandle candle +z r
hgift gift +z r
kiddush cup +z rs
olivebranch olive +z ry""")
add("NocheDeOfrenda", """sugarskull skull +z rs
marigold marigold +z r
ofrendacandle candle +z rs
monarch butterfly +y vy
panmuerto bread +z rs
guitarra guitar +z rys
maraca maraca +z rys
hummer hummer +x vys
dahlia dahlia +z ry""")
add("MidnightCountdown", """bottle bottle +z rs
flute flute +z rs
alarmclock clock +z rs
partyhat hat +z rs
noisemaker horn +x vy
mirrorball ball +z ry
nystar star +z ry
sparkler sparkler +z r
tophat tophat +z rs""")
add("CosmicVoyage", """robot robot +z vs
rocket rocket +y rys
raygun raygun +x rys
saucer saucer +z rys
satellite satellite +z ry
drone drone +z rys""")
add("HoppyEaster", """bunny bunny +z vs
easterbasket basket +z rs
easteregg egg +z rs
chocbunny chocbunny +z rs
chick chick +z rs
carrot carrot +z rs
tulip tulip +z rs
lollipop lollipop +z rs
bluefly butterfly +y vy""")
add("ShamrockShine", """leprechaun leprechaun +z vs
potofgold pot +z rs
scoin coin +z ry
goldbag bag +z rs
clover clover +z rs
horseshoe horseshoe +z rys
greenhat hat +z rs
harp harp +z rs
emerald emerald +z ry""")
add("BrassSteam", """airship airship +x rys
gear gear +z ry
watch watch +z rysg
steamhat tophat +z rs
clockbird bird +x vys
balloon balloon +z rys
tesla tesla +z rs
spyglass spyglass +x rys
brasskey key +x rys
pressure gauge +z rysg""")
add("HarvestGathering", """turkey turkey +z vs
pie pie +z rs
capotain hat +z rs
pilgrim pilgrim +z vs
wampanoag wampanoag +z vs
flintcorn corn +z r
hpumpkin pumpkin +z rs
cornucopia cornucopia +z rs
acorn acorn +z rs""")
add("JollyChristmas", """santa santa +z vs
xtree tree +z r
elf elf +z vs
ornament ornament +z rys
wreath wreath +z ry
reindeer reindeer +x v
sleigh sleigh +x r
hearth hearth +z r""")
GLB = {"gdragon": ("dragon", 34000, "yw"), "gwhale": ("whale", 26000, "yt"), "gmanta": ("manta", 20000, "ywu"), "gphoenix": ("phoenix", 34000, "yw")}

def tables(repo):
    t = ast.parse(open(f"{HOME}/{repo}/tools/build_models.py").read()); r = {}
    for n in t.body:
        if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") in ("NAMES_", "LOOK"): r[n.targets[0].id] = eval(compile(ast.Expression(n.value), "", "eval"))
    return r["NAMES_"], r["LOOK"]
def fb(p, o=4): return noise.fractal(p, 1.0, 2.0, o)
def reset(): bpy.ops.wm.read_factory_settings(use_empty=True)
def obj(V, F, fm, aux, flag, smooth):
    me = bpy.data.meshes.new("m"); me.from_pydata(V.tolist(), [], F.tolist()); ob = bpy.data.objects.new("m", me); bpy.context.scene.collection.objects.link(ob); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    for i in range(int(fm.max()) + 1): me.materials.append(bpy.data.materials.new(str(i)))
    me.polygons.foreach_set("material_index", fm.astype("i4")); me.polygons.foreach_set("use_smooth", smooth)
    a = me.attributes.new("aux", "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", aux.astype("f4").ravel()); a = me.attributes.new("flag", "FLOAT", "POINT"); a.data.foreach_set("value", flag.astype("f4")); return ob
def sharp(ob, deg=42):
    bm = bmesh.new(); bm.from_mesh(ob.data); bmesh.ops.recalc_face_normals(bm, faces=bm.faces) if ob.get("fix") else None
    cr = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    for e in bm.edges:
        s = len(e.link_faces) != 2 or e.link_faces[0].material_index != e.link_faces[1].material_index and e.calc_face_angle(0) > .5 or e.calc_face_angle(0) > math.radians(deg); e.smooth = not s; e[cr] = 1.0 if s else 0.0
    bm.to_mesh(ob.data); bm.free()
def mod(ob, kind, **k):
    d = ob.modifiers.new("x", kind)
    for a, b in k.items(): setattr(d, a, b)
    bpy.ops.object.modifier_apply(modifier="x")
def get(ob, colour=False):
    m = ob.data; n = len(m.vertices); v = np.empty(n * 3, "f4"); m.vertices.foreach_get("co", v); nn = np.empty(n * 3, "f4"); m.vertices.foreach_get("normal", nn); a = np.empty(n * 3, "f4"); m.attributes["aux"].data.foreach_get("vector", a); f = np.empty(n, "f4"); m.attributes["flag"].data.foreach_get("value", f)
    return v.reshape(-1, 3), nn.reshape(-1, 3), a.reshape(-1, 3), f
def write(ob, path, cls, mode, centre):
    m = ob.data; m.calc_loop_triangles(); nt = len(m.loop_triangles); v, _, a, f = get(ob)
    tl = np.empty(nt * 3, "i4"); m.loop_triangles.foreach_get("loops", tl); tp = np.empty(nt, "i4"); m.loop_triangles.foreach_get("polygon_index", tp); lv = np.empty(len(m.loops), "i4"); m.loops.foreach_get("vertex_index", lv); mi = np.empty(len(m.polygons), "i4"); m.polygons.foreach_get("material_index", mi)
    cn = np.empty(len(m.loops) * 3, "f4"); m.corner_normals.foreach_get("vector", cn); cn = cn.reshape(-1, 3)[tl]; col = np.empty(len(v) * 4, "f4"); m.attributes["col"].data.foreach_get("color", col); col = col.reshape(-1, 4)[:, :3]; vi = lv[tl]
    lo = v.min(0).copy(); sz = np.maximum(np.ptp(v, 0), 1e-5); sc = max(float(np.abs(a).max()), 1e-4) if mode != "r" else 4.0
    r = np.zeros(nt * 3, dtype=[("p", "<u2", 3), ("n", "i1", 3), ("m", "u1"), ("c", "u1", 3), ("f", "u1"), ("a", "<i2", 3)])
    r["p"] = np.round((v[vi] - lo) / sz * 65535); r["n"] = np.round(cn * 127); r["m"] = np.array(cls)[np.repeat(mi[tp], 3)]; r["c"] = np.round(np.sqrt(np.clip(col[vi], 0, 1)) * 255); r["f"] = np.round(f[vi]); r["a"] = np.round(np.clip(a[vi] / sc, -1, 1) * 32767)
    u, ix = np.unique(r.view("V20"), return_inverse=True); ix = ix.ravel(); first = np.full(len(u), len(ix)); np.minimum.at(first, ix, np.arange(len(ix))); order = np.argsort(first); rank = np.empty(len(u), "i8"); rank[order] = np.arange(len(u)); ix = rank[ix]; u = u[order]
    z = zlib.compressobj(9, zlib.DEFLATED, -15); d = b"KIT1" + struct.pack("<II f 3f 3f", len(u), nt, sc, *lo, *sz) + u.tobytes() + ix.astype("<u2" if len(u) < 65536 else "<u4").tobytes(); open(path, "wb").write(z.compress(d) + z.flush()); return nt, sz, os.path.getsize(path)

def finish(name, ob, cls, base, mode, opt, tris, texcol=None):
    """detail sculpt, paint, occlusion, then the two files"""
    v, n, a, f = get(ob); me = ob.data; size = float(np.ptp(v, 0).max()); nv = len(v); vm = np.zeros(nv, "i4"); mi = np.empty(len(me.polygons), "i4"); me.polygons.foreach_get("material_index", mi)
    for p in me.polygons:
        for q in p.vertices: vm[q] = p.material_index
    sd = (abs(hash(name)) if False else sum(map(ord, name))) % 97; lo, hi = v.min(0), v.max(0); hue = np.ones((nv, 3), "f4")
    for i in range(nv):
        k = cls[vm[i]]; p = Vector(v[i]) / size * 9 + Vector((sd, 0, 0)); h = (v[i, 1] - lo[1]) / (hi[1] - lo[1] + 1e-6); up = n[i, 1]
        if k == SCALES:
            e = fb(p * 1.3); d = noise.noise(p * 5) * .0016 + e * .003; me.vertices[i].co += Vector(n[i]) * d * size; st = math.sin(v[i, 2] / size * 34 + 3.2 * fb(p * .55)); s = min(max((st + .15) * 2.2, 0), 1) * min(max(up * 1.6 + .45, 0), 1)
            c = (1 - .55 * s) * (1.12 + .35 * e) * (1.18 - .30 * max(up, 0) + .30 * max(-up, 0)); hue[i] = (c, c * (1 + .10 * e), c * (1 + .08 * (h - .5)))
        elif k == FUR:
            e = fb(p * .9); me.vertices[i].co += Vector(n[i]) * (fb(p * 2.4) * .004) * size; c = 1.05 + .28 * e + .16 * max(-up, 0); hue[i] = (c, c * (1 - .05 * e), c * (1 - .10 * e))
        elif k == FEATHER: c = 1 + .30 * noise.noise(p * 2.2) + .18 * noise.noise(p * 7); hue[i] = (c, c, c)
        elif k in (STONE, WOOD): e = fb(p * 1.5); me.vertices[i].co += Vector(n[i]) * e * .0045 * size; c = 1 + .42 * e; hue[i] = (c, c * (1 + .04 * e), c)
        elif k in (LEAF, PETAL): c = 1 + .35 * noise.noise(p * 1.7); hue[i] = (c * (1 + .18 * noise.noise(p * .8)), c, c * .96)
        elif k in (FOOD, CLOTH, FELT, SNOW, SKIN): e = fb(p * 1.4); c = 1 + .16 * e; hue[i] = (c * (1 + .03 * e), c, c)
        elif k == METAL: c = 1 + .12 * fb(p * 1.2); hue[i] = (c, c * (1 - .02), c)
    me.update(); v, n, a, f = get(ob); T = BVHTree.FromPolygons([Vector(q) for q in v], [tuple(p.vertices) for p in me.polygons]); rng = np.random.default_rng(3); N = 22; dirs = rng.normal(size=(64, 3)); dirs /= np.linalg.norm(dirs, axis=1)[:, None]; ao = np.ones(nv, "f4"); R = size * .30
    for i in range(nv):
        nn = Vector(n[i]); o = Vector(v[i]) + nn * size * .004; hit = 0.0; w = 0.0
        for j in range(N):
            d = Vector(dirs[(i * 7 + j * 3) % 64]) * .97 + nn; l = d.length
            if l < .05: continue
            q = T.ray_cast(o, d / l, R); w += 1
            if q[3] is not None: hit += 1 - .6 * q[3] / R
        ao[i] = 1 - hit / max(w, 1)
    e = np.empty(len(me.edges) * 2, "i4"); me.edges.foreach_get("vertices", e); e = e.reshape(-1, 2)
    for _ in range(2):
        s = ao.copy(); c = np.ones(nv, "f4"); np.add.at(s, e[:, 0], ao[e[:, 1]]); np.add.at(s, e[:, 1], ao[e[:, 0]]); np.add.at(c, e[:, 0], 1); np.add.at(c, e[:, 1], 1); ao = s / c
    ao = .30 + .70 * np.clip(ao, 0, 1) ** 1.3; glow = np.isin(np.array(cls)[vm], [GLOW, FLAME]); ao[glow] = 1
    col = (texcol if texcol is not None else np.array(base, "f4")[vm]) * hue * ao[:, None]; at = me.attributes.new("col", "FLOAT_COLOR", "POINT"); at.data.foreach_set("color", np.concatenate([np.clip(col, 0, 1), np.ones((nv, 1))], 1).astype("f4").ravel())
    nt, sz, b = write(ob, f"{OUT}/{name}.kit", cls, mode, 0); far = max(500, min(2600, nt // 6))
    if nt > 1500: mod(ob, "DECIMATE", ratio=far / nt, use_collapse_triangulate=True)
    n2, _, b2 = write(ob, f"{OUT}/{name}.far.kit", cls, mode, 0); print(f"KIT {name:14s} {nt:6d} / {n2:5d} tris  {sz[0]:.2f} x {sz[1]:.2f} x {sz[2]:.2f}  {b // 1024} + {b2 // 1024} KB", flush=True)

def turn(P, front):
    if front == "+x": return np.stack([P[:, 2], P[:, 1], -P[:, 0]], 1)         # +x -> -z
    if front == "-x": return np.stack([-P[:, 2], P[:, 1], P[:, 0]], 1)
    if front == "+z": return np.stack([-P[:, 0], P[:, 1], -P[:, 2]], 1)
    if front == "+y": return np.stack([P[:, 0], P[:, 2], -P[:, 1]], 1)         # rockets: nose up becomes nose forward
    return P
def ground(ob, opt):
    v, *_ = get(ob); lo, hi = v.min(0), v.max(0); c = (lo + hi) / 2
    if "y" not in opt: c[1] = lo[1]
    me = ob.data; me.vertices.foreach_set("co", (v - c).astype("f4").ravel()); me.update(); return c
def bake(name):
    repo, mesh, front, opt, tint = M[name]; names, look = tables(repo); d = gzip.open(f"{HOME}/{repo}/saver/assets/{mesh}.mesh").read(); n, norm = struct.unpack("<if", d[4:12]); q = np.frombuffer(d[12:], "<f4").reshape(n, 10).astype("f8")
    walker = "w" in opt; raw = "r" in opt; P = turn(q[:, :3] * norm, front); Nn = turn(q[:, 3:6], front); A = q[:, 6:9].copy(); flag = np.zeros(n); mt = np.round(q[:, 9]).astype(int)
    if raw: flag[:] = 3
    else:
        if walker: leg = np.abs(A[:, 2]) > .5; flag[leg] = np.where(A[leg, 2] > 0, 1, 2); A[leg, 2] = 0
        A = turn(A * norm, front)
    gl = names.index('glass') if 'g' in opt else -1
    keep = [i for i in range(n // 3) if mt[i * 3] != gl and np.linalg.norm(np.cross(P[i * 3 + 1] - P[i * 3], P[i * 3 + 2] - P[i * 3])) > 1e-10]; ii = np.array(keep)[:, None] * 3 + np.arange(3); ii = ii.ravel(); P, Nn, A, flag, mt = P[ii], Nn[ii], A[ii], flag[ii], mt[ii]
    size = np.ptp(P, 0).max(); key = np.column_stack([np.round(P / size * 40000), mt]).astype("i8"); _, fi, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.ravel().reshape(-1, 3); ok = (inv[:, 0] != inv[:, 1]) & (inv[:, 1] != inv[:, 2]) & (inv[:, 0] != inv[:, 2]); inv = inv[ok]; fm = mt.reshape(-1, 3)[ok][:, 0]; Pt, Nt = P.reshape(-1, 3, 3)[ok], Nn.reshape(-1, 3, 3)[ok]
    fn = np.cross(Pt[:, 1] - Pt[:, 0], Pt[:, 2] - Pt[:, 0]); fl = (fn * Nt.sum(1)).sum(1) < 0; inv[fl] = inv[fl][:, ::-1]; fn /= np.linalg.norm(fn, axis=1)[:, None]; smooth = (np.abs((fn[:, None] * Nt).sum(2)).min(1) < .9995)
    used = np.unique(fm); re = np.zeros(used.max() + 1, "i4"); re[used] = np.arange(len(used)); nm = [names[u] for u in used]; rc = RC.get(repo, {})
    cls = [rc.get(x, C.get(x, METAL if look[x][1] > .5 else GLOW if look[x][3] else SATIN)) for x in nm]; base = [tint.get(x, tuple(look[x][0])) for x in nm]
    reset(); ob = obj(P[fi], inv, re[fm], A[fi], flag[fi], smooth); sharp(ob)
    if "s" in opt and len(inv) < 26000:
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.tris_convert_to_quads(face_threshold=.7, shape_threshold=.7); bpy.ops.object.mode_set(mode="OBJECT"); mod(ob, "SUBSURF", levels=2 if len(inv) < 2500 else 1, render_levels=1, subdivision_type="CATMULL_CLARK")
        if len(ob.data.polygons) * 2 > 48000: mod(ob, "DECIMATE", ratio=48000 / (len(ob.data.polygons) * 2))
    if raw: pass
    ground(ob, opt); finish(name, ob, cls, base, "r" if raw else "v", opt, 0)

def bake_glb(name):
    src, tris, opt = GLB[name]; reset(); bpy.ops.import_scene.gltf(filepath=f"{ROOT}/Assets/source/{src}.glb"); o = [x for x in bpy.context.scene.objects if x.type == "MESH"][0]; bpy.context.view_layer.objects.active = o; o.select_set(True); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    img = next((nd.image for m in o.data.materials for nd in m.node_tree.nodes if nd.type == "TEX_IMAGE" and nd.image and any(l.to_socket.name == "Base Color" for l in nd.outputs[0].links)), None); me = o.data; nv = len(me.vertices); tc = np.full((nv, 3), .4, "f4")
    if img:
        w, h = img.size; px = np.empty(w * h * 4, "f4"); img.pixels.foreach_get(px); px = px.reshape(h, w, 4)[:, :, :3]; px = np.where(px < .04045, px / 12.92, ((px + .055) / 1.055) ** 2.4); uv = np.empty(len(me.loops) * 2, "f4"); me.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2) % 1; lv = np.empty(len(me.loops), "i4"); me.loops.foreach_get("vertex_index", lv); tc[lv] = px[np.minimum((uv[:, 1] * h).astype(int), h - 1), np.minimum((uv[:, 0] * w).astype(int), w - 1)]
    a = me.attributes.new("tc", "FLOAT_COLOR", "POINT"); a.data.foreach_set("color", np.concatenate([tc, np.ones((nv, 1), "f4")], 1).astype("f4").ravel())
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.remove_doubles(threshold=1e-5); bpy.ops.object.mode_set(mode="OBJECT"); mod(o, "DECIMATE", ratio=min(1, tris / len(me.polygons)))
    v = np.empty(len(me.vertices) * 3, "f4"); me.vertices.foreach_get("co", v); v = v.reshape(-1, 3); v = np.stack([-v[:, 0], v[:, 2], v[:, 1]], 1); v = np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1) if 'u' in opt else v; v *= 3 / np.ptp(v, 0).max(); v -= (v.min(0) + v.max(0)) / 2; me.vertices.foreach_set("co", v.astype("f4").ravel()); A = np.zeros_like(v)
    if "w" in opt:                                                              # wings: rotate about a fore-and-aft hinge at the shoulder
        x = np.abs(v[:, 0]); h = .16 * np.abs(v[:, 0]).max() / 1.0; k = np.clip((x - h) / (x.max() - h), 0, 1); an = .75 * k ** .8; A[:, 1] = np.sin(an) * np.maximum(x - h, 0); A[:, 0] = -np.sign(v[:, 0]) * (1 - np.cos(an)) * np.maximum(x - h, 0)
    if "t" in opt: k = np.clip(v[:, 2] / v[:, 2].max(), 0, 1); A[:, 1] = .28 * k ** 2
    for nme, arr, ty in (("aux", A, "FLOAT_VECTOR"), ("flag", np.zeros(len(v)), "FLOAT")): at = me.attributes.new(nme, ty, "POINT"); at.data.foreach_set("vector" if ty != "FLOAT" else "value", arr.astype("f4").ravel())
    t = np.empty(len(v) * 4, "f4"); me.attributes["tc"].data.foreach_get("color", t); t = t.reshape(-1, 4)[:, :3]; me.polygons.foreach_set("material_index", np.zeros(len(me.polygons), "i4")); me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool)); me.update()
    y = (v[:, 1] - v[:, 1].min()) / np.ptp(v[:, 1]); nn = np.empty(len(v) * 3, "f4"); me.vertices.foreach_get("normal", nn); up = nn.reshape(-1, 3)[:, 1]; s1 = np.clip(up * 1.4 + .5, 0, 1)[:, None]
    PAL = {"gdragon": ((.55, .36, .10), (.50, .035, .02)), "gwhale": ((.42, .46, .50), (.055, .085, .13)), "gmanta": ((.62, .66, .70), (.03, .05, .09)), "gphoenix": ((.95, .50, .06), (.75, .10, .02))}[name]
    if not img or t.std() < .02: t = np.array(PAL[0]) * (1 - s1) + np.array(PAL[1]) * s1
    if name == "gphoenix": k = np.clip(np.abs(v[:, 0]) / np.abs(v[:, 0]).max() * 1.3, 0, 1)[:, None]; t = t * (1 - k) + np.array((1.0, .72, .15)) * k
    finish(name, o, [{"gwhale": SKIN, "gmanta": SKIN, "gphoenix": FEATHER}.get(name, SCALES)], [(.4, .4, .4)], "v", opt, tris, t)
if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []; import traceback
    for n in [*M, *GLB]:
        if a and n not in a: continue
        try: (bake if n in M else bake_glb)(n)
        except Exception: print("FAILED", n); traceback.print_exc()
