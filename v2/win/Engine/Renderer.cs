// Runs a scene, then bloom pyramid -> grade -> output (PQ / BT.2020 for HDR10, sRGB otherwise). Mirrors Engine/Renderer.swift.
using System;
using System.Collections.Generic;

namespace Saver2
{
    struct View { public int x, y, w, h; public View(int x, int y, int w, int h) { this.x = x; this.y = y; this.w = w; this.h = h; } }   // y down from the top

    class Renderer
    {
        public readonly Gfx g; public readonly Scene scene; public float PeakNits = 1600;
        readonly Prog down, up, grade; Tex hdr; readonly List<Tex> pyr = new List<Tex>();

        public Renderer() { g = new Gfx(); down = g.Program("fsq_vs", "bloom_down"); up = g.Program("fsq_vs", "bloom_up"); grade = g.Program("fsq_vs", "grade_fs"); scene = new SaverScene(g); }

        void Ensure(int w, int h)
        {
            if (hdr != null && hdr.w == w && hdr.h == h) return;
            if (hdr != null) hdr.Free(); foreach (Tex t in pyr) t.Free(); pyr.Clear();
            hdr = g.Texture(w, h); int bw = w / 2, bh = h / 2;
            while (pyr.Count < 7 && Math.Min(bw, bh) >= 6) { pyr.Add(g.Texture(bw, bh)); bw /= 2; bh /= 2; }
        }
        public void Step(double t, double dt) { scene.Step((float)t, (float)dt); }
        public int RenderW { get { return hdr == null ? 0 : hdr.w; } } public int RenderH { get { return hdr == null ? 0 : hdr.h; } }

        /// Renders one frame for the biggest view and shows it, cropped to fill, in every view of `fbo` (total height H).
        public void Draw(uint fbo, int W, int H, IList<View> views, bool toTexture, double t, double dt, float scale, bool hdrOut)
        {
            View m = views[0]; foreach (View v in views) if ((long)v.w * v.h > (long)m.w * m.h) m = v;
            float s = Math.Min(1, M.Sqrt(scene.MaxPixels / ((float)m.w * m.h))) * scale;
            Ensure(Math.Max(16, (int)(m.w * s)), Math.Max(16, (int)(m.h * s)));
            scene.Draw(hdr, (float)t, (float)dt);
            Tex src = hdr;
            for (int i = 0; i < pyr.Count; i++) { g.Bind(0, src); g.Uni(0, i == 0 ? 1 : 0); g.Full(down, pyr[i]); src = pyr[i]; }
            for (int i = pyr.Count - 1; i > 0; i--) { g.Bind(0, pyr[i]); g.Uni(0, 0.85f); g.Full(up, pyr[i - 1], true); }
            Look k = scene.look;
            GL.BindFramebuffer(GL.FRAMEBUFFER, fbo); GL.Disable(GL.DEPTH_TEST); g.Blend(false);
            GL.Disable(GL.SCISSOR_TEST); if (views.Count > 1) { GL.ClearColor(0, 0, 0, 1); GL.Clear(GL.COLOR_BIT); }
            g.Bind(0, hdr); g.Bind(1, pyr.Count > 0 ? pyr[0] : hdr); g.Use(grade, toTexture); GL.Enable(GL.SCISSOR_TEST);
            foreach (View v in views)
            {
                // cover-fit: keep the picture's shape and let the overhang fall outside the scissor
                float c = Math.Max(v.w / (float)m.w, v.h / (float)m.h); int w = (int)Math.Round(m.w * c), h = (int)Math.Round(m.h * c);
                int y = toTexture ? v.y : H - v.y - v.h;
                g.Uni(0, new[] { w, h, hdr.w, hdr.h, BitConverter.ToSingle(BitConverter.GetBytes(hdrOut ? 1 : 0), 0), PeakNits, k.exposure, k.bloom, k.saturation, k.vignette, k.aberration, k.grain, (float)t, M.Smooth(0, 1.5f, (float)t), 0, 0 });
                GL.Scissor(v.x, y, v.w, v.h); GL.Viewport(v.x + (v.w - w) / 2, y + (v.h - h) / 2, w, h); GL.DrawArrays(GL.TRIANGLES, 0, 3);
            }
            GL.Disable(GL.SCISSOR_TEST);
        }
    }
}
