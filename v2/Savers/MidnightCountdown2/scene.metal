KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = mix(float3(.22, .12, .17), float3(.018, .018, .060), smoothstep(-.05, .55, d.y)); float k = k_cloud(d, F.t, .45, .8, 6); return c + k_stars(d, .7, F.t) * (1 - k) + k * mix(float3(.12, .065, .08), float3(.035, .028, .055), smoothstep(0., .5, d.y));
}
