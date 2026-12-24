KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  if (F.p0.x > .5) return float3(.02, .015, .012); float3 c = mix(float3(.085, .13, .27), float3(.012, .024, .080), smoothstep(-.02, .5, d.y)); float cv; float3 mo = k_moon(d, S.sun.xyz, .115, float3(1.0, .97, .86), cv); float k = k_cloud(d, F.t, .28, .7, 5);
  return c + (k_stars(d, 1.5, F.t) + k_milky(d) * .5) * (1 - cv) * (1 - k) + mo * (1 - .5 * k) + k * float3(.035, .048, .085);
}
