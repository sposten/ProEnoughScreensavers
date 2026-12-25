// ------------------------------------------------------------------ world: physically based renderer for the round-five savers.
// Skinned models baked in Blender, GGX light with a live sky reflection, three shadow cascades plus one shadowed spot, a ray-marched
// medium (dust, water, fog), lit soft particles, motion blur from real velocities and lens blur. Alpha of the main target is distance.
struct WV { packed_float3 p; uint n; uchar4 c, m, bi, bw; };             // m: material, roughness (128 neutral), occlusion, extra
struct WI { float4x4 m, q; float4 a; int4 k; };                          // q: last frame. k: bone base now, bone base before
struct Lamp { float4 p, c, d; };                                         // p.w radius, c.w size, d: direction + cosine of the cone (-2: all round)
struct WU { float4x4 sm[4]; float4x4 pvp; float4 sun, sunCol, skyT, skyH, gnd, fog, fogCol, misc, dof, mb, med, w0, w1, w2, w3; Lamp L[32]; };
// fog: density, height falloff, base, shaft strength. fogCol.w: march length. misc: lamps, spot shadow on, ambient occlusion radius, 1 while drawing the env
// dof: focus, strength. mb: shutter, near fade distance, wetness, dust on surfaces. med: medium on, steps, softness of its sun, 0
struct WO { float4 pos [[position]]; float3 w, n, o, no, ax, ay; float4 c, a, m; float3 now, old; uint mat [[flat]]; };
typedef depth2d_array<float> ShTex;
constexpr sampler s_cmp(filter::linear, address::clamp_to_edge, compare_func::less_equal);
constexpr sampler s_det(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
constexpr sampler s_env(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);
struct Surf { float3 alb, n, em; float rough, metal, ao, sss, sheen, coat, alpha; };
struct Tx { ShTex sh; texture2d<float> env; texture2d_array<float> det; texture3d<float> vol; };

// a.x 30 to 35: a small fish, its tail beating; 35 to 40: a jellyfish, pulsing. Model space, nose at -z
static float3 swim(float3 p, float4 a, constant Frame& F) { if (a.x < 30 || a.x >= 40) return p; float ph = fract(a.x * 7.31) * 6.283; if (a.x < 35) { float s = sat(p.z / .52 + .5); p.x += .085 * (s * s + .06) * sin(F.t * (11 + 5 * fract(a.x * 3.7)) + ph - s * 3.2); return p; } float k = sin(F.t * 1.9 + ph), rim = smoothstep(.40, -.05, p.y); p.xz *= 1 - .24 * rim * k * (p.y > -.12 ? 1. : 1. + .25 * p.y); p.y += .06 * k * (1 - rim); if (p.y < -.1) { float d = -p.y - .1; p.x += sin(p.y * 1.9 + F.t * 1.6 + ph) * .10 * d; p.z += cos(p.y * 1.5 + F.t * 1.3 + ph * 2) * .10 * d; } return p; }
// plants (a.x 9 to 10) sink out of the way when they stand between the lens and what it looks at. dof.z: how wide a gap, 0 for none
static float4x4 duck(float4x4 M, float4 a, constant Frame& F, constant WU& S) { if (S.dof.z <= 0 || a.x < 9 || a.x >= 10) return M; float2 o = M[3].xz - F.eye.xz, d = normalize(F.fwd.xz + 1e-5); float t = clamp(dot(o, d), 0., S.dof.x * .85), r = length(o - d * t), k = max(.03, smoothstep(S.dof.z * (.5 + .5 * t / max(S.dof.x, .1)), S.dof.z * (1.4 + .5 * t / max(S.dof.x, .1)), r)); M[0] *= k; M[1] *= k; M[2] *= k; return M; }
static void wdeform(thread float3& w, thread float3& n, WV v, float4 a, constant Frame& F, constant WU& S);
static void wsurf(thread Surf& s, WO in, float3 v, float D, constant Frame& F, constant WU& S, Tx T);
static float3 skyc(float3 d, constant Frame& F, constant WU& S);
static float4 medium(float3 p, constant Frame& F, constant WU& S, texture3d<float> vol);        // rgb tint, a density per metre

static float ign(float2 p, float t) { return fract(52.9829189 * fract(dot(p + 5.588 * fract(t * 7.31) * 64, float2(.06711056, .00583715)))); }
static float3 octN(uint u) { float2 e = float2(float(u & 65535), float(u >> 16)) / 32767.5 - 1; float3 v = float3(e, 1 - abs(e.x) - abs(e.y)); if (v.z < 0) v.xy = (1 - abs(v.yx)) * select(float2(-1), float2(1), v.xy >= 0); return normalize(v); }
static float3 envDir(float2 uv) { float a = (uv.x - .5) * TAU, b = uv.y * PI; return float3(cos(a) * sin(b), cos(b), sin(a) * sin(b)); }
static float3 envAt(float3 d, float r, Tx T) { return T.env.sample(s_env, float2(atan2(d.z, d.x) / TAU + .5, acos(clamp(d.y, -1.0, 1.0)) / PI), level(r * 6)).rgb; }
static float noise3(texture3d<float> v, float3 p) { return v.sample(s_rep, p / 32).r; }          // like vnoise, from a texture; repeats every 32
static float fbm3(texture3d<float> v, float3 p, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a * v.sample(s_rep, p / 32, level(0)).r; p = p.yzx * 2.03 + 5.3; a *= .5; } return s; }

