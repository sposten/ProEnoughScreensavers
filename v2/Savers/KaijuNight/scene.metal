KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float k = k_cloud(d, F.t * 2, .7, .8, 6); float3 a = mix(float3(.17, .075, .20), float3(.020, .022, .062), smoothstep(-.05, .6, d.y)) + k * mix(float3(.10, .035, .10), float3(.03, .026, .05), smoothstep(0., .5, d.y)); float3 b = k_day(d, float3(.12, .20, .44), float3(.86, .44, .30), float3(1.6, .8, .4), .4, F, S); return mix(a, b, F.p0.y);
}
