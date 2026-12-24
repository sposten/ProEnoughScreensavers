KIT_SCENE
// High morning sky over a floor of cloud that rolls away for ever
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 c = k_day(d, float3(.035, .15, .50), float3(.62, .66, .74), float3(1.7, 1.2, .7), .30, F, S);
  if (d.y < .02) { float D = (F.eye.y + 95) / max(-d.y, .004); float2 q = (F.eye.xz + d.xz * D) * .010 + F.t * .006; float n = fbm(float3(q, 1), 6), m = fbm(float3(q * 2.7 + normalize(S.sun.xyz).xz * .12, 4), 5); float3 cl = mix(float3(.34, .40, .56), float3(1.05, .92, .80), smoothstep(.30, .68, n * .65 + m * .4)); c = mix(cl, float3(.62, .66, .74) * .95, smoothstep(200., 2600., D)); }
  float g = F.p0.x; if (g > 0) { float n = fbm(float3(d.xz / (abs(d.y) + .22) * 1.6 + F.t * .03, F.t * .02), 5); c = mix(c, mix(float3(.028, .036, .062), float3(.17, .19, .26), smoothstep(.3, .75, n)), g * .94); }
  return c;
}
