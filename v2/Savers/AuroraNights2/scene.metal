KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float y = max(d.y, 0.0); float3 c = mix(float3(.040, .085, .115), float3(.005, .010, .034), pow(y, .45)); float cv; float3 mo = k_moon(d, S.sun.xyz, .045, float3(.85, .95, 1.15), cv);
  c += (k_stars(d, 1.8, F.t) + k_milky(d, float3(.7, .2, .5)) * .55) * (1 - cv) * smoothstep(-.02, .12, d.y); c += k_aurora(F.eye.xyz, d, F.t * 1.6, float3(.10, 1.35, .50), float3(.62, .14, 1.05)) * F.p0.x; return c + mo;
}
