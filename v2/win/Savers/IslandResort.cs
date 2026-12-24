// Island Resort, ported from Savers/IslandResort/Scene.swift. A drone's day at a lagoon hideaway.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace Saver2
{
    sealed class SaverScene : Scene
    {
        const float Cycle = 160, EXT = 1100, Axis = 0.61f, D = M.PI / 180; const int N = 1024;
        readonly Stage st; readonly Tex hmap; readonly Prog water; readonly Group boats, dolphins; readonly FrameU f = new FrameU();
        readonly List<Lamp> villas = new List<Lamp>(); readonly List<F3> torches = new List<F3>();       // villas: position and a random number
        public override int MaxPixels { get { return g.Weak ? 1100000 : 3400000; } }

        static F3 V(float x, float y, float z) { return new F3(x, y, z); }
        static F4 A(float x) { return new F4(x, 0, 0, 0); }
        static float q2(float p, float r) { float s = M.Sin(p * 127.1f + r * 311.7f) * 43758.5453f; return s - M.Floor(s); }
        static float n2(float x, float y) { float i = M.Floor(x), j = M.Floor(y), u = x - i, v = y - j, a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v); return M.Mix(M.Mix(q2(i, j), q2(i + 1, j), a), M.Mix(q2(i, j + 1), q2(i + 1, j + 1), a), b); }
        static float fb(float x, float y, int n) { float s = 0, a = 0.5f, p = x, q = y; for (int i = 0; i < n; i++) { s += a * n2(p, q); float t = p * 1.6f + q * 1.2f; q = q * 1.6f - p * 1.2f + 3.1f; p = t; a *= 0.5f; } return s; }
        static float L2(float x, float y) { return M.Sqrt(x * x + y * y); }
        static float Rim(float a) { return 150 * (1 + 0.15f * M.Sin(2 * a + 1.2f) + 0.09f * M.Sin(3 * a + 0.4f) + 0.035f * M.Sin(7 * a)); }
        static float Ground(float x, float z)
        {
            float r = L2(x, z), a = (float)Math.Atan2(z, x), R = Rim(a) + 9 * (fb(x * 0.03f, z * 0.03f, 3) - 0.45f), d = R - r;      // d > 0: on land
            if (d > 0)
            {
                float inl = M.Smooth(16, 125, d), px = x + 26, pz = z + 22, pr = L2(px, pz), an = (float)Math.Atan2(pz, px), flute = 1 + 0.16f * M.Sin(an * 9 + 5 * fb(x * 0.02f, z * 0.02f, 3)) * M.Smooth(8, 40, pr);
                float pk = M.Max(M.Pow(M.Max(0, 1 - pr * flute / 132), 1.5f) * 112 + 6 * M.Smooth(26, 8, pr), M.Max(M.Pow(M.Max(0, 1 - L2(x - 34, z + 62) / 74), 1.3f) * 58, M.Pow(M.Max(0, 1 - L2(x + 84, z - 34) / 66), 1.3f) * 46)), rid = 1 - M.Abs(2 * fb(x * 0.018f + 5, z * 0.018f, 5) - 0.95f) * 1.5f;
                return 0.05f + 0.085f * M.Min(d, 18) + 2.2f * M.Smooth(14, 40, d) + pk * (0.55f + 0.55f * rid) * inl + 9 * inl * fb(x * 0.03f, z * 0.03f, 4) * M.Smooth(25, 70, d);
            }
            float o = -d, coral = fb(x * 0.045f, z * 0.045f, 4), bed = M.Max(-0.10f * o, -2.6f - 1.2f * coral), reef = R + 165 + 26 * (fb(x * 0.012f + 9, z * 0.012f, 3) - 0.5f) - r, crest = M.Exp(-reef * reef / 260) * 2.4f;
            return reef > 0 ? bed + crest + 1.1f * M.Smooth(0.55f, 0.75f, coral) * M.Smooth(20, 60, o) : -1.1f + 0.24f * reef * (1 + M.Smooth(0, 60, -reef)) - 0.3f;
        }
        static F3 Jet(float u) { F3 d = V(M.Cos(Axis), 0, M.Sin(Axis)), s = V(-d.z, 0, d.x); float R = Rim(Axis) - 6; return d * (R + u * 105) + s * (62 * u * u) + V(0, 1.75f, 0); }
        static readonly float[] Sides = { -1, 1 };

        static void Thatch(Mesh m, float hx, float hz, float y0, float h)
        {
            for (int l = 0; l < 4; l++)
            {
                float t = l / 4f, u = (l + 1) / 4f + 0.05f, a = 1 - t, b = M.Max(0, 1 - u), v = 1 - 0.07f * l; m.Paint(0.34f * v, 0.25f * v, 0.14f * v, 7);
                F3 P(float k, float yy, float sx, float sz) { return V(sx * (hx * k + hz * 0.10f * (1 - k)), y0 + yy, sz * hz * k); }
                float ya = h * M.Pow(t, 0.86f), yb = h * M.Pow(M.Min(1, u), 0.86f);
                m.Quad(P(a, ya, -1, 1), P(a, ya, 1, 1), P(b, yb, 1, 1), P(b, yb, -1, 1)); m.Quad(P(a, ya, 1, -1), P(a, ya, -1, -1), P(b, yb, -1, -1), P(b, yb, 1, -1)); m.Quad(P(a, ya, 1, 1), P(a, ya, 1, -1), P(b, yb, 1, -1), P(b, yb, 1, 1));
                m.Quad(P(a, ya, -1, -1), P(a, ya, -1, 1), P(b, yb, -1, 1), P(b, yb, -1, -1)); m.Quad(P(a, ya, 1, 1), P(a, ya, -1, 1), P(a, ya, -1, -1), P(a, ya, 1, -1));
            }
        }

        public SaverScene(Gfx g) : base(g)
        {
            st = new Stage(g) { useMirror = true }; water = g.Program("sea_vs", "sea_fs");
            float[] hm = new float[N * N]; System.Threading.Tasks.Parallel.For(0, N, j => { for (int i = 0; i < N; i++) hm[j * N + i] = Ground((i / (float)(N - 1) - 0.5f) * EXT, (j / (float)(N - 1) - 0.5f) * EXT); });
            hmap = g.Texture(N, N, GL.R16F); g.Bind(0, hmap); GCHandle pin = GCHandle.Alloc(hm, GCHandleType.Pinned); GL.TexImage2D(GL.TEXTURE_2D, 0, (int)GL.R16F, N, N, 0, GL.RED, GL.FLOAT, pin.AddrOfPinnedObject()); pin.Free();
            Mesh m = new Mesh(); m.Paint(1, 1, 1, 1); m.Field(-215, 215, -215, 215, 250, 250, Ground); st.Add(m);
            Rng r = new Rng(11);
            // palms
            Mesh[] pal = new Mesh[3];
            for (int k = 0; k < 3; k++)
            {
                m = new Mesh(); float bend = 1.2f + k * 1.1f, H = 8 + k * 1.6f; F3 c(float t) { return V(bend * t * t, H * t, 0); }
                m.Paint(0.30f, 0.23f, 0.16f, 2); for (int i = 0; i < 9; i++) { float a = i / 9f; m.Rod(c(a), c(a + 1f / 9), 0.21f - 0.09f * a + (i == 0 ? 0.08f : 0), 0.19f - 0.09f * a, 7); }
                for (int i = 0; i < 15; i++)
                {
                    float a = i * 2.4f, up = 0.35f + 0.75f * i / 15, L = r.F(3.0f, 3.9f); F3 d = V(M.Cos(a), 0, M.Sin(a)), s = V(-M.Sin(a), 0, M.Cos(a)); F3 q(float t) { return c(1) + d * (L * t * (1 - 0.18f * t)) + V(0, L * (up * t - 0.95f * t * t), 0); }
                    float v = r.F(0.75f, 1.25f);
                    for (int j = 0; j < 13; j++) { float t = (j + 0.7f) / 13.6f, w = 0.95f * M.Pow(M.Sin(M.Min(1, t * 0.86f + 0.13f) * M.PI), 0.6f), h = 0.055f; m.Paint(0.10f * v * (1 + 0.5f * t), 0.20f * v, 0.045f * v, 3, 0.3f + 0.7f * t); foreach (float e in new[] { 1f, -1f }) m.Tri(q(t - h), q(t + h), q(M.Min(1, t + 0.09f)) + s * (e * w * 0.8f) - V(0, 0.28f * w, 0)); }
                }
                m.Paint(0.20f, 0.13f, 0.06f, 2); for (int i = 0; i < 5; i++) { float a = i * 1.26f; m.Ball(0.17f, c(1) + V(M.Cos(a) * 0.26f, -0.22f, M.Sin(a) * 0.26f), 6); }
                pal[k] = m;
            }
            List<Inst>[] pi = { new List<Inst>(), new List<Inst>(), new List<Inst>() }; int tries = 0;
            while (pi[0].Count + pi[1].Count + pi[2].Count < 620 && tries < 90000)
            {
                tries++; float a = r.F(0, 6.283f), d = r.F(3, 62) * r.F(0.3f, 1), R = Rim(a) - d, x = M.Cos(a) * R, z = M.Sin(a) * R, y = Ground(x, z); if (y < 1.0f || y > 11) continue;
                float da = M.Abs((float)Math.Atan2(M.Sin(a - Axis), M.Cos(a - Axis))); if (da < 0.30f && d < 60 && r.F() < (da < 0.2f ? 0.86f : 0.55f)) continue; if (da < 0.035f) continue;
                int k = r.I(3); float turn = -a + r.F(-0.8f, 0.8f), size = r.F(0.75f, 1.25f); pi[k].Add(new Inst(X.Mul(X.T(x, y - 0.1f, z), X.RY(turn), X.S(size)), A(r.F())));
            }
            for (int k = 0; k < 3; k++) st.Add(pal[k], pi[k]);
            // jungle canopy: lumpy crowns packed over the slopes
            Rng r0 = r; List<Inst> ji = new List<Inst>();
            for (int k = 0; k < 26000; k++)
            {
                float x = r.F(-150, 150), z = r.F(-150, 150), y = Ground(x, z); if (y < 6.5f) continue; float e = L2(Ground(x + 2, z) - Ground(x - 2, z), Ground(x, z + 2) - Ground(x, z - 2)) / 4; if (e > 2.1f || (y > 88 && r.F() < 0.6f)) continue; if (ji.Count > 7500) break;
                float turn = r.F(0, 6.28f), sx = r.F(0.9f, 2.0f), sy = r.F(0.9f, 1.9f), sz = r.F(0.9f, 2.0f); ji.Add(new Inst(X.Mul(X.T(x, y + 0.4f, z), X.RY(turn), X.S(sx, sy, sz)), A(r.F())));
            }
            Mesh Crown(int rows, int seg)
            {
                Rng q0 = r0; Mesh o = new Mesh();
                for (int i = 0; i < 7; i++)
                {
                    float a = i * 2.4f, q = i == 0 ? 0 : 1.35f, v = q0.F(0.7f, 1.25f); int n = i; o.Paint(0.075f * v, 0.15f * v, 0.04f * v, 4); F3 c = V(M.Cos(a) * q, i == 0 ? 1.0f : q0.F(0, 0.8f), M.Sin(a) * q); float R = q0.F(1.1f, 1.6f);
                    F2[] pr = new F2[rows + 1]; for (int k = 0; k <= rows; k++) { float b = k / (float)rows * M.PI - M.PI / 2; pr[k] = new F2(M.Cos(b) * R, M.Sin(b) * R * 0.8f); }
                    o.With(X.T(c), () => o.Lathe(pr, seg, (an, y) => 1 + 0.17f * M.Sin(an * 4 + y * 5 + n) + 0.10f * M.Sin(an * 7 - y * 8)));
                }
                return o;
            }
            Group jungle = st.Add(Crown(6, 11), ji); jungle.low = st.Add(Crown(3, 6), new List<Inst>()); jungle.lowAt = 70;
            // boardwalk
            m = new Mesh(); const int nJ = 120;
            for (int i = 0; i < nJ; i++)
            {
                F3 a = Jet(i / (float)nJ), b = Jet((i + 1) / (float)nJ), d = M.Norm(b - a); float l = X.Len(b - a), v = r.F(0.8f, 1.15f); int k = i;
                m.With(X.Facing((a + b) * 0.5f, d), () =>
                {
                    m.Paint(0.36f * v, 0.25f * v, 0.16f * v, 5); m.Box(V(2.3f, 0.10f, l * 0.93f)); m.Paint(0.25f, 0.17f, 0.11f, 5); foreach (float s in Sides) m.Box(V(0.07f, 0.07f, l * 1.02f), V(s * 1.12f, 0.85f, 0));
                    if (k % 4 == 0) foreach (float s in Sides) m.Rod(V(s * 1.12f, -5, 0), V(s * 1.12f, 0.95f, 0), 0.09f, 0.09f, 6);
                    if (k % 8 == 4) foreach (float s in Sides) { m.Paint(3.2f, 1.75f, 0.65f, 6); m.Box(V(0.13f, 0.17f, 0.13f), V(s * 1.12f, 1.03f, 0)); }
                });
            }
            st.Add(m);
            // overwater villas
            m = new Mesh(); m.Paint(0.40f, 0.28f, 0.18f, 5); m.Box(V(9, 0.18f, 11), V(0, 0, -1)); foreach (float x in new[] { -4f, 0, 4 }) foreach (float z in new[] { -6f, -1, 4 }) m.Rod(V(x, -6, z), V(x, 0, z), 0.14f, 0.14f, 7);
            m.Paint(0.46f, 0.33f, 0.21f, 5); m.Box(V(6.6f, 2.7f, 6), V(0, 1.42f, 0.6f)); m.Paint(3.0f, 1.75f, 0.75f, 6); m.Box(V(4.8f, 1.9f, 0.06f), V(0, 1.25f, -2.42f)); foreach (float s in Sides) m.Box(V(0.06f, 1.3f, 3.2f), V(s * 3.32f, 1.5f, 0.4f));
            m.Paint(0.24f, 0.16f, 0.10f, 5); for (int i = 0; i < 5; i++) m.Box(V(0.09f, 2.0f, 0.10f), V(-2.4f + i * 1.2f, 1.25f, -2.44f)); for (int i = 0; i < 4; i++) foreach (float s in Sides) m.Box(V(0.10f, 1.4f, 0.08f), V(s * 3.33f, 1.5f, -1.2f + i * 1.06f));
            foreach (float x in new[] { -4f, 4 }) m.Rod(V(x, 0, -3.6f), V(x, 2.8f, -3.6f), 0.09f, 0.09f, 6); Thatch(m, 5.0f, 5.4f, 2.65f, 3.7f);
            m.Paint(0.02f, 0.32f, 0.38f, 8); m.Box(V(2.6f, 0.12f, 2.6f), V(-2.6f, 0.08f, -4.9f)); m.Paint(0.62f, 0.58f, 0.50f, 5); m.Box(V(2.9f, 0.16f, 0.15f), V(-2.6f, 0.09f, -3.55f)); m.Paint(0.92f, 0.90f, 0.86f, 5);
            foreach (float x in new[] { 1.4f, 3.0f }) m.With(X.T(x, 0.36f, -5), () => { m.Box(V(0.8f, 0.12f, 1.5f)); m.With(M.Mul(X.T(0, 0.28f, 0.9f), X.RX(0.8f)), () => m.Box(V(0.8f, 0.1f, 0.9f))); });
            m.Paint(0.35f, 0.25f, 0.16f, 5); for (int i = 0; i < 6; i++) m.Box(V(1.1f, 0.07f, 0.3f), V(3.6f, -0.3f - i * 0.32f, -6.6f - i * 0.3f));
            List<Inst> vi = new List<Inst>(), plank = new List<Inst>();
            for (int i = 0; i < 14; i++)
            {
                float u = 0.26f + 0.74f * (i / 2) / 6.0f; F3 p = Jet(u), d = M.Norm(Jet(u + 0.01f) - Jet(u - 0.01f)), s = V(-d.z, 0, d.x) * (i % 2 == 0 ? 1 : -1), c = p + s * 9.6f - V(0, 0.15f, 0);
                vi.Add(new Inst(X.Facing(c, s), A(X.Hash1(i)))); villas.Add(new Lamp(c, X.Hash1(i), c)); plank.Add(new Inst(X.Facing(p + s * 2.8f, d)));
            }
            F3 ed = M.Norm(Jet(1) - Jet(0.98f)), ec = Jet(1) + ed * 5.5f; vi.Add(new Inst(M.Mul(X.Facing(ec, ed), X.S(1.12f)))); villas.Add(new Lamp(ec, 0.2f, ec)); st.Add(m, vi);
            m = new Mesh(); m.Paint(0.36f, 0.25f, 0.16f, 5); m.Box(V(3.4f, 0.12f, 1.3f)); st.Add(m, plank);
            // the lodge, its pool, the beach
            F3 dir = V(M.Cos(Axis), 0, M.Sin(Axis)), side = V(-dir.z, 0, dir.x); float R0 = Rim(Axis);
            m = new Mesh(); m.Paint(0.50f, 0.38f, 0.26f, 5); m.Box(V(24, 1.2f, 13)); for (int i = 0; i < 7; i++) foreach (float s in Sides) m.Rod(V(-11 + i * 3.66f, 0, s * 5.8f), V(-11 + i * 3.66f, 5, s * 5.8f), 0.2f, 0.17f, 8);
            m.Paint(2.6f, 1.45f, 0.6f, 6); m.Box(V(19, 3.2f, 0.1f), V(0, 2.4f, -2.5f)); m.Paint(0.3f, 0.2f, 0.13f, 5); for (int i = 0; i < 11; i++) m.Box(V(0.16f, 3.4f, 0.2f), V(-9.5f + i * 1.9f, 2.4f, -2.55f)); m.Box(V(20, 3.4f, 5), V(0, 2.4f, 0.3f)); Thatch(m, 14.5f, 9, 4.7f, 7.5f);
            F3 lc = dir * (R0 - 40), l1 = lc + side * 34, l2 = lc - side * 33;
            F3 h1 = l1 - dir * 6 + V(0, Ground(l1.x, l1.z) + 0.3f, 0), h2 = l2 - dir * 3 + V(0, Ground(l2.x, l2.z) + 0.3f, 0);
            st.Add(m, new List<Inst> { new Inst(X.Facing(V(lc.x, Ground(lc.x, lc.z) + 0.4f, lc.z), dir)), new Inst(M.Mul(X.Facing(h1, dir), X.S(0.62f))), new Inst(M.Mul(X.Facing(h2, dir), X.S(0.62f))) });
            m = new Mesh(); F3 pc = dir * (R0 - 24);
            m.With(X.Facing(V(pc.x, Ground(pc.x, pc.z) + 0.25f, pc.z), dir), () => { m.Paint(0.66f, 0.60f, 0.50f, 5); m.Box(V(27, 0.9f, 10), V(0, -0.2f, 0)); m.Paint(0.02f, 0.34f, 0.42f, 8); m.Box(V(24, 0.1f, 7.2f), V(0, 0.26f, -0.6f)); m.Paint(0.3f, 1.5f, 1.9f, 6); for (int i = 0; i < 8; i++) m.Box(V(0.25f, 0.05f, 0.25f), V(-11 + i * 3.1f, 0.32f, 2.7f)); });
            st.Add(m);
            m = new Mesh(); m.Paint(0.85f, 0.82f, 0.76f, 9); m.Rod(V(0, 0, 0), V(0, 2.6f, 0), 0.05f, 0.05f, 6);
            for (int i = 0; i < 10; i++) { float a = i / 10f * 6.283f, b = (i + 1) / 10f * 6.283f; if (i % 2 == 0) m.Paint(0.90f, 0.88f, 0.84f, 9); else m.Paint(0.10f, 0.30f, 0.55f, 9); F3 p = V(M.Cos(a) * 1.7f, 2.05f, M.Sin(a) * 1.7f), q = V(M.Cos(b) * 1.7f, 2.05f, M.Sin(b) * 1.7f); m.Tri(V(0, 2.75f, 0), q, p); m.Tri(V(0, 2.70f, 0), p, q); }
            m.Paint(0.92f, 0.9f, 0.85f, 9); foreach (float s in Sides) { m.Box(V(0.62f, 0.14f, 1.7f), V(s * 0.8f, 0.32f, 0.5f)); m.With(M.Mul(X.T(s * 0.8f, 0.5f, -0.5f), X.RX(-0.7f)), () => m.Box(V(0.62f, 0.1f, 0.8f))); }
            List<Inst> ui = new List<Inst>();
            for (int i = -13; i <= 13; i++) if (i != 0) for (int row = 0; row < 2; row++) { float a = Axis + i * 0.036f + row * 0.015f, q = Rim(a) - 11 - row * 5.5f, x = M.Cos(a) * q, z = M.Sin(a) * q, y = Ground(x, z); if (y < 0.45f || y > 4) continue; ui.Add(new Inst(X.Facing(V(x, y, z), V(-M.Cos(a), 0, -M.Sin(a))), A(X.Hash1(i * 3 + row)))); }
            st.Add(m, ui);
            m = new Mesh(); m.Paint(0.25f, 0.17f, 0.1f, 5); m.Rod(V(0, 0, 0), V(0, 1.9f, 0), 0.06f, 0.05f, 6); m.Paint(7, 2.9f, 0.6f, 6); m.Lathe(new[] { new F2(0.02f, 1.9f), new F2(0.13f, 2.05f), new F2(0.09f, 2.3f), new F2(0, 2.55f) }, 7);
            List<Inst> ti = new List<Inst>(); for (int i = -9; i <= 9; i++) { float a = Axis + i * 0.05f + 0.02f, q = Rim(a) - 16, x = M.Cos(a) * q, z = M.Sin(a) * q, y = Ground(x, z); if (y > 0.4f && y < 5) { torches.Add(V(x, y, z)); ti.Add(new Inst(X.T(x, y, z))); } }
            st.Add(m, ti);
            // catamarans and dolphins
            m = new Mesh(); foreach (float s in Sides) { m.Paint(0.88f, 0.88f, 0.90f, 9); m.With(M.Mul(X.T(s * 2.1f, 0.35f, 0), X.RX(-M.PI / 2)), () => m.Lathe(new[] { new F2(0, -5), new F2(0.42f, -4.4f), new F2(0.55f, -1), new F2(0.5f, 2.5f), new F2(0.2f, 5), new F2(0, 5.6f) }, 10)); }
            m.Paint(0.80f, 0.78f, 0.74f, 9); m.Box(V(4.3f, 0.18f, 4.5f), V(0, 0.85f, 0.6f)); m.Box(V(3.2f, 1.1f, 2.6f), V(0, 1.4f, 0.9f)); m.Paint(2.6f, 1.6f, 0.8f, 6); m.Box(V(2.7f, 0.4f, 2.7f), V(0, 1.5f, 0.9f)); m.Paint(0.5f, 0.5f, 0.52f, 9); m.Rod(V(0, 0.9f, -0.6f), V(0, 14, -0.6f), 0.08f, 0.05f, 6);
            F3 sl(float t, float u) { return V(0.9f * M.Sin(u * 3) * (1 - t) * 0.9f, 2.4f + 11 * t, -0.5f + u * 5.2f * (1 - M.Pow(t, 1.5f))); }
            F3 jb(float t, float u) { return V(0.7f * M.Sin(u * 3) * (1 - t), 1.6f + 10.5f * t, -5 + 4.3f * t + u * 3.9f * (1 - t)); }
            for (int i = 0; i < 9; i++) { float a = i / 9f, b = (i + 1) / 9f; m.Paint(0.93f, 0.92f, 0.88f, 9, 0, 1); for (int j = 0; j < 4; j++) { float u = j / 4f, w = u + 0.25f; m.Quad(sl(a, u), sl(a, w), sl(b, w), sl(b, u)); m.Quad(sl(a, w), sl(a, u), sl(b, u), sl(b, w)); } m.Quad(jb(a, 0), jb(a, 1), jb(b, 1), jb(b, 0)); m.Quad(jb(a, 1), jb(a, 0), jb(b, 0), jb(b, 1)); }
            boats = st.Add(m, new List<Inst>());
            m = new Mesh(); m.Paint(0.17f, 0.21f, 0.27f, 9); m.With(X.RX(-M.PI / 2), () => m.Lathe(new[] { new F2(0, -1.3f), new F2(0.05f, -1.1f), new F2(0.16f, -0.6f), new F2(0.24f, 0), new F2(0.21f, 0.5f), new F2(0.11f, 0.85f), new F2(0.05f, 1.05f), new F2(0, 1.15f) }, 12));
            void Both(F3 a, F3 b, F3 c) { m.Tri(a, b, c); m.Tri(c, b, a); }
            Both(V(0, 0.18f, -0.12f), V(0, 0.5f, 0.28f), V(0, 0.16f, 0.3f)); foreach (float s in Sides) { Both(V(0, 0, 1.2f), V(s * 0.42f, 0, 1.5f), V(0, 0, 1.4f)); Both(V(s * 0.2f, -0.08f, -0.35f), V(s * 0.55f, -0.25f, 0.05f), V(s * 0.2f, -0.1f, -0.05f)); }
            dolphins = st.Add(m, new List<Inst>());
        }

        static readonly float[][] Path = {      // time  angle radius height  look: angle radius height  fov
            new[] { 0, 82, 380, 7, 48, 90, 34, 0.95f }, new[] { 18, 58, 292, 4.0f, 36, 175, 8, 1.0f }, new[] { 34, 44, 246, 7.5f, 24, 186, 3, 1.08f }, new[] { 48, 22, 236, 26, 38, 180, 2, 1.05f }, new[] { 66, -8, 262, 58, 26, 90, 14, 1.0f }, new[] { 84, 12, 330, 16, 32, 110, 26, 0.92f },
            new[] { 100, 27, 286, 5.0f, 37, 160, 12, 0.95f }, new[] { 114, 33, 232, 6.5f, 37, 120, 14, 1.05f }, new[] { 130, 50, 300, 22, 34, 120, 52, 1.05f }, new[] { 146, 70, 352, 34, 40, 90, 40, 1.0f }, new[] { 160, 82, 380, 7, 48, 90, 34, 0.95f } };
        static readonly F3[] Fire = { V(9, 4.6f, 1.2f), V(2.0f, 5.0f, 10), V(8.5f, 7.8f, 6.6f), V(6.5f, 2.6f, 9) }; static readonly float[] BoatR = { 345, 395, 300, 450 };

        public override void Draw(Tex o, float t, float dt)
        {
            float s = t % Cycle; float[] c = X.Spline(Path, t);
            F3 eye = V(M.Cos(c[0] * D) * c[1], M.Max(2.4f, c[2]), M.Sin(c[0] * D) * c[1]); float clear = 0; foreach (Lamp v in villas) clear = M.Max(clear, 13 * (1 - M.Smooth(9, 26, L2(v.p.x - eye.x, v.p.z - eye.z)))); eye.y = M.Max(eye.y, clear);   // over the thatched roofs, not through them
            F3 lk = V(M.Cos(c[3] * D) * c[4], c[5], M.Sin(c[3] * D) * c[4]);
            f.t = t; f.dt = dt; f.resX = o.w; f.resY = o.h; f.Camera(eye, lk, V(0.03f * M.Sin(t * 0.2f), 1, 0), c[6], f.resX / f.resY, 0.1f);
            float night = M.Smooth(90, 104, s) * (1 - M.Smooth(148, 158, s)), gold = M.Smooth(44, 74, s) * (1 - M.Smooth(92, 101, s)), dawn = M.Smooth(144, 152, s) * (1 - M.Smooth(155, 160, s) * 0.6f);
            F3 hi = M.Norm(V(0.10f, 0.80f, 0.60f)), lo = M.Norm(V(M.Cos(213 * D), 0.10f, M.Sin(213 * D))), moon = M.Norm(V(M.Cos(222 * D), 0.42f, M.Sin(222 * D))), sd = M.Norm(M.Mix(M.Mix(hi, lo, M.Smooth(40, 80, s)), moon, night)); float sink = M.Smooth(84, 95, s);
            StageU u = st.u; u.sun = new F4(sd, 1); F3 sc = M.Mix(M.Mix(V(3.5f, 3.15f, 2.6f), V(4.8f, 2.1f, 0.62f), gold) * (1 - 0.93f * sink), V(0.34f, 0.46f, 0.75f), night); u.sunCol = new F4(sc, night);
            u.skyT = new F4(M.Mix(M.Mix(V(0.16f, 0.38f, 0.92f), V(0.17f, 0.22f, 0.52f), gold), V(0.018f, 0.035f, 0.095f), night), gold); u.skyH = new F4(M.Mix(M.Mix(V(0.46f, 0.64f, 0.86f), V(0.72f, 0.33f, 0.17f), gold), V(0.045f, 0.070f, 0.14f), night) + V(0.20f, 0.09f, 0.05f) * (dawn * night), dawn);
            u.gnd = new F4(M.Mix(V(0.26f, 0.28f, 0.24f), V(0.02f, 0.03f, 0.04f), night) * (1 - 0.35f * gold), 0);
            u.fog = new F4(M.Mix(0.00045f, 0.0007f, gold), 0.012f, 0, 0.10f); u.fogCol = new F4(M.Mix(M.Mix(V(0.44f, 0.62f, 0.84f), V(0.50f, 0.25f, 0.17f), gold), V(0.035f, 0.055f, 0.11f), night), 260); u.misc = new F4(0, 0, 1.6f, 0);
            look = new Look { exposure = M.Mix(1.0f, 1.5f, night), bloom = 0.10f, saturation = 1.12f, vignette = 0.38f, aberration = 0.0009f, grain = 0.010f };
            f.p0 = new F4(night, gold, EXT, sink);
            // boats drift outside the villas, dolphins cross the lagoon
            boats.inst.Clear(); for (int i = 0; i < 4; i++) { float a = (8 + i * 19 + (i == 1 ? -1 : 1) * t * 0.22f) * D, R = BoatR[i]; F3 p = V(M.Cos(a) * R, 0.12f * M.Sin(t * 0.8f + i), M.Sin(a) * R); boats.inst.Add(new Inst(M.Mul(X.Facing(p, V(-M.Sin(a), 0, M.Cos(a)) * (i == 1 ? -1 : 1), 0.05f * M.Sin(t * 0.6f + i) + 0.05f), X.S(1.15f)))); }
            dolphins.inst.Clear();
            if (s < 40 || s > 156) for (int i = 0; i < 5; i++)
                {
                    float ph = (t + i * 0.55f) / 3.4f, k = ph - M.Floor(ph); F3 bs = V(M.Cos(52 * D) * 268, 0, M.Sin(52 * D) * 268), d = M.Norm(V(-0.75f, 0, -0.5f)), e = V(-d.z, 0, d.x), p = bs + d * (t % 40 * 2.6f - 45 + i * 1.1f) + e * (i * 1.9f - 4); float y = 2.3f * M.Sin(k * 2 * M.PI) - 1.0f;
                    dolphins.inst.Add(new Inst(X.Facing(p + V(0, y, 0), d + V(0, 0.95f * M.Cos(k * 2 * M.PI), 0))));
                    if (M.Abs(y) < 0.35f && y < 0.3f) for (int j = 0; j < 7; j++) { float h = j + i * 9; st.Glow(p + V(X.Hash1(h) - 0.5f, 0.15f + 0.5f * X.Hash1(h + 4), X.Hash1(h + 7) - 0.5f) * 1.3f, 0.16f, sc * 0.10f); }
                }
            // lamps: torches, villas nearby, fireworks
            List<Lamp> lamps = new List<Lamp>(); float dusk = M.Max(night, M.Smooth(82, 92, s) * (1 - M.Smooth(150, 158, s)));
            if (night > 0.02f && s > 106 && s < 147) for (int i = 0; i < 30; i++)
                {
                    float t0 = 107.5f + i * 1.22f + 0.5f * X.Hash1(i), a = s - t0; if (a < 0 || a > 4.2f) continue; float size = 34 + 24 * X.Hash1(i + 3), at = (34 + 30 * (X.Hash1(i + 1) - 0.5f)) * D, H = 62 + 42 * X.Hash1(i + 2); F3 bs = V(M.Cos(at) * 215, 0, M.Sin(at) * 215), col = Fire[i % 4];
                    if (a < 1.1f) { float y = H * (1 - M.Pow(1 - a / 1.1f, 2)); st.Bolt(bs + V(0, y, 0), bs + V(0, M.Max(0, y - 5), 0), 0.22f, V(6, 3.6f, 1.4f) * (1.15f - a)); continue; }
                    float b = a - 1.1f, b1 = M.Max(0, b - 0.16f), k = 1 - M.Exp(-b * 1.9f), k1 = 1 - M.Exp(-b1 * 1.9f), fade = M.Max(0, 1 - b / 3.1f); F3 oo = bs + V(0, H, 0); st.Glow(oo, 30, col * (M.Exp(-b * 7) * 0.9f)); lamps.Add(new Lamp(oo, 330, col * (1.3f * fade * fade))); const int n = 130;
                    for (int j = 0; j < n; j++)
                    {
                        float z = 1 - 2 * (j + 0.5f) / n, an = j * 2.39996f, rr = M.Sqrt(1 - z * z), jit = i % 3 == 0 && j % 2 == 0 ? 0.55f : 1; F3 d = V(M.Cos(an) * rr, z, M.Sin(an) * rr) * ((0.94f + 0.12f * X.Hash1(j)) * jit);
                        F3 p = oo + d * (size * 0.62f * k) + V(0, -3.4f * b * b * 0.6f, 0), p2 = oo + d * (size * 0.62f * k1) + V(0, -3.4f * b1 * b1 * 0.6f, 0); float tw = b > 1.4f ? (X.Hash1(j + M.Floor(t * 14)) > 0.45f ? 1.5f : 0.15f) : 1; st.Bolt(p, p2, 0.30f, (jit < 1 ? V(9, 5.4f, 1.6f) : col) * (fade * fade * tw * 2.4f));
                    }
                }
            if (dusk > 0.01f)
            {
                float fk = 0.85f + 0.15f * M.Sin(t * 11); foreach (F3 p in torches) st.Glow(p + V(0, 2.2f, 0), 1.6f, V(1.6f, 0.75f, 0.2f) * (dusk * fk)); foreach (Lamp v in villas) st.Glow(v.p + V(0, 1.4f, 0), 6.5f, V(0.34f, 0.18f, 0.06f) * dusk);
                List<F3> near = new List<F3>(); foreach (Lamp v in villas) near.Add(v.p + V(0, 1.2f, 0)); near.Sort((x, y) => X.Len(x - eye).CompareTo(X.Len(y - eye))); for (int i = 0; i < 9; i++) lamps.Add(new Lamp(near[i], 22, V(6.5f, 3.4f, 1.2f) * (dusk * 1.6f)));
                for (int i = 2; i < torches.Count; i += 6) lamps.Add(new Lamp(torches[i] + V(0, 3, 0), 26, V(6, 3, 0.9f) * (dusk * 1.3f))); F3 lp = V(M.Cos(Axis), 0, M.Sin(Axis)) * (Rim(Axis) - 29) + V(0, 7, 0); lamps.Add(new Lamp(lp, 42, V(5, 3, 1.4f) * (dusk * 1.6f)));
            }
            f.p1 = new F4(dusk, 0, 0, 0); u.Lights(lamps); st.focus = M.Mix(V(M.Cos(36 * D) * 170, 4, M.Sin(36 * D) * 170), eye, 0.25f); st.shadowR0 = 75; st.shadowR1 = 260; st.shadowDepth = 900;
            st.Render(o, f, () => { g.Bind(2, hmap); g.Use(water); GL.DrawArrays(GL.TRIANGLES, 0, 6 * 220 * 260); });
        }
    }
}
