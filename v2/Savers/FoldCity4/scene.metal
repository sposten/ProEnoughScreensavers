// Fold City V4. Sheet space: x across, h up, s ahead of the camera. bend() is the whole trick; Scene.swift has a CPU twin for culling.
struct Fr { float3 p, r, u, f; bool cut; };
static float3 tilt(float3 w, float st, float ct) { return float3(w.x, w.y * ct - w.z * st, w.y * st + w.z * ct); }
// xr, sr: where the thing stands. It picks the slab, so that nothing is ever stretched across a crease.
static Fr bend0(float x, float h, float s, constant Frame& F, float xr, float sr) {
  float kz = F.p0.x, kx = F.p0.y, tw = F.p0.z, s0 = F.p0.w; Fr o; o.cut = false; float X, Y, b;
  if (F.p4.y > .001) {                                         // four square walls of city
    float A = F.p4.y * PI * .5, sg = xr < 0 ? -1.0 : 1.0, ax = x * sg, ar = abs(xr); float2 q = float2(ar > 10 ? 10 : ax, 0); float an = 0;
    if (ar > 10) { an = A; q += (ar > 30 ? 20 : ax - 10) * float2(cos(A), sin(A)); } if (ar > 30) { an = 2 * A; q += (ax - 30) * float2(cos(an), sin(an)); }
    b = an * sg; X = q.x * sg - h * sin(b); Y = q.y + h * cos(b);
  } else { b = kx * x; if (abs(kx) > 1e-4) { X = sin(b) / kx - h * sin(b); Y = (1 - cos(b)) / kx + h * cos(b); } else { X = x; Y = h; } }
  float sb = sin(b), cb = cos(b); float3 r = float3(cb, sb, 0), u = float3(-sb, cb, 0), f = float3(0, 0, -1);
  if (F.p3.x > .001 || F.p4.z > .001) {                        // hard hinges every third cross street: roll up (p3.x) or pleat like an accordion (p4.z)
    const float LC = 21; float g0 = ceil((F.p1.x + s0) / LC), h0 = g0 * LC - F.p1.x + .5, cum = 0, ang = 0, prev = 0; float2 q = float2(0);
    for (int i = 0; i < 8; i++) { float hs = h0 + i * LC; if (sr <= hs) break; q += (hs - prev) * float2(cos(ang), sin(ang)); float w = smoothstep(-2.0, LC * 1.15, hs - s0); cum += F.p3.x * w; ang = cum + F.p4.z * smoothstep(-3.0, LC, hs - s0) * (fmod(g0 + i, 2.0) < .5 ? 1.0 : -1.0); prev = hs; }
    q += (s - prev) * float2(cos(ang), sin(ang)); float st = sin(ang), ct = cos(ang);
    o.p = float3(X, q.y + Y * ct, -q.x + Y * st); o.r = tilt(r, st, ct); o.u = tilt(u, st, ct); o.f = tilt(f, st, ct); return o;
  }
  float q = kz < 0 ? s - s0 : max(s - s0, 0.0), a = tw * q * smoothstep(0.0, 12.0, q), ca = cos(a), sa = sin(a), yc = F.p2.x;
  float2 v = float2(X, Y - yc); X = v.x * ca - v.y * sa; Y = v.x * sa + v.y * ca + yc;
  r = float3(r.x * ca - r.y * sa, r.x * sa + r.y * ca, 0); u = float3(u.x * ca - u.y * sa, u.x * sa + u.y * ca, 0);
  if (abs(kz) > 1e-4 && q != 0) {
    float t = kz * q, st = sin(t), ct = cos(t), R = 1 / kz;
    o.p = float3(X, (1 - ct) * R + Y * ct, -(s0 + st * R) + Y * st); r = tilt(r, st, ct); u = tilt(u, st, ct); f = tilt(f, st, ct);
  } else o.p = float3(X, Y, -s);
  o.r = r; o.u = u; o.f = f; return o;
}
// a box of city: four faces round a strip of five blocks each, two lids made from side flaps, three layers that turn like a combination lock
static Fr cubeFr(float x, float h, float s, constant Frame& F, float xr, float sr) {
  Fr o; float v = sr - F.p6.y, ar = abs(xr), sg = xr < 0 ? -1.0 : 1.0; int k = int(floor(v / 35)); o.cut = v < 0 || v >= 140; bool lid = ar > 15.5; if (lid && (k == 1 || k == 3 || ar > (k == 0 ? 32.5 : 33.5))) o.cut = true;
  float u = s - F.p6.y - 35 * k - 17.5; float3 p; if (lid) { p = float3(sg * (15.5 + h), 17.5 - (x * sg - 15.5), -u); o.r = float3(0, -sg, 0); o.u = float3(sg, 0, 0); } else { p = float3(x, 17.5 + h, -u); o.r = float3(1, 0, 0); o.u = float3(0, 1, 0); } o.f = float3(0, 0, -1);
  float a = k * PI * .5 + (ar < 5.5 ? F.p7.y : xr < 0 ? F.p7.x : F.p7.z), c = cos(a), e = sin(a);
  #define RX(q) q = float3(q.x, q.y * c + q.z * e, q.z * c - q.y * e)
  RX(p); RX(o.r); RX(o.u); RX(o.f);
  float w = F.p6.z; float3 ax = normalize(float3(.35, .85, .4)); float cw = cos(w), sw = sin(w);
  #define RT(q) q = q * cw + cross(ax, q) * sw + ax * dot(ax, q) * (1 - cw)
  RT(p); RT(o.r); RT(o.u); RT(o.f); o.p = p + float3(0, -17.5, -(F.p6.y + 17.5)); return o;
}
static Fr bend(float x, float h, float s, constant Frame& F, float xr, float sr) {
  Fr a = bend0(x, h, s, F, xr, sr); float k = F.p5.x; if (k < .0005) return a; Fr c = cubeFr(x, h, s, F, xr, sr); float3 ctr = float3(0, -17.5, -(F.p6.y + 17.5));
  float ang = (sr - F.p0.w) * F.p0.x; bool ca = abs(ang) > 3.0 || (F.p0.y < 0 && abs(xr * F.p0.y) > 1.40); if (ca) a.p = ctr; if (c.cut) c.p = ctr;
  Fr o; o.p = mix(a.p, c.p, k); o.r = normalize(mix(a.r, c.r, k) + 1e-4); o.u = normalize(mix(a.u, c.u, k) + 1e-4); o.f = normalize(mix(a.f, c.f, k) + 1e-4); o.cut = (ca && c.cut) || (c.cut && k > .9995); return o;
}
static Fr bend(float x, float h, float s, constant Frame& F) { return bend(x, h, s, F, x, s); }
// 0 beside a hard crease, 1 away from it: flying things fade there, because the air above two slabs does not join up
static float crease(float x, float h, float s, constant Frame& F) {
  if (F.p3.x < .001 && F.p4.z < .001) return 1; float3 a = bend(x, h, s - .9, F).p, b = bend(x, h, s + .9, F).p; return smoothstep(.10, .02, abs(length(b - a) / 1.8 - 1));
}
static bool cutS(float s, constant Frame& F) { float a = (s - F.p0.w) * F.p0.x; return F.p0.x < 0 ? abs(a) > 3.0 : a > 5.4; }
// the second city hangs from the sky: the same sheet turned half a turn about the flight line, so its signs still read
static void mirrorFr(thread Fr& f, constant Frame& F, float m) { if (m > .5) { f.p.y = F.p4.x - f.p.y; f.p.x = -f.p.x; f.r.xy = -f.r.xy; f.u.xy = -f.u.xy; f.f.xy = -f.f.xy; } }
// blocks that have come loose
struct Chunk { float3 c, lift; float3x3 R; };
static float modp(float a, float b) { return a - b * floor(a / b); }
static float cellHash(float2 c, float s) { return h21(float2(c.x + 400, modp(c.y, 7000.0)) + s); }
static Chunk chunkOf(float2 id, constant Frame& F) {
  Chunk k; k.c = float3(id.x * 5 + 2.5, -.2, id.y * 7 + 3.5 - F.p1.x); float a = cellHash(id, 61.3), b = cellHash(id, 12.9), on = F.p2.w * smoothstep(2.0, 16.0, k.c.z) * step(.40, a);
  float big = step(.88, a); k.lift = float3(0, on * (mix(.7 + 4.5 * b, 11.0, big) + .12 * sin(F.t * .7 + a * 40)), 0);
  float rz = on * (.16 * sin(F.t * .31 + b * 30) + big * F.t * .22), rx = on * .12 * sin(F.t * .27 + a * 50); float c = cos(rz), s = sin(rz), d = cos(rx), e = sin(rx);
  k.R = float3x3(float3(c, s, 0), float3(-s, c, 0), float3(0, 0, 1)) * float3x3(float3(1, 0, 0), float3(0, d, e), float3(0, -e, d)); return k;
}
static Fr place(float3 q, float3 org, float loose, constant Frame& F, thread bool& bad, bool ground = false) {
  Fr f; if (loose > .5 && F.p2.w > .001) {
    Chunk k = chunkOf(floor(float2(org.x, org.z + F.p1.x) / float2(5, 7)), F); q = k.c + k.R * (q - k.c) + k.lift; f = bend(q.x, q.y, q.z, F); Fr g = f;
    f.r = g.r * k.R[0].x + g.u * k.R[0].y + g.f * k.R[0].z; f.u = g.r * k.R[1].x + g.u * k.R[1].y + g.f * k.R[1].z; f.f = g.r * k.R[2].x + g.u * k.R[2].y + g.f * k.R[2].z;
  } else f = bend(q.x, q.y, q.z, F, ground ? q.x : org.x, org.z);
  bad = F.p5.x > .0005 ? f.cut : (cutS(q.z, F) || (F.p0.y < 0 && abs(q.x * F.p0.y) > 1.40)); if (F.p5.w > 0 && org.z > F.p5.w) bad = true; return f;
}
constant float3 SUN = float3(.80, .42, .43);
static float fogAt(float d, constant Frame& F) { return 1 - exp(-pow(d * F.p2.y * (1 - .66 * F.p3.w), 1.35)); }
static float3 fogCol(float3 d, constant Frame& F) {
  if (F.p4.w > .001) d.y = mix(d.y, .18 + .5 * abs(d.y), F.p4.w);
  float3 dusk = mix(float3(.40, .16, .065), float3(.035, .055, .16), smoothstep(-.12, .42, d.y)); dusk = mix(dusk, float3(.10, .13, .20), F.p3.z * .55);
  float sd = sat(dot(d, SUN)); dusk = mix(dusk, 1.7 * (mix(float3(.98, .60, .38), float3(.12, .28, .66), smoothstep(-.06, .42, d.y)) * .62 + float3(1.0, .55, .22) * (pow(sd, 6.0) * .5 + pow(sd, 60.0) * 1.2)), F.p3.w); float ax = sat(-d.z);
  float3 tube = float3(.022, .030, .085) + float3(.50, .20, .07) * pow(ax, 10.0) + float3(2.2, 1.15, .5) * pow(ax, 90.0) + float3(7.0, 4.6, 2.6) * pow(ax, 900.0); return mix(dusk * .5, tube, F.p2.z);
}
constant float3 NEON[6] = { float3(.10, .75, 1.6), float3(1.5, .52, .08), float3(1.15, .20, 1.25), float3(.55, .70, 1.6), float3(1.5, 1.1, .5), float3(.9, .35, 1.6) };
static float3 neonOf(float h) { return NEON[uint(sat(h) * 5.99)]; }

