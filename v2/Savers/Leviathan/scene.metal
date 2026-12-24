struct Rib { float4 pos, right, up; };
struct Body { float kind, form, dissolve, scale, flap, speed, half_, idx; float4 c0, c1, c2; };
struct Rec { packed_short3 p; packed_char2 n; };
struct Part { float4 pos; float4 vel; };          // pos.w: wake life (0..1), vel.w: how attached
#define NREC 262144u

static float3 octN(float2 e) { float3 n = float3(e, 1 - abs(e.x) - abs(e.y)); if (n.z < 0) n.xy = (1 - abs(n.yx)) * select(float2(-1), float2(1), n.xy >= 0); return normalize(n); }

// body-space point + swim animation -> world, following the ribs along the path
static float3 place(Rec r, uint i, constant Body& B, constant Rib* R, float flapT, thread float3& nrm, thread float& along) {
  float3 p = float3(r.p[0], r.p[1], r.p[2]) / 32767.0, n = octN(float2(r.n[0], r.n[1]) / 127.0);
  float3 j = h13(float(i) * .173 + 3.1) - .5; float ex = h11(float(i) * .719);
  float aura = ex > .86 ? pow((ex - .86) / .14, 5.0) * .10 : ex * .004;
  p += j * .006 + n * aura;
  float S = B.scale / B.half_, ax = abs(p.x) * S, z = p.z * S, tail = sat(.5 - .5 * z), sx = sign(p.x);
  float dy = 0, slope = 0;
  if (B.kind < .5) {                       // whale: vertical tail beat, slow flipper sweep
    dy = .20 * tail * tail * tail * 1.6 * sin(tail * 3.2 - flapT * 2.3);
    float f = max(ax - .17, 0.0); slope = .55 * sin(flapT * 1.1) + .25; dy += f * slope;
  } else if (B.kind < 1.5) {               // phoenix: deep wingbeats with the tips trailing, streaming tail
    float w = max(ax - .10, 0.0), ph = flapT * 3.3 - w * 2.4; slope = .85 * sin(ph) + .14; dy = w * slope * (1 + .4 * w);
    float tl = max(-z - .1, 0.0); dy += .16 * tl * sin(tl * 5 - flapT * 3.3); p.x += .10 * tl * sin(tl * 4.2 - flapT * 1.9) / S;
    dy -= .05 * sin(flapT * 3.3) * (1 - tl);
  } else if (B.kind < 2.5) {               // manta: a travelling wave out along the wings
    float w = max(ax - .12, 0.0), ph = flapT * 1.9 - w * 2.6; slope = .72 * sin(ph); dy = w * slope * (.6 + .7 * w);
    float tl = max(-z - .15, 0.0); p.x += .16 * tl * sin(tl * 4 - flapT * 1.6) / S; dy += .1 * tl * sin(tl * 3 - flapT * 1.9);
  } else {                                 // dragon: the path does the work; whiskers and legs ripple
    dy = .010 * sin(z * 14 + flapT * 5) * smoothstep(.02, .1, ax);
  }
  float2 nn = normalize(float2(n.x - n.y * slope * sx * step(.12, ax), n.y + n.x * slope * sx * step(.12, ax)) + 1e-5) * length(n.xy); n = float3(nn, n.z);
  along = sat(.5 - .5 * p.z * S);
  float f = along * 63.0; uint a = min(uint(f), 62u); float k = f - a;
  float3 c = mix(R[a].pos.xyz, R[a + 1].pos.xyz, k), rt = mix(R[a].right.xyz, R[a + 1].right.xyz, k), up = mix(R[a].up.xyz, R[a + 1].up.xyz, k), fw = normalize(cross(rt, up));
  float over = (.5 - .5 * p.z * S) - along;               // whiskers / tail tips past the ends of the ribs
  nrm = normalize(rt * n.x + up * n.y + fw * n.z);
  return c + rt * (p.x * B.scale) + up * (p.y * B.scale + dy * B.half_) - fw * over * 2 * B.half_;
}

