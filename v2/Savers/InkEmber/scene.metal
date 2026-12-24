// The sheet is periodic in both directions, so it has no edges: the landscape never ends.
struct Jet { float2 pos, vel; float radius, push; float2 pad; float4 dye; };
#define ASP (5.0 / 3.0)
constexpr sampler wr(filter::linear, mip_filter::linear, address::repeat);
static float2 wrapd(float2 d) { float2 A = float2(ASP, 1); return d - A * floor(d / A + .5); }
#define KSIZE(T) uint2 R = uint2(T.get_width(), T.get_height()); if (any(i >= R)) return; float2 px = 1.0 / float2(R), uv = (float2(i) + .5) * px; (void)uv;
#define AT(T, dx, dy) T.read(uint2((int2(i) + int2(dx, dy) + int2(R)) % int2(R)))

kernel void ink_init(texture2d<float, access::write> d [[texture(0)]], texture2d<float, access::write> v [[texture(1)]], texture2d<float, access::write> p [[texture(2)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(d) float2 q = uv * TAU; float3 z = float3(cos(q.x) * 1.2, sin(q.x) * 1.2, 0) + float3(cos(q.y), sin(q.y), cos(q.y) * .7) * .8;   // seamless start
  float a = fbm(z * 1.7, 6), b = fbm(z * 2.1 + 9, 6);
  d.write(float4(smoothstep(.45, .62, a), smoothstep(.55, .66, b), smoothstep(.68, .8, fbm(z * 2 + 20, 5)), smoothstep(.62, .7, fbm(z * 2.6 + 33, 5))) * .8, i);
  if (all(i < uint2(v.get_width(), v.get_height()))) { v.write(float4(0), i); p.write(float4(0), i); }
}
kernel void ink_advect_v(constant Frame& F [[buffer(0)]], texture2d<float> v [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(v) float2 A = float2(ASP, 1), k1 = v.sample(wr, uv, level(0)).xy, k2 = v.sample(wr, uv - k1 * F.dt * .5 / A, level(0)).xy;
  o.write(float4(v.sample(wr, uv - k2 * F.dt / A, level(0)).xy * exp(-F.dt * .22), 0, 0), i);
}
kernel void ink_curl(texture2d<float> v [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(v) o.write(float4(.5 * (AT(v, 1, 0).y - AT(v, -1, 0).y - AT(v, 0, 1).x + AT(v, 0, -1).x)), i);
}
kernel void ink_force(constant Frame& F [[buffer(0)]], constant Jet* J [[buffer(1)]], texture2d<float> v [[texture(0)]], texture2d<float> c [[texture(1)]], texture2d<float, access::write> o [[texture(2)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(v) float2 u = v.read(i).xy;
  float2 g = .5 * float2(abs(AT(c, 1, 0).r) - abs(AT(c, -1, 0).r), abs(AT(c, 0, 1).r) - abs(AT(c, 0, -1).r)); g /= length(g) + 1e-4;
  u += float2(g.y, -g.x) * c.read(i).r * 3.2 * F.dt;                      // vorticity confinement keeps the small curls alive
  float2 p = uv * float2(ASP, 1);
  for (int k = 0; k < int(F.p0.x); k++) { float2 d = wrapd(p - J[k].pos); float w = exp(-dot(d, d) / (J[k].radius * J[k].radius)); u = mix(u, J[k].vel, w * sat(length(J[k].vel) * 4) * (1 - exp(-F.dt * 16))); }
  o.write(float4(clamp(u, -4.0, 4.0), 0, 0), i);
}
kernel void ink_div(constant Frame& F [[buffer(0)]], constant Jet* J [[buffer(1)]], texture2d<float> v [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(v) float d = .5 * (AT(v, 1, 0).x - AT(v, -1, 0).x + AT(v, 0, 1).y - AT(v, 0, -1).y), s = 0; float2 p = uv * float2(ASP, 1);
  for (int k = 0; k < int(F.p0.x); k++) if (J[k].push > 0) { float2 q = wrapd(p - J[k].pos); s += J[k].push * exp(-dot(q, q) / (J[k].radius * J[k].radius)); }
  o.write(float4(d - s * px.y, 0, 0, 0), i);                              // detonations are sources: the fluid really expands
}
kernel void ink_jacobi(texture2d<float> p [[texture(0)]], texture2d<float> d [[texture(1)]], texture2d<float, access::write> o [[texture(2)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(p) o.write(float4((AT(p, 1, 0).r + AT(p, -1, 0).r + AT(p, 0, 1).r + AT(p, 0, -1).r - d.read(i).r) * .2499), i);
}
kernel void ink_project(texture2d<float> v [[texture(0)]], texture2d<float> p [[texture(1)]], texture2d<float, access::write> o [[texture(2)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(v) float2 av = .25 * (AT(v, 1, 0).xy + AT(v, -1, 0).xy + AT(v, 0, 1).xy + AT(v, 0, -1).xy); o.write(float4(mix(v.read(i).xy, av, .10) - .5 * float2(AT(p, 1, 0).r - AT(p, -1, 0).r, AT(p, 0, 1).r - AT(p, 0, -1).r), 0, 0), i);
}
static float2 trace(texture2d<float> v, float2 uv, float dt) { float2 A = float2(ASP, 1), k = v.sample(wr, uv, level(0)).xy; k = v.sample(wr, uv - k * dt * .5 / A, level(0)).xy; return uv - k * dt / A; }
kernel void ink_advect_d(constant Frame& F [[buffer(0)]], texture2d<float> d [[texture(0)]], texture2d<float> v [[texture(1)]], texture2d<float, access::write> o [[texture(2)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(d) o.write(d.sample(wr, trace(v, uv, F.dt), level(0)), i);
}
kernel void ink_correct_d(constant Frame& F [[buffer(0)]], constant Jet* J [[buffer(1)]], texture2d<float> d [[texture(0)]], texture2d<float> a [[texture(1)]], texture2d<float> v [[texture(2)]], texture2d<float, access::write> o [[texture(3)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(d) float2 b = trace(v, uv, F.dt); float4 back = a.sample(wr, trace(v, uv, -F.dt), level(0));      // MacCormack: undo the blur of advection
  float4 c = a.read(i) + .5 * (d.read(i) - back);
  float2 q = (floor(b * float2(R) - .5) + .5) * px; float4 s0 = d.sample(wr, q, level(0)), s1 = d.sample(wr, q + float2(px.x, 0), level(0)), s2 = d.sample(wr, q + float2(0, px.y), level(0)), s3 = d.sample(wr, q + px, level(0));
  c = clamp(c, min(min(s0, s1), min(s2, s3)), max(max(s0, s1), max(s2, s3)));
  float2 p = uv * float2(ASP, 1);
  for (int k = 0; k < int(F.p0.x); k++) {
    float2 e = wrapd(p - J[k].pos); float w = exp(-dot(e, e) / (J[k].radius * J[k].radius * .8)), amt = max(max(J[k].dye.x, J[k].dye.y), max(J[k].dye.z, J[k].dye.w)) * w * F.dt;
    c *= 1 - sat(amt * .8); c += J[k].dye * w * F.dt;                      // fresh pigment displaces what was there
  }
  c *= exp(-F.dt * float4(.055, .030, .20, .060)); float sum = dot(c, float4(1)); c *= sum > 1.6 ? mix(1.0, 1.6 / sum, .1) : 1; o.write(max(c, 0.0), i);
}
kernel void ink_height(texture2d<float> d [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], uint2 i [[thread_position_in_grid]]) {
  KSIZE(d) float4 c = d.read(i); float h = .55 * (1 - exp(-1.6 * c.x)) * .5 + (1 - exp(-2.4 * c.y)) * .85 + (1 - exp(-1.8 * c.z)) * .55 + (1 - exp(-2.2 * c.w)) * .7;
  o.write(float4(h), i);
}
// ------------------------------------------------------------------ look
static float HS(texture2d<float> h, float2 p, float l) { float2 u = p / float2(ASP, 1); return (h.sample(wr, u, level(l + 1.6)).r * .30 + h.sample(wr, u, level(l + 3.2)).r * .40 + h.sample(wr, u, level(l + 4.6)).r * .30) * .105; }
static float3 studio(float3 d, float2 k) {                                 // softboxes over a dark room
  float3 c = float3(.012, .018, .035) + float3(.03, .05, .10) * sat(d.y);
  float2 q = float2(d.x * k.x + d.z * k.y, -d.x * k.y + d.z * k.x) / max(d.y, .08);
  float a = smoothstep(.10, .0, abs(q.x - .75) - .16) * smoothstep(.25, .0, abs(q.y) - 1.5), b = smoothstep(.10, .0, abs(q.x + 1.05) - .10) * smoothstep(.3, .0, abs(q.y - .2) - 1.2), e = smoothstep(.45, .0, length(q - float2(-.1, -1.5)) - .22);
  c += (a * float3(7.5, 6.6, 5.4) + b * float3(2.6, 4.4, 9.0) + e * float3(9.0, 5.2, 2.2)) * step(.02, d.y);
  return c + float3(.9, .45, .2) * .16 * exp(-abs(d.y) * 5);
}
fragment float4 ink_fs(FSQ in [[stage_in]], constant Frame& F [[buffer(0)]], texture2d<float> dy [[texture(0)]], texture2d<float> h [[texture(1)]], texture2d<float> v [[texture(2)]]) {
  float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2); float3 ro = F.eye.xyz, rd = normalize(F.fwd.xyz + F.right.xyz * s.x + F.up.xyz * s.y);
  const float TOP = .19; float t0 = (TOP - ro.y) / min(rd.y, -.02), t1 = -ro.y / min(rd.y, -.02), dt = (t1 - t0) / 64, t = t0, lod = .4;
  float3 p = ro + rd * t; float pd = 0;
  for (int i = 0; i < 66; i++) { p = ro + rd * t; float d = p.y - HS(h, p.xz, 1.0); if (d < 0) { float k = pd / (pd - d); t -= dt * (1 - k); break; } pd = d; t += dt; }
  p = ro + rd * t; for (int i = 0; i < 3; i++) { float d = p.y - HS(h, p.xz, lod); t += d * .6; p = ro + rd * t; }
  float e = .0016 + t * .0006; float hc = HS(h, p.xz, lod), hx = HS(h, p.xz + float2(e, 0), lod) - HS(h, p.xz - float2(e, 0), lod), hz = HS(h, p.xz + float2(0, e), lod) - HS(h, p.xz - float2(0, e), lod);
  float3 n = normalize(float3(-hx, 2 * e, -hz));
  float4 c = dy.sample(wr, p.xz / float2(ASP, 1), level(0)); float speed = length(v.sample(wr, p.xz / float2(ASP, 1), level(0)).xy);
  float ao = sat(1 - 7.5 * (HS(h, p.xz, 5.0) - hc)) ; ao = ao * ao;
  float3 V = -rd, L = normalize(float3(F.p2.x * .7, .62, F.p2.y * .7)); float nv = sat(dot(n, V)), nl = sat(dot(n, L));
  float sh = 1; for (int i = 1; i < 9; i++) { float3 q = p + L * (.006 * i * i * .35 + .004); sh = min(sh, 1 - sat((HS(h, q.xz, 1.5) - q.y) * 55)); }
  float gold = smoothstep(.20, .34, c.y), pearl = smoothstep(.24, .42, c.w) * (1 - gold), ink = 1 - exp(-1.1 * c.x * c.x), heat = c.z;
  float3 nr = normalize(n + float3(0, 1.6 * (1 - gold), 0)), r = reflect(rd, nr); r.y = abs(r.y); float3 env = studio(r, F.p2.xy);   // only gold is mirror-sharp
  float fr = .035 + .965 * pow(1 - nv, 5.0);
  // ink: deep glossy liquid, cobalt where thick, black where bare
  float3 inkc = mix(float3(.004, .006, .014), mix(float3(.012, .09, .42), float3(.02, .30, .62), sat(speed * .8)), ink);
  float3 col = inkc * (nl * sh * 2.2 + .35) * ao + env * fr * ao;
  // pearl: pale lacquer with a thin-film sheen
  float3 film = .5 + .5 * cos(TAU * (float3(.0, .33, .60) + 1.1 * nv + hc * 9)); float3 pc = mix(float3(.50, .56, .70), film, .30);
  col = mix(col, pc * (nl * sh * 1.25 + .16) * ao + env * (fr + .05) * ao, pearl);
  // gold: polished metal
  float3 F0 = float3(1.0, .66, .26); float3 gc = env * (F0 + (1 - F0) * pow(1 - nv, 5.0)) * ao * 1.05 + F0 * F0 * float3(.55, .36, .16) * (nl * sh * .9 + .12) * ao;
  col = mix(col, gc, gold);
  // heat: glows from inside, brightest in thin fresh filaments
  float crust = sat(.5 + (HS(h, p.xz, .0) - HS(h, p.xz, 1.6)) * 260), ht = sat(heat * 1.15) * (.42 + .75 * crust); col = mix(col, float3(.010, .006, .005) + env * fr, smoothstep(.06, .30, heat)); col += (mix(float3(1.0, .07, .002), float3(1.0, .30, .02), ht) * pow(ht, 1.8) * 3.4 + float3(5.0, 2.6, .5) * pow(ht, 6.0)) * (.5 + .5 * nv);
  float gl = HS(h, p.xz, 6.0); (void)gl; float4 far = dy.sample(wr, p.xz / float2(ASP, 1) + n.xz * .02, level(0)); col += float3(1.0, .30, .05) * far.z * .30 * ao;   // heat lights its surroundings
  col *= exp(-max(t - .9, 0.0) * .55);
  return float4(min(col, 50.0), 1);
}
