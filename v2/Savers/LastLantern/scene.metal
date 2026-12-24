KIT_SCENE
// p0: dusk, night, storm, hall. p1: direction and strength of the star that went home
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  if (F.p0.w > .5) return float3(.006, .007, .011); float du = F.p0.x, ni = F.p0.y, st = F.p0.z;
  float3 zen = mix(mix(float3(.13, .29, .66), float3(.12, .10, .34), du), float3(.006, .010, .036), ni), hor = mix(mix(float3(.86, .80, .68), float3(1.25, .46, .16), du), float3(.030, .045, .110), ni);
  zen = mix(zen, float3(.040, .022, .026), st); hor = mix(hor, float3(.26, .075, .030), st);
  float3 c = k_day(d, zen, hor, S.sunCol.rgb * (1 - ni) * (1 - .7 * st), .50 + .28 * st, F, S); float k = k_cloud(d, F.t, .40 + .5 * st, .8, 5);
  if (ni > .01) { c += ni * (1 - st) * (k_stars(d, 1.5, F.t) + 1.6 * k_milky(d)) * (1 - .8 * k); }
  if (F.p1.w > .001) { float a = acos(clamp(dot(d, normalize(F.p1.xyz)), -1., 1.)); float3 r = normalize(cross(F.p1.xyz, float3(0, 1, 0))), q = normalize(cross(r, F.p1.xyz)); float x = abs(dot(d, r)), y = abs(dot(d, q)); float ray = exp(-x * 260) * exp(-y * 12) + exp(-y * 260) * exp(-x * 16);
    c += F.p1.w * (float3(5, 6, 8) * exp(-a * 160) + float3(1.1, 1.5, 2.4) * ray * step(0, dot(d, F.p1.xyz)) + float3(.16, .22, .40) * exp(-a * 9)); } return c;
}
