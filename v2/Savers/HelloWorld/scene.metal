KIT_SCENE
// The inside of a computer case at night: a deep blue gloom, lit from the horizon, with far-off lights winking on other boards. p0.x is 1 in the room outside.
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float y = d.y; float3 c = mix(float3(.020, .060, .150), float3(.004, .006, .022), smoothstep(-.02, .55, y)) + float3(.10, .04, .16) * exp(-abs(y - .04) * 14);
  float2 u = float2(atan2(d.x, -d.z) * 26, y * 40), id = floor(u), q = fract(u) - .5; float h = h21(id), on = step(.80, h) * step(1., id.y) * step(id.y, 15.) * (.35 + .65 * step(.4, fract(h * 37 + F.t * (.1 + .4 * fract(h * 91)))));
  float3 l = fract(h * 57) < .5 ? float3(.15, .55, 1.6) : float3(1.5, .55, .10); c += l * on * smoothstep(.22, .06, length(q * float2(1., .7))) * .8; return mix(c, float3(.010, .013, .030), F.p0.x);
}
