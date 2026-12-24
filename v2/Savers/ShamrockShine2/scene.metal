KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 a = k_day(d, float3(.12, .27, .60), float3(.66, .72, .74), float3(1.5, 1.15, .7), .48, F, S), b = mix(float3(.62, .28, .24), float3(.035, .045, .17), smoothstep(-.02, .42, d.y)); float k = k_cloud(d, F.t, .42, .8, 5); b = mix(b, mix(float3(.55, .22, .20), float3(.10, .07, .16), smoothstep(0., .35, d.y)), k * .7) + k_stars(d, 1.2, F.t) * (1 - k) * smoothstep(.1, .4, d.y); return mix(a, b, F.p0.y);
}
