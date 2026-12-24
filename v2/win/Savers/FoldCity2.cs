// Fold City V2, ported from Savers/FoldCity2/Scene.swift.
using System;

namespace Saver2
{
    sealed class SaverScene : Scene
    {
        const int NX = 80, NZ = 190; const float Act = 20;
        readonly Prog bld, ground, cars, hero, rain, beam, sky; MSTarget ms; readonly FrameU f = new FrameU(); float z; float[] cur;
        public override int MaxPixels { get { return g.Weak ? 1500000 : 5000000; } }

        public SaverScene(Gfx g) : base(g)
        {
            look = new Look { exposure = 1.0f, bloom = 0.20f, saturation = 1.14f, vignette = 0.45f, aberration = 0.0018f, grain = 0.012f };
            bld = g.Program("bld_vs", "bld_fs"); ground = g.Program("gnd_vs", "gnd_fs"); cars = g.Program("car_vs", "car_fs"); sky = g.Program("fsq_vs", "csky_fs");
            hero = g.Program("hero_vs", "hero_fs"); rain = g.Program("rain_vs", "car_fs"); beam = g.Program("beam_vs", "car_fs");
        }

        //   kz     kx    twist  camH  pitch speed wave bendAt hinge mirror rain dawn
        static readonly float[][] acts = {
            new[] { 0.000f, 0.00f, 0.000f, 0.85f, 0.07f, 2.2f, 0.0f, 6f, 0.00f, 0f, 1f, 0f },      // rain at street level
            new[] { 0.000f, 0.00f, 0.000f, 3.20f, 0.30f, 3.2f, 0.0f, 10f, 0.62f, 0f, 0f, 0f },     // slabs of city hinge up and over
            new[] { 0.000f, 0.00f, 0.000f, 6.60f, 0.04f, 4.2f, 0.0f, 6f, 0.00f, 1f, 0f, 0f },      // a second city comes down from the sky
            new[] { 0.000f, 1.00f, 0.000f, 11.0f, -0.10f, 6.0f, 0.0f, 6f, 0.00f, 0f, 0f, 0f },     // closed tube
            new[] { 0.012f, 1.00f, 0.050f, 11.6f, 0.10f, 7.0f, 0.35f, 4f, 0.00f, 0f, 0f, 0f },     // corkscrew
            new[] { 0.000f, 0.00f, 0.000f, 5.80f, -0.10f, 3.4f, 0.0f, 6f, 0.00f, 0f, 0f, 1f },     // first light
            new[] { 0.000f, 0.00f, 0.000f, 3.40f, 0.26f, 3.2f, 0.0f, 9f, 0.60f, 0f, 0f, 1f },      // the morning city folds
            new[] { 0.040f, 0.42f, 0.010f, 4.60f, 0.16f, 4.0f, 0.0f, 8f, 0.00f, 0f, 0f, 1f },      // and curls
            new[] { 0.000f, 0.55f, 0.000f, 6.20f, -0.06f, 4.2f, 0.9f, 6f, 0.00f, 0f, 0f, 0f },     // night valley, towers pumping like a piano
            new[] { 0.034f, 0.30f, 0.018f, 2.30f, 0.24f, 3.0f, 0.0f, 7f, 0.00f, 0f, 1f, 0f },      // a leaning canyon in the rain
        };

        public override void Step(float t, float dt)
        {
            int i = (int)(t / Act); float k = M.Smooth(0, 7.5f, t - i * Act); float[] a = acts[i % acts.Length], p = i == 0 ? a : acts[(i - 1) % acts.Length];
            float[] c = new float[a.Length]; for (int j = 0; j < c.Length; j++) c[j] = M.Mix(p[j], a[j], k); cur = c;
            z += cur[5] * dt; if (z > 7000) z -= 7000;          // 7000 = whole number of blocks and traffic periods
        }

        public override void Draw(Tex o, float t, float dt)
        {
            if (cur == null) return;
            if (ms == null || ms.w != o.w || ms.h != o.h) { if (ms != null) ms.Free(); ms = new MSTarget(o.w, o.h, 4); }
            f.t = t; f.dt = dt; f.resX = o.w; f.resY = o.h;
            F3 sway = new F3(0.10f * M.Sin(t * 0.31f), 0.10f * M.Sin(t * 0.43f), 0), eye = new F3(0, cur[3], 0) + sway;
            float yaw = 0.16f * M.Sin(t * 0.17f) + (cur[3] > 2 ? 0.14f * M.Smooth(2, 4, cur[3]) * M.Sin(t * 0.09f + 1) : 0), roll = 0.10f * M.Sin(t * 0.13f) + 0.5f * M.Smooth(0.6f, 1, cur[1]) * M.Sin(t * 0.11f), pitch = cur[4] + 0.05f * M.Sin(t * 0.21f);
            F3 dir = new F3(M.Sin(yaw) * M.Cos(pitch), M.Sin(pitch), -M.Cos(yaw) * M.Cos(pitch));
            f.Camera(eye, eye + dir, new F3(M.Sin(roll), M.Cos(roll), 0), 1.12f, f.resX / f.resY, 0.03f);
            f.p0 = new F4(cur[0], cur[1] * 2 * M.PI / NX, cur[2], cur[7]); f.p1 = new F4(z, cur[6], NX, NZ);
            f.p2 = new F4(M.Mix(cur[3], NX / (2 * M.PI), M.Smooth(0.4f, 1, cur[1])), 0.021f, M.Smooth(0.3f, 0.9f, cur[1]), 0);
            f.p3 = new F4(cur[8], cur[9], cur[10], cur[11]); f.p4 = new F4(M.Mix(62, 14.5f, M.Smooth(0, 1, cur[9])), 0, 0, 0);
            ms.Begin(); g.Uni(0, f.Data());
            g.Blend(false); g.Depth(GL.ALWAYS, false); g.Use(sky); GL.DrawArrays(GL.TRIANGLES, 0, 3);
            int cells = NX * NZ; g.Depth(GL.GREATER, true);
            for (int m = 0; m < (cur[9] > 0.01f ? 2 : 1); m++)
            {
                g.Uni(1, m);
                g.Use(bld); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 30, cells * 3);
                g.Use(hero); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 28 * 18 * 6, 17 * 29);
                g.Use(ground); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 6, cells);
            }
            g.Blend(true); g.Depth(GL.GREATER, false);
            g.Use(cars); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 6, g.Weak ? 2500 : 6000);
            g.Use(beam); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 6, 24);
            if (cur[10] > 0.01f) { g.Use(rain); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 6, 5000); }
            g.Blend(false); ms.Resolve(o);
        }
    }
}
