KIT_SCENE
// The sky of Mars, from thin butterscotch to breathable blue. p0.x: how much air, p0.y: night, p0.z: cloud
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float a = F.p0.x, n = F.p0.y; float3 c = k_day(d, mix(float3(.17, .075, .040), float3(.06, .19, .50), a), mix(float3(.62, .32, .16), float3(.66, .66, .62), a), mix(float3(.9, 1.0, 1.25), float3(1.7, 1.1, .6), a), F.p0.z, F, S);
  float3 st = k_stars(d, 1.6, F.t) + k_milky(d) * 1.4; return mix(c + st * .35 * (1 - a) * smoothstep(.15, .8, d.y), float3(.006, .012, .035) + float3(.03, .05, .10) * exp(-max(d.y, 0.) * 6) + st, n);
}
