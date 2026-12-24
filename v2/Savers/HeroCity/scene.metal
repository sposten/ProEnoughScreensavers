KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float e = sat(d.y * 1.6 + .05); float3 day = mix(float3(.50, .78, 1.0), float3(.05, .26, .80), e), dusk = mix(float3(1.0, .48, .18), float3(.30, .10, .46), sat(e * 1.4)); float3 c = mix(day, dusk, F.p0.y);
  float k = smoothstep(.50, .53, fbm(float3(d.x * 3 + F.t * .01, d.y * 7, d.z * 3), 4)); c = mix(c, mix(float3(1.0), float3(1.0, .72, .40), F.p0.y), k * smoothstep(.02, .15, d.y) * .9);
  float a = atan2(d.x, -d.z), ry = step(0., sin(a * 26 + F.t * .15)); c = mix(c, c * float3(1.25, 1.12, .8), ry * .5 * smoothstep(.9, .1, d.y) * F.p0.y); return c + F.p0.z * float3(1.5, .9, .2);
}
