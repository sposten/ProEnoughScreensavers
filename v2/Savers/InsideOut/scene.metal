KIT_SCENE
// Seen through the long windows: stars, a sun and a banded planet, wheeling past as the station turns (p0.x: its angle)
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float a = F.p0.x; d.xy = float2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a)); float3 c = k_stars(d, 2.2, F.t) * 1.4 + 2.4 * k_milky(d);
  float3 P = normalize(float3(.9, .3, -.25)); float b = dot(d, P), R = .42, disc = b * b - (1 - R * R);
  if (b > 0 && disc > 0) { float3 n = normalize(d * (b - sqrt(disc)) - P); float l = sat(dot(n, normalize(float3(-.4, .8, .5)))); float y = dot(n, normalize(float3(.3, 1, .2))); float w = fbm(float3(y * 9, atan2(n.z, n.x) * 1.5, 1), 5); float3 g = mix(float3(.75, .50, .30), float3(.95, .86, .70), .5 + .5 * sin(y * 26 + w * 5)); c = g * (l * 1.3 + .01) + float3(.3, .5, 1) * pow(1 - sat(-dot(n, d)), 4) * l; }
  float s = acos(clamp(dot(d, normalize(float3(-.6, .8, .1))), -1., 1.)); return c + float3(9, 8, 6.5) * smoothstep(.030, .024, s) + float3(.5, .4, .28) * exp(-s * 7);
}
