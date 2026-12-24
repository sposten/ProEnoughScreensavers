KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  if (F.p0.x > .5) return float3(.02, .014, .012); float3 c = mix(float3(.10, .11, .22), float3(.010, .018, .070), smoothstep(-.03, .5, d.y)); float cv; float3 mo = k_moon(d, normalize(float3(.62, .52, -.58)), .05, float3(.95, .96, 1.05), cv); float k = k_cloud(d, F.t, .30, .7, 5);
  return c + (k_stars(d, 1.7, F.t) + k_milky(d) * .9) * (1 - cv) * (1 - k) + mo * (1 - .5 * k) + k * float3(.03, .034, .062);
}