// ---- shadows
static int casc(float3 w, constant WU& S, thread float3& q, float lim) { for (int i = 0; i < 3; i++) { q = (S.sm[i] * float4(w, 1)).xyz; if (max(abs(q.x), abs(q.y)) < lim && q.z > 0 && q.z < 1) return i; } return -1; }
static float shade1(float3 w, constant WU& S, ShTex sh) { float3 q; int i = casc(w, S, q, .98); return i < 0 ? 1 : sh.sample_compare(s_cmp, float2(q.x, -q.y) * .5 + .5, i, q.z); }
static float shadow(float3 w, float3 n, float2 px, constant WU& S, ShTex sh) {
  float nl = dot(n, S.sun.xyz); if (nl < -.02) return 0; float3 q; int i = casc(w, S, q, .96); if (i < 0) return 1;
  float tx = 2 / (length(float3(S.sm[i][0].x, S.sm[i][1].x, S.sm[i][2].x)) * sh.get_width()); q = (S.sm[i] * float4(w + n * tx * (1.3 + 2.2 * (1 - sat(nl))), 1)).xyz;
  float2 u = float2(q.x, -q.y) * .5 + .5; float s = 0, r = (i == 0 ? 2.6 : i == 1 ? 1.7 : 1.3) / sh.get_width(), a = ign(px, 0) * TAU; float2x2 R = rot(a);
  for (int k = 0; k < 10; k++) s += sh.sample_compare(s_cmp, u + R * (float2(cos(k * 2.4), sin(k * 2.4)) * sqrt((k + .5) / 10)) * r, i, q.z); return s / 10;
}
static float spotShadow(float3 w, float3 n, float2 px, constant WU& S, ShTex sh) {
  float4 c = S.sm[3] * float4(w + n * .03, 1); if (c.w <= 0) return 1; float3 q = c.xyz / c.w; if (max(abs(q.x), abs(q.y)) > .99) return 1; float2 u = float2(q.x, -q.y) * .5 + .5; float s = 0, a = ign(px, 0) * TAU; float2x2 R = rot(a);
  for (int k = 0; k < 8; k++) s += sh.sample_compare(s_cmp, u + R * (float2(cos(k * 2.4), sin(k * 2.4)) * sqrt((k + .5) / 8)) * 2.2 / sh.get_width(), 3, q.z); return s / 8;
}
// ---- light
static float3 amb(float3 n, constant WU& S) { return mix(mix(S.skyH.rgb, S.gnd.rgb, sat(-n.y)), S.skyT.rgb, sat(n.y)); }
static float ggx(float nh, float nl, float nv, float a) { float a2 = a * a, d = nh * nh * (a2 - 1) + 1, k = a * .5 + .001; return a2 / (d * d) * .25 / ((nl * (1 - k) + k) * (nv * (1 - k) + k)); }
static float3 lampsum(Surf s, float3 w, float3 v, float3 f0, float a, float nv, float2 px, constant WU& S, Tx T) {
  float3 c = 0; for (int i = 0; i < int(S.misc.x); i++) { Lamp L = S.L[i]; float3 l = L.p.xyz - w; float d2 = dot(l, l), r = L.p.w; if (d2 > r * r) continue; float d = sqrt(d2); l /= d;
    float at = pow(1 - d2 / (r * r), 2.0) / (1 + d2 / (L.c.w * L.c.w + .01)); if (L.d.w > -1.5) at *= smoothstep(L.d.w, mix(L.d.w, 1.0, .35), dot(-l, L.d.xyz)); if (at < 1e-4) continue;
    if (i == 0 && S.misc.y > .5) at *= spotShadow(w, s.n, px, S, T.sh);
    float nl = dot(s.n, l), wr = sat((nl + s.sss * .5) / (1 + s.sss * .5)); nl = sat(nl); float3 h = normalize(l + v); float aa = sat(a + L.c.w * .15 / d); c += L.c.rgb * at * (s.alb * (1 - s.metal) * wr + (f0 + (1 - f0) * pow(1 - sat(dot(h, v)), 5.0)) * min(ggx(sat(dot(s.n, h)), nl, nv, aa), 60.0) * nl * s.ao); } return c;
}
static float3 light(Surf s, float3 w, float3 v, float2 px, constant Frame& F, constant WU& S, Tx T) {
  float nv = max(dot(s.n, v), .04), nl = dot(s.n, S.sun.xyz); float3 dnx = dfdx(s.n), dny = dfdy(s.n); float r2 = s.rough * s.rough; r2 = sqrt(min(1.0, r2 * r2 + min(.18, .5 * (dot(dnx, dnx) + dot(dny, dny))))); float a = max(r2, .02), rr = sqrt(a);
  float3 f0 = mix(float3(.04), s.alb, s.metal), dif = s.alb * (1 - s.metal), c = s.em; float sh = S.sunCol.r + S.sunCol.g + S.sunCol.b > .001 && nl > -.3 * s.sss - .02 ? shadow(w, s.sss > .3 && nl < 0 ? S.sun.xyz : s.n, px, S, T.sh) : 0;
  float wr = sat((nl + s.sss * .45) / (1 + s.sss * .45)); nl = sat(nl); float3 h = normalize(S.sun.xyz + v); float vh = sat(dot(v, h)); float3 fr = f0 + (1 - f0) * pow(1 - vh, 5.0);
  float3 dl = mix(float3(nl), float3(wr, mix(nl, wr, .55), mix(nl, wr, .4)), s.sss); c += S.sunCol.rgb * sh * (dif * dl + fr * min(ggx(sat(dot(s.n, h)), nl, nv, a), 90.0) * nl);
  float bk = sat(dot(-v, S.sun.xyz) * .5 + .5); c += dif * s.sheen * pow(1 - nv, 3.0) * (S.sunCol.rgb * sh * bk + amb(s.n, S)) * 1.6;
  c += dif * amb(s.n, S) * s.ao; float3 R = reflect(-v, s.n); float4 k = rr * float4(-1, -.0275, -.572, .022) + float4(1, .0425, 1.04, -.04); float x = min(k.x * k.x, exp2(-9.28 * nv)) * k.x + k.y; float2 ab = float2(-1.04, 1.04) * x + k.zw;
  float so = sat(pow(nv + s.ao, exp2(-16 * a - 1)) - 1 + s.ao); float3 env = envAt(R, rr, T); c += env * (f0 * ab.x + ab.y) * so;
  if (s.coat > 0) { float f = (.04 + .96 * pow(1 - nv, 5.0)) * s.coat; c = c * (1 - f) + envAt(R, .06, T) * f * so + S.sunCol.rgb * sh * s.coat * .04 * min(ggx(sat(dot(s.n, h)), nl, nv, .012), 900.0) * nl; }
  return c + lampsum(s, w, v, f0, a, nv, px, S, T);
}
// ---- detail textures: tiling height, slope and variation, made on the GPU at start (dt_make)
// layers: 0 grain 1 scratches 2 cracked rock 3 clods 4 sand 5 weave 6 leather 7 scales 8 moss 9 blotches 10 bark 11 hull plates 12 brushed 13 gravel 14 flesh ridges 15 planks
struct Det { float3 g; float h, v; };
static Det tri(texture2d_array<float> T, float3 p, float3 n, int l, float s) {
  float3 b = pow(abs(n), 4.0); b /= b.x + b.y + b.z; Det d; d.g = 0; d.h = 0; d.v = 0; p *= s;
  if (b.x > .02) { float4 t = T.sample(s_det, p.zy, l); d.g += b.x * float3(0, t.y, t.x); d.h += b.x * t.z; d.v += b.x * t.w; }
  if (b.y > .02) { float4 t = T.sample(s_det, p.xz, l); d.g += b.y * float3(t.x, 0, t.y); d.h += b.y * t.z; d.v += b.y * t.w; }
  if (b.z > .02) { float4 t = T.sample(s_det, p.xy, l); d.g += b.z * float3(t.x, t.y, 0); d.h += b.z * t.z; d.v += b.z * t.w; } return d;
}
static Det flat2(texture2d_array<float> T, float2 p, int l, float s) { float4 t = T.sample(s_det, p * s, l); Det d; d.g = float3(t.x, 0, t.y); d.h = t.z; d.v = t.w; return d; }
static float3 bend(float3 n, float3 g, float k) { return normalize(n - (g - n * dot(g, n)) * k); }                   // g: slope of a height field in the space of n
static float3 toW(WO in, float3 g) { return in.ax * g.x + in.ay * g.y + cross(in.ax, in.ay) * g.z; }                 // model space to world
static float th(float2 i, float P) { i -= floor(i / P) * P; return h21(i + .37); }
static float tn(float2 p, float P) { float2 i = floor(p), f = p - i; f = f * f * f * (f * (f * 6 - 15) + 10); return mix(mix(th(i, P), th(i + float2(1, 0), P), f.x), mix(th(i + float2(0, 1), P), th(i + 1, P), f.x), f.y); }
static float tf(float2 p, float P, int n) { float a = .5, s = 0; for (int i = 0; i < n; i++) { s += a * tn(p + i * 7, P); p *= 2; P *= 2; a *= .5; } return s; }
static float3 tc(float2 p, float P) { float2 i = floor(p), f = p - i; float a = 9, b = 9, id = 0; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 g = float2(x, y), c = i + g; float2 o = float2(th(c, P), th(c + 31, P)); float d = length(g + o * .9 + .05 - f); if (d < a) { b = a; a = d; id = th(c + 77, P); } else if (d < b) b = d; } return float3(a, b, id); }
static float dth(float2 u, int l) {
  switch (l) {
  case 0: return tf(u * 32, 32, 5);
  case 1: { float h = .7 + .2 * tf(u * 8, 8, 4); for (int k = 0; k < 4; k++) { float2 q = k % 2 ? u : u.yx; q = q * float2(2, 24) + tf(u * 4, 4, 3) * float2(0, 3.) + k * 13; float2 c = floor(q); float r = th(c, 24.); if (r > .55) h -= .35 * smoothstep(.08, 0., abs(fract(q.y) - .5 + (fract(q.x) - .5) * (r - .77) * 2)) * smoothstep(.5, .2, abs(fract(q.x) - .5)); } return h; }
  case 2: { float w = tf(u * 6, 6, 5); float3 c = tc(u * 5 + (w - .5) * .7, 5), e = tc(u * 13 + 3, 13); return .45 * smoothstep(0., .16, c.y - c.x) + .25 * w + .16 * c.z + .14 * smoothstep(0., .25, e.y - e.x); }
  case 3: { float h = .35 * tf(u * 8, 8, 6); for (int k = 0; k < 3; k++) { float P = k == 0 ? 9 : k == 1 ? 21 : 47; float3 c = tc(u * P + k * 5, P); float r = .30 + .28 * c.z; h = max(h, .22 + sqrt(max(0., 1 - pow(c.x / r, 2.))) * r * (k == 0 ? 1.1 : k == 1 ? .55 : .28) * step(.35, c.z) + .1 * tf(u * 32, 32, 3)); } return h; }
  case 4: { float w = tf(u * 4, 4, 4) * 1.6; float r = u.y * 14 + w; float s = abs(fract(r) - .35); s = fract(r) < .35 ? fract(r) / .35 : 1 - (fract(r) - .35) / .65; return .55 * s * s * (3 - 2 * s) * (.5 + tf(u * 3 + 9, 3, 2)) + .10 * tn(u * 256, 256) + .1 * tn(u * 128, 128); }
  case 5: { float2 q = u * 48; float a = sin(q.x * TAU * .5) * sin(q.x * TAU * .5), b = sin(q.y * TAU * .5) * sin(q.y * TAU * .5); float o = fmod(floor(q.x) + floor(q.y), 2.); return mix(a * (.6 + .4 * sin(q.y * TAU)), b * (.6 + .4 * sin(q.x * TAU)), o) * .8 + .2 * tf(u * 32, 32, 3); }
  case 6: { float3 a = tc(u * 22, 22), b = tc(u * 45 + 4, 45); return .55 * smoothstep(0., .35, a.y - a.x) + .25 * smoothstep(0., .4, b.y - b.x) + .2 * tf(u * 8, 8, 4); }
  case 7: { float2 q = u * float2(16, 20); float h = 0; for (int k = 0; k < 2; k++) for (int x = -1; x <= 1; x++) { float2 c = float2(floor(q.x) + x, floor(q.y) + k); float2 o = q - c - float2(.5 + .5 * fmod(c.y, 2.), 0); o.y -= -.25; float r = length(o * float2(1.05, .8)); h = max(h, smoothstep(.72, .1, r) * (.65 + .35 * th(c, 16.)) - .28 * k * (1 - smoothstep(.3, .8, r))); } return h * .9 + .1 * tf(u * 32, 32, 3); }
  case 8: { float h = 0; for (int k = 0; k < 3; k++) { float P = 11 * (1 << k); float3 c = tc(u * P + k * 3, P); h += (1 - c.x) * (.5 / (1 << k)); } return h * .8 + .3 * tn(u * 128, 128) * .5; }
  case 9: return smoothstep(.25, .75, tf(u * 5 + tf(u * 7, 7, 4) * 2, 5, 7));
  case 10: { float w = tf(u * float2(8, 2), 8, 4); float3 c = tc(float2(u.x * 14 + w * 2, u.y * 4), 14); float r = tf(float2(u.x * 32, u.y * 4), 32, 5); return .6 * smoothstep(0., .35, c.y - c.x) + .4 * r; }
  case 11: { float2 q = u * 4; float h = .5; float3 e = 0; for (int k = 0; k < 3; k++) { float s = 1 << k; float2 p = q * s + k; float2 c = floor(p); c.x -= fmod(c.y, 2.) * 0; float r = th(c, 4 * s); float2 f = fract(p); float2 m = min(f, 1 - f) / s; float ln = smoothstep(.012, .022, min(m.x, m.y)); if (k == 0 || r > .55) { h = min(h, .5 + (r - .5) * .16) * 1.; h -= (1 - ln) * .35; } if (k == 2 && r > .86) { h += .12 * smoothstep(.40, .37, max(abs(f.x - .5), abs(f.y - .5))); } } float2 rv = fract(u * 64) - .5; float2 m2 = min(fract(q), 1 - fract(q)); if (min(m2.x, m2.y) < .07 && min(m2.x, m2.y) > .03) h += .06 * smoothstep(.32, .2, length(rv)); return h + .03 * tf(u * 16, 16, 4); }
  case 12: return tf(float2(u.x * 2, u.y * 128), 128, 3) * .8 + .2 * tn(u * 16, 16);
  case 13: { float h = .25 * tf(u * 16, 16, 4); for (int k = 0; k < 2; k++) { float P = k ? 58 : 30; float3 c = tc(u * P, P); h = max(h, (1 - smoothstep(.15, .5, c.x)) * (.45 + .4 * c.z) * (k ? .6 : 1.)); } return h; }
  case 14: { float r = u.y * 18 + 1.5 * tf(u * 6, 6, 4) * 2; float s = pow(abs(sin(r * PI)), .6); float3 c = tc(u * 12, 12); return .7 * s + .3 * smoothstep(0., .4, c.y - c.x); }
  default: { float2 q = float2(u.x * 8, u.y * 2); float b = floor(q.x); float z = q.y + th(float2(b, 3), 8.); float e = min(fract(q.x), 1 - fract(q.x)); float g = tf(float2(u.x * 64, u.y * 6 + b * 3), 64, 4); return smoothstep(0., .04, e) * smoothstep(0., .01, min(fract(z), 1 - fract(z))) * (.6 + .15 * th(float2(b, floor(z)), 8.)) + .25 * g; }
  }
}
kernel void dt_make(texture2d_array<float, access::write> T [[texture(0)]], uint3 p [[thread_position_in_grid]]) {
  if (p.x >= T.get_width() || p.y >= T.get_height()) return; float N = T.get_width(), e = 1 / N; float2 u = (float2(p.xy) + .5) / N; int l = p.z; float h = dth(u, l), hx = dth(u + float2(e, 0), l), hy = dth(u + float2(0, e), l);
  T.write(float4((hx - h) / e * .05, (hy - h) / e * .05, h, tf(u * 6 + l, 6, 6)), p.xy, p.z);
}
static float tn3(float3 p, float P) { float3 i = floor(p), f = p - i; f = f * f * (3 - 2 * f); float r = 0; for (int k = 0; k < 8; k++) { float3 g = float3(k & 1, (k >> 1) & 1, k >> 2), c = i + g; c -= floor(c / P) * P; float3 w = mix(1 - f, f, g); r += h31(c + .19) * w.x * w.y * w.z; } return r; }
kernel void vol_make(texture3d<float, access::write> T [[texture(0)]], uint3 p [[thread_position_in_grid]]) { if (p.x >= T.get_width() || p.y >= T.get_height()) return; float3 u = float3(p) / 4; T.write(float4(tn3(u, 32)), p); }

