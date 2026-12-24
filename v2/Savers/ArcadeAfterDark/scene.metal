KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  int p = int(F.p0.x + .5); float2 q = floor(float2(atan2(d.x, -d.z) * 40, d.y * 40)) / 40; float st = step(.993, h21(q * 91.7)) * (.5 + .5 * sin(F.t * 3 + h21(q) * 40));
  if (p == 1) { float y = floor(max(d.y, 0.) * 14) / 14; float3 c = mix(float3(.72, .30, .42), float3(.07, .13, .52), sat(y * 1.9)); float s = length(q - float2(.35, .30)); return mix(c, float3(3, 2.2, .7), step(s, .13)) + st * .5 * sat(y * 2); }
  if (p == 2) return float3(.006, .006, .03) + st * float3(.8, .9, 1.4) + float3(.10, .01, .16) * exp(-abs(d.y) * 5);
  if (p == 3) return float3(.004, .006, .02) + st * .3;
  if (p == 4) return mix(float3(.02, .01, .06), float3(.10, .02, .16), sat(.5 - d.y)) + st * float3(.5, .4, .9);
  return float3(.004, .003, .008);
}
