// Sheet space: x across, h up, s ahead of the camera. bend() is the whole trick.
struct Fr { float3 p, r, u, f; };      // position and the local right / up / forward directions
static float3 tilt(float3 w, float st, float ct) { return float3(w.x, w.y * ct - w.z * st, w.y * st + w.z * ct); }
static Fr bend(float x, float h, float s, constant Frame& F) {
  float kz = F.p0.x, kx = F.p0.y, tw = F.p0.z, s0 = F.p0.w; Fr o;
  float b = kx * x, sb = sin(b), cb = cos(b); float X, Y;      // across: roll the sheet into a tube
  if (kx > 1e-4) { X = sb / kx - h * sb; Y = (1 - cb) / kx + h * cb; } else { X = x; Y = h; }
  float3 r = float3(cb, sb, 0), u = float3(-sb, cb, 0), f = float3(0, 0, -1);
  if (F.p3.x > .001) {                                         // hard hinges every third cross street: slabs of city swing up as they come
    const float LC = 21; float h0 = (ceil((F.p1.x + s0) / LC)) * LC - F.p1.x + .5, ang = 0, prev = 0; float2 q = float2(0);
    for (int i = 0; i < 7; i++) { float hs = h0 + i * LC; if (s <= hs) break; q += (hs - prev) * float2(cos(ang), sin(ang)); ang += F.p3.x * smoothstep(-2.0, LC * 1.15, hs - s0); prev = hs; }
    q += (s - prev) * float2(cos(ang), sin(ang)); float st = sin(ang), ct = cos(ang);
    o.p = float3(X, q.y + Y * ct, -q.x + Y * st); o.r = tilt(r, st, ct); o.u = tilt(u, st, ct); o.f = tilt(f, st, ct); return o;
  }
  float q = max(s - s0, 0.0), a = tw * q * smoothstep(0.0, 12.0, q), ca = cos(a), sa = sin(a), yc = F.p2.x;   // along: twist about the flight line
  float2 v = float2(X, Y - yc); X = v.x * ca - v.y * sa; Y = v.x * sa + v.y * ca + yc;
  r = float3(r.x * ca - r.y * sa, r.x * sa + r.y * ca, 0); u = float3(u.x * ca - u.y * sa, u.x * sa + u.y * ca, 0);
  if (kz > 1e-4 && q > 0) {                                    // along: curl up and over
    float t = kz * q, st = sin(t), ct = cos(t), R = 1 / kz;
    o.p = float3(X, (1 - ct) * R + Y * ct, -(s0 + st * R) + Y * st);
    r = tilt(r, st, ct); u = tilt(u, st, ct); f = tilt(f, st, ct);
  } else o.p = float3(X, Y, -s);
  o.r = r; o.u = u; o.f = f; return o;
}
constant float3 SUN = float3(.80, .42, .43);
static float cityFog(float3 p, constant Frame& F) { float d = length(p - F.eye.xyz); return 1 - exp(-pow(d * F.p2.y * (1 - .66 * F.p3.w), 1.35)); }
static float3 fogCol(float3 d, constant Frame& F) {
  float3 dusk = mix(float3(.40, .16, .065), float3(.035, .055, .16), smoothstep(-.12, .42, d.y)); dusk = mix(dusk, float3(.10, .13, .20), F.p3.z * .55);
  float sd = sat(dot(d, SUN)); dusk = mix(dusk, 1.7 * (mix(float3(.98, .60, .38), float3(.12, .28, .66), smoothstep(-.06, .42, d.y)) * .62 + float3(1.0, .55, .22) * (pow(sd, 6.0) * .5 + pow(sd, 60.0) * 1.2)), F.p3.w); float ax = sat(-d.z);                                             // in the tube a sun burns at the far end of the street
  float3 tube = float3(.022, .030, .085) + float3(.50, .20, .07) * pow(ax, 10.0) + float3(2.2, 1.15, .5) * pow(ax, 90.0) + float3(7.0, 4.6, 2.6) * pow(ax, 900.0); return mix(dusk * .5, tube, F.p2.z);
}
static float cellHash(float2 c, float s) { return h21(float2(c.x + 400, fmod(c.y + 7000, 7000.0)) + s); }
static bool avenue(float2 c) { return fmod(abs(c.x), 5.0) < .5 || fmod(abs(c.y), 7.0) < .5; }
// the second city: the same sheet, hung upside down from the sky
static void mirrorFr(thread Fr& f, constant Frame& F, float m) { if (m > .5) { f.p.y = F.p4.x - f.p.y; f.r.y = -f.r.y; f.u.y = -f.u.y; f.f.y = -f.f.y; } }
static bool heroBlock(float2 c) { float2 b = floor(c / float2(5, 7)); return cellHash(b + 11, 77.7) > .52; }
static bool heroCell(float2 c) { float2 m = c - floor(c / float2(5, 7)) * float2(5, 7); return (m.x == 2 || m.x == 3) && (m.y == 3 || m.y == 4) && heroBlock(c); }
constant float3 NEON[4] = { float3(.10, .75, 1.6), float3(1.5, .52, .08), float3(1.15, .20, 1.25), float3(.55, .70, 1.6) };
static float2 corner(uint v) { return float2((0x26u >> v) & 1, (0x34u >> v) & 1); }