kernel void lev_sim(constant Frame& F [[buffer(0)]], constant Body& B [[buffer(1)]], constant Rib* R1 [[buffer(2)]], constant Rib* R0 [[buffer(3)]],
                    const device Rec* cloud [[buffer(4)]], device Part* P [[buffer(5)]], constant uint& N [[buffer(6)]], uint i [[thread_position_in_grid]]) {
  if (i >= N) return;
  Rec r = cloud[i % NREC]; float3 n, n0; float al, al0;
  float3 T1 = place(r, i, B, R1, B.flap, n, al), T0 = place(r, i, B, R0, B.flap - F.dt, n0, al0);
  Part p = P[i]; float dt = F.dt, h = h11(float(i) * .377 + 1.3);
  float3 rnd = h13(float(i) * .211 + 9.7) - .5;
  if (F.frame < 1.5) { float a = h * TAU, q = 3 + 9 * h11(float(i) * .91); p.pos = float4(cos(a) * q, 1 + 5 * abs(rnd.y), sin(a) * q, 0); p.vel = float4(0); }
  // gathers from the head back; dissolves from the tail forward
  float gd = al * .42 + h * .22, a = smoothstep(gd, gd + .34, B.form) * (1 - smoothstep((1 - al) * .4 + h * .2, (1 - al) * .4 + h * .2 + .3, B.dissolve));
  float3 medium = float3(0, 0, -B.speed);                 // still water, seen from the swimming frame
  bool wake = (i % 6u) == 0u;
  if (wake && a > .5) {                                    // the shed trail: born on the skin, left behind in the current
    p.pos.w -= dt / mix(1.4, 5.5, h);
    if (p.pos.w <= 0) {
      p.pos = float4(T1, p.pos.w < -.5 ? h : 1); float3 v = (T1 - T0) / dt; p.vel = float4(v * .25 + medium * .6 + rnd * .5, 0);
      if (abs(T1.y) < .45) p.vel.xyz += float3(rnd.x * 2.6, 2.2 + 5.5 * h * h * sat(length(v) * .25), rnd.z * 2.6) * sat(abs(v.y) * .5);   // splash
    } else {
      float3 want = medium + curl(p.pos.xyz * .55 + float3(0, 0, F.t * 1.4)) * .75;
      p.vel.xyz += (want - p.vel.xyz) * (1 - exp(-dt * 1.3)); if (p.pos.y > .05) p.vel.y -= 1.1 * dt;
      p.pos.xyz += p.vel.xyz * dt;
    }
  } else {
    if (wake) p.pos.w = h;
    p.pos.xyz += (T1 - T0) * a;
    float3 d = T1 - p.pos.xyz; float3 acc = d * (52.0 * a);
    float free_ = 1 - a;
    float3 q = p.pos.xyz - float3(0, 3.2, 0); float R = length(q.xz) + .3;
    float3 swirl = float3(q.z, 0, -q.x) / R * 3.4 - q * .20 * smoothstep(3.0, 9.0, length(q)) * 2.5;      // a slow maelstrom holds the dust together
    float3 want = swirl + curl(q * .42 + float3(F.t * .35, 0, 0)) * 2.6 + float3(0, .9 * sin(q.x * .6 + F.t), 0);
    acc += (want - p.vel.xyz) * (2.1 * free_);
    if (p.pos.y < .1) acc.y += 9 * free_;
    p.vel.xyz += acc * dt; p.vel.xyz *= exp(-dt * 11.0 * a); p.pos.xyz += p.vel.xyz * dt;
  }
  p.vel.w = a; P[i] = p;
}

