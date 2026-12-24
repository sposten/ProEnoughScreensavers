KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  int p = int(F.p0.x + .5); float h = max(d.y, 0.); float3 s = normalize(S.sun.xyz); float sd = max(dot(d, s), 0.);
  if (p == 1) { float r = length(d.xy) / max(abs(d.z), .02), a = atan2(d.y, d.x); float z = 1.6 / max(r, .02) + F.t * 5; float3 c = .5 + .5 * cos(float3(0, 1.4, 2.6) + z * .5 + a * 2); float w = fbm(float3(cos(a) * 2, sin(a) * 2, z * .8), 4); float ln = smoothstep(.06, .0, abs(fract(z * .5) - .5) - .02) + .7 * smoothstep(.05, .0, abs(fract(a * 1.9099 + z * .12) - .5) - .015); c = c * c * w * .9 + float3(1.6, 1.1, .4) * ln * .5; return c * sat(r * 1.3) + float3(2.2, 2.0, 1.6) * exp(-r * 5); }
  float3 lo = p == 2 ? float3(.86, .72, .50) : p == 3 ? float3(.98, .80, .54) : p == 4 ? float3(.80, .52, .38) : p == 5 ? float3(.72, .42, .66) : float3(.10, .10, .18);
  float3 hi = p == 2 ? float3(.20, .40, .62) : p == 3 ? float3(.14, .38, .74) : p == 4 ? float3(.13, .18, .40) : p == 5 ? float3(.13, .17, .56) : float3(.015, .02, .06);
  float3 c = mix(lo, hi, 1 - exp(-h * 3.6)); float n = fbm(float3(d.x / (h + .18) * .7 + F.t * .01, 1, d.z / (h + .18) * .7), 5); c = mix(c, mix(lo, float3(1.05), .55), smoothstep(.50, .80, n) * smoothstep(.02, .2, h) * (p == 3 ? .25 : .75)); c += S.sunCol.rgb * (pow(sd, 700.) * 5 + pow(sd, 14.) * .07);
  if (p == 5) { float3 m = normalize(float3(.5, .36, -.8)); float a = acos(clamp(dot(d, m), -1., 1.)); c = mix(c, float3(1.0, .86, 1.0) * (.75 + .4 * fbm(d * 24, 4)), smoothstep(.20, .196, a) * .8); }
  return c;
}