// ---- the shared surfaces. c is albedo, o model space; terrain classes use world space.
static float3 lin(float3 c) { return c * c * (c * .305306 + .682171) + c * .012523; }
static void dusty(thread Surf& s, WO in, constant WU& S, Tx T, float k) { if (k <= 0) return; float f = sat(k * (.35 + .9 * sat(s.n.y)) * (.55 + .9 * T.det.sample(s_det, in.o.xz * .9 + in.o.y * .6, 9).z) * 1.3 - .12); s.alb = mix(s.alb, S.w3.rgb, f); s.rough = mix(s.rough, .95, f); s.metal *= 1 - f; s.coat *= 1 - f; }
static void baseSurf(thread Surf& s, WO in, float3 v, float D, constant Frame& F, constant WU& S, Tx T) {
  float3 o = in.o, no = normalize(in.no), n = s.n; float x = in.m.w, nf = exp(-D * .035); float3 a = s.alb; float rk = in.m.y * 2; bool dst = false;
  switch (in.mat) {
  case 0: { Det d = tri(T.det, o, no, 0, 1.5); s.rough = .52 * rk + .1 * (d.v - .5); s.alb *= .92 + .16 * d.v; s.n = bend(n, toW(in, d.g), .10 * nf); dst = true; break; }                          // plastic, plain paint
  case 1: { Det d = tri(T.det, o, no, 0, .7); s.rough = .34 * rk + .10 * d.v; s.metal = .25; s.coat = 1; s.alb *= .94 + .1 * d.v; dst = true; break; }                                                 // lacquered bodywork
  case 2: { Det d = tri(T.det, o, no, 1, 1.9), e = tri(T.det, o, no, 9, 1.3); s.metal = 1; s.rough = (.28 + .26 * e.h - .1 * (d.h - .7)) * rk; s.alb *= .74 + .30 * e.v + .10 * d.h; s.n = bend(n, toW(in, d.g), .025 * nf); dst = true; break; }     // worked steel
  case 3: { s.metal = 1; s.rough = .09 * rk; dst = true; break; }                                                                                                                                 // chrome
  case 4: { Det d = tri(T.det, o, no, 9, .8), e = tri(T.det, o, no, 0, 3.); float r = smoothstep(.30, .62, d.h * .8 + e.h * .3 + (x - .5) * .8); s.alb = mix(a, mix(float3(.23, .085, .03), float3(.09, .035, .02), e.h * 1.3) * (.6 + d.v), r); s.metal = (1 - r) * .9; s.rough = mix(.42, .92, r) * min(rk, 1.2); s.n = bend(n, toW(in, d.g * 1. + e.g * .8 * r), .30 * nf); dst = true; break; }   // rusty
  case 5: { Det d = tri(T.det, o, no, 0, 3.); s.rough = .78 * rk; s.alb *= .8 + .5 * d.h; s.n = bend(n, toW(in, d.g), .2 * nf); s.sheen = .3; dst = true; break; }                                    // rubber
  case 6: { Det d = tri(T.det, o, no, 5, 9.), e = tri(T.det, o, no, 9, 1.6); s.rough = .88; s.alb *= (.80 + .24 * d.h) * (.80 + .4 * e.v); s.n = bend(n, toW(in, d.g), .22 * exp(-D * .12)); s.sheen = .6; dst = true; break; }      // cloth
  case 7: { Det d = tri(T.det, o, no, 6, 7.); s.rough = (.40 + .2 * (1 - d.h)) * rk; s.alb *= .7 + .4 * d.h; s.n = bend(n, toW(in, d.g), .20 * exp(-D * .10)); dst = true; break; }                              // leather
  case 8: { Det d = tri(T.det, o, no, 6, 13.), e = tri(T.det, o, no, 9, 2.); s.rough = .46 * rk; s.sss = .75; s.alb *= (.86 + .2 * d.h) * mix(float3(1.05, .92, .9), float3(1), e.h); s.n = bend(n, toW(in, d.g), .12 * nf); break; }   // skin
  case 9: { Det d = tri(T.det, o, no, 14, .55), e = tri(T.det, o, no, 6, 1.8); s.rough = (.20 + .25 * (1 - e.h)) * rk; s.alb *= .45 + .7 * d.h; s.n = bend(n, toW(in, d.g * .8 + e.g * .7), .45 * nf); s.coat = .8; s.sheen = .4; break; }    // wet shell
  case 10: { s.rough = .05; s.coat = 1; s.alb *= .5; break; }                                                                                                                                      // dark glass
  case 11: { s.em = a * (x * x * 40 + .02); s.alb = a * .2; s.rough = .4; break; }                                                                                                               // light. extra: strength
  case 12: { Det d = tri(T.det, in.w, n, 2, .16), e = tri(T.det, in.w, n, 2, .9), g = tri(T.det, in.w, n, 9, .05); s.rough = .88; s.alb *= (.45 + .75 * d.h) * (.7 + .45 * e.h) * (.7 + .6 * g.v); s.n = bend(n, d.g * .9 + e.g * .7 * nf, .55); s.ao *= .5 + .5 * d.h; dst = true; break; }   // rock
  case 13: { Det d = flat2(T.det, in.w.xz, 3, .45), e = flat2(T.det, in.w.xz * float2(.8, -.6) + in.w.zx * float2(.6, .8), 3, .11), g = flat2(T.det, in.w.xz, 9, .021); float wt = sat(x * 1.2 + (g.v - .5) * .9); s.alb *= (.42 + .62 * d.h) * (.65 + .5 * e.h) * (.72 + .55 * g.v) * mix(1.0, .55, wt); s.rough = mix(.95, .50, wt * sat(1.3 - d.h * 1.5)); s.n = bend(n, d.g * nf * .7 + e.g * .5, .85); s.ao *= .55 + .55 * d.h; break; }   // dirt; extra: damp
  case 14: { float2 u = in.w.xz; Det d = flat2(T.det, u * float2(.96, 1) + u.yx * float2(-.28, .28), 4, .22), e = flat2(T.det, u, 9, .013), g = flat2(T.det, u, 0, .9); float sl = smoothstep(.72, .95, n.y); s.alb *= (.80 + .22 * d.h) * (.80 + .4 * e.v) * (.93 + .14 * g.h); s.rough = .92; s.n = bend(n, d.g * sl * exp(-D * .012) + g.g * .3 * nf, .55); s.sheen = .25; break; }   // sand
  case 15: { Det d = tri(T.det, o, no, 10, .8), e = tri(T.det, o, no, 8, 1.2); float m = smoothstep(.45, .8, no.y * .5 + .4 * e.h + x - .3); s.rough = .9; s.alb *= .35 + .95 * d.h; s.alb = mix(s.alb, float3(.07, .13, .025) * (.4 + e.h), m); s.n = bend(n, toW(in, mix(d.g, e.g * .7, m)), .7 * nf); s.ao *= .5 + .5 * d.h; break; }   // bark; extra: moss
  case 16: { Det d = tri(T.det, o, no, 15, .7); s.rough = .72 * rk; s.alb *= .4 + .9 * d.h; s.n = bend(n, toW(in, d.g), .4 * nf); dst = true; break; }                                               // planks
  case 17: { float4 t = T.det.sample(s_det, o.xz * 1.3 + o.y, 9); if (dot(s.n, v) < 0) s.n = -s.n; s.rough = .48 * rk; s.sss = 1; s.alb *= .72 + .5 * t.w; float b = sat(dot(-s.n, S.sun.xyz)); s.em = a * float3(1.1, 1.25, .45) * S.sunCol.rgb * b * .55 * shade1(in.w + S.sun.xyz * .03, S, T.sh); break; }   // leaves
  case 18: { if (dot(s.n, v) < 0) s.n = -s.n; float b = sat(dot(-s.n, S.sun.xyz)); s.rough = .6; s.sss = 1; s.sheen = .5; s.em = a * S.sunCol.rgb * b * .5 * shade1(in.w + S.sun.xyz * .03, S, T.sh); break; }                         // petals
  case 19: { Det d = tri(T.det, o, no, 9, 1.3), e = tri(T.det, o, no, 6, 2.2); s.rough = .38 * rk; s.sss = .9; s.alb *= .78 + .35 * d.v; s.n = bend(n, toW(in, e.g), .12 * nf); s.coat = .35; break; }   // mushroom
  case 20: { Det d = tri(T.det, o, no, 7, x > 0 ? x * 4 : 1.), e = tri(T.det, o, no, 9, .3); s.rough = (.26 + .3 * (1 - d.h)) * rk; s.alb *= (.42 + .85 * d.h) * (.7 + .6 * e.v); s.n = bend(n, toW(in, d.g), .5 * exp(-D * .012)); s.coat = .5; s.ao *= .6 + .4 * d.h; break; }   // scales; extra: size
  case 21: { Det d = tri(T.det, in.w, n, 0, .5), e = tri(T.det, in.w, n, 9, .12), g = tri(T.det, in.w, n, 13, .8); s.rough = .86; s.alb *= (.75 + .3 * d.h) * (.65 + .6 * e.v); s.n = bend(n, g.g * nf, .12); break; }                      // concrete
  case 22: { Det d = tri(T.det, o, no, 11, x > 0 ? x : .25), e = tri(T.det, o, no, 9, .35), g = tri(T.det, o, no, 1, 1.); float w = smoothstep(.60, .66, e.h * .6 + (1 - g.h) * .55 + .12 * (d.v - .5)); s.alb *= (.55 + .55 * smoothstep(.1, .42, d.h)) * (.78 + .4 * d.v) * (.9 + .5 * (d.h - .5)); s.alb = mix(s.alb, float3(.42, .43, .45), w); s.metal = .15 + .8 * w; s.rough = mix(.48, .30, w) * rk + .12 * (e.v - .5); s.n = bend(n, toW(in, d.g), .35 * exp(-D * .01)); s.ao *= .55 + .45 * smoothstep(.1, .42, d.h); dst = true; break; }   // hull plates; extra: scale
  case 23: { Det d = tri(T.det, o, no, 2, 1.1); s.rough = .55 * rk; s.sss = .3; s.alb *= .6 + .5 * d.h; s.n = bend(n, toW(in, d.g), .2 * nf); break; }                                                  // bone, horn
  case 24: { float3 q = o * float3(9, 1.2, 9); float4 t = T.det.sample(s_det, float2(q.x + q.z * .7, q.y), 12), u = T.det.sample(s_det, float2(q.z - q.x * .6, q.y + .3), 12); float h = t.z * .6 + u.z * .4; s.alb *= .35 + 1.1 * h; s.rough = .55; s.sheen = 1.; s.sss = .4; s.n = bend(n, toW(in, float3(t.y, 0, u.y)), .35 * nf); break; }   // hair
  case 25: { Det d = tri(T.det, o, no, 8, 1.4), e = flat2(T.det, in.w.xz, 9, .06); s.rough = .92; s.alb *= (.3 + 1.1 * d.h) * (.7 + .6 * e.v); s.n = bend(n, toW(in, d.g), .7 * nf); s.sheen = .8; s.sss = .4; s.ao *= .4 + .6 * d.h; break; }        // moss
  case 26: { Det d = tri(T.det, o, no, 1, 1.7), e = tri(T.det, o, no, 9, .55), g = tri(T.det, o, no, 0, 2.6), q = tri(T.det, o, no, 9, 3.1); float m = e.h * .34 + g.h * .55 + q.h * .22 + (1 - d.h) * .25 + x * .30 + (.75 - s.ao) * .25, w = smoothstep(.74, .82, m), r = smoothstep(.62, .76, m); s.alb = mix(a * (.62 + .6 * e.v) * (.9 + .2 * g.h), float3(.17, .075, .035) * (.5 + g.h), r * .75); s.alb = mix(s.alb, mix(float3(.15, .14, .135), float3(.10, .045, .02), q.v), w); s.metal = .5 * w; s.rough = mix(.50, .80, r) * rk; s.n = bend(n, toW(in, d.g + g.g * r * .7), .10 * nf); dst = true; break; }   // battered paint; extra: wear
  case 27: { Det d = tri(T.det, o, no, 9, 1.2); s.metal = 1; s.rough = (.20 + .3 * d.h) * rk; s.alb *= .6 + .5 * d.v; dst = true; break; }                                                          // brass, gold
  default: break; }
  if (dst) dusty(s, in, S, T, S.mb.w);
  if (S.mb.z > 0 && in.mat != 11 && in.mat != 17) { float w = S.mb.z; s.rough = mix(s.rough, s.rough * .35 + .04, w); s.alb *= 1 - .35 * w * (1 - s.metal); }
}

