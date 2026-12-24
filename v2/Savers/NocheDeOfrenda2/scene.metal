KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = mix(float3(.20, .10, .18), float3(.016, .014, .070), smoothstep(-.03, .48, d.y)); float cv; float3 mo = k_moon(d, normalize(float3(.36, .40, -.84)), .085, float3(1.1, .90, .62), cv); float k = k_cloud(d, F.t, .38, .8, 5);
  return c + (k_stars(d, 1.6, F.t) + k_milky(d) * (.6 + F.p0.y)) * (1 - cv) * (1 - k) + mo * (1 - .6 * k) + k * mix(float3(.09, .045, .07), float3(.03, .022, .06), smoothstep(0., .4, d.y));
}
