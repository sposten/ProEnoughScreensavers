// Event Horizon V2, ported from Savers/EventHorizon2/Scene.swift.
using System;

namespace Saver2
{
    sealed class SaverScene : Scene
    {
        const float Cycle = 156;
        readonly Prog ps, taa; Tex[] hist; int flip; bool cut = true; float lastS; readonly Tex noise, sky; readonly FrameU f = new FrameU(); readonly F4[] stream = new F4[20]; float flare;
        public override int MaxPixels { get { return g.Weak ? 500000 : 1350000; } }

        public SaverScene(Gfx g) : base(g)
        {
            noise = g.Volume(96, 96, 96, GL.RG16F); sky = g.Texture(g.Weak ? 2048 : 4096, g.Weak ? 1024 : 2048, GL.RGBA16F, GL.REPEAT, GL.CLAMP);
            g.Bake("bake_noise", noise); g.Bake("bake_sky", sky);
            ps = g.Program("fsq_vs", "v2_fs"); taa = g.Program("fsq_vs", "taa_fs");
        }

        // Parabolic fall: time from closest approach -> point in the orbit plane (Barker's equation).
        static F3 Orbit(float tau)
        {
            float q = 4.6f, w = tau * 0.155f, b = 1.5f * w, a = M.Cbrt(b + M.Sqrt(b * b + 1)), D = a - 1 / a, nu = 2 * M.Atan(D), r = q * (1 + D * D);
            return new F3(M.Cos(nu + 2.4f) * r, 0.10f * r * M.Sin(nu + 0.6f), M.Sin(nu + 2.4f) * r);
        }

        public override void Draw(Tex o, float t, float dt)
        {
            float c = Cycle, s = t % c, n = M.Floor(t / c), tau = s - 58;       // the star's closest approach
            float shred = M.Smooth(-7, 9, tau), gone = M.Smooth(17, 31, tau), here = M.Smooth(-29, -24, tau);
            flare = M.Smooth(0, 9, tau) * (1 - M.Smooth(24, 44, tau));
            look = new Look { exposure = 1.0f, bloom = 0.11f + 0.04f * flare, saturation = 1.22f, vignette = 0.45f, aberration = 0.0016f, grain = 0.012f };
            for (int i = 0; i < stream.Length; i++)
            {
                float e = i / (float)(stream.Length - 1) * 2 - 1, spread = shred * (1.0f + M.Max(0, tau) * 0.42f);      // e: -1 leading, +1 trailing
                F3 p = Orbit(tau - e * spread * 4.2f);
                float sink = M.Max(0, tau - 3) * 0.05f * (0.5f + 0.5f * e); p = p * M.Max(0.35f, 1 - sink); p.y *= 1 - M.Smooth(4, 16, tau);
                stream[i] = new F4(p, M.Mix(0.62f, 0.34f, shred) * (1 - 0.45f * M.Abs(e) * shred));
            }
            // one continuous flight; after the wormhole (s > 140) the clock is already the next loop's
            bool late = s > 140; float u = late ? s - 156 : s, m = late ? n + 1 : n;
            float skim = late ? 0 : M.Smooth(88, 101, s), fall = late ? 0 : M.Smooth(103, 121.5f, s), turn = late ? 0 : M.Smooth(106, 115, s);
            float wide = 21.5f + 4.0f * M.Sin(u * 0.052f + 0.6f) - 3.5f * flare * (late ? 0 : 1);
            float d = 1.004f + (M.Mix(wide, 7.4f, skim) - 1.004f) * M.Pow(1 - fall, 1.5f), el = M.Mix(0.16f + 0.12f * M.Sin(u * 0.083f + 0.4f), 0.105f, skim) + 0.50f * M.Smooth(0, 0.6f, fall);
            float a = u * 0.045f + m * 1.3f + 0.35f * M.Sin(u * 0.07f) + 2.4f * skim * M.Smooth(88, 122, u);
            F3 eye = new F3(M.Sin(a) * M.Cos(el), M.Sin(el), M.Cos(a) * M.Cos(el)) * d, side = new F3(M.Cos(a), 0, -M.Sin(a)), inward = -M.Norm(eye);
            float roll = 0.28f * M.Sin(u * 0.041f + 0.5f) * (1 - fall) + 0.35f * skim * (1 - fall);
            F3 ahead = M.Norm(side + inward * 0.95f), aimWide = M.Norm(side * (1.6f * M.Sin(u * 0.06f)) + new F3(0, 0.3f, 0) - eye);
            F3 aim = M.Norm(M.Mix(aimWide, ahead, skim)); float w0 = turn * M.PI * 0.72f;
            if (turn > 0) { aim = M.Norm(side * M.Cos(w0 - 0.72f) - inward * M.Sin(w0 - 0.72f) + new F3(0, 0.12f * turn * (1 - fall), 0)); aim = M.Norm(M.Mix(aim, -inward + side * 0.10f, M.Smooth(0.6f, 1, turn))); }
            f.t = t; f.dt = dt; f.resX = o.w; f.resY = o.h;
            f.Camera(eye, eye + aim, M.Norm(new F3(0, 1, 0) + side * roll), M.Mix(0.80f, 1.15f, M.Max(skim, turn)), f.resX / f.resY, 0.05f);
            f.p0 = new F4(flare, here * (1 - gone), shred, M.Max(0, tau)); f.p1 = new F4(g.Weak ? 110 : 150, 0, 0, 0);
            float pa = u * 0.034f + m * 1.3f + 2.62f;                                                // the ocean world, on its own slow orbit
            f.p3 = new F4(M.Sin(pa) * 14.5f, 1.2f, M.Cos(pa) * 14.5f, s < 90 || late ? 1.75f : 0);
            F3 rel = f.fwd.xyz * (2.1f + 0.07f * M.Max(u, 0)) + M.Norm(f.right.xyz) * (-1.25f + 0.062f * u) + M.Norm(f.up.xyz) * (-0.42f + 0.012f * u);   // the ship
            f.p4 = new F4(eye + rel, u < 42 ? 0.34f * (1 - M.Smooth(36, 42, u)) : 0);
            float inside = s > 121.5f && s < 147.5f ? 1 : 0, flash = 0.14f * M.Exp(-M.Abs(s - 121.5f) * 3.2f);
            f.p5 = new F4(inside, M.Smooth(122, 140, s), s > 139.5f ? 0.02f + 3.2f * M.Pow(M.Smooth(139.5f, 147.5f, s), 2.2f) : 0, flash);
            f.p6 = new F4(side * (0.50f * skim * (1 - turn)), 0);
            if (hist == null || hist[0].w != o.w || hist[0].h != o.h) { if (hist != null) foreach (Tex x in hist) x.Free(); hist = new[] { g.Texture(o.w, o.h), g.Texture(o.w, o.h), g.Texture(o.w, o.h) }; cut = true; }
            if (s < lastS || (lastS < 121.5f) != (s < 121.5f) || (lastS < 147.5f) != (s < 147.5f)) cut = true; lastS = s;
            float[] sd = new float[80]; int k = 0; foreach (F4 v in stream) v.Put(sd, ref k);
            g.Uni(0, f.Data()); g.Uni(1, sd); g.Bind(0, noise); g.Bind(1, sky); g.Full(ps, hist[2]);
            int w = 1 - flip; g.Uni(0, cut ? 0 : 0.72f); g.Bind(0, hist[2]); g.Bind(1, hist[flip]); g.Full(taa, hist[w]); flip = w; cut = false;
            g.Copy(hist[w], o);
        }
    }
}
