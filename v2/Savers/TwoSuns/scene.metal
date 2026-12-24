KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  if (F.p0.y > .5) { float k = pow(sat(fbm(d * 2.2 + 3, 6) * 1.5 - .45), 2.0), j = fbm(d * 3.1 + 9, 5); float3 c = mix(float3(.004, .005, .012), mix(float3(.26, .07, .04), float3(.03, .12, .20), smoothstep(.35, .65, j)), k * .8); float st = h31(floor(d * 260)); return c + float3(1., .95, .9) * smoothstep(.9972, 1., st) * 1.6 + S.sunCol.rgb * pow(sat(dot(d, S.sun.xyz)), 900.) * 4; }
  float low = F.p0.x, h = max(d.y, 0.0); float3 c = mix(mix(float3(.88, .66, .44), float3(1.05, .40, .13), low), mix(float3(.16, .32, .62), float3(.12, .075, .24), low), 1 - exp(-h * mix(4.2, 5.4, low)));
  float ck = fbm(float3(d.x * 2.2 + F.t * .004, d.y * 14, d.z * 2.2), 5); c = mix(c, mix(float3(1.0, .84, .66), float3(1.5, .46, .20), low), smoothstep(.52, .78, ck) * smoothstep(.0, .12, h) * (1 - smoothstep(.3, .6, h)) * .6);
  float3 a = S.sun.xyz, b = normalize(a + float3(.17, .065, .02)); float pa = acos(clamp(dot(d, a), -1., 1.)), pb = acos(clamp(dot(d, b), -1., 1.)); float3 ca = mix(float3(5, 4.2, 3), float3(5, 1.9, .45), low), cb = mix(float3(4.6, 3.4, 2.2), float3(4, .9, .22), low);
  c += ca * (smoothstep(.052, .048, pa) + .10 * exp(-pa * 9)) + cb * (smoothstep(.030, .027, pb) + .05 * exp(-pb * 14)); return c;
}
