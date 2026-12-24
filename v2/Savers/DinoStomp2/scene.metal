KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float dusk = F.p0.x, night = F.p0.y, morn = F.p0.w; float3 zen = mix(mix(float3(.12, .30, .78), float3(.20, .13, .34), dusk), float3(.006, .010, .034), night), hor = mix(mix(mix(float3(.62, .78, .95), float3(1.05, .74, .46), morn), float3(1.10, .36, .12), dusk), float3(.030, .045, .085), night);
  float3 c = k_day(d, zen, hor, S.sunCol.rgb * (1 - night), .50, F, S); if (night > .01) { float cv; float3 mo = k_moon(d, S.sun.xyz, .055, float3(.8, .9, 1.1), cv); c += night * ((k_stars(d, 1.4, F.t) + k_milky(d, float3(.5, .3, .8)) * .8) * (1 - cv) * smoothstep(-.02, .2, d.y) + mo); } return c;
}
