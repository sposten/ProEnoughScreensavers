KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float dusk = F.p0.x, night = F.p0.y, morn = F.p0.w; float3 zen = mix(mix(float3(.26, .44, .80), float3(.26, .16, .40), dusk), float3(.008, .012, .040), night), hor = mix(mix(mix(float3(.86, .82, .90), float3(1.0, .74, .62), morn), float3(1.05, .46, .34), dusk), float3(.050, .045, .105), night);
  float3 c = k_day(d, zen, hor, S.sunCol.rgb * (1 - night), .50 + .4 * F.p0.z, F, S); if (night > .01) { float cv; float3 mo = k_moon(d, S.sun.xyz, .085, float3(1.0, .93, .85), cv); c += night * (k_stars(d, 1.1, F.t) * (1 - cv) * smoothstep(-.02, .2, d.y) + mo); } return c;
}
