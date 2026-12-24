KIT_SCENE
// Deep space painted by a telescope: folded clouds of blue, violet and amber gas, dark lanes, and stars of every size. p0.x: how much gas, p0.y: 0 cool to 1 warm.
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float3 q = d * 1.7 + float3(2, 5, 1), w = float3(fbm(q, 5), fbm(q + 7.3, 5), fbm(q - 4.1, 5)); float n = fbm(q + 1.9 * w, 6), m = fbm(q * 2.1 - 1.4 * w + 3, 6), dust = smoothstep(.44, .68, fbm(q * 1.5 + 2.2 * w.zxy + 9, 6));
  float3 cool = mix(float3(.04, .12, .42), float3(.34, .10, .48), smoothstep(.35, .65, w.x)), warm = mix(float3(.10, .30, .44), float3(.95, .36, .10), smoothstep(.38, .62, w.x)); float3 gas = mix(cool, warm, F.p0.y);
  float3 c = gas * pow(smoothstep(.36, .80, n), 1.6) * 1.5 + mix(float3(.5, .7, 1.), float3(1., .8, .5), F.p0.y) * pow(smoothstep(.56, .80, n * .6 + m * .5), 3.) * .9; c *= F.p0.x * (1 - .82 * dust);
  float3 st = k_stars(d, 2.4, F.t) * 1.2; float3 g = d * 34, id = floor(g); float h = h31(id); float3 o = fract(g) - .5 - .5 * (float3(h31(id + 3), h31(id + 5), h31(id + 9)) - .5); float r = length(o), big = step(.988, h); st += big * (smoothstep(.10, .02, r) * 5. + exp(-r * 16) * .5) * mix(float3(.6, .8, 1.5), float3(1.5, .9, .5), fract(h * 531)); return c + st * (1 - .6 * dust * F.p0.x);
}
