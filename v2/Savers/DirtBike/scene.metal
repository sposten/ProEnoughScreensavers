STD_DEFORM(.55 + S.w2.x) NO_MEDIUM
static void wsurf(thread Surf& s, WO in, float3 v, float D, constant Frame& F, constant WU& S, Tx T) {
  if (in.mat == 100) {   // the ground: dirt track, worn verge, grass. extra: how much grass
    float g = in.m.w; Det d = tri(T.det, in.w, s.n, 3, 1.15), e = flat2(T.det, in.w.xz * float2(.8, -.6) + in.w.zx * float2(.6, .8), 0, .16), b = flat2(T.det, in.w.xz, 9, .021), m = flat2(T.det, in.w.xz, 8, .5), f = flat2(T.det, in.w.xz, 9, .13); float nf = exp(-D * .03);
    float k = smoothstep(.35, .62, g + (f.h - .5) * .35 + (m.h - .5) * .25), damp = sat(S.w2.y + (b.v - .5) * 1.3) * (1 - k);
    float3 dirt = in.c.rgb * (.62 + .5 * d.h) * (.55 + .8 * e.h) * (.72 + .55 * b.v) * mix(1.0, .5, damp), gr = mix(float3(.105, .135, .035), float3(.27, .215, .085), smoothstep(.3, .75, b.v + (f.v - .5) * .6)) * (.35 + .95 * m.h) * (.75 + .5 * e.h);
    s.alb = mix(dirt, gr, k); s.rough = mix(mix(.95, .5, damp), .95, k); s.n = bend(s.n, mix(d.g * nf * .55 + e.g * .9, m.g * .9 * nf, k), .85); s.ao *= .55 + .5 * mix(d.h, m.h, k); s.sheen = k * .7; s.sss = k * .3; }
}
static float3 skyc(float3 d, constant Frame& F, constant WU& S) { float3 c = k_day(d, S.w0.rgb, S.w1.rgb, S.sunCol.rgb, S.w1.w, F, S); float st = sat(1 - S.w1.b * 3.2); if (st > 0 && S.misc.w < .5) c += k_stars(d, 1., F.t) * st * smoothstep(.05, .4, d.y); return mix(c, S.fogCol.rgb, smoothstep(.05, -.01, d.y) * .9); }