struct BV { float4 pos [[position]]; float3 w, V, n, lp, half_, wn; float4 h; float2 ht; float tier [[flat]]; };
static void cellOf(uint id, constant Frame& F, thread float2& c, thread float& x, thread float& s) {
  uint NX = uint(F.p1.z); float base = floor(F.p1.x); c = float2(float(id % NX) - float(NX / 2), float(id / NX) - 14 + base); x = c.x; s = c.y - F.p1.x;
}
static bool cut(float s, constant Frame& F) { return F.p0.x > .001 && (s - F.p0.w) * F.p0.x > 5.4; }
vertex BV bld_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]]) {
  float2 c; float x, s; cellOf(i / 3, F, c, x, s); float2 c0 = c; c.x += mir * 137; uint tier = i % 3; BV o;
  float a = cellHash(c, 1.7), b = cellHash(c, 9.1), d = cellHash(c, 23.3), e = cellHash(c, 41.9);
  float dist = vnoise(float3(c * float2(.13, .09), 2)); float H = .45 + 1.1 * a + 5.8 * pow(a, 3.0) * smoothstep(.35, .75, dist) + 2.2 * smoothstep(.60, .8, dist) * b;
  float wave = F.p1.y * pow(.5 + .5 * sin(c.y * .42 + F.t * 2.4 + sin(c.x * .3) * 1.2), 6.0); H *= 1 + .9 * wave; H = mix(H, min(H, 6.6), F.p2.z);
  H *= 1 - smoothstep(F.p1.w - 34.0, F.p1.w - 14.0, s + 14);
  float3 hf = float3(mix(.30, .43, b), H * .5, mix(.30, .43, d)); float y0 = 0;
  if (tier > 0) {
    if (a < .35) H = 0; y0 = H; hf.xz *= tier == 1 ? mix(.55, .82, e) : .22; float h2 = H * (tier == 1 ? .30 * b + .06 : .22 * e);
    if (tier == 2) { y0 = H * (1 + .30 * b + .06); if (e < .45) h2 = 0; hf.xz *= mix(.3, 1.0, d); } hf.y = h2 * .5;
  }
  bool skip = avenue(c0) || heroCell(c0) || hf.y < .004 || cut(s, F);
  uint face = v / 6; float2 q = corner(v % 6) * 2 - 1; float3 n, p;
  if (face == 0) { n = float3(1, 0, 0); p = float3(1, q.y, q.x); } else if (face == 1) { n = float3(-1, 0, 0); p = float3(-1, q.y, q.x); }
  else if (face == 2) { n = float3(0, 0, 1); p = float3(q.x, q.y, 1); } else if (face == 3) { n = float3(0, 0, -1); p = float3(q.x, q.y, -1); } else { n = float3(0, 1, 0); p = float3(q.x, 1, q.y); }
  float3 l = p * hf; Fr f = bend(x + l.x, y0 + hf.y + l.y, s + l.z, F); mirrorFr(f, F, mir); o.wn = f.r * n.x + f.u * n.y + f.f * n.z;
  o.pos = skip ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); o.w = f.p; float3 V = F.eye.xyz - f.p; o.V = float3(dot(V, f.r), dot(V, f.u), dot(V, f.f));   // view vector in the building's own frame
  o.n = n; o.lp = float3(l.x, y0 + hf.y + l.y, l.z); o.half_ = hf; o.h = float4(a, b, d, e); o.ht = float2(y0 + 2 * hf.y, wave); o.tier = float(tier); return o;
}
static float3 envc(float3 r, float seed) {        // what the glass sees: dusk sky above, lit streets below
  float3 c = mix(float3(.26, .12, .06), float3(.02, .045, .13), smoothstep(-.1, .5, r.y)); float g = pow(sat(vnoise(r * 7 + seed)), 4.0); return c * .6 + g * float3(.9, .55, .3) * (1 - smoothstep(-.2, .35, r.y));
}
fragment float4 bld_fs(BV in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float3 n = normalize(in.n), V = normalize(in.V), l = in.lp; float a = in.h.x, b = in.h.y, sty = in.h.z, e = in.h.w; float3 col;
  bool side = abs(n.x) > .5; float2 uv = side ? float2(l.z, l.y) : float2(l.x, l.y); float hw = side ? in.half_.z : in.half_.x, fwE = length(fwidth(uv)), topd = in.ht.x - uv.y;
  float3 neon = NEON[uint(e * 3.99)] * (1 - .93 * F.p3.w);
  if (n.y > .5) {
    float2 m = in.half_.xz - abs(l.xz); float ed = min(m.x, m.y), fe = length(fwidth(l.xz)); col = float3(.012, .014, .022); col += neon * (1 - smoothstep(.010, .022 + fe, ed)) * step(.90, b) * 2.2;
    float2 g = fract(l.xz * 7) - .5; col += float3(.02) * step(.3, abs(g.x)) * (1 - sat(fe * 9)); col = mix(col, (float3(.30, .27, .25) + .06 * step(.3, abs(g.x))) * (float3(1.9, 1.25, .74) * sat(dot(normalize(in.wn), SUN)) + float3(.24, .32, .48)), F.p3.w);
  } else {
    float2 cs = sty < .3 ? float2(.046, .062) : sty < .55 ? float2(.10, .055) : sty < .8 ? float2(.030, .115) : float2(.060, .060);
    float2 g = (uv + float2(hw, 0)) / cs, id = floor(g), q = fract(g), fw = fwidth(g); float lod = sat(max(fw.x, fw.y) * 1.25 - .25);
    float2 fr = sty < .55 ? float2(.10, .20) : float2(.14, .10), aa = max(fw, .001), w2 = smoothstep(fr - aa, fr + aa, q) * smoothstep(fr - aa, fr + aa, 1 - q); float win = w2.x * w2.y;
    float fs = dot(n, float3(1, 0, 2)) * 13, rh = h21(id + float2(a * 517 + fs, b * 311)), fl = h21(float2(id.y, a * 97 + fs)), lit = mix(.22, .62, b);
    lit *= 1 - .72 * F.p3.w; float on = step(1 - lit, mix(rh, fl, sty < .55 && sty > .3 ? .6 : .2)); on = abs(on - step(.985, h21(id + floor(F.t * .35 + rh * 9))));
    float3 warm = mix(float3(1.25, .66, .26), float3(1.1, .88, .62), rh), cool = float3(.45, .74, 1.25), tone = (sty > .3 && sty < .55) || h21(id + 7) > .86 ? cool : warm;
    // a room behind every window
    float3 T = side ? float3(-V.z, -V.y, abs(V.x)) : float3(-V.x, -V.y, abs(V.z)), rd = float3(T.xy / cs, T.z / .085); rd = select(rd, float3(1e-4), abs(rd) < 1e-4); float3 k = (step(0.0, rd) - float3(q, 0)) / rd; float tm = min(k.x, min(k.y, k.z)); float3 hit = float3(q, 0) + rd * tm;
    float room = tm == k.z ? .75 + .5 * step(.5, h21(floor(hit.xy * float2(3, 2)) + id)) : (tm == k.y ? (rd.y > 0 ? 1.7 : .35) : .55); room *= .55 + .45 * exp(-hit.z * 1.2);
    float lum = mix(win * on * room, .15 * lit * lit + .03, lod);
    float3 R = reflect(-V, n); float fz = .05 + .95 * pow(1 - sat(dot(V, n)), 5.0); float3 body = mix(float3(.012, .016, .026), float3(.030, .022, .020), step(.55, sty));
    col = body + envc(R, a * 40) * fz * mix(.4, 1.0, win * (1 - lod)) + tone * lum * mix(1.0, 3.2, pow(h21(id + 3), 3.0) * (1 - lod));
    col += float3(1.0, .48, .16) * exp(-uv.y * 3.4) * .30 * (1 - win * on * .5);                                       // glow rising from the traffic
    if (F.p3.w > .01) {                                                                                               // morning: stone, glass and a low sun
      float3 alb = sty < .3 ? float3(.40, .31, .25) : sty < .55 ? float3(.20, .25, .32) : sty < .8 ? float3(.46, .40, .34) : float3(.30, .30, .33); alb *= mix(.8, 1.15, e);
      float nl = sat(dot(normalize(in.wn), SUN)), up = smoothstep(.15 + .9 * h21(floor(l.xz * 2.3) + a * 50), .5 + 1.0 * b, uv.y); float glint = pow(sat(dot(reflect(normalize(in.w - F.eye.xyz), normalize(in.wn)), SUN)), 90.0);
      float glass = win * (1 - lod * .6); float3 day = mix(alb, float3(.05, .07, .10), glass * .85) * (float3(4.6, 2.9, 1.55) * nl * up * 1.25 + float3(.13, .21, .40) * (.35 + .65 * sat(uv.y * .8)));
      day += glass * (fogCol(reflect(normalize(in.w - F.eye.xyz), normalize(in.wn)), F) * (.18 + fz) + float3(9, 5.6, 2.6) * glint * up); col = mix(col, day + tone * lum * .5, F.p3.w);
    }
    float thin = sat(.02 / max(fwE, .004));
    if (b > .88) col += neon * (1 - smoothstep(.006, .013 + fwE, hw - abs(uv.x))) * 3.2 * thin;                       // edge neon
    if (b > .80 && a > .45) col += neon * (1 - smoothstep(.015, .030 + fwE, abs(topd - .03))) * 2.6 * thin;
    if (e > .80 && a > .42 && in.tier < .5) {                                                                         // giant screens
      float2 s = uv - float2(0, in.ht.x * .55), hs = float2(hw * .72, min(in.ht.x * .22, .55));
      if (all(abs(s) < hs)) { float2 z = s / hs; float ph = F.t * .6 + a * 40; float3 sc = .5 + .5 * cos(TAU * (float3(.02, .22, .55) + vnoise(float3(z * 1.6 + float2(ph, 0), ph * .4)) + .25 * z.y)); sc = mix(sc, neon * .8, .35); sc *= .75 + .25 * sin(s.y * 420) * (1 - sat(fwE * 90)); col = sc * 1.9; }
    }
    col += neon * in.ht.y * (exp(-abs(topd) * 5) * 1.6 + .10) * (1 - .8 * F.p3.w);                                                        // the wave lights what it lifts
  }
  if (in.tier > 1.5) col += float3(1.6, .35, .1) * (1 - smoothstep(.0, .10, in.ht.x - l.y)) * pow(.5 + .5 * sin(F.t * 2.2 + a * 60), 8.0) * 5;
  float rz = F.eye.z - in.w.z, pu = fract(rz / 60 - F.t * .22); col += mix(float3(.15, .55, 1.6), float3(1.5, .5, .1), step(.5, fract((rz / 60 - F.t * .22 - pu) * .5))) * exp(-(1 - pu) * 30) * F.p2.z * .30;   // rings of light race down the tube
  return float4(mix(col, fogCol(normalize(in.w - F.eye.xyz), F), cityFog(in.w, F)), 1);
}
struct GV { float4 pos [[position]]; float3 w, V; float2 q; float2 c [[flat]]; };
vertex GV gnd_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]]) {
  float2 c; float x, s; cellOf(i, F, c, x, s); float2 q = corner(v) - .5; Fr f = bend(x + q.x, 0, s + q.y, F); mirrorFr(f, F, mir); GV o;
  o.pos = cut(s, F) ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); o.w = f.p; o.q = q; o.c = c; float3 V = F.eye.xyz - f.p; o.V = float3(dot(V, f.r), dot(V, f.u), dot(V, f.f)); return o;
}
// one lane of traffic: comet-shaped lights sliding along s
static float3 lane(float x, float s, float off, float dir, float seed, float t, float fx, float per) {
  float u = s * dir - t * (.9 + .5 * h11(seed)), n = floor(u / per), k = fract(u / per) * per, on = step(.42, h11(fmod(n + 7e4, 7000.0) * .37 + seed)), d = abs(x - off), w = .010 + fx;
  float core = exp(-d * d / (w * w)) * .010 / w, body = smoothstep(per * .75, per * .80, k) * (1 - smoothstep(per * .93, per * .97, k)) + .30 * exp(-(per * .95 - k) * 3.2) * step(k, per * .95);
  float3 c = dir < 0 ? float3(.85, 1.05, 1.6) : float3(1.7, .42, .06); return c * body * on * (core * 5.5 + exp(-d * 9) * .05);
}
fragment float4 gnd_fs(GV in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float2 P = in.c + in.q; bool ax = fmod(abs(in.c.x), 5.0) < .5, az = fmod(abs(in.c.y), 7.0) < .5; float2 fw = fwidth(P); float3 V = normalize(in.V), col = float3(.012, .013, .018);
  float wet = vnoise(float3(P * 5, 1)); col += fogCol(float3(0, .1, 1), F) * (.05 + .9 * pow(1 - sat(V.y), 4.0)) * smoothstep(.35, .7, wet);
  if (ax) for (int k = 0; k < 6; k++) col += lane(in.q.x, P.y, (k - 2.5) * .125, k < 3 ? -1.0 : 1.0, fmod(in.c.x + 40, 80.0) * 3.1 + k * 7.7, F.t, fw.x, k % 2 ? 1.0 : 1.25);
  if (az) for (int k = 0; k < 4; k++) col += lane(in.q.y, P.x, (k - 1.5) * .15, k < 2 ? -1.0 : 1.0, fmod(in.c.y, 91.0) * 2.3 + k * 5.1, F.t, fw.y, 1.4);
  if (ax != az) { float a = ax ? in.q.x : in.q.y, b = ax ? P.y : P.x; col += float3(.10, .09, .07) * (1 - smoothstep(.003, .006 + (ax ? fw.x : fw.y), abs(a))); col += float3(.78, .43, .18) * exp(-pow((abs(a) - .47) * 26, 2.0)) * (.25 + 1.6 * exp(-pow((fract(b * 2) - .5) * 7, 2.0))); }
  if (!ax && !az) col += float3(.09, .045, .018);
  if (F.p3.z > .01 && (ax || az)) {                             // wet asphalt: the neon of the facades smeared down towards you
    float2 rp = float2(vnoise(float3(P * float2(40, 9), F.t * 1.5)), vnoise(float3(P * float2(31, 12), 4 - F.t))) - .5; float g = pow(1 - sat(V.y), 2.2), pud = smoothstep(.30, .62, vnoise(float3(P * 1.7, 3))); float3 acc = 0;
    for (int k = -1; k <= 1; k += 2) { float2 nb = in.c + (ax ? float2(k, 0) : float2(0, k)); float side = ax ? k * in.q.x : k * in.q.y; float2 pp = P + rp * .22; float hh = vnoise(float3((ax ? pp.y : pp.x) * 1.6, k * 17.0 + side * 1.5, 5)); acc += mix(float3(1.1, .62, .25), NEON[uint(cellHash(nb, 41.9) * 3.99)], step(.55, hh)) * smoothstep(.25, .9, hh) * smoothstep(-.6, .5, side + rp.x); }
    float2 rr = P * 14, ri = floor(rr), rf = fract(rr) - .5; float rt = fract(F.t * 1.7 + h21(ri) * 9), ring = smoothstep(.05, .0, abs(length(rf) - rt * .45)) * (1 - rt); acc += .35 * ring * (1 - sat(length(fw) * 30));
    col = mix(col, col * 1.25 + acc * (.03 + .50 * g) * mix(.15, 1.0, pud), F.p3.z);
  }
  if (F.p3.w > .01) { float n = vnoise(float3(P * 3, 9)); float3 day = ((ax || az) ? float3(.13, .125, .13) : float3(.34, .30, .27)) * (.8 + .4 * n) * (float3(1.5, 1.0, .6) * .35 + float3(.24, .32, .48)); col = mix(col, day + col * .35, F.p3.w); }
  return float4(mix(col, fogCol(normalize(in.w - F.eye.xyz), F), cityFog(in.w, F)), 1);
}
// flying traffic: ribbons of light in stacked corridors above the avenues
struct CV { float4 pos [[position]]; float2 q; float3 col; };
vertex CV car_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float a = h11(i * .371 + 1), b = h11(i * .713 + 5), c = h11(i * .197 + 9), d = h11(i * .557 + 3); float2 q = corner(v) * 2 - 1; CV o; o.q = q;
  float dir = b > .5 ? 1.0 : -1.0, lvl = floor(c * 4), h = 1.5 + lvl * .75 + .05 * sin(F.t + i), L = 175; float s = d * L + dir * F.t * (2.2 + 1.4 * lvl + .8 * a) - F.p1.x; s = fmod(fmod(s, L) + L, L) - 12;
  float x = (floor(a * 16) - 8) * 5 + dir * (.14 + .08 * lvl), len = .20 + .16 * a; Fr f0 = bend(x, h, s - len, F), f1 = bend(x, h, s + len, F);
  float4 A = F.vp * float4(f0.p, 1), B = F.vp * float4(f1.p, 1); bool bad = A.w < .05 || B.w < .05 || cut(s + 1, F);
  float2 t = (B.xy / B.w - A.xy / A.w) * float2(F.aspect, 1); t = length(t) > 1e-5 ? normalize(t) : float2(0, 1); float4 P = q.y < 0 ? A : B; float w0 = .022 / P.w / length(F.up.xyz), px = max(w0, 1.6 / F.res.y);
  P.xy += (float2(-t.y, t.x) * q.x + t * q.y) * px * P.w * float2(1 / F.aspect, 1); o.pos = bad ? float4(0, 0, -2, 1) : P;
  o.col = (dir > 0 ? float3(1.9, .55, .10) : float3(.6, .95, 1.8)) * (.5 + .5 * dir * q.y) * 3.6 * w0 / px * (1 - cityFog(q.y < 0 ? f0.p : f1.p, F)) * smoothstep(.3, 1.5, P.w); return o;
}
fragment float4 car_fs(CV in [[stage_in]]) { return float4(in.col * exp(-in.q.x * in.q.x * 4), 0); }
fragment float4 csky_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y), c = fogCol(d, F);
  if (d.y > .02) { float2 p = d.xz / (d.y + .12); float n = fbm(float3(p * 1.3 + float2(F.t * .02, 0), F.t * .01), 5); c += mix(float3(.30, .13, .06), float3(.05, .06, .14), sat(d.y * 1.6)) * smoothstep(.42, .8, n) * .6; float3 g = d * 150, f = fract(g) - .5; if (h31(floor(g)) > .988) c += exp(-dot(f, f) * 50) * smoothstep(.2, .6, d.y) * .5 * (1 - smoothstep(.4, .6, n)); }
  return float4(c, 1);
}

