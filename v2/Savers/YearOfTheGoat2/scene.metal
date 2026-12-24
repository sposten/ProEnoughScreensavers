KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = mix(float3(.24, .095, .13), float3(.016, .018, .062), smoothstep(-.05, .45, d.y)); float cv; float3 mo = k_moon(d, normalize(float3(-.42, .42, -.80)), .075, float3(1.05, .95, .78), cv); float k = k_cloud(d, F.t, .42, .8, 6);
  return c + (k_stars(d, 1.3, F.t) + k_milky(d) * .5) * (1 - cv) * (1 - k) + mo * (1 - .6 * k) + k * mix(float3(.11, .045, .05), float3(.03, .026, .05), smoothstep(0., .4, d.y));
}
