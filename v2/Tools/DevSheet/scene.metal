NO_DEFORM NO_SURF NO_MEDIUM
static float3 skyc(float3 d, constant Frame& F, constant WU& S) { float3 c = k_day(d, float3(.12, .26, .62), float3(.60, .66, .74), S.sunCol.rgb, .45, F, S); return d.y < 0 ? mix(c, float3(.20, .19, .18), smoothstep(0., -.05, d.y)) : c; }
