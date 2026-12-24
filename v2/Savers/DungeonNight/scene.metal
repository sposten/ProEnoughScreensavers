KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) { float k = fbm(d * 3 + F.t * .01, 5); return mix(float3(.010, .007, .020), float3(.075, .025, .105), k * k) + float3(.9, .9, 1.) * smoothstep(.9975, 1., h31(floor(d * 210))) * .5; }
