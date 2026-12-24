KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 a = k_day(d, float3(.16, .12, .26), float3(.66, .27, .12), float3(1.0, .44, .15), .52, F, S); float k = k_cloud(d, F.t * 2, .66, .8, 6); float3 b = mix(float3(.17, .12, .16), float3(.03, .035, .075), smoothstep(-.03, .5, d.y)) * (.5 + .9 * k * (1 - .6 * F.p0.w)) + F.p0.z * k * float3(.35, .5, .95) * (.3 + .7 * vnoise(d * 5 + floor(F.t * 6))); return mix(a, b, F.p0.y);
}
