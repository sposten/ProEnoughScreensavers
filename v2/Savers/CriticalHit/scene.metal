KIT_SCENE
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) { return mix(float3(.05, .03, .025), float3(.018, .014, .022), smoothstep(-.1, .5, d.y)); }
