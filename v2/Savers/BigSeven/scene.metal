KIT_SCENE
// p0.x: storm, p0.y: dawn, p0.z: lightning
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 q = float3(d.xz / (abs(d.y) + .20) * 1.3 + F.t * float2(.035, .02), F.t * .012); float n = fbm(q, 6), m = fbm(q * 2.3 + 5, 5);
  float3 st = mix(float3(.012, .018, .034), float3(.085, .105, .15), smoothstep(.30, .78, n * .7 + m * .35)) * (1 + 5 * F.p0.z * smoothstep(.4, .8, m));
  float3 dw = k_day(d, float3(.07, .17, .42), float3(1.05, .62, .38), float3(2.6, 1.3, .55), .36, F, S);
  return mix(st, dw, F.p0.y);
}
