static void deform(thread float3& w, thread float3& n, Vtx v, float4 a, constant Frame& F) {}
static float3 material(SV in, float3 n, float3 v, float D, constant Frame& F, constant StageU& S, ShTex sh, texture2d<float> mir) { if (in.mat >= 99.5) return kitMat(in, n, v, D * .02, F, S, sh, mir); return lit(in.w, n, v, in.c.rgb, .8, .03, 1, in.pos.xy, S, sh); }
static float3 skyc(float3 d, constant Frame& F, constant StageU& S) { return float3(.10, .13, .18); }
fragment float4 glass_fs(SV in [[stage_in]]) { return 0; }
