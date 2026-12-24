KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = mix(float3(.23, .11, .20), float3(.018, .016, .068), smoothstep(-.05, .5, d.y)); float cv; float3 mo = k_moon(d, normalize(float3(.40, .50, .70)), .06, float3(1.0, .96, .88), cv); float k = k_cloud(d, F.t, .40, .8, 6);
  return c + k_stars(d, 1.1, F.t) * (1 - cv) * (1 - k) + mo * (1 - .6 * k) + k * mix(float3(.10, .05, .08), float3(.03, .024, .055), smoothstep(0., .4, d.y));
}