// ------------------------------------------------------------------ drawing
struct Pt { float4 pos [[position]]; float size [[point_size]]; float3 col; float soft; };
static void sprite(thread Pt& o, constant Frame& F, float3 w, float3 col, float size) {
  o.pos = F.vp * float4(w, 1); float d = max(o.pos.w, .01), px = F.res.y * .5 / length(F.up.xyz) / d;
  float coc = min(abs(d - F.p0.x) / F.p0.x * .013 * smoothstep(.12, .5, abs(d - F.p0.x) / F.p0.x), .02) * px * F.p0.x * .35;   // thin-lens blur
  float s = size * px, full = clamp(s, 1.5, 9.0) + min(coc, 26.0) * F.res.y / 1600;
  o.size = full; o.col = col * (s * s) / (full * full) * F.p0.w * smoothstep(.35, 1.6, d); o.soft = full > 5 ? .35 : 1;
  if (o.pos.w < .2 || max3(o.col.r, o.col.g, o.col.b) < 2e-4) o.pos = float4(0, 0, -2, 1);
}
fragment float4 pt_fs(Pt in [[stage_in]], float2 c [[point_coord]]) {
  float r = length(c - .5) * 2; return float4(in.col * (1 - smoothstep(1 - in.soft, 1.0, r)), 1);
}
static float seaH(float2 p, float t) {
  return .16 * sin(p.x * .55 + p.y * .32 + t * .9) + .12 * sin(p.y * .83 - p.x * .28 + t * 1.2) + .07 * sin(p.x * 1.7 + p.y * 1.1 - t * 1.7) + .045 * sin(p.y * 2.9 - p.x * 1.9 + t * 2.3);
}
vertex Pt lev_vs(uint i [[vertex_id]], constant Frame& F [[buffer(0)]], constant Body& B [[buffer(1)]], constant Rib* R [[buffer(2)]],
                 const device Rec* cloud [[buffer(4)]], const device Part* P [[buffer(5)]], constant float& mir [[buffer(7)]]) {
  Part p = P[i]; float3 n; float al; place(cloud[i % NREC], i, B, R, B.flap, n, al);
  float a = p.vel.w, h = h11(float(i) * .531 + 2.2); float3 w = p.pos.xyz, V = normalize(F.eye.xyz - w);
  float nv = dot(n, V), rim = pow(1 - abs(nv), 2.6), key = sat(dot(n, normalize(float3(-.35, .85, -.3)))), face = nv > 0 ? 1.0 : .10;
  float pulse = pow(.5 + .5 * sin(al * 15 - F.t * 3.6), 14.0), pulse2 = pow(.5 + .5 * sin(al * 4 - F.t * 1.3 + 1), 8.0);
  float3 lit = (B.c0.rgb * (.10 + .75 * key) + B.c1.rgb * (rim * .95 + .02)) * face + B.c2.rgb * (pulse * .85 + pulse2 * .16) * (.35 + rim) * face;
  float tw = pow(.5 + .5 * sin(F.t * (2 + 5 * h) + h * 90), 24.0) * step(.93, h);
  lit += (B.c1.rgb + .5) * tw * 9 * (.3 + face);
  float sp = length(p.vel.xyz);
  float3 dust = mix(B.c0.rgb, B.c2.rgb, smoothstep(.2, .9, h)) * (.16 + .05 * sp) + tw * 3;
  float3 col = mix(dust, lit, a); float size = .0125 * mix(.7, 1.3, h11(float(i) * .17));
  if ((i % 6u) == 0u && a > .5) { float L = p.pos.w; col = mix(B.c0.rgb, B.c2.rgb, sat(1.4 * L - .3) * .8) * L * L * 1.1 + tw * 4 * L; size *= .85; }
  if (B.kind > 1.0 && B.kind < 1.5) col *= .8;
  if (w.y < seaH(w.xz + float2(0, B.flap * 0), F.t) && mir > 0) col *= float3(.30, .42, .55);   // submerged: dimmed and cooled
  if (mir < 0) { float wv = seaH(w.xz * 2.3, F.t * 1.3); float y = w.y; w.y = -y + wv * .7 * sat(y); w.x += wv * .5 * sat(y * .6); col *= y > 0 ? 3 * .16 * exp(-y * .16) : 0; }
  Pt o; sprite(o, F, w, col * (mir > 0 ? .62 : 1.1), size); return o;
}
vertex Pt sea_vs(uint i [[vertex_id]], constant Frame& F [[buffer(0)]], constant Body& B [[buffer(1)]], constant Rib* R [[buffer(2)]]) {
  bool far = (i & 1u); float T = far ? 150.0 : 34.0; float2 h = h22(float2(i & 1023u, i >> 10) + .5);
  float drift = fmod(F.t * B.speed, 5100.0);              // 5100 = 150 * 34: both tiles wrap seamlessly
  float2 q = h * T; q.y -= drift; q -= F.eye.xz; q -= floor(q / T + .5) * T; float2 rel = q; q += F.eye.xz;
  float2 wp = q + float2(0, fmod(F.t * B.speed, 5100.0));
  float e = .12, y = seaH(wp, F.t); float2 gr = float2(seaH(wp + float2(e, 0), F.t) - y, seaH(wp + float2(0, e), F.t) - y) / e;
  float3 glow = 0; float push = 0;
  for (int k = 0; k < 8; k++) {
    float3 b = R[k * 8 + 3].pos.xyz; float2 d2 = q - b.xz; float r2 = dot(d2, d2), near = exp(-b.y * b.y * .5), r = sqrt(r2);
    glow += mix(B.c0.rgb, B.c1.rgb, .35) / (1.0 + .9 * (r2 + b.y * b.y));
    push += near * (.16 * exp(-r2 * .8) + .10 * sin(r * 4.2 - F.t * 6) * exp(-r * .55));
  }
  float vis = smoothstep(0.0, 1.0, B.form) * (1 - .6 * B.dissolve); glow *= vis; y += push * vis;
  float3 w = float3(q.x, y, q.y), V = normalize(F.eye.xyz - w), n = normalize(float3(-gr.x, 1, -gr.y));
  float fres = pow(1 - sat(dot(n, V)), 3.0), crest = smoothstep(.10, .34, y);
  float dist = length(rel), fade = smoothstep(T * .5, T * .30, dist) * (far ? smoothstep(8.0, 17.0, dist) : 1);
  float tw = pow(.5 + .5 * sin(F.t * (1.5 + 4 * h.x) + h.y * 80), 30.0) * step(.9, h.y);
  float3 col = float3(.012, .045, .13) * (.5 + 2.6 * fres) + float3(.05, .16, .34) * crest * .9 + glow * (.32 + 1.5 * fres + crest) + (float3(.3, .5, .9) + glow * 3) * tw * 1.3;
  Pt o; sprite(o, F, w, col * fade * 2.6, far ? .06 : .021); return o;
}
fragment float4 sky_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant Body& B [[buffer(1)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 d = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y);
  float y = d.y; float3 c = mix(float3(.0015, .004, .012), float3(.012, .030, .075), exp(-abs(y) * 7.0));
  if (y > 0) {
    float neb = fbm(d * 3.1 + 4, 5); neb = smoothstep(.42, .85, neb) * smoothstep(.0, .25, y); c += mix(float3(.02, .035, .11), B.c0.rgb * .07, .4) * neb;
    float3 g = d * 170, id = floor(g), f = fract(g) - .5; float h = h31(id); if (h > .985) { float3 o = (h33(id) - .5) * .6; c += exp(-dot(f - o, f - o) * 60) * (h - .985) * 60 * smoothstep(.02, .2, y) * mix(float3(.6, .8, 1.3), float3(1.3, .9, .6), h33(id + 3).x); }
  }
  return float4(c, 1);
}