// ---- drawing
static float4x4 skinM(const device float4* B, int b, uchar4 bi, uchar4 bw) { float4 r[3] = { 0, 0, 0 }; for (int i = 0; i < 4; i++) { float w = bw[i] / 255.0; if (w <= 0) continue; int k = (b + bi[i]) * 3; for (int j = 0; j < 3; j++) r[j] += B[k + j] * w; } return transpose(float4x4(r[0], r[1], r[2], float4(0, 0, 0, 1))); }
vertex WO world_vs(uint vi [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], const device WV* V [[buffer(2)]], const device WI* I [[buffer(3)]], const device float4* B [[buffer(4)]]) {
  WV v = V[vi]; WI q = I[i]; float3 p0 = swim(float3(v.p), q.a, F), n0 = octN(v.n); float4x4 M = duck(q.m, q.a, F, S), Q = duck(q.q, q.a, F, S); if (q.k.x >= 0) { M = M * skinM(B, q.k.x, v.bi, v.bw); Q = Q * skinM(B, q.k.y, v.bi, v.bw); }
  float3 w = (M * float4(p0, 1)).xyz, old = (Q * float4(p0, 1)).xyz; float3x3 R = float3x3(M[0].xyz / max(length_squared(M[0].xyz), 1e-12), M[1].xyz / max(length_squared(M[1].xyz), 1e-12), M[2].xyz / max(length_squared(M[2].xyz), 1e-12));
  float3 n = R * n0, w1 = w; wdeform(w, n, v, q.a, F, S); old += w - w1; WO o; o.pos = F.vp * float4(w, 1); o.w = w; o.n = n; o.o = p0; o.no = n0; o.ax = normalize(M[0].xyz); o.ay = normalize(M[1].xyz);
  o.c = float4(lin(float4(v.c).rgb / 255), v.c.a / 255.0); o.a = q.a; o.m = float4(v.m) / 255; o.mat = q.k.z > 0 ? uint(q.k.z) : uint(v.m.x); o.now = o.pos.xyw; o.old = (S.pvp * float4(old, 1)).xyw; return o;
}
vertex float4 world_shadow_vs(uint vi [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], const device WV* V [[buffer(2)]], const device WI* I [[buffer(3)]], const device float4* B [[buffer(4)]], constant int& c [[buffer(5)]]) {
  WV v = V[vi]; WI q = I[i]; float4x4 M = q.m; M = duck(M, q.a, F, S); if (q.k.x >= 0) M = M * skinM(B, q.k.x, v.bi, v.bw); float3 w = (M * float4(swim(float3(v.p), q.a, F), 1)).xyz, n = octN(v.n); wdeform(w, n, v, q.a, F, S); return S.sm[c] * float4(w, 1);
}
struct FO { float4 c [[color(0)]]; float2 v [[color(1)]]; };
static float2 vel(WO in) { float2 a = in.now.xy / in.now.z, b = in.old.xy / max(in.old.z, .02); return (a - b) * float2(.5, -.5); }
static Surf surfOf(WO in, bool S_GLASS, float3 v, float d, constant Frame& F, constant WU& S, Tx T) { Surf s; s.alb = in.c.rgb; if (!S_GLASS && in.c.a < .999 && in.a.y + in.a.z + in.a.w > 0) { s.alb *= mix(float3(1), in.a.yzw, sat(2 - 2 * in.c.a)); in.c.rgb = s.alb; } s.n = normalize(in.n); s.em = 0; s.rough = .5; s.metal = 0; s.ao = in.m.z; s.sss = 0; s.sheen = 0; s.coat = 0; s.alpha = 1; baseSurf(s, in, v, d, F, S, T); wsurf(s, in, v, d, F, S, T); s.rough = clamp(s.rough, .04, 1.0); return s; }
fragment FO world_fs(WO in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], ShTex sh [[texture(0)]], texture2d<float> env [[texture(1)]], texture2d_array<float> det [[texture(2)]], texture3d<float> vol [[texture(3)]]) {
  float3 v = F.eye.xyz - in.w; float d = length(v); v /= d; if (d < S.mb.y && smoothstep(S.mb.y * .3, S.mb.y, d) < fract(52.9829189 * fract(dot(floor(in.pos.xy), float2(.06711056, .00583715))))) discard_fragment();
  Tx T = { sh, env, det, vol }; Surf s = surfOf(in, false, v, d, F, S, T); FO o; o.c = float4(clamp(light(s, in.w, v, in.pos.xy, F, S, T), 0.0, 100.0), min(d, 50000.0)); o.v = vel(in); return o;
}
fragment FO world_glass_fs(WO in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], ShTex sh [[texture(0)]], texture2d<float> env [[texture(1)]], texture2d_array<float> det [[texture(2)]], texture3d<float> vol [[texture(3)]]) {   // blended over; alpha is coverage
  float3 v = F.eye.xyz - in.w; float d = length(v); v /= d; Tx T = { sh, env, det, vol }; if (dot(in.n, v) < 0) in.n = -in.n; Surf s = surfOf(in, true, v, d, F, S, T); s.alpha = in.c.a; wsurf(s, in, v, d, F, S, T);
  float nv = sat(dot(s.n, v)), f = .04 + .96 * pow(1 - nv, 5.0); float3 h = normalize(v + S.sun.xyz); float3 c = s.em + envAt(reflect(-v, s.n), s.rough * .5, T) * f + S.sunCol.rgb * min(ggx(sat(dot(s.n, h)), sat(dot(s.n, S.sun.xyz)), max(nv, .05), .02), 300.0) * .05 * sat(dot(s.n, S.sun.xyz));
  float a = max(s.alpha, f); c += s.alb * s.alpha * (amb(s.n, S) + S.sunCol.rgb * .3 * sat(dot(s.n, S.sun.xyz))); float T0 = exp(-d * S.fog.x); c = mix(S.fogCol.rgb * a, c, T0); FO o; o.c = float4(min(c, 100.0), a); o.v = 0; return o;
}
fragment FO world_sky(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 r = F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y; FO o; o.c = float4(clamp(skyc(normalize(r), F, S), 0.0, 100.0), 60000);
  float4 p = S.pvp * float4(r, 0); o.v = p.w > .01 ? (s - p.xy / p.w) * float2(.5, -.5) : 0; return o;
}
fragment float4 world_env(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]]) { float3 d = envDir(in.uv); float3 c = d.y > -.02 || S.misc.w > 1.5 ? skyc(d, F, S) : float3(0); if (S.misc.w < 1.5) c = mix(c, S.gnd.rgb * 1.2, smoothstep(.03, -.10, d.y)); return float4(clamp(c, 0.0, 30.0), 1); }
static float3 rayAt(float2 uv, constant Frame& F) { float2 s = float2(uv.x * 2 - 1, 1 - uv.y * 2); return F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y; }
// half resolution: the medium (light gathered, light let through) and ambient occlusion
struct HO { float4 v [[color(0)]]; float ao [[color(1)]]; };
fragment HO world_half(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], ShTex sh [[texture(0)]], texture2d<float> tx [[texture(1)]], texture3d<float> vol [[texture(3)]]) {
  float3 r = rayAt(in.uv, F), d = normalize(r); float D = tx.sample(s_lin, in.uv).a, far = min(D, S.fogCol.w), j = ign(in.pos.xy, F.t); float3 acc = 0; float T = 1;
  float mu = dot(d, S.sun.xyz), g = .70, ph = (1 - g * g) / pow(1 + g * g - 2 * g * mu, 1.5) * .22 + .14;
  if (S.med.x > 0) { int N = int(S.med.y); float prev = 0; for (int i = 0; i < N && T > .01; i++) { float z = (i + j) / N; z = z * z * far; float ds = z - prev; prev = z; float3 p = F.eye.xyz + d * z; float4 m = medium(p, F, S, vol); if (m.a < 1e-6) continue; float k = 1 - exp(-m.a * ds); float l = shade1(p, S, sh);
      if (S.med.z > 0) l *= exp(-medium(p + S.sun.xyz * S.med.z, F, S, vol).a * S.med.z * 1.4) * (1 - .5 * exp(-m.a * S.med.z * 2)) * 1.4; float3 c = m.rgb * (S.sunCol.rgb * ph * l + S.skyH.rgb * .55 + S.skyT.rgb * .25);
      for (int q = 0; q < int(S.misc.x); q++) { Lamp L = S.L[q]; float3 e = L.p.xyz - p; float d2 = dot(e, e), R = L.p.w; if (d2 > R * R) continue; float at = pow(1 - d2 / (R * R), 2.0) / (1 + d2 / (L.c.w * L.c.w + .01)); if (L.d.w > -1.5) at *= smoothstep(L.d.w, mix(L.d.w, 1.0, .35), dot(-e / sqrt(d2), L.d.xyz)); c += m.rgb * L.c.rgb * at * .22; } acc += T * k * c; T *= 1 - k; } }
  else if (S.fog.w > 0) { const int N = 24; float prev = 0, t = 1; for (int i = 0; i < N; i++) { float z = (i + j) / N; z = z * z * far; float ds = z - prev; prev = z; float3 p = F.eye.xyz + d * z; float k = 1 - exp(-S.fog.x * exp(-max(p.y - S.fog.z, 0.0) * S.fog.y) * ds * 3); acc += t * k * shade1(p, S, sh); t *= 1 - k; } acc *= S.sunCol.rgb * ph * S.fog.w; }
  float ao = 1; if (S.misc.z > 0 && D < 2000) {
    float3 p = F.eye.xyz + d * D; float2 px = 1 / float2(tx.get_width(), tx.get_height()); float dx = tx.sample(s_lin, in.uv + float2(px.x * 2, 0)).a, dxm = tx.sample(s_lin, in.uv - float2(px.x * 2, 0)).a, dy = tx.sample(s_lin, in.uv + float2(0, px.y * 2)).a, dym = tx.sample(s_lin, in.uv - float2(0, px.y * 2)).a;
    float3 a = abs(dx - D) < abs(dxm - D) ? F.eye.xyz + normalize(rayAt(in.uv + float2(px.x * 2, 0), F)) * dx - p : p - F.eye.xyz - normalize(rayAt(in.uv - float2(px.x * 2, 0), F)) * dxm, b = abs(dy - D) < abs(dym - D) ? F.eye.xyz + normalize(rayAt(in.uv + float2(0, px.y * 2), F)) * dy - p : p - F.eye.xyz - normalize(rayAt(in.uv - float2(0, px.y * 2), F)) * dym;
    float3 n = normalize(cross(b, a)); float R = S.misc.z * (.35 + D * .035), k = R / (D * length(F.up.xyz) * 2), o = 0; float2 asp = float2(1 / F.aspect, 1);
    for (int i = 0; i < 12; i++) { float q = (i + .5) / 12, an = i * 2.4 + j * TAU; float2 u = in.uv + float2(cos(an), sin(an)) * sqrt(q) * min(k, .12) * asp; float z = tx.sample(s_lin, u).a; float3 e = F.eye.xyz + normalize(rayAt(u, F)) * z - p; float l = length(e); o += sat(dot(e, n) / max(l, 1e-4) - .12) * smoothstep(R * 2.2, R * .4, l); }
    ao = sat(1 - o / 12 * 1.9); }
  HO h; h.v = float4(acc, T); h.ao = ao; return h;
}
// lit particles, drawn into a half-size layer. a: centre + radius. b: kind, seed, turn, age. c: colour + cover. d: stretch
struct Puff { float4 a, b, c, d; };
struct PO { float4 pos [[position]]; float2 q; float2 scr; float4 b [[flat]], c [[flat]]; float dist [[flat]], rad [[flat]], sh [[flat]]; float3 X [[flat]], Y [[flat]]; };
vertex PO puff_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], const device Puff* P [[buffer(2)]], ShTex sh [[texture(0)]]) {
  const float2 c[6] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, -1), float2(1, 1), float2(-1, 1) }; Puff p = P[i]; PO o; o.q = c[v]; float3 X = normalize(F.right.xyz), Y = normalize(F.up.xyz); float2x2 R = rot(p.b.z); float2 e = R * o.q; float3 w = p.a.xyz + (X * e.x + Y * e.y) * p.a.w;
  float l = length(p.d.xyz); if (l > 1e-4) { float3 t = p.d.xyz / l, s = normalize(cross(t, F.eye.xyz - p.a.xyz) + 1e-6); w = p.a.xyz + s * o.q.x * p.a.w + t * o.q.y * (p.a.w + l * .5); X = s; Y = t; } else { X = normalize(F.right.xyz) * R[0].x + normalize(F.up.xyz) * R[0].y; Y = normalize(F.right.xyz) * R[1].x + normalize(F.up.xyz) * R[1].y; }
  o.pos = F.vp * float4(w, 1); o.dist = length(w - F.eye.xyz); o.scr = o.pos.xy / max(o.pos.w, 1e-3) * float2(.5, -.5) + .5; o.scr *= o.pos.w; if (dot(p.a.xyz - F.eye.xyz, F.fwd.xyz) < .05) o.pos = float4(0, 0, -2, 1); o.b = p.b; o.c = p.c; o.rad = p.a.w; o.sh = S.sunCol.r + S.sunCol.b > .001 ? shade1(p.a.xyz + S.sun.xyz * p.a.w * .5, S, sh) : 0; o.X = X; o.Y = Y; return o;
}
fragment float4 puff_fs(PO in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], texture2d<float> tx [[texture(1)]], texture3d<float> vol [[texture(3)]]) {
  float r = length(in.q); if (r > 1) discard_fragment(); float2 uv = in.pos.xy * 2 / F.res; float D = tx.sample(s_lin, uv).a; int k = int(in.b.x + .5); float age = in.b.w, sd = in.b.y * 31; float3 V = -F.fwd.xyz;
  if (k == 1) { if (in.dist > D) discard_fragment(); float an = atan2(in.q.y, in.q.x) + sd, lump = fbm3(vol, float3(in.q * 1.1, 0) + sd, 3) - .5, R = .70 + .13 * sin(an * 2. + sd * 3.) + .09 * sin(an * 3. + sd * 7.) + .06 * sin(an * 7. + sd * 5.) + lump * .45; r /= max(R, .3); if (r > 1) discard_fragment(); float a = smoothstep(1., .82, r) * in.c.a * smoothstep(.5, 2., in.dist); float3 n = normalize(in.X * (in.q.x + lump * 1.6) + in.Y * (in.q.y - lump * 1.3) + V * sqrt(max(0., 1 - r * r))); return float4(in.c.rgb * (S.sunCol.rgb * sat(dot(n, S.sun.xyz)) * in.sh + amb(n, S)) * a, a); }      // clods, chips
  float soft = sat((D - in.dist) / (in.rad * .7 + .01)) * smoothstep(.0, 1., (in.dist - .15) / (k == 0 ? in.rad * 2.6 + .8 : in.rad * .8 + .2)); if (soft <= 0) discard_fragment();
  float2 q = in.q; float3 sp = float3(q * 1.7, age * 1.6) + sd; float n1 = fbm3(vol, sp * 1.7, 4), n2 = fbm3(vol, (sp + float3(dot(S.sun.xyz, in.X), dot(S.sun.xyz, in.Y), 0) * .25) * 1.7, 3);
  if (k == 2) { float h = sat((1.25 - r - age * .55) + (n1 - .5) * 2.4); float a = smoothstep(.25, .75, h) * in.c.a * soft; float3 fire = blackbody(h * 1.1 - age * .7) * pow(sat(h * 1.15 - age * .5), 2.5) * float3(9., 6.2, 5.) * in.c.rgb; float3 smoke = float3(.035, .03, .028) * (S.sunCol.rgb * .5 + S.skyH.rgb); float f = smoothstep(.75, .25, age); return float4((fire * f + smoke * (1 - f)) * a, a * mix(.85, .55, f)); }   // fireball to smoke
  float d = sat(1 - r * r) ; float a = sat(smoothstep(.0, .9, d * (.45 + 1.25 * n1) - .12 - .25 * age)) * in.c.a * soft; if (a < .002) discard_fragment(); float z = sqrt(max(0., 1 - r * r)); float3 n = normalize(in.X * q.x + in.Y * q.y + V * z * .8 + float3(0, .25, 0)); float lit = sat(.45 + .55 * dot(n, S.sun.xyz) + (n1 - n2) * 1.6);
  float mu = dot(-V, S.sun.xyz), fw = pow(sat(mu), 6.) * (1 - a) * 1.4; float3 c = in.c.rgb * (S.sunCol.rgb * in.sh * (lit * .75 + fw) + mix(S.gnd.rgb, S.skyT.rgb, .5 + .5 * n.y) * .55 + S.skyH.rgb * .4);
  for (int i = 0; i < int(S.misc.x); i++) { Lamp L = S.L[i]; float3 w = F.eye.xyz + normalize(rayAt(uv, F)) * in.dist, e = L.p.xyz - w; float d2 = dot(e, e), R = L.p.w; if (d2 > R * R) continue; float at = pow(1 - d2 / (R * R), 2.0) / (1 + d2 / (L.c.w * L.c.w + .01)); if (L.d.w > -1.5) at *= smoothstep(L.d.w, mix(L.d.w, 1.0, .35), dot(-e / sqrt(d2), L.d.xyz)); c += in.c.rgb * L.c.rgb * at * .45; }
  return float4(c * a, a);
}
static float3 fogged(float3 c, float D, float3 d, float ao, constant Frame& F, constant WU& S) {
  if (D < 5e4) { float hy = S.fog.y, y0 = F.eye.y - S.fog.z, k = max(hy * d.y * D, -20.0); float od = S.fog.x * D * exp(-max(hy * y0, -3.0)) * (abs(k) > 1e-3 ? (1 - exp(-k)) / k : 1.0); float T = exp(-min(od, 40.0)); float3 fc = S.fogCol.rgb + S.sunCol.rgb * .10 * pow(sat(dot(d, S.sun.xyz)), 8.0) * min(S.fog.w, 1.0); c = c * ao * T + fc * (1 - T); } return c;
}
static float4 upsample(texture2d<float> lo, texture2d<float> tx, float2 uv, float D) { float2 lp = 1 / float2(lo.get_width(), lo.get_height()); float4 h = 0; float w = 0; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 u = uv + float2(x, y) * 1.3 * lp; float z = tx.sample(s_lin, u).a, k = exp(-abs(z - D) / (.03 * D + .05)) + 1e-3; h += lo.sample(s_lin, u) * k; w += k; } return h / w; }
fragment float4 world_comp(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], texture2d<float> tx [[texture(0)]], texture2d<float> vo [[texture(1)]], texture2d<float> ao [[texture(2)]], texture2d<float> pf [[texture(3)]]) {
  float4 c = tx.read(uint2(in.pos.xy)); float4 v = upsample(vo, tx, in.uv, c.a); float o = upsample(ao, tx, in.uv, c.a).r; float3 k = fogged(c.rgb, c.a, normalize(rayAt(in.uv, F)), o, F, S) * v.a + v.rgb; float4 p = pf.sample(s_lin, in.uv); return float4(k * (1 - p.a) + p.rgb, c.a);
}
// shutter and lens
fragment float4 world_lens(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], texture2d<float> tx [[texture(0)]], texture2d<float> vl [[texture(1)]]) {
  float4 c0 = tx.sample(s_lin, in.uv); float3 col = c0.rgb; float D = c0.a, j = ign(in.pos.xy, F.t);
  if (S.mb.x > 0) { float2 v = vl.sample(s_lin, in.uv).rg; float m = dot(v, v); for (int i = 0; i < 6; i++) { float a = (i + j) * TAU / 6; float2 q = vl.sample(s_lin, in.uv + float2(cos(a) / F.aspect, sin(a)) * .018).rg; float l = dot(q, q); if (l > m * 1.5) { m = l; v = q; } }
    v *= S.mb.x; float l = length(v * F.res); if (l > .8) { v *= min(1.0, .045 * F.res.y / l); float3 s = 0; float w = 0; for (int i = 0; i < 13; i++) { float k = (i + j) / 13 - .5; float2 u = in.uv + v * k; float4 q = tx.sample(s_lin, u); float2 vv = vl.sample(s_lin, u).rg * S.mb.x; float cov = q.a > D * 1.03 ? 1.0 : sat(length(vv * F.res) / max(abs(k) * length(v * F.res), 1.0)); if (q.a > D * 1.03) cov = sat(length(vl.sample(s_lin, in.uv).rg * S.mb.x * F.res) / max(abs(k) * length(v * F.res), 1.0)); cov = max(cov, .02); s += min(q.rgb, 40.0) * cov; w += cov; } col = s / w; } }
  if (S.dof.y > 0) { float N = D; { float2 px = 1 / F.res; for (int i = 0; i < 4; i++) N = min(N, tx.sample(s_lin, in.uv + px * float2(i < 2 ? -.75 : .75, i % 2 ? -.75 : .75)).a); }
    float coc = clamp(abs(N - S.dof.x) / max(N, .01) * S.dof.y, 0.0, 1.0), mx = .014; float3 s = col; float tw = 1, a0 = j * TAU, rr = max(coc, .35 * min(S.dof.y, 1.0)); for (int i = 1; i < 32; i++) { float r = sqrt(i / 32.0); float4 q = tx.sample(s_lin, in.uv + float2(cos(i * 2.39996 + a0) / F.aspect, sin(i * 2.39996 + a0)) * r * mx * rr); float cq = clamp(abs(q.a - S.dof.x) / max(q.a, .01) * S.dof.y, 0.0, 1.0), k = q.a > N ? coc : cq, ww = smoothstep(r * rr - .08, r * rr + .02, k) * (k > .01 ? 1 : 0); s += min(q.rgb, 14.0) * ww; tw += ww; } col = s / tw; }
  return float4(col, 1);
}
// glowing sprites: soft lights (kind 0), streaks. Full size, added after everything else, tested against the distance channel.
struct Spr { float4 a, b, c; };
struct PV { float4 pos [[position]]; float2 q; float3 col; float dist [[flat]]; };
static float2 corn(uint v) { const float2 c[6] = { float2(-1, -1), float2(1, -1), float2(1, 1), float2(-1, -1), float2(1, 1), float2(-1, 1) }; return c[v % 6]; }
vertex PV wglow_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], const device Spr* P [[buffer(2)]]) { Spr s = P[i]; PV o; o.q = corn(v); float4 c = F.vp * float4(s.a.xyz, 1); float r = s.a.w, k = length(F.up.xyz), e = max(r / k, 1.6 / F.res.y * c.w), sc = r / k / e; o.dist = length(s.a.xyz - F.eye.xyz) - r * .5; o.pos = c.w < .06 ? float4(0, 0, -2, 1) : c + float4(o.q * e * float2(1 / F.aspect, 1), 0, 0); o.col = s.c.rgb * sc * sc * exp(-o.dist * S.fog.x); return o; }
vertex PV wbolt_vs(uint v [[vertex_id]], uint i [[instance_id]], constant Frame& F [[buffer(0)]], constant WU& S [[buffer(1)]], const device Spr* P [[buffer(2)]]) { Spr s = P[i]; PV o; float2 q = corn(v); o.q = q; o.dist = min(length(s.a.xyz - F.eye.xyz), length(s.b.xyz - F.eye.xyz)); float4 A = F.vp * float4(s.a.xyz, 1), B = F.vp * float4(s.b.xyz, 1); if (A.w < .06 || B.w < .06) { o.pos = float4(0, 0, -2, 1); o.col = 0; return o; } float2 t = normalize((B.xy / B.w - A.xy / A.w) * float2(F.aspect, 1) + 1e-6); float4 P0 = q.y < 0 ? A : B; float k = 1 / length(F.up.xyz), e = max(s.a.w * k, 1.3 / F.res.y * P0.w); P0.xy += (float2(-t.y, t.x) * q.x + t * q.y) * e * float2(1 / F.aspect, 1); o.pos = P0; o.col = s.c.rgb * min(1.0, s.a.w * k / e) * exp(-o.dist * S.fog.x); return o; }
fragment float4 wglow_fs(PV in [[stage_in]], constant Frame& F [[buffer(0)]], texture2d<float> tx [[texture(0)]]) { float d = dot(in.q, in.q); float D = tx.read(uint2(in.pos.xy)).a; if (in.dist > D || d > 1) discard_fragment(); return float4(in.col * exp(-d * 5) * sat(1.1 - d), 0); }
fragment float4 wbolt_fs(PV in [[stage_in]], texture2d<float> tx [[texture(0)]]) { float D = tx.read(uint2(in.pos.xy)).a; if (in.dist > D) discard_fragment(); float x = in.q.x, y = sat(1 - in.q.y * in.q.y), k = exp(-x * x * 22); return float4((in.col * exp(-x * x * 5) + float3(1) * dot(in.col, float3(.3)) * k) * y, 0); }
// ---- skies shared by scenes
static float3 k_stars(float3 d, float dens, float t) { float3 c = 0; for (int k = 0; k < 2; k++) { float s = k ? 130 : 260; float3 q = d * s, i = floor(q); float h = h31(i + k * 7); float2 tw = float2(h31(i + 3), h31(i + 5)); c += step(1 - .012 * dens, h) * smoothstep(.36, .0, length(fract(q) - .5)) * (.25 + 2.6 * pow(tw.x, 4.0)) * (.8 + .2 * sin(t * (1 + 3 * tw.y) + tw.x * 60)) * mix(float3(1, .82, .62), float3(.72, .86, 1.25), tw.y); } return c; }
static float k_cloud(float3 d, float t, float cover, float sc, int oct) { float2 p = d.xz / (max(d.y, 0.0) + .14) * sc; float n = fbm(float3(p + t * .015, 3 + t * .006), oct); return smoothstep(1 - cover, 1.28 - cover, n + .12) * smoothstep(.0, .10, d.y); }
static float3 k_day(float3 d, float3 zen, float3 hor, float3 sunc, float cover, constant Frame& F, constant WU& S) {
  float y = max(d.y, 0.0), sd = max(dot(d, S.sun.xyz), 0.0); float3 c = mix(hor, zen, pow(y, .55)); c += sunc * (pow(sd, 6.0) * .10 + pow(sd, 60.0) * .22 + (S.misc.w > .5 ? 0 : smoothstep(.9991, .9995, sd) * 14)); if (cover <= 0) return c; int oc = S.misc.w > .5 ? 3 : 6; float k = k_cloud(d, F.t, cover, .8, oc), k2 = k_cloud(normalize(d + S.sun.xyz * .09), F.t, cover, .8, min(oc, 4)); float3 cc = mix(hor, zen, .35) * .75 + sunc * (.16 + .55 * sat(k * 1.1 - k2 * .75 + .15)) + sunc * pow(sd, 12.0) * .4 * (1 - k); return mix(c, cc, k * .92);
}
// a.x: below 10 a seed; 10-20 a cheering crowd; 20-30 a flag, its pole along y. Leaves (17) always sway.
#define STD_DEFORM(WIND) static void wdeform(thread float3& w, thread float3& n, WV v, float4 a, constant Frame& F, constant WU& S) { float3 p = float3(v.p); if (a.x >= 20 && a.x < 30) { if (p.y > 1.9 && p.x > .02) { float x = p.x, ph = x * 4.2 - F.t * 7.5 + a.x * 40, k = x * .16; float3 z = normalize(n + float3(1e-5, 0, 0)); w += z * sin(ph + p.y * 1.3) * k; w.y -= x * x * .05; n = normalize(n + normalize(float3(w.x, 0, w.z) * 0 + cross(float3(0, 1, 0), n)) * -cos(ph) * .45); } } else if (a.x >= 10 && a.x < 20) { float q = F.t * (4.5 + fract(a.x * 7.3) * 3) + a.x * 90, e = max(0., sin(F.t * .37 + a.x * 31) + .5); w.y += max(0., sin(q)) * .16 * e * step(.35, fract(a.x * 3.7)); w.x += sin(q * .5) * .05 * p.y; } else if (uint(v.m.x) == 17) { float h = max(p.y, 0.) * (a.x < 0 ? 0. : 1.); float2 u = w.xz * .22; float g = sin(u.x + u.y * .7 + F.t * 1.3) + .6 * sin(u.x * 2.3 - u.y * 1.7 + F.t * 2.1) + .5 * sin(dot(w, float3(5.1, 3.3, 4.7)) + F.t * 5.); w.xz += float2(.8, .5) * g * (WIND) * min(h * .10, .22) * (1 + h * .02); } }
#define NO_DEFORM static void wdeform(thread float3& w, thread float3& n, WV v, float4 a, constant Frame& F, constant WU& S) {}
#define NO_SURF static void wsurf(thread Surf& s, WO in, float3 v, float D, constant Frame& F, constant WU& S, Tx T) {}
#define NO_MEDIUM static float4 medium(float3 p, constant Frame& F, constant WU& S, texture3d<float> vol) { return 0; }
