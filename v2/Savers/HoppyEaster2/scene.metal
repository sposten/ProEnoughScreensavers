KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) {
  float la = F.p0.x; float3 c = k_day(d, mix(float3(.16, .38, .84), float3(.26, .26, .66), la), mix(float3(.80, .82, .80), float3(1.15, .62, .42), la), S.sunCol.rgb * .8, .5, F, S);
  float3 ax = normalize(float3(-.3, -.25, -1)); float a = acos(clamp(dot(d, ax), -1.0, 1.0)), x = (a - .62) / .09; if (x > 0 && x < 1 && d.y > -.02) { float3 r = sat(abs(fract(1 - x * .8 + float3(0, .67, .33)) * 6 - 3) - 1); c += r * sin(x * 3.14159) * .22; } return c;
}