struct Vt { float4 p, n, u; };                                  // p.w material, n.w bone (people) or part top, u: surface uv, half width, index
struct In { float4 a, b; };                                    // a: x, h, s, yaw   b: scale, seed, phase / y scale, loose or mode
struct OV { float4 pos [[position]]; float3 w, V, n, wn, l; float4 u; float2 tm; float4 h [[flat]]; float mat [[flat]]; };
static float3 yawed(float3 v, float c, float s) { return float3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z); }
static void finish(thread OV& o, thread Fr& f, float c, float s, float3 n, constant Frame& F) {
  o.w = f.p; float3 V = F.eye.xyz - f.p, L = float3(dot(V, f.r), dot(V, f.u), dot(V, f.f)); o.V = yawed(L, c, -s); float3 m = yawed(n, c, s); o.wn = f.r * m.x + f.u * m.y + f.f * m.z; o.n = n;
}
static OV objv(uint v, uint i, constant Frame& F, const device Vt* M, const device In* I, float mir) {
  Vt q = M[v]; In k = I[i]; OV o; float3 p = q.p.xyz, n = q.n.xyz; o.mat = q.p.w; o.u = q.u; float sd = k.b.y;
  if (o.mat > 59.5) { float a = F.t * (o.mat < 60.5 ? .16 : o.mat < 61.5 ? .10 : 9.0) + sd * 6; float cc = cos(a), ss = sin(a);      // turning parts: ferris wheel, crane jib, rotors
    if (o.mat < 60.5) { float2 d = p.xy - float2(0, 1.02); p.xy = float2(cc * d.x - ss * d.y, ss * d.x + cc * d.y) + float2(0, 1.02); n.xy = float2(cc * n.x - ss * n.y, ss * n.x + cc * n.y); o.mat = q.n.w; }
    else if (o.mat < 61.5) { p = yawed(p, cc, ss); n = yawed(n, cc, ss); o.mat = q.n.w; } else { float3 ce = float3(q.u.x, q.p.y, q.u.y); p = ce + yawed(p - ce, cc, ss); o.mat = q.n.w; } }
  p *= k.b.x; p.y *= k.b.z; o.tm = float2(q.n.w * k.b.x * k.b.z, k.b.z); o.l = p; float c = cos(k.a.w), s = sin(k.a.w); bool bad;
  Fr f = place(k.a.xyz + yawed(p, c, s), k.a.xyz, k.b.w, F, bad); mirrorFr(f, F, mir); finish(o, f, c, s, n, F);
  o.h = float4(sd, fract(sd * 57.31 + .13), fract(sd * 113.7 + .41), fract(sd * 311.9 + .77)); o.pos = bad ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); return o;
}
vertex OV obj_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]], const device Vt* M [[buffer(2)]], const device In* I [[buffer(3)]]) { return objv(v, i, F, M, I, mir); }
struct SV { float4 pos [[position]]; };
vertex SV shadow_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float4x4& S [[buffer(1)]], const device Vt* M [[buffer(2)]], const device In* I [[buffer(3)]]) {
  OV o = objv(v, i, F, M, I, 0); SV s; s.pos = o.pos.z < -1 ? float4(0, 0, -2, 1) : S * float4(o.w, 1); return s;
}
// ------------------------------------------------------------------ people: thirteen rigid bones, one gait
static float2 pit(float2 yz, float a) { float c = cos(a), s = sin(a); return float2(yz.x * c + yz.y * s, yz.y * c - yz.x * s); }
static void swing(thread float3& p, thread float3& n, float3 j, float a) { p.yz = j.yz + pit(p.yz - j.yz, a); n.yz = pit(n.yz, a); }
static void side(thread float3& p, thread float3& n, float3 j, float a) { float c = cos(a), s = sin(a); float2 d = p.xy - j.xy; p.xy = j.xy + float2(c * d.x - s * d.y, s * d.x + c * d.y); n.xy = float2(c * n.x - s * n.y, s * n.x + c * n.y); }
static OV person(uint v, uint i, constant Frame& F, const device Vt* M, const device In* I, float mir) {
  Vt q = M[v]; In k = I[i]; OV o; float3 p = q.p.xyz, n = q.n.xyz; int b = int(q.n.w + .5); float ph = k.b.z; int mode = int(k.b.w + .5); float sd = k.b.y;
  bool L = b & 1; float sg = L ? -1 : 1, x = ph + (L ? 0 : PI), dance = mode == 2 ? 1 : 0, walk = mode == 0 ? 1 : 0; float3 hip = float3(sg * .052, .50, 0), kne = float3(sg * .052, .27, 0), ank = float3(sg * .052, .045, 0), sho = float3(sg * .118, .80, 0), elb = float3(sg * .135, .63, 0);
  float th = walk * (.44 * sin(x) + .06), kn = walk * (.10 + 1.05 * pow(max(0.0, cos(x - 5.45)), 2.0) + .16 * pow(max(0.0, sin(x - .9)), 2.0)), fp = walk * (.30 * pow(max(0.0, sin(x)), 3.0) - .75 * pow(max(0.0, cos(x - 4.6)), 3.0));
  float ar = -walk * .46 * sin(x) , el = walk * (.30 + .25 * max(0.0, -sin(x))) + (1 - walk) * .25, up = 0;
  if (dance > 0) { th = .28 * max(0.0, sin(ph * .5 + (L ? 0 : PI))); kn = th * 2.1; up = 1.2 + .9 * sin(ph * .5 + (L ? 0 : 1.7)); el = .9 + .6 * sin(ph + sg); }
  float hold = q.u.w;                                            // 1: this arm carries something in front (umbrella, phone)
  if (b == 6 || b == 7 || b == 8 || b == 9) { if (hold > .5) { ar = .75; el = 1.35; } }
  if (b == 10 || b == 11) swing(p, n, ank, fp);
  if (b == 4 || b == 5 || b == 10 || b == 11) swing(p, n, kne, -kn);
  if (b == 2 || b == 3 || b == 4 || b == 5 || b == 10 || b == 11) swing(p, n, hip, th);
  if (b == 8 || b == 9) swing(p, n, elb, el);
  if (b >= 6 && b <= 9) { swing(p, n, sho, ar); side(p, n, sho, sg * (.08 + up)); }
  if (b == 12) { float a = -.36 * sin(ph) * smoothstep(.55, .25, p.y) * walk; p.z += a * .35 * (p.x > 0 ? 1.0 : -1.0) * smoothstep(0.0, .06, abs(p.x)); p.z += .02 * walk * sin(ph * 2) * smoothstep(.5, .2, p.y); }     // coat tails and skirts
  p.y += walk * .014 * cos(2 * ph + .5) - (walk > 0 ? .012 : 0) + dance * .03 * abs(sin(ph)); p.x += walk * .010 * sin(ph) + dance * .05 * sin(ph * .5) * p.y; if (walk > 0 && (b < 2 || b >= 6)) p.z += .035 * max(0.0, p.y - .5);
  if (mode == 1) p.x += .012 * sin(F.t * .9 + sd * 40) * p.y;
  p *= k.b.x; o.mat = q.p.w; o.u = q.u; o.l = p / k.b.x; o.tm = 0; float c = cos(k.a.w), s = sin(k.a.w); bool bad;
  Fr f = place(k.a.xyz + yawed(p, c, s), k.a.xyz, 0, F, bad); mirrorFr(f, F, mir); finish(o, f, c, s, n, F); o.h = float4(sd, fract(sd * 57.31 + .13), fract(sd * 113.7 + .41), fract(sd * 311.9 + .77)); o.pos = bad ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); return o;
}
vertex OV ped_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]], const device Vt* M [[buffer(2)]], const device In* I [[buffer(3)]]) { return person(v, i, F, M, I, mir); }
// ------------------------------------------------------------------ light
constexpr sampler s_cmp(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
constexpr sampler s_ad(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
static float sunAt(float3 w, float3 n, constant float4x4& S, depth2d<float> sh, constant Frame& F) {
  if (F.p3.w < .02) return 0; float4 q = S * float4(w + n * .02, 1); float2 u = float2(q.x * .5 + .5, .5 - q.y * .5); float2 e = abs(q.xy); if (max(e.x, e.y) > .99) return 1;
  float px = 1.2 / sh.get_width(), r = 0; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) r += sh.sample_compare(s_cmp, u + float2(x, y) * px, q.z - .0009); return mix(r / 9, 1.0, smoothstep(.85, .99, max(e.x, e.y)));
}
constant float3 LAMPD = float3(-.55, .80, -.22), LAMPC = float3(1.5, 1.02, .58);
static float3 shade(float3 alb, float3 wn, float3 I, float y, float sun, float gloss, constant Frame& F) {
  float3 nt = alb * (float3(.030, .042, .085) * (.5 + .5 * wn.y) + float3(1.0, .52, .20) * .34 * exp(-max(y, 0.0) * 2.6) + float3(.10, .05, .09)); float nl = sat(dot(wn, SUN));
  float3 day = alb * (float3(4.6, 2.9, 1.55) * nl * sun * 1.15 + float3(.25, .34, .54) * (.55 + .45 * wn.y) + float3(.26, .18, .12) * (.5 - .5 * wn.y));
  float3 r = reflect(I, wn); float fz = .04 + .96 * pow(1 - sat(-dot(I, wn)), 5.0); float3 sp = fogCol(r, F) * fz * gloss + mix(float3(0), float3(9, 5.6, 2.6) * pow(sat(dot(r, SUN)), 90.0) * sun * gloss, F.p3.w);
  nt += alb * LAMPC * F.p7.w * (.10 + sat(dot(wn, LAMPD))); return mix(nt, day, F.p3.w) + sp;
}
static float3 envc(float3 r, float seed) { float3 c = mix(float3(.26, .12, .06), float3(.02, .045, .13), smoothstep(-.1, .5, r.y)); float g = pow(sat(vnoise(r * 7 + seed)), 4.0); return c * .6 + g * float3(.9, .55, .3) * (1 - smoothstep(-.2, .35, r.y)); }
// ------------------------------------------------------------------ advertising
static float3 adArt(int k, float2 z, float t, float2 sd) {        // moving pictures drawn on the spot. z: -1..1, y up
  float2 p = z * float2(2, 1);
  if (k == 0) { float2 e = .28 * float2(sin(t * .7 + sin(t * 1.9)), .5 * cos(t * .9)); float lid = abs(z.y) - (.72 - .55 * z.x * z.x) * (1 - pow(sat(sin(t * .8)), 60.0)); float r = length(p - e); float3 c = mix(float3(.95, .92, .88), float3(.10, .45, .75) * (.6 + .6 * vnoise(float3(atan2(p.y - e.y, p.x - e.x) * 6, r * 9, 1))), smoothstep(.52, .49, r)); c = mix(c, float3(.01), smoothstep(.23, .20, r)); c += smoothstep(.09, .05, length(p - e - float2(-.14, .16))); return mix(c, float3(.85, .32, .10), smoothstep(-.01, .02, lid)); }      // an eye, looking around
  if (k == 1) { float3 c = float3(.02, .05, .12) + float3(.02, .10, .16) * (z.y + 1); for (int i = 0; i < 4; i++) { float h = h11(i * 3.7 + sd.x * 9), dir = h > .5 ? 1.0 : -1.0; float2 o = float2(fract(t * (.05 + .05 * h) * dir + h * 3) * 5.4 - 2.7, (h11(i + 4.0) - .5) * 1.3); float2 q = (p - o) * float2(dir, 1); q.y += .06 * sin(q.x * 5 + t * 5); float body = length(q / float2(.42, .17)) - 1, tail = max(abs(q.y) - .30 * (-q.x - .30), abs(q.x + .48) - .15); float m = smoothstep(.06, -.04, min(body, tail * 5)); c = mix(c, mix(float3(1.0, .42, .08), float3(1, .95, .9), step(.5, vnoise(float3(q * 5 + i * 7, 2)))), m); } return c; }      // koi
  if (k == 2) { float2 g = floor(z * float2(16, 8)); float f = pow(1 - fract(g.y / 9 + t * (.4 + .5 * h11(g.x + sd.x * 50)) + h11(g.x)), 4.0); float2 u = fract(z * float2(16, 8)); float gl = step(.45, h21(floor(u * float2(4, 5)) + g * 3 + floor(t * 3 + g.y))) * step(.12, u.x); return mix(float3(.02, .08, .16), float3(.35, 1.1, 1.5), f * gl) + gl * pow(f, 6.0); }    // falling glyphs
  if (k == 3) { float3 c = float3(.04, .01, .07); for (int i = 0; i < 26; i++) { float x = (i + .5) / 13.0 - 1, h = .12 + .8 * pow(vnoise(float3(i * .6, t * 2.2, sd.x * 9)), 2.0); c = mix(c, mix(float3(.2, .6, 1.5), float3(1.5, .5, .1), abs(z.y) / .9), step(abs(z.x - x), .028) * step(abs(z.y), h)); } return c; }      // music
  if (k == 4) { float a = t * .5; float3 c = mix(float3(.95, .55, .12), float3(1.0, .80, .30), z.y * .5 + .5); float2 q = p; float d = 1e3; float fold = .9 * sin(a); for (int i = 0; i < 4; i++) { float an = i * TAU / 4 + a * .4; float2 u = float2(cos(an), sin(an)), v = float2(-u.y, u.x); float2 e = float2(dot(q, u), dot(q, v)); float s = max(max(-e.x, abs(e.y) - .36 * (1 + .5 * fold)), e.x - .72 + abs(e.y) * (1 + fold)); if (s < 0) c = mix(float3(.98), float3(.35, .42, .55), .25 * i + .15 * step(0, e.y)); d = min(d, s); } return c * (1 - .3 * smoothstep(.12, .0, d) * step(0, d)); }     // paper folding itself
  if (k == 6) { float3 c = float3(.02, .03, .05); float tt = t * .8; float2 b = float2(1 - abs(fract(tt * .23) * 4 - 2), (1 - abs(fract(tt * .37) * 4 - 2)) * .8) * float2(1.75, 1); float l = (1 - abs(fract((tt - .15) * .37) * 4 - 2)) * .8; c += float3(1.2) * (step(length(max(abs(p - b) - .03, 0.0)), .03) + step(abs(p.x + 1.88), .035) * step(abs(p.y - l), .24) + step(abs(p.x - 1.88), .035) * step(abs(p.y - l * .9), .24) + .4 * step(abs(p.x), .012) * step(.5, fract(p.y * 6))); return c; }       // two paddles
  if (k == 7) { float r = length(p); float3 c = float3(.01, .02, .06) + step(.985, h21(floor(p * 40))) * .5; if (r < .82) { float zz = sqrt(.6724 - r * r); float2 g = float2(atan2(p.x, zz) + t * .4, asin(p.y / .82)); float land = vnoise(float3(g * 2.6, 3)) + .3 * vnoise(float3(g * 7, 1)); c = mix(float3(.05, .30, .70), float3(.75, .62, .35), smoothstep(.62, .66, land)) * (.25 + .9 * sat(dot(float3(p, zz) / .82, normalize(float3(-.5, .4, .8))))); float2 gr = abs(fract(g / .35) - .5); c = mix(c, float3(1), .25 * smoothstep(.46, .5, max(gr.x, gr.y))); } return c; }      // a globe
  if (k == 8) { float a = fract(t * .35), st = floor(t * .35); float2 q = p * float2(1, 1); float3 c = mix(float3(.95, .93, .88), float3(.10, .32, .60), fmod(st, 2.0)); float3 c2 = mix(float3(.95, .93, .88), float3(.10, .32, .60), 1 - fmod(st, 2.0)); for (int i = 0; i < 5; i++) { float s0 = .25 + .4 * i, w = abs(max(abs(q.x) * .8, abs(q.y)) - fract(s0 * .5 + a * .5) * 2); c = mix(c, c2, smoothstep(.10, .09, w)); } return c; }       // squares inside squares
  float2 q = p + float2(t * .22, 0); float3 c = mix(float3(1.3, .45, .12), float3(.12, .05, .22), sat(z.y * .8 + .45)); c = mix(c, float3(1.5, 1.2, .7), smoothstep(.34, .33, length(p - float2(.2, .15)))); for (int i = 0; i < 3; i++) { float h = .30 * vnoise(float3(q.x * (1.4 + i) + i * 9, i, 3)) - .35 - .20 * i; c = mix(c, float3(.10, .05, .14) * (1.6 - .5 * i), step(p.y, h)); } return c;      // sunset over somewhere flat
}
static float3 screenCol(float2 uv, float kind, float idx, float4 h, texture2d<float> A, constant Frame& F, float fine) {
  float t = F.t + h.x * 97; float2 z = uv; float3 c;                                        // uv 0..1, y down
  if (kind < .5) { float slot = t / 7.0 + h.y * 9, k = fract(slot), n = floor(slot); float wipe = smoothstep(.93, 1.0, k); float pick = h21(float2(n, idx * 7.7 + h.x * 91)), nx = h21(float2(n + 1, idx * 7.7 + h.x * 91)); if (wipe > uv.x) pick = nx;
    int id = int(pick * 74.99); if (id < 64) { float2 o = float2(id % 8, id / 8 + (id > 31 ? 4 : 0)), q = clamp((uv - .5) * (1 - .05 * k) + .5, .01, .99); c = A.sample(s_ad, (o * float2(512, 256) + q * float2(510, 254) + 1) / float2(4096, 4096)).rgb; float sw = uv.x + uv.y * .4 - fract(t * .13) * 2.4; c *= 1 + .5 * exp(-sw * sw * 60); } else c = adArt(id < 73 ? (id - 64) % 9 : 7, float2(uv.x * 2 - 1, 1 - uv.y * 2), t, h.xy);
    c += float3(1.5, 1.2, .9) * exp(-abs(uv.x - wipe) * 90) * step(.001, wipe) * step(wipe, .999);
    if (h.z > .93) { float g = step(.94, h11(floor(t * 7))); c = mix(c, c.brg, g); } }
  else if (kind < 1.5) { int id = int(h21(float2(idx * 3.1, h.x * 77)) * 31.99); c = A.sample(s_ad, (float2(id * 128, 1024) + clamp(uv, .02, .98) * float2(128, 512)) / float2(4096, 4096)).rgb; float ch = floor(uv.y * 6); if (h.y > .6) c *= .35 + .65 * step(ch, fmod(t * 3, 9.0)); if (h.z > .85) c *= .5 + .5 * step(.2, h11(floor(t * 9))); }
  else if (kind < 2.5) { int id = int(h21(float2(idx * 5.3, h.x * 55)) * 31.99); c = A.sample(s_ad, (float2(id % 8, id / 8) * float2(512, 64) + float2(0, 1536) + clamp(uv, .01, .99) * float2(512, 63)) / float2(4096, 4096)).rgb; }
  else { float r = floor(h.y * 2.99); c = A.sample(s_rep, float2(uv.x * .22 + t * .012, (1792 + r * 64 + uv.y * 62 + 1) / 4096)).rgb; }
  (void)z; if (kind < .5) { float2 d = uv * float2(256, 128); float dots = smoothstep(.5, .3, length(fract(d) - .5)); c *= mix(1.0, .35 + 1.3 * dots, fine); }
  return c;
}
// ------------------------------------------------------------------ a wall of windows
static float3 facade(OV in, float3 V, float3 I, float3 wn, float sun, constant Frame& F, float forced) {
  float a = in.h.x, b = in.h.y, sty = forced >= 0 ? forced : in.h.z * 8, e = in.h.w; int S = int(sty); float2 uv = in.u.xy; uv.y *= in.tm.y; float hw = in.u.z; float3 n = normalize(in.n); float3 T = float3(-n.z, 0, n.x); float3 vt = float3(dot(V, T), V.y, dot(V, n));
  float2 cs = float2(.05, .062), fr = float2(.10, .16); float dep = .10, warmK = .75, flo = .2; float3 body = float3(.030, .032, .040), alb = float3(.34, .33, .33); float gls = .6;
  if (S == 0) { cs = float2(.052, .062); fr = float2(.045, .05); dep = .02; body = float3(.012, .016, .026); alb = float3(.16, .22, .30); warmK = .35; flo = .35; gls = 1; }          // curtain wall
  else if (S == 1) { cs = float2(.13, .062); fr = float2(.02, .27); body = float3(.030, .030, .034); alb = float3(.52, .50, .47); warmK = .3; flo = .7; }                              // ribbon windows
  else if (S == 2) { cs = float2(.044, .124); fr = float2(.26, .09); dep = .35; body = float3(.040, .032, .024); alb = float3(.62, .50, .36); warmK = .85; }                         // stone piers
  else if (S == 3) { cs = float2(.075, .066); fr = float2(.27, .22); dep = .22; body = float3(.050, .020, .013); alb = float3(.48, .20, .12); warmK = .95; }                       // brick
  else if (S == 4) { cs = float2(.082, .072); fr = float2(.15, .16); dep = .55; body = float3(.036, .035, .034); alb = float3(.48, .46, .43); }                                    // deep concrete grid
  else if (S == 5) { cs = float2(.105, .062); fr = float2(.10, .10); dep = .12; body = float3(.045, .042, .040); alb = float3(.72, .68, .62); warmK = .9; }                         // flats
  else if (S == 6) { cs = float2(.060, .062); fr = float2(.05, .06); dep = .03; body = float3(.010, .020, .024); alb = float3(.12, .26, .28); warmK = .4; gls = 1; }                // diagrid glass
  else { cs = float2(.040, .062); fr = float2(.14, .14); dep = .15; body = float3(.034, .026, .030); alb = float3(.40, .31, .30); warmK = .7; }
  alb *= mix(.75, 1.2, e); float2 g = (uv + float2(hw, 0)) / cs, id = floor(g), q = fract(g), fw = max(fwidth(g), .0005); float lod = sat(max(fw.x, fw.y) * 1.25 - .25);
  float2 aa = fw, w2 = smoothstep(fr - aa, fr + aa, q) * smoothstep(fr - aa, fr + aa, 1 - q); float win = w2.x * w2.y;
  if (S == 3 || S == 2) { float2 c = q - float2(.5, 1 - fr.y - .22); if (c.y > 0 && e > .5) win *= smoothstep(.06, -.02, length(c / float2(.5 - fr.x, .22)) - 1); }                      // some openings are arched
  float2 sh = -vt.xy / max(vt.z, .12) * dep * cs.x / cs; float2 q2 = q + sh * (1 - lod); float2 w3 = smoothstep(fr - aa, fr + aa, q2) * smoothstep(fr - aa, fr + aa, 1 - q2); float glass = win * mix(w3.x * w3.y, 1.0, lod), rev = win - glass;      // the glass sits back in the wall
  float rh = h21(id + float2(a * 517, b * 311) + floor(n.xz * 3.1) * 13), fl = h21(float2(id.y, a * 97)), lit = mix(.20, .58, b) * (1 - .74 * F.p3.w);
  float on = step(1 - lit, mix(rh, fl, flo)); on = abs(on - step(.985, h21(id + floor(F.t * .35 + rh * 9))));
  float3 warm = mix(float3(1.25, .66, .26), float3(1.1, .88, .62), rh), cool = float3(.45, .74, 1.25), tone = h21(id + 7) > warmK ? cool : warm; if (S == 5 && h21(id + 9) > .82) tone = float3(.35, .55, 1.3) * (.6 + .5 * vnoise(float3(F.t * 3 + rh * 90, 1, 1)));      // somebody is watching television
  // a room behind every window
  float3 rd = float3(-vt.x / cs.x, -vt.y / cs.y, vt.z / .10); rd = select(rd, float3(1e-4), abs(rd) < 1e-4); float2 q3 = fract(q2); float3 k = (step(0.0, rd) - float3(q3, 0)) / rd; float tm = min(k.x, min(k.y, k.z)); float3 hit = float3(q3, 0) + rd * tm;
  float room = tm == k.z ? .75 + .5 * step(.5, h21(floor(hit.xy * float2(3, 2)) + id)) : (tm == k.y ? (rd.y > 0 ? 1.8 : .35) : .55); room *= .55 + .45 * exp(-hit.z * 1.2);
  float kp = .45 / max(rd.z, .05); float2 pp = float3(float3(q3, 0) + rd * kp).xy - float2(.5 + .22 * sin(F.t * .12 + rh * 40), .40); if (h21(id + 21) > .72 && kp < tm) { float2 u = pp * cs / .06; float who = min(length(max(abs(u + float2(0, .15)) - float2(.07, .24), 0.0)) - .055, length(u - float2(0, .27)) - .068); room *= smoothstep(-.02, .05, who) * .9 + .1; }     // and someone in some of them
  if (h21(id + 33) > .70) room *= mix(1.0, .45 + .12 * sin(q.x * 60), smoothstep(.02, .0, abs(q.x - .5) < .5 - fr.x - .16 * h21(id + 2) ? 1.0 : 0.0));                              // curtains
  float2 mb = abs(q2 - .5); float bar = S >= 2 && S != 6 ? max(smoothstep(.030, .018, mb.x) * (S == 4 ? 0.0 : 1.0), smoothstep(.026, .014, abs(q2.y - .62))) * (1 - lod) : 0; float2 fe = min(q2 - fr, 1 - fr - q2); bar = max(bar, smoothstep(.035, .020, min(fe.x, fe.y)) * (1 - lod) * (S < 2 ? .6 : 1.0)); tone *= mix(float3(1), .55 + .9 * float3(h21(id + 51), h21(id + 52), h21(id + 53)), .45 * (tm == k.z ? 1.0 : .4)); if (tm == k.z && !isinf(tm)) { float2 pc = hit.xy - float2(.3 + .4 * rh, .55); if (abs(pc.x) < .11 && abs(pc.y) < .13) room *= .35 + h21(id + 71); } glass *= 1 - .85 * bar;
  float lum = mix(glass * on * room, .15 * lit * lit + .03, lod); float3 R = reflect(-V, n); float fz = .05 + .95 * pow(1 - sat(dot(V, n)), 5.0);
  float grime = .75 + .35 * vnoise(float3(uv * float2(9, 2.5), a * 40)); float brick = S == 3 ? mix(1.0, .72 + .4 * h21(floor(float2(uv.x * 150 + .5 * fmod(floor(uv.y * 300), 2.0), uv.y * 300))), sat(1 - fwidth(uv.y) * 260)) : 1; float ledge = smoothstep(.10, .03, q.y) * (1 - lod);
  float3 col = body * grime * brick * (1 + .5 * ledge) * (1 - .6 * rev) + envc(R, a * 40) * fz * mix(.3, gls * 1.2, glass * (1 - lod)) + tone * lum * mix(1.0, 3.2, pow(h21(id + 3), 3.0) * (1 - lod));
  float2 st = float2(uv.x, uv.y); col += (float3(1.0, .48, .16) * .34 * exp(-st.y * 3.2) + float3(.05, .035, .06)) * (.25 + alb) * grime * brick * (1 - glass) + alb * grime * brick * (1 - .8 * glass) * LAMPC * F.p7.w * (.10 + sat(dot(wn, LAMPD)));
  if (F.p3.w > .01) { float nl = sat(dot(wn, SUN)) * sun; float3 r = reflect(I, wn); float gl = glass * (1 - lod * .6); float3 wall = alb * grime * brick * (1 + .25 * ledge) * (1 - .55 * rev);
    float3 day = mix(wall, float3(.04, .06, .09), gl * .9) * (float3(4.6, 2.9, 1.55) * nl * 1.15 + float3(.24, .32, .52) * (.55 + .45 * sat(uv.y * .8))); day += gl * (fogCol(r, F) * (mix(.18, .55, step(.9, gls)) + fz) * (.35 + .65 * sat(uv.y)) * (.55 + .9 * vnoise(r * float3(5, 9, 5) + a * 9)) + float3(9, 5.6, 2.6) * pow(sat(dot(r, SUN)), 90.0) * sun); col = mix(col, day + tone * lum * .5, F.p3.w); }
  if (S == 6) { float2 d = float2(uv.x + uv.y * .5, uv.x - uv.y * .5) / .26; float2 dd = abs(fract(d) - .5), df = fwidth(d); float l = max(smoothstep(.47 - df.x, .48, dd.x), smoothstep(.47 - df.y, .48, dd.y)); col = mix(col, shade(float3(.55), wn, I, uv.y, sun, .3, F), l * .9); }
  float fwE = length(fwidth(uv)), topd = in.tm.x - uv.y; float3 neon = neonOf(e) * (1 - .93 * F.p3.w); float thin = sat(.02 / max(fwE, .004));
  if (b > .86) col += neon * (1 - smoothstep(.003, .007 + fwE, hw - abs(uv.x))) * 2.4 * thin; if (b > .76 && hw > .1) col += neon * (1 - smoothstep(.005, .011 + fwE, abs(topd - .03))) * 2.4 * thin;
  float wv = sat(in.tm.y - 1); col += neon * wv * (exp(-abs(topd) * 5) * 1.6 + .10) * (1 - .8 * F.p3.w); return col;
}
static float3 ledWall(OV in, float3 wn, float3 I, constant Frame& F) {         // a tower that is one tall screen
  float2 uv = in.u.xy; float t = F.t; float3 n1 = neonOf(in.h.y), n2 = neonOf(in.h.z); float y = uv.y, x = uv.x, v; int m = int(in.h.w * 4.99);
  if (m == 0) v = pow(.5 + .5 * sin(y * 5 - t * 2.2), 10.0); else if (m == 1) v = pow(.5 + .5 * sin(x * 9 + y * 3.2 - t * 1.3), 14.0); else if (m == 2) v = smoothstep(.62, .75, vnoise(float3(x * 3, y * 1.6 - t * .5, in.h.x * 30))); else if (m == 3) { float2 g = floor(uv * 9); v = step(.72, vnoise(float3(g * .45, t * .8))); } else { float r = length(float2(x, fmod(y, 2.4) - 1.2)); v = pow(.5 + .5 * sin(r * 16 - t * 4), 6.0) * smoothstep(1.3, .2, r); }
  float2 d = uv * 60; float f = sat(1 - length(fwidth(d))); float dots = mix(.6, 1.5 * smoothstep(.5, .25, length(fract(d) - .5)), f); return mix(n1, n2, sat(y / max(in.tm.x, .1))) * (v * 2.0 + .05) * dots * (1 - .45 * F.p3.w) + shade(float3(.05), wn, I, y, 1, .8, F) * .6;
}
fragment float4 obj_fs(OV in [[stage_in]], constant Frame& F [[buffer(0)]], constant float4x4& S [[buffer(4)]], texture2d<float> A [[texture(0)]], depth2d<float> sh [[texture(1)]]) {
  float3 V = normalize(in.V), wn = normalize(in.wn), I = normalize(in.w - F.eye.xyz); float d = length(in.w - F.eye.xyz); if (dot(wn, I) > 0 && in.mat > 1.5) wn = -wn; float day = F.p3.w, nite = 1 - .85 * day; int m = int(in.mat + .5); float4 h = in.h; float3 col = 0;
  float sun = sunAt(in.w, wn, S, sh, F), y = in.l.y;
  if (m == 0) col = facade(in, V, I, wn, sun, F, in.u.w);
  else if (m == 13) col = ledWall(in, wn, I, F);
  else if (m == 5) { float fn = sat(1.4 - length(fwidth(in.u.xy * float2(256, 128)))); col = screenCol(in.u.xy, in.u.z, in.u.w, h, A, F, fn) * mix(2.1, 1.25, day); col = dot(normalize(in.wn), I) > 0 ? shade(float3(.05), wn, I, y, sun, 0, F) : col + .3 * fogCol(reflect(I, wn), F) * pow(1 - sat(-dot(I, wn)), 5.0); }
  else if (m == 6) col = neonOf(in.u.w < 0 ? h.w : in.u.w) * 3.4 * nite * (h.z > .9 ? .4 + .6 * step(.2, h11(floor(F.t * 11 + h.x * 50))) : 1.0) + .05;
  else if (m == 9) col = float3(1.6, .35, .1) * (.2 + 7 * pow(.5 + .5 * sin(F.t * 2.2 + h.x * 60), 8.0));
  else if (m == 12) col = float3(2.4, 1.6, .85) * mix(1.6, .35, day);
  else if (m == 4) {                                                                       // shop windows
    float2 cs = float2(.16, .085), uv = in.u.xy; float2 g = (uv + float2(in.u.z, 0)) / cs, id = floor(g), q = fract(g); float3 T = float3(-in.n.z, 0, in.n.x), vt = float3(dot(V, T), V.y, dot(V, in.n)); float3 rd = float3(-vt.x / cs.x, -vt.y / cs.y, max(vt.z, .02) / .2), k = (step(0.0, rd) - float3(q, 0)) / select(rd, float3(1e-4), abs(rd) < 1e-4); float tm = min(k.x, min(k.y, k.z)); float3 hit = float3(q, 0) + rd * tm; float r = h21(id + h.xy * 50);
    float3 lamp = mix(float3(1.3, .85, .45), mix(float3(.7, .95, 1.3), neonOf(r), .5), step(.5, r)); float2 hu = tm == k.x ? float2(hit.z * 2 + 7 * step(0.0, rd.x), hit.y) : hit.xy; float2 gi = floor(hu * float2(13, 5)); float3 goods = .35 + .9 * float3(h21(gi + id * 7), h21(gi + id * 7 + 3), h21(gi + id * 7 + 9)); bool onS = h21(gi + id * 3) > .25 && fract(hit.y * 5) < .35 + .5 * h21(gi + 5) && fract(hu.x * 13) > .12; float shelf = tm == k.y ? (rd.y > 0 ? 1.1 + 1.6 * step(.75, fract(hit.z * 3)) : .22 + .10 * step(.5, fract(hit.x * 3 + floor(hit.z * 4) * .5))) : true ? (onS ? .75 : .20 + .25 * step(fract(hit.y * 5), .06)) : .32; if (tm != k.y && onS) lamp *= goods; float kp = .35 / max(rd.z, .05); float2 pp = (float3(q, 0) + rd * kp).xy - float2(.3 + .4 * fract(r * 7), .30); if (r > .35 && kp < tm) shelf *= smoothstep(-.01, .05, min(length(pp * float2(3.4, 1.0)) - .26, length(pp * float2(1.9, 1.0) - float2(0, .33)) - .075));
    float fw = max(fwidth(g.x), fwidth(g.y)), frm = smoothstep(.02, .03 + fw, q.x) * smoothstep(.02, .03 + fw, 1 - q.x) * smoothstep(.04, .06, q.y) * smoothstep(.03, .05, 1 - q.y); col = lamp * shelf * frm * mix(1.35, .45, day) + shade(float3(.10), wn, I, uv.y, sun, .8, F) * (.4 + .6 * frm);
  } else if (m == 7) { float3 a = mix(float3(.05, .12, .045), float3(.16, .20, .05), h21(floor(in.l.xz * 40))) * (.7 + .8 * vnoise(in.l * 60)); col = shade(a * mix(1.6, 1.0, day), wn, I, y, sun, .1, F); float tw = h31(floor(in.l * 110)); col += float3(2.5, 1.5, .6) * step(.965, tw) * (1 - day) * step(.35, h.y) * step(d, 9.0); }
  else if (m == 16) { float3 r = normalize(wn + .05 * (float3(vnoise(in.l * 40 + F.t), .5, vnoise(in.l * 40 - F.t + 9)) - .5)); col = float3(.01, .03, .04) + fogCol(reflect(I, r), F) * (.15 + .85 * pow(1 - sat(-dot(I, r)), 4.0)); }
  else if (m == 1) { float2 g = fract(in.l.xz * 9) - .5; float3 a = float3(.16, .15, .15) * (.7 + .5 * vnoise(in.l * 30)) + .03 * step(.42, abs(g.x)); col = shade(a, wn, I, y, sun, .05, F) * (1 - .3 * (1 - day)); }
  else if (m == 40) { float3 p = h.y < .28 ? float3(.72, .74, .77) : h.y < .50 ? float3(.03) : h.y < .64 ? float3(.05, .16, .42) : h.y < .76 ? float3(.55, .07, .05) : h.y < .88 ? float3(.80, .40, .06) : float3(.28, .30, .33); if (in.u.w > .5) p = in.u.w < 1.5 ? float3(.95, .58, .05) : in.u.w < 2.5 ? float3(.85) : float3(.10, .24, .50); if (in.u.z > .4 && in.u.y > .12 && in.u.y < .97) { float sm = min(abs(in.u.x + .024), min(abs(in.u.x), abs(in.u.x - .024))); p *= mix(.25, 1.0, smoothstep(.0003, .0009, sm)); p *= mix(.6, 1.0, smoothstep(.02, .05, abs(in.u.y - .62))); } if (in.u.z > .4 && in.u.y < .12) p = float3(.03); col = shade(p, wn, I, y, sun, 1.0, F) + p * nite * .05; col += nite * float3(.9, .6, .4) * pow(sat(reflect(I, wn).y), 6.0) * .25; }
  else if (m == 41) { float pl = in.u.z > .4 && in.u.y < .9 ? smoothstep(.0022, .0014, min(abs(in.u.x + .012), abs(in.u.x + .036))) : 0; col = shade(mix(float3(.012, .016, .022), float3(.10), pl), wn, I, y, sun, 2.0 * (1 - pl), F); }
  else if (m == 48) { float2 g = fract(float2(in.u.x * 34, 0)); col = mix(shade(float3(.02), wn, I, y, sun, 1.5, F), float3(1.2, 1.05, .75) * (.7 + .5 * h11(floor(in.u.x * 34) + h.x * 90)), step(.10, g.x) * mix(.9, .25, day)); }
  else if (m == 43) col = float3(5.5, 5.4, 5.0) * mix(1.0, .35, day); else if (m == 44) col = float3(4.2, .42, .08) * mix(1.0, .3, day);
  else if (m >= 52 && m < 56) { float ph = fract(-F.t / 24.0); bool ave = m == 52 || m == 54, go = ave ? (ph > .94 || ph < .40) : (ph > .45 && ph < .90), lamp = m > 53; col = go == lamp ? (lamp ? float3(.5, 3.4, 2.6) : float3(5.0, .7, .12)) : float3(.03); }
  else if (m == 46) { float k = step(.5, fract(F.t * 1.7 + h.x)); col = (in.l.x > 0 ? float3(.2, .5, 5) * k : float3(5, 1.3, .3) * (1 - k)) * 1.6; }
  else if (m == 36) { float3 n1 = mix(neonOf(h.z), float3(.8), .35); float rib = smoothstep(.10, .0, abs(fract(atan2(in.l.z, in.l.x) * 8 / TAU) - .5) - .40); col = shade(n1 * .5, wn, I, .1, sun, .6, F) + n1 * nite * .22 * (1 - .5 * rib); }
  else {
    float3 a = float3(.30); float gl = .1; float s1 = h.y, s2 = h.z;
    if (m == 2) a = float3(.46, .42, .38) * (.8 + .4 * vnoise(in.l * 25)); else if (m == 3) { a = float3(.10, .105, .115); gl = .7; } else if (m == 8) { a = float3(.02, .03, .04); gl = 2.0; } else if (m == 10) a = float3(.26, .15, .08) * (.7 + .5 * step(.2, fract(atan2(in.l.x, in.l.z) * 6)));
    else if (m == 11) a = float3(.42, .19, .12) * (.8 + .4 * vnoise(in.l * 60)); else if (m == 14) { a = float3(.16, .38, .32); gl = .5; } else if (m == 15) a = float3(.90, .50, .06); else if (m == 17) { a = float3(.85, .62, .22); gl = 1.6; } else if (m == 18) a = float3(.14, .26, .07) * (.8 + .4 * step(.5, fract(in.l.x * 7)));
    else if (m == 19) a = mix(float3(.65, .12, .05), float3(.85, .8, .72), step(.5, fract(in.u.x * 12))); else if (m == 20) { a = float3(.09, .065, .05) * (.6 + .8 * vnoise(float3(in.l.x * 3, in.l.y * 14, in.l.z * 3))); float pp = smoothstep(.06, .03, abs(fract(in.l.y * 7 + .3) - .5)) * step(.4, h21(float2(floor(in.l.y * 7), 1))); a = mix(a, float3(.4, .38, .35), pp); col += float3(1.6, .8, .3) * step(.93, h21(floor((in.l.xz + in.l.yy) * 14))) * nite * .8; }      // the underside of a loose block
    else if (m == 21) { a = float3(.03); float2 g = abs(fract(float2(in.l.x + in.l.z, y) * 4) - .5); col += float3(.25, .7, 1.6) * smoothstep(.46, .5, max(g.x, g.y)) * .8 * exp(y * 1.2); } else if (m == 22) a = float3(.85, .84, .82);
    else if (m == 30) a = mix(float3(.78, .52, .38), float3(.20, .10, .06), s1); else if (m == 31) a = mix(float3(.03, .02, .02), float3(.34, .20, .09), step(.6, s2) * s1); else if (m == 32 || m == 33) { float q = m == 32 ? s1 : fract(s2 * 3.3); a = m == 33 ? mix(float3(.03, .035, .05), float3(.12, .16, .28), q) : q < .22 ? float3(.04) : q < .38 ? float3(.62, .58, .52) : q < .52 ? float3(.10, .20, .45) : q < .64 ? float3(.72, .40, .08) : q < .76 ? float3(.42, .08, .10) : q < .88 ? float3(.30, .34, .38) : float3(.50, .30, .52); }
    else if (m == 34) a = float3(.03); else if (m == 35) a = mix(float3(.30, .15, .06), float3(.05, .20, .40), step(.5, s2)); else if (m == 42) a = float3(.02); else if (m == 47) { a = float3(.55); gl = 2; }
    else if (m >= 23 && m < 27) { a = m == 23 ? float3(.92, .40, .06) : m == 24 ? float3(.08, .32, .75) : m == 25 ? float3(.98, .74, .10) : float3(.92, .42, .58); gl = 1.3; float seam = smoothstep(.06, .0, abs(fract(in.u.x * 9) - .5)); a *= 1 - .25 * seam; col += a * F.p3.w * float3(.9, .75, .6) * .30; }      // balloon skin
    else if (m == 27) a = float3(.32, .15, .06) * (.75 + .4 * vnoise(in.l * float3(30, 90, 12))); else if (m == 28) { a = float3(.62, .05, .03); gl = 1.2; } else if (m == 29) { a = float3(.98, .55, .04); col += a * .25 * nite; }
    float yy = (m >= 30 && m < 40) ? .1 : y; col += shade(a, wn, I, yy, sun, gl, F); if (m >= 30 && m < 40) { float rim = pow(1 - sat(-dot(I, wn)), 3.0); col += a * nite * float3(.40, .30, .28) * .55 + rim * nite * mix(float3(1.1, .55, .22), float3(.3, .55, 1.2), step(0.0, wn.x)) * .38; }
  }
  if (F.p5.y > .01 && in.n.y > .1 && (m < 4 || (m > 6 && m < 9) || (m > 9 && m < 12) || (m > 13 && m < 16) || (m > 16 && m < 23) || m == 40 || m == 41 || m == 47)) { float sn = smoothstep(m == 7 ? .15 : .45, m == 7 ? .55 : .8, in.n.y) * smoothstep(.0, .5, F.p5.y - .35 * vnoise(in.l * 40 + h.x * 9)); col = mix(col, shade(float3(.80, .84, .92), wn, I, min(y, .9), sun, .05, F) + float3(.05, .07, .13) * nite, sn); }
  float rz = F.eye.z - in.w.z, pu = fract(rz / 60 - F.t * .22); col += mix(float3(.15, .55, 1.6), float3(1.5, .5, .1), step(.5, fract((rz / 60 - F.t * .22 - pu) * .5))) * exp(-(1 - pu) * 30) * F.p2.z * .30;
  return float4(mix(col, fogCol(I, F), fogAt(d, F)), d);
}
// holograms: the same meshes, drawn as light
fragment float4 holo_fs(OV in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float3 wn = normalize(in.wn), I = normalize(in.w - F.eye.xyz); float d = length(in.w - F.eye.xyz), rim = pow(1 - abs(dot(wn, I)), 1.6), sc = .55 + .45 * sin(in.l.y * 420 + F.t * 5), gl = step(.06, h11(floor(F.t * 8 + in.h.x * 40))); float3 a = neonOf(in.h.y), b = neonOf(in.h.z);
  float3 c = mix(a, b, sat(in.l.y)) * (rim * 1.5 + .10) * (.5 + .5 * sc) * (.4 + .6 * gl); return float4(c * (1 - fogAt(d, F)) * (1 - .85 * F.p3.w) * .75, 0);
}
vertex OV koi_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]], const device Vt* M [[buffer(2)]], const device In* I [[buffer(3)]]) {
  Vt q = M[v]; In k = I[i]; OV o; float3 p = q.p.xyz; p.x += .16 * sin(p.z * 3.2 + F.t * 2.4 + k.b.y * 9) * smoothstep(.7, -1.0, p.z); o.l = float3(p.x, p.y * .5 + .5, p.z); p *= k.b.x; float c = cos(k.a.w), s = sin(k.a.w); bool bad; Fr f = place(k.a.xyz + yawed(p, c, s), k.a.xyz, 0, F, bad); mirrorFr(f, F, mir); finish(o, f, c, s, q.n.xyz, F); o.u = q.u; o.mat = 0; o.tm = 0; o.h = float4(k.b.y, fract(k.b.y * 57.3), fract(k.b.y * 113.7), 0); o.pos = bad ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); return o;
}
vertex OV crane_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]], const device Vt* M [[buffer(2)]], const device In* I [[buffer(3)]]) {      // folded paper birds
  Vt q = M[v]; In k = I[i]; OV o; float3 p = q.p.xyz; float fl = .75 * sin(F.t * 7 + k.b.y * 40) + .15; float ax = abs(p.x); if (ax > .02) { p.y += ax * sin(fl) ; p.x = sign(p.x) * ax * cos(fl); } p *= k.b.x; float c = cos(k.a.w), s = sin(k.a.w); bool bad; Fr f = place(k.a.xyz + yawed(p, c, s), k.a.xyz, 0, F, bad); finish(o, f, c, s, normalize(q.n.xyz + float3(-sign(q.p.x) * sin(fl), 0, 0) * step(.02, ax)), F); o.l = float3(0, 3, 0); o.u = q.u; o.mat = 22; o.tm = 0; o.h = float4(k.b.y); o.pos = bad ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); (void)mir; return o;
}
// ------------------------------------------------------------------ streets
constant float CYC = 24.0;                                      // seconds per signal cycle; avenues and cross streets run in turns, so nothing ever collides
static float2 slotOf(float along, float dir, float C, float w0, float t, thread float& inside) { float u = along * dir / C - t / CYC, n = floor(u), k = fract(u) - w0; inside = k * C / .21; return float2(modp(n, 1000.0), floor(inside)); }
static float3 farLane(float a, float along, float off, float dir, float C, float w0, float w, float seed, float t, float fx) {
  float x; float2 s = slotOf(along, dir, C, w0, t, x); if (x < 0 || x > w * C / .21) return 0; if (h21(s * float2(1, 7.3) + seed) < .30) return 0; float d = abs(a - off), wd = .012 + fx, f = fract(x); float core = exp(-d * d / (wd * wd)) * .012 / wd; return (dir < 0 ? float3(1.0, 1.15, 1.5) : float3(1.8, .42, .06)) * core * exp(-pow((f - (dir < 0 ? .8 : .3)) * 5, 2.0)) * 5;
}
struct GV { float4 pos [[position]]; float3 w, V, wn; float2 q; float2 c [[flat]]; };
static bool isAve(float x) { return modp(x, 5.0) < .5; } static bool isStr(float y) { return modp(y, 7.0) < .5; }
static float2 corner(uint v) { return float2((0x26u >> v) & 1, (0x34u >> v) & 1); }
vertex GV gnd_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]]) {
  uint NX = uint(F.p1.z); float2 c = float2(float(i % NX) - float(NX / 2), float(i / NX) - 14 + floor(F.p1.x)), q = corner(v) - .5; float s = c.y - F.p1.x; bool st = isAve(c.x) || isStr(c.y), bad; Fr f = place(float3(c.x + q.x, 0, s + q.y), float3(c.x, 0, s), st ? 0 : 1, F, bad, true); mirrorFr(f, F, mir); GV o;
  o.pos = bad ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); o.w = f.p; o.q = q; o.c = c; o.wn = f.u; float3 V = F.eye.xyz - f.p; o.V = float3(dot(V, f.r), dot(V, f.u), dot(V, f.f)); return o;
}
static float line(float d, float w, float f) { return smoothstep(w + f, w, abs(d)) * sat(w * 2 / max(f, 1e-5) + .15); }
fragment float4 gnd_fs(GV in [[stage_in]], constant Frame& F [[buffer(0)]], constant float4x4& S [[buffer(4)]], depth2d<float> sh [[texture(1)]]) {
  float2 q = in.q, P = in.c + q; bool ax = isAve(in.c.x), az = isStr(in.c.y); float2 fw = fwidth(P); float ff = max(fw.x, fw.y); float3 V = normalize(in.V), I = normalize(in.w - F.eye.xyz), wn = normalize(in.wn); float d = length(in.w - F.eye.xyz), day = F.p3.w;
  bool road = (ax && abs(q.x) < .28) || (az && abs(q.y) < .20); float grain = vnoise(float3(P * 160, 1)) * sat(1 - ff * 120), patch = vnoise(float3(P * 3, 2)); float3 alb; float paint = 0, glow = 0;
  if (road) {
    alb = float3(.085, .085, .092) * (.75 + .35 * patch + .25 * grain); alb *= 1 - .4 * smoothstep(.52, .5, vnoise(float3(P * 9, 7))) * step(.7, patch);
    if (ax && !az) { float a = abs(q.x); paint = line(a, .0022, fw.x) * step(.0, a); paint = max(line(a - .006, .0018, fw.x), max(line(a - .075, .0014, fw.x), line(a - .150, .0014, fw.x)) * step(.5, fract(P.y * 7))); paint = max(paint, line(a - .226, .0016, fw.x)); }
    if (az && !ax) { float a = abs(q.y); paint = max(line(a - .006, .0018, fw.y), line(a - .075, .0014, fw.y) * step(.5, fract(P.x * 7))); paint = max(paint, line(a - .151, .0016, fw.y)); }
    if (ax && az) { float2 a = abs(q); if (a.x < .28 && a.y > .22 && a.y < .32) paint = step(.5, fract(q.x * 22)); if (a.y < .20 && a.x > .30 && a.x < .40) paint = step(.5, fract(q.y * 22)); if (a.x < .28) paint = max(paint, line(a.y - .345, .005, fw.y) * step(0, -q.x * q.y)); if (a.y < .2) paint = max(paint, line(a.x - .425, .005, fw.x)); }
    float2 mh = fract(P * float2(1, 1.7)) - float2(.12, .5); float r = length(mh * float2(1, .59)); alb = mix(alb, float3(.05), smoothstep(.013, .011, r)); alb += .05 * line(r - .012, .001, ff); alb = mix(alb, float3(.75, .72, .66) * (.7 + .3 * grain), paint * .85);
  } else if (ax || az) {
    float2 g = P * 22; float2 e = abs(fract(g) - .5); float jo = max(smoothstep(.46, .49, e.x), smoothstep(.46, .49, e.y)) * sat(1 - ff * 44); alb = float3(.30, .285, .27) * (.8 + .25 * h21(floor(g)) + .2 * patch) * (1 - .45 * jo); float cb = min(ax ? abs(abs(q.x) - .284) : 9.0, az ? abs(abs(q.y) - .204) : 9.0); alb = mix(alb, float3(.50, .48, .45), smoothstep(.005 + ff, .004, cb)); glow = smoothstep(.10, .0, cb);
  } else { float2 e = abs(fract(P * 22) - .5); alb = float3(.27, .255, .24) * (.8 + .3 * patch) * (1 - .4 * max(smoothstep(.46, .49, e.x), smoothstep(.46, .49, e.y)) * sat(1 - ff * 44)); }
  float sno = F.p5.y; if (sno > .01) { float nn = vnoise(float3(P * 14, 4)) * .6 + vnoise(float3(P * 47, 8)) * .4, cover = road ? smoothstep(.75 - .5 * sno, .95, nn + .25 * smoothstep(.0, .04, abs(abs(ax ? q.x : q.y) - (ax ? .10 : .07)) - .02)) * .7 : smoothstep(-.1, .35, nn + sno - .75); float st = smoothstep(.62, .70, vnoise(float3(P * 95, 5))) * sat(1 - ff * 70); alb = mix(alb, float3(.80, .84, .92) * (.92 + .1 * nn) * (1 - .35 * st), cover * sno); }
  float sun = sunAt(in.w, wn, S, sh, F); float3 dayc = alb * (float3(4.6, 2.9, 1.55) * sat(dot(wn, SUN)) * sun * 1.15 + float3(.26, .35, .55));
  // lamps every half block, plus the wash of the shop fronts
  float2 lp = float2(ax ? abs(abs(q.x) - .31) : 9, fract(P.y * 2) - .5) , lq = float2(az ? abs(abs(q.y) - .23) : 9, fract(P.x * 2) - .5); float pool = exp(-(lp.x * lp.x * 40 + lp.y * lp.y * 18)) + exp(-(lq.x * lq.x * 40 + lq.y * lq.y * 18));
  float shop = (ax && !az ? smoothstep(.30, .5, abs(q.x)) : 0) + (az && !ax ? smoothstep(.22, .5, abs(q.y)) : 0); float3 sc = mix(float3(1.2, .75, .36), neonOf(cellHash(in.c + float2(ax ? sign(q.x) : 0, ax ? 0 : sign(q.y)), 41.9)), .45);
  float3 col = alb * (float3(.10, .11, .17) + float3(1.6, .95, .45) * pool * 1.4 + sc * shop * .9); if (!ax && !az) col = alb * (float3(.10, .10, .15) + float3(1.1, .68, .36) * .55 * smoothstep(.40, .5, max(abs(q.x), abs(q.y))) + float3(.12, .07, .03));
  float far = smoothstep(16.0, 26.0, d) * (1 - .6 * day); if (far > .001) {
    if (ax) for (int k = 0; k < 6; k++) { float dir = k < 3 ? -1 : 1; col += far * farLane(q.x, P.y, dir * (.0375 + .075 * (k % 3)), dir, 7, 0, .36, modp(in.c.x + 40, 80.0) * 3.1 + k * 7.7, F.t, fw.x); }
    if (az) for (int k = 0; k < 4; k++) { float dir = k < 2 ? -1 : 1; col += far * farLane(q.y, P.x, -dir * (.0375 + .075 * (k % 2)), dir, 5, .53, .30, modp(in.c.y, 910.0) * 2.3 + k * 5.1, F.t, fw.y); }
    col += far * (1 - day) * (ax != az ? 1.0 : 0.0) * float3(.78, .43, .18) * .5 * exp(-pow(((ax ? abs(q.x) : abs(q.y)) - .33) * 14, 2.0)); }
  float wet = vnoise(float3(P * 5, 1)); col += (1 - day) * fogCol(float3(0, .1, 1), F) * (.05 + .9 * pow(1 - sat(V.y), 4.0)) * smoothstep(.35, .7, wet) * .6; col = mix(col, dayc + (far > 0 ? col * .25 : 0), day);
  if (F.p3.z > .01 && (ax || az)) { float2 rr = P * 26, ri = floor(rr), rf = fract(rr) - .5; float rt = fract(F.t * 1.7 + h21(ri) * 9), ring = smoothstep(.05, .0, abs(length(rf) - rt * .45)) * (1 - rt); col = col * mix(1.0, .55, F.p3.z) + .22 * float3(.8, .7, .8) * ring * F.p3.z * sat(1 - ff * 40); }
  col += alb * LAMPC * F.p7.w * (.10 + sat(dot(wn, LAMPD)));
  if (F.p5.z > .01 && road) { float2 g = P * 34; float t = F.t; float2 e = float2(vnoise(float3(g, t * .9)) - vnoise(float3(g + 2.7, t * .8)), vnoise(float3(g.yx + 9, t * .8)) - vnoise(float3(g.yx + 4.1, t))) * sat(1 - ff * 30); float3 R = reflect(I, normalize(wn + float3(e.x, 0, e.y) * .16)); float fz = .03 + .97 * pow(1 - sat(V.y), 5.0); float3 w = float3(.006, .030, .040) + fogCol(R, F) * fz + float3(1.0, .60, .28) * .05 * pool * (.6 + e.x); float kb = ax && az ? 1 : ax ? .28 - abs(q.x) : .20 - abs(q.y); w += float3(.20, .22, .22) * smoothstep(.012, .0, kb + e.x * .012) * .5; col = mix(col, w, F.p5.z); }
  (void)glow; return float4(mix(col, fogCol(I, F), fogAt(d, F)), (ax || az) && F.p6.x > .001 ? -d : d);
}
// ------------------------------------------------------------------ wet streets really reflect what is standing on them
// shallow focus, so that the model on the desk looks like one
static float4 dofAt(FSQ in, constant Frame& F, texture2d<float> tx) {
  float4 c = tx.sample(s_lin, in.uv); float a = abs(c.a), fo = F.seed, co = clamp(abs(a - fo) / max(a, 1.0) * 1.5 - .10, 0.0, 1.0) * F.p6.w, R = co * .012 * F.res.y; if (R < .7) return float4(c.rgb, 1); float3 s = c.rgb; float w = 1, j = fract(52.98 * fract(dot(in.pos.xy, float2(.0671, .00584)))) * TAU;
  for (int i = 1; i < 26; i++) { float r = sqrt(i / 25.0) * R, an = i * 2.39996 + j; float4 k = tx.sample(s_rep, in.uv + float2(cos(an), sin(an)) * r / F.res, level(clamp(log2(R * .22), 0.0, 3.0))); float ck = clamp(abs(abs(k.a) - fo) / max(abs(k.a), 1.0) * 1.5 - .10, 0.0, 1.0), q = max(.03, step(a, abs(k.a) + 1.0) * .5 + ck); s += min(k.rgb, 12.0) * q; w += q; } return float4(s / w, 1);
}
fragment float4 wet_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], texture2d<float> tx [[texture(0)]]) {
  uint2 p = uint2(in.pos.xy); float4 c = tx.read(p); float fl = F.p5.z, amt = max(max(F.p3.z, fl), .16 * (1 - F.p3.w)) * F.p6.x * (1 - .7 * F.p5.y); if (F.p6.w > .01) return dofAt(in, F, tx); if (c.a > -.02 || amt < .01) return float4(c.rgb, 1); float d = -c.a; if (d > 14) return float4(c.rgb, 1);
  float2 px = 1 / F.res; auto P_ = [&](float2 uv, float a) { float2 s = float2(uv.x * 2 - 1, 1 - uv.y * 2); return F.eye.xyz + normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y) * a; };
  float3 P = P_(in.uv, d); float ax = tx.read(p + uint2(p.x + 2 < tx.get_width() ? 2 : 0, 0)).a, ay = tx.read(p + uint2(0, p.y + 2 < tx.get_height() ? 2 : 0)).a; float3 N = float3(0, 1, 0);
  if (ax < 0 && ay < 0) { float3 n = cross(P_(in.uv + float2(2, 0) * px, -ax) - P, P_(in.uv + float2(0, 2) * px, -ay) - P); n = normalize(n); if (dot(n, F.eye.xyz - P) < 0) n = -n; if (all(isfinite(n))) N = normalize(mix(N, n, step(.97, abs(n.y)) > .5 ? 0.0 : 1.0)); }
  float2 g = float2(P.x, P.z - F.p1.x); float pud = max(smoothstep(.30, .60, vnoise(float3(g * 2.3, 3))), fl), ru = mix(mix(.030, .007, pud), .055, fl) / (1 + d * .9); float3 rp = (float3(vnoise(float3(g * float2(46, 22), F.t * 1.6)), .5, vnoise(float3(g * float2(38, 22), 7 - F.t * 1.4))) - .5) * ru * 2; float3 I = normalize(P - F.eye.xyz), R = reflect(I, normalize(N + rp));
  float jt = fract(52.9829189 * fract(dot(in.pos.xy, float2(.06711056, .00583715))) + F.t * 3.7), len = .012 * (.5 + jt); float3 hit = 0; float got = 0;
  for (int i = 0; i < 34; i++) { float3 Q = P + R * len; float4 k = F.vp * float4(Q, 1); if (k.w < .01) break; float2 uv = float2(k.x / k.w * .5 + .5, .5 - k.y / k.w * .5); if (any(uv < 0) || any(uv > 1)) break; float a = abs(tx.sample(s_lin, uv).a), dq = length(Q - F.eye.xyz); if (a < dq - .002 && a > dq - (.05 + len * .35)) { float2 e = min(uv, 1 - uv); got = smoothstep(0.0, .06, min(e.x, e.y)); float lv = mix(2.4, .9, pud) + min(len * .5, 1.5); hit = (tx.sample(s_rep, uv, level(lv)).rgb * 2 + tx.sample(s_rep, uv + float2(0, 7) * px, level(lv)).rgb + tx.sample(s_rep, uv - float2(0, 7) * px, level(lv)).rgb) / 4; break; } len *= 1.23; }
  float fz = .06 + .94 * pow(1 - sat(-dot(I, N)), 4.0); float3 r = mix(fogCol(R, F), min(hit, 9.0), got); float k = amt * fz * mix(.45, 1.15, pud) * smoothstep(14.0, 8.0, d); return float4(c.rgb * (1 - .5 * k) + r * k, 1);
}
// ------------------------------------------------------------------ flying traffic far away, rain, searchlights, steam (all additive)
struct CV { float4 pos [[position]]; float2 q; float3 col; float k [[flat]]; };
vertex CV car_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float a = h11(i * .371 + 1), b = h11(i * .713 + 5), c = h11(i * .197 + 9), d = h11(i * .557 + 3); float2 q = corner(v) * 2 - 1; CV o; o.q = q; o.k = 0;
  float dir = b > .5 ? 1.0 : -1.0, lvl = floor(c * 4), h = 1.5 + lvl * .75 + .05 * sin(F.t + i), L = 175; float s = d * L + dir * F.t * (2.2 + 1.4 * lvl + .8 * a) - F.p1.x; s = modp(s, L) - 12;
  float x = (floor(a * 16) - 8) * 5 + dir * (.14 + .08 * lvl), len = .20 + .16 * a; Fr f0 = bend(x, h, s - len, F, x, s), f1 = bend(x, h, s + len, F, x, s);
  float4 A = F.vp * float4(f0.p, 1), B = F.vp * float4(f1.p, 1); bool bad = A.w < .05 || B.w < .05 || cutS(s + 1, F) || F.p5.x > .5 || F.p7.w > .5;
  float2 t = (B.xy / B.w - A.xy / A.w) * float2(F.aspect, 1); t = length(t) > 1e-5 ? normalize(t) : float2(0, 1); float4 P = q.y < 0 ? A : B; float w0 = .022 / P.w / length(F.up.xyz), px = max(w0, 1.6 / F.res.y);
  P.xy += (float2(-t.y, t.x) * q.x + t * q.y) * px * P.w * float2(1 / F.aspect, 1); o.pos = bad ? float4(0, 0, -2, 1) : P; float ds = length((q.y < 0 ? f0.p : f1.p) - F.eye.xyz);
  o.col = (dir > 0 ? float3(1.9, .55, .10) : float3(.6, .95, 1.8)) * (.5 + .5 * dir * q.y) * 3.6 * w0 / px * (1 - fogAt(ds, F)) * smoothstep(5.0, 9.0, P.w) * crease(x, h, s, F) * (1 - F.p7.w) * sat(1 - 2 * F.p5.x); return o;
}
fragment float4 car_fs(CV in [[stage_in]]) { return float4(in.k > .5 ? in.col * pow(sat(1 - dot(in.q, in.q)), 2.0) : in.col * exp(-in.q.x * in.q.x * 4), 0); }
fragment float4 csky_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y), c = fogCol(d, F);
  if (F.p4.w > .5) d.y = .12 + abs(d.y); if (d.y > .02) { float2 p = d.xz / (d.y + .12); float n = fbm(float3(p * 1.3 + float2(F.t * .02, 0), F.t * .01), 5); c += mix(mix(float3(.30, .13, .06), float3(.05, .06, .14), sat(d.y * 1.6)), float3(1.1, .75, .55), F.p3.w) * smoothstep(.42, .8, n) * .6; float3 g = d * 150, f = fract(g) - .5; if (h31(floor(g)) > .988) c += exp(-dot(f, f) * 50) * smoothstep(.2, .6, d.y) * .5 * (1 - smoothstep(.4, .6, n)) * (1 - F.p3.w); }
  return float4(c, 900);
}
vertex CV rain_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float3 h = h13(i * .317 + 2); float2 q = corner(v) * 2 - 1; CV o; o.q = q; o.k = 0; float sc = F.eye.y < 1 ? .28 : 1; float3 B = float3(7, 5, 7) * sc, p = h * B; p.y -= F.t * (6.5 + 2 * h.x) * mix(.5, 1.0, sc); p.z += F.p1.x; p.x += F.t * .3 * sc; float3 C0 = F.eye.xyz + float3(0, 0, -3 * sc); p -= C0; p -= B * floor(p / B + .5); p += C0;
  float4 A = F.vp * float4(p, 1), C = F.vp * float4(p + float3(-.02, .16, .05) * mix(.5, 1.0, sc), 1); bool bad = A.w < .25 * sc || C.w < .25 * sc || p.y < 0; float2 t = normalize((C.xy / C.w - A.xy / A.w) * float2(F.aspect, 1) + 1e-6); float4 P = q.y < 0 ? A : C; P.xy += float2(-t.y, t.x) * q.x * max(.0016 * sc, 1.1 / F.res.y * P.w) * float2(1 / F.aspect, 1);
  o.pos = bad ? float4(0, 0, -2, 1) : P; o.col = float3(.5, .62, .85) * .20 * F.p3.z * smoothstep(5.0 * sc, 1.0 * sc, A.w) * smoothstep(.25 * sc, .8 * sc, A.w); return o;
}
vertex CV snow_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float3 h = h13(i * .317 + 2); float2 q = corner(v) * 2 - 1; CV o; o.q = q; o.k = 1; float sc = F.eye.y < 1 ? .22 : 1, con = F.pad; float3 B = float3(7, 5, 7) * sc, p = h * B; p.y -= F.t * (.55 + .5 * h.x) * mix(.8, 1.0, sc) * (1 + con); p.z += F.p1.x; p.xz += sc * .25 * float2(sin(F.t * .9 + i), cos(F.t * .7 + i * 1.7)); p.x += F.t * .12 * sc; float3 C0 = F.eye.xyz + float3(0, 0, -3 * sc); p -= C0; p -= B * floor(p / B + .5); p += C0;
  float sz = .013 * sc * (.6 + h.y * .8); float d = length(p - F.eye.xyz); float fl = con > .01 ? abs(cos(F.t * (3 + 4 * h.x) + i)) : 1; float3 w = p + normalize(F.right.xyz) * q.x * sz + normalize(F.up.xyz) * q.y * sz * fl; o.pos = p.y < 0 || d < .25 * sc ? float4(0, 0, -2, 1) : F.vp * float4(w, 1);
  o.col = mix(float3(.62, .72, .95) * .8 * F.p5.y, neonOf(h.z) * 1.6 * con, step(.01, con)) * smoothstep(3.6 * sc, 1.5 * sc, d) * smoothstep(.25 * sc, .6 * sc, d); return o;
}
// ------------------------------------------------------------------ the room with the desk
struct RV { float4 pos [[position]]; float3 w, n; float4 u; float mat [[flat]]; };
vertex RV room_vs(uint v [[vertex_id]], constant Frame& F [[buffer(0)]], const device Vt* M [[buffer(2)]]) { Vt q = M[v]; RV o; o.w = q.p.xyz; o.n = q.n.xyz; o.u = q.u; o.mat = q.p.w; o.pos = F.vp * float4(o.w, 1); return o; }
fragment float4 room_fs(RV in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float3 p = in.w, n = normalize(in.n), I = normalize(p - F.eye.xyz); float d = length(p - F.eye.xyz); if (dot(n, I) > 0) n = -n; int m = int(in.mat + .5); const float3 L0 = float3(-46, 55, -52); float3 a = float3(.3); float gl = .15, em = 0; float3 ec = 0;
  if (m == 20) { float2 e = float2(vnoise(float3(p.xy * .55, 1)), vnoise(float3(p.xy * .55 + 40, 1))); float dr = smoothstep(.80, .86, vnoise(float3(p.x * .9, p.y * .9 + F.t * .25 * step(.6, e.x), 3))); if (dr < .3) discard_fragment(); return float4(float3(.10, .13, .20) + float3(.9, .8, .6) * pow(vnoise(float3(p.xy * 2.5, 7)), 5.0), 60); }      // rain on the glass
  if (m == 1) { float y = p.x * .16 + 1.4 * vnoise(float3(p.z * .035, p.x * .05, 2)); float gr = vnoise(float3(p.z * .10, y * 9, 1)), pl = step(.985, fract(p.x / 28)); a = mix(float3(.19, .085, .036), float3(.40, .20, .09), gr * .7 + .3 * fract(y)) * (1 - .6 * pl); gl = .5; }                           // desk
  else if (m == 2) { a = float3(.30, .27, .25) * (.94 + .08 * vnoise(p * .8)); }                                                 // wall
  else if (m == 3) { a = float3(.035, .036, .042); gl = .8; } else if (m == 4) { a = float3(.80, .56, .20); gl = 1.6; } else if (m == 5) { a = float3(.80, .77, .70); gl = .3; }
  else if (m == 6) { float2 g = abs(fract(p.xz / 5) - .5), g2 = abs(fract(p.xz / 25) - .5); float fw = fwidth(p.x) / 5 + fwidth(p.z) / 5; a = mix(float3(.03, .10, .17), float3(.35, .52, .60), max(smoothstep(.49 - fw, .5, max(g.x, g.y)) * .35, smoothstep(.496 - fw * .3, .5, max(g2.x, g2.y)) * .8)); }         // cutting mat
  else if (m == 7) { em = 1; ec = float3(16, 10.5, 5.6); } else if (m == 8) { a = float3(.05, .022, .010); gl = 2.0; } else if (m == 9) { a = float3(.92, .60, .08); gl = .5; } else if (m == 10) { a = float3(.08, .26, .60); gl = .4; } else if (m == 11) { a = float3(.62, .20, .08); }
  else if (m == 12) { a = float3(.86, .84, .78); float l = step(.88, fract(p.x * 1.0)) * step(p.z, in.u.x); a *= 1 - .8 * l; } else if (m == 13) a = float3(.10, .20, .07) * (.6 + .8 * vnoise(p * 3)); else if (m == 14) { a = float3(.86, .88, .90); float2 g = abs(fract(p.xz * .5) - .5); a = mix(float3(.05, .16, .42), float3(.75, .85, .95), smoothstep(.46, .5, max(g.x, g.y)) * .5); }     // blueprint
  float3 L = L0 - p; float dl = length(L); L /= dl; float cone = smoothstep(.30, .72, dot(-L, normalize(float3(46, -55, 26)))), at = 3600 / (dl * dl + 900);
  float sh = 1; if (p.y < -1.0 && p.y > -5 && n.y > .5) { float2 b = abs(p.xz - float2(0, -26)) - 42; float o = length(max(b, 0.0)) + min(max(b.x, b.y), 0.0); float2 b2 = abs(p.xz - float2(5, -23)) - 44; float o2 = length(max(b2, 0.0)); sh = mix(.35, 1.0, smoothstep(0.0, 7.0, o)) * mix(.55, 1.0, smoothstep(0.0, 9.0, o2)); }
  float3 c = a * float3(1.6, 1.02, .56) * (sat(dot(n, L)) * cone * at * 1.25 * sh + .035 + .05 * at) ; c += a * float3(.05, .085, .19) * (.5 + .5 * sat(dot(n, normalize(float3(0, 30, -130) - p)))) * 3600 / (dot(p - float3(0, 40, -130), p - float3(0, 40, -130)) + 3600) * 1.5;
  float3 r = reflect(I, n); float fz = .04 + .96 * pow(1 - sat(-dot(I, n)), 5.0); c += gl * fz * (float3(.10, .07, .05) + float3(.10, .16, .30) * smoothstep(.2, .9, -r.z)) + gl * float3(2.6, 1.6, .8) * pow(sat(dot(r, L)), 60.0) * cone * sh * .6; if (em > 0) c = ec; return float4(c, d);
}
vertex CV beam_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float2 q = corner(v) * 2 - 1; CV o; o.q = q; o.k = 0; float a = h11(i * .77 + 4), b = h11(i * .33 + 8); float base = floor(F.p1.x / 35), j = float(i % 6) + base; float s = j * 35 + 17 + a * 10 - F.p1.x, x = (h11(fmod(j, 200.0) * .7 + i) - .5) * 60; Fr f = bend(x, 2.0, s, F); float L = 30;
  float ph = F.t * (.25 + .2 * b) + i; float3 d = normalize(f.u + f.r * sin(ph) * .55 + f.f * cos(ph * .8) * .45), sd = normalize(cross(d, f.p + d * L * .5 - F.eye.xyz)); float y = q.y * .5 + .5; float3 p = f.p + d * y * L + sd * q.x * (.05 + 1.5 * y);
  o.pos = (cutS(s, F) || F.p3.w > .9) ? float4(0, 0, -2, 1) : F.vp * float4(p, 1); o.col = float3(.30, .42, .70) * .16 * (1 - y) * (1 - y) * (1 - F.p3.w) * (1 - F.p2.z) * (1 - F.p7.w) * exp(-max(s, 0.0) * .02); return o;
}
// round glows: a = x, h, s, size; b = colour, steam
vertex CV glow_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]], const device In* I [[buffer(3)]]) {
  In k = I[i]; float2 q = corner(v) * 2 - 1; CV o; o.q = q; o.k = 1; Fr f = bend(k.a.x, k.a.y, k.a.z, F); mirrorFr(f, F, mir); float3 p = f.p + (normalize(F.right.xyz) * q.x + normalize(F.up.xyz) * q.y) * k.a.w; float d = length(f.p - F.eye.xyz); p += (F.eye.xyz - f.p) / d * min(k.a.w * .5, d * .3); o.pos = (F.p5.x < .0005 ? cutS(k.a.z, F) : F.p5.x > .5) ? float4(0, 0, -2, 1) : F.vp * float4(p, 1); o.col = k.b.xyz * (1 - fogAt(d, F)) * smoothstep(.0, .25, d) * (1 - .9 * F.p3.w); return o;
}