// ------------------------------------------------------------------ hero towers: twisted, swollen and faceted, one per superblock
struct HV { float4 pos [[position]]; float3 w, V, n, wn; float3 uvh; float4 h; };
#define HS_ 28
#define HL_ 18
vertex HV hero_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant float& mir [[buffer(1)]]) {
  float base = floor(F.p1.x / 7) - 2; float2 b = float2(float(i % 17) - 8, float(i / 17) + base), c = b * float2(5, 7) + float2(2.5, 3.5); float s = c.y - F.p1.x; HV o; float2 k = b + mir * 31;
  float a = cellHash(k, 3.3), d = cellHash(k, 8.8), e = cellHash(k, 15.1), g = cellHash(k, 27.4); float H = 3.6 + 4.2 * a * a; H = mix(H, min(H, 6.6), F.p2.z); H *= 1 - smoothstep(F.p1.w - 34.0, F.p1.w - 14.0, s + 14);
  float wave = F.p1.y * pow(.5 + .5 * sin(c.y * .42 + F.t * 2.4 + sin(c.x * .3) * 1.2), 6.0); H *= 1 + .5 * wave;
  uint q = v / 6; float2 cr = corner(v % 6); float ti = float(q % HS_) + cr.x, lv = float(q / HS_) + cr.y, y = min(lv / float(HL_ - 1), 1.0); bool cap = lv > HL_ - 1; float3 P[3];
  for (int j = 0; j < 3; j++) {                                // surface point plus two neighbours for the normal
    float th = (ti + (j == 1 ? .5 : 0)) / HS_ * TAU, yy = y + (j == 2 ? .02 : 0), R = .80, tw = 0, ex = 2;
    if (d < .28) { ex = 6; tw = yy * 2.2 * (g > .5 ? 1 : -1); R *= 1 - .30 * yy; }                     // twisted square
    else if (d < .52) { R *= .70 + .42 * sin(yy * 2.5 + .45) - .62 * pow(yy, 5.0); }                   // gherkin
    else if (d < .76) { ex = 5; float st = floor(yy * 4.0 + .001); R *= 1 - .20 * st * (yy < 1.0 ? 1 : .9); tw = st * .39; }   // stacked, each block turned
    else { ex = 1.25; R *= 1 - .75 * yy * yy; tw = yy * .8; }                                          // crystal
    float2 u = float2(cos(th), sin(th)); u /= pow(pow(abs(u.x), ex) + pow(abs(u.y), ex), 1 / ex); u = rot(tw) * u * R * (cap && j == 0 ? 0.0 : 1.0); P[j] = float3(u.x, yy * H, u.y);
  }
  float3 n = cap ? float3(0, 1, 0) : normalize(cross(P[2] - P[0], P[1] - P[0])); Fr f = bend(c.x + P[0].x, P[0].y, s + P[0].z, F); mirrorFr(f, F, mir);
  o.pos = (H < .05 || cellHash(b + 11, 77.7) <= .52 || cut(s, F)) ? float4(0, 0, -2, 1) : F.vp * float4(f.p, 1); o.w = f.p; float3 V = F.eye.xyz - f.p; o.V = float3(dot(V, f.r), dot(V, f.u), dot(V, f.f)); o.n = n; o.wn = f.r * n.x + f.u * n.y + f.f * n.z; o.uvh = float3(ti / HS_, y, H); o.h = float4(a, d, e, g); return o;
}
fragment float4 hero_fs(HV in [[stage_in]], constant Frame& F [[buffer(0)]]) {
  float3 n = normalize(in.n), V = normalize(in.V), wn = normalize(in.wn), I = normalize(in.w - F.eye.xyz); float y = in.uvh.y * in.uvh.z, e = in.h.z; float3 neon = NEON[uint(e * 3.99)], n2 = NEON[uint(fract(e * 7) * 3.99)];
  float2 g = float2(in.uvh.x * 112, y / .075), id = floor(g), q = fract(g), fw = fwidth(g); float lod = sat(max(fw.x, fw.y) * 1.2 - .25); float2 aa = max(fw, .001), w2 = smoothstep(.07 - aa, .07 + aa, q) * smoothstep(.07 - aa, .07 + aa, 1 - q); float win = mix(w2.x * w2.y, .8, lod);
  float rh = h21(id + in.h.x * 99), on = step(.72, rh); float fz = .06 + .94 * pow(1 - sat(dot(V, n)), 5.0); float3 col = float3(.010, .016, .028) + envc(reflect(-V, n), in.h.x * 30) * fz * 1.3 + mix(float3(.45, .74, 1.25), float3(1.2, .74, .36), h21(id + 5)) * mix(on * win, .10, lod) * mix(.8, 2.4, pow(rh, 6.0));
  float led; if (in.h.w < .34) led = pow(.5 + .5 * sin(y * 5 - F.t * 2.2), 10.0); else if (in.h.w < .67) led = pow(.5 + .5 * sin(in.uvh.x * TAU * 3 + y * 3.2 - F.t * 1.3), 14.0); else led = smoothstep(.62, .75, vnoise(float3(cos(in.uvh.x * TAU) * 2, y * 1.6 - F.t * .5, sin(in.uvh.x * TAU) * 2)));     // the whole tower is a screen
  col += mix(neon, n2, sat(in.uvh.y)) * led * win * 1.7 * (1 - .85 * F.p3.w); col += neon * smoothstep(.985, 1.0, in.uvh.y) * 3.2; col += float3(1.0, .48, .16) * exp(-y * 3.4) * .30;
  if (F.p3.w > .01) { float nl = sat(dot(wn, SUN)); float3 r = reflect(I, wn), day = float3(.10, .13, .17) * (float3(1.9, 1.25, .74) * nl + .5) + fogCol(r, F) * (.30 + fz) * win + float3(12, 7.4, 3.4) * pow(sat(dot(r, SUN)), 160.0); col = mix(col, day, F.p3.w); }
  return float4(mix(col, fogCol(I, F), cityFog(in.w, F)), 1);
}
// ------------------------------------------------------------------ rain and searchlights (additive)
vertex CV rain_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float3 h = h13(i * .317 + 2); float2 q = corner(v) * 2 - 1; CV o; o.q = q; float3 B = float3(7, 5, 7), p = h * B; p.y -= F.t * (6.5 + 2 * h.x); p.z += F.p1.x; p.x += F.t * .5; p -= F.eye.xyz + float3(0, 0, -3); p -= B * floor(p / B + .5); p += F.eye.xyz + float3(0, 0, -3);
  float4 A = F.vp * float4(p, 1), C = F.vp * float4(p + float3(-.02, .16, .05), 1); bool bad = A.w < .25 || C.w < .25; float2 t = normalize((C.xy / C.w - A.xy / A.w) * float2(F.aspect, 1) + 1e-6); float4 P = q.y < 0 ? A : C; P.xy += float2(-t.y, t.x) * q.x * max(.0016, 1.1 / F.res.y * P.w) * float2(1 / F.aspect, 1);
  o.pos = bad ? float4(0, 0, -2, 1) : P; o.col = float3(.5, .62, .85) * .20 * F.p3.z * smoothstep(5.0, 1.0, A.w) * smoothstep(.25, .8, A.w); return o;
}
vertex CV beam_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]]) {
  float2 q = corner(v) * 2 - 1; CV o; o.q = q; float a = h11(i * .77 + 4), b = h11(i * .33 + 8); float base = floor(F.p1.x / 35), j = float(i % 6) + base; float s = j * 35 + 17 + a * 10 - F.p1.x, x = (h11(fmod(j, 200.0) * .7 + i) - .5) * 60; Fr f = bend(x, 2.0, s, F); float L = 30;
  float ph = F.t * (.25 + .2 * b) + i; float3 d = normalize(f.u + f.r * sin(ph) * .55 + f.f * cos(ph * .8) * .45), side = normalize(cross(d, f.p + d * L * .5 - F.eye.xyz)); float y = q.y * .5 + .5; float3 p = f.p + d * y * L + side * q.x * (.05 + 1.5 * y);
  o.pos = (cut(s, F) || F.p3.w > .9) ? float4(0, 0, -2, 1) : F.vp * float4(p, 1); o.col = float3(.30, .42, .70) * .16 * (1 - y) * (1 - y) * (1 - F.p3.w) * (1 - F.p2.z) * exp(-max(s, 0.0) * .02); return o;
}
