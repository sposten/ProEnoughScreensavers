KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float h = max(d.y, 0.); float3 c = mix(float3(.16, .12, .30), float3(.012, .020, .085), 1 - exp(-h * 3.5)); float st = h31(floor(d * 210)); c += float3(1., .95, .85) * smoothstep(.9965, 1., st) * 1.8 * smoothstep(.02, .3, h) * (.7 + .3 * sin(F.t * 2 + st * 900));
  float3 m = normalize(float3(-.45, .40, -.80)); float a = acos(clamp(dot(d, m), -1., 1.)); c = mix(c, float3(1.9, 1.7, 1.3) * (.72 + .5 * fbm(d * 26, 4)), smoothstep(.118, .114, a)); c += float3(.30, .26, .32) * exp(-a * 5.5);
  float n = fbm(float3(d.x * 2.4 + F.t * .006, d.y * 7, d.z * 2.4), 5); c = mix(c, float3(.20, .16, .32) + float3(.5, .4, .3) * exp(-a * 4), smoothstep(.52, .78, n) * .65 * smoothstep(.0, .12, h)); return c;
}
