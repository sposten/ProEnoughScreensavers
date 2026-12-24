// Runs the PC engine on this Mac: Shot <outdir> <w> <h> <t1,t2,...>  Same timing as Tools/shot.swift, so frames compare 1:1.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;

namespace Saver2
{
    static class Shot
    {
        const string OGL = "/System/Library/Frameworks/OpenGL.framework/OpenGL";
        [DllImport(OGL)] static extern int CGLChoosePixelFormat(int[] a, out IntPtr pf, out int n);
        [DllImport(OGL)] static extern int CGLCreateContext(IntPtr pf, IntPtr share, out IntPtr ctx);
        [DllImport(OGL)] static extern int CGLSetCurrentContext(IntPtr c);

        static void Png(string path, byte[] rgba, int w, int h)
        {
            using (FileStream f = File.Create(path))
            {
                f.Write(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }, 0, 8);
                void Chunk(string t, byte[] d) { byte[] b = new byte[d.Length + 4]; System.Text.Encoding.ASCII.GetBytes(t).CopyTo(b, 0); d.CopyTo(b, 4); f.Write(Be(d.Length)); f.Write(b); uint c = 0xFFFFFFFF; foreach (byte x in b) { c ^= x; for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1; } f.Write(Be((int)~c)); }
                byte[] Be(int v) { return new[] { (byte)(v >> 24), (byte)(v >> 16), (byte)(v >> 8), (byte)v }; }
                byte[] ih = new byte[13]; Be(w).CopyTo(ih, 0); Be(h).CopyTo(ih, 4); ih[8] = 8; ih[9] = 2; Chunk("IHDR", ih);
                MemoryStream m = new MemoryStream(); using (ZLibStream z = new ZLibStream(m, CompressionLevel.Fastest, true)) { byte[] row = new byte[1 + w * 3]; for (int y = 0; y < h; y++) { for (int x = 0; x < w; x++) for (int c = 0; c < 3; c++) row[1 + x * 3 + c] = rgba[(y * w + x) * 4 + c]; z.Write(row, 0, row.Length); } }
                Chunk("IDAT", m.ToArray()); Chunk("IEND", new byte[0]);
            }
        }
        static double Pq(double e) { double p = Math.Pow(Math.Max(e, 0), 1 / 78.84375); return 10000 * Math.Pow(Math.Max(p - 0.8359375, 0) / (18.8515625 - 18.6875 * p), 1 / 0.1593017578125); }

        static int Main(string[] a)
        {
            string dir = a[0]; int w = int.Parse(a[1]), h = int.Parse(a[2]); Directory.CreateDirectory(dir);
            IntPtr pf, cx; int n; int e = CGLChoosePixelFormat(new[] { 99, 0x4100, 73, 8, 24, 0 }, out pf, out n);
            if (e != 0 || pf == IntPtr.Zero || CGLCreateContext(pf, IntPtr.Zero, out cx) != 0) { Console.WriteLine("no GL context " + e); return 1; }
            CGLSetCurrentContext(cx); IntPtr lib = NativeLibrary.Load(OGL);
            GL.Load(s => { IntPtr p; return NativeLibrary.TryGetExport(lib, s, out p) ? p : IntPtr.Zero; });
            Stopwatch sw = Stopwatch.StartNew(); Renderer r = new Renderer(); GL.Finish();
            Console.WriteLine(GL.Str(GL.VERSION) + " | " + GL.Str(GL.RENDERER) + " | start " + sw.ElapsedMilliseconds + " ms | 0..1 clip " + r.g.ZeroToOne);
            Tex sdr = r.g.Texture(w, h, GL.RGBA8), hdr = r.g.Texture(w, h, GL.RGBA16F); double dt = 1.0 / 60; int i = 0; View[] v = { new View(0, 0, w, h) };
            if (a.Length > 4)      // "views": window orientation (bottom row first) with a 16:9 and a portrait monitor side by side
            {
                int pw = h * 9 / 16; Tex wn = r.g.Texture(w + pw, h, GL.RGBA8); View[] two = { new View(0, h / 4, w * 3 / 4, h * 3 / 4), new View(w * 3 / 4, 0, pw, h) }; double T = double.Parse(a[3]);
                while (i < (int)(T * 60)) { i++; r.Step(i * dt, dt); } r.Draw(wn.fbo, w + pw, h, two, false, i * dt, dt, 1, false); GL.Finish(); byte[] b = new byte[wn.w * h * 4], f = new byte[b.Length];
                GCHandle kk = GCHandle.Alloc(b, GCHandleType.Pinned); GL.BindFramebuffer(GL.FRAMEBUFFER, wn.fbo); GL.PixelStorei(GL.PACK_ALIGNMENT, 1); GL.ReadPixels(0, 0, wn.w, h, GL.RGBA, GL.UBYTE, kk.AddrOfPinnedObject()); kk.Free();
                for (int y = 0; y < h; y++) Array.Copy(b, (h - 1 - y) * wn.w * 4, f, y * wn.w * 4, wn.w * 4); Png(Path.Combine(dir, "views.png"), f, wn.w, h); Console.WriteLine("views ok, GL error " + GL.GetError()); return 0;
            }
            foreach (string ts in a[3].Split(','))
            {
                double T = double.Parse(ts, System.Globalization.CultureInfo.InvariantCulture); int N = (int)(T * 60);
                while (i < N) { i++; r.Step(i * dt, dt); }
                double t = i * dt; r.Draw(sdr.fbo, w, h, v, true, t, dt, 1, false); GL.Finish(); sw.Restart();
                r.Draw(hdr.fbo, w, h, v, true, t, dt, 1, true); GL.Finish(); double ms = sw.Elapsed.TotalMilliseconds; i++; r.Step(i * dt, dt);
                byte[] px = new byte[w * h * 4]; GCHandle k = GCHandle.Alloc(px, GCHandleType.Pinned); GL.BindFramebuffer(GL.FRAMEBUFFER, sdr.fbo); GL.PixelStorei(GL.PACK_ALIGNMENT, 1); GL.ReadPixels(0, 0, w, h, GL.RGBA, GL.UBYTE, k.AddrOfPinnedObject()); k.Free();
                Png(Path.Combine(dir, "t" + (T * 10).ToString("0000") + ".png"), px, w, h);
                float[] q = new float[w * h * 4]; k = GCHandle.Alloc(q, GCHandleType.Pinned); GL.BindFramebuffer(GL.FRAMEBUFFER, hdr.fbo); GL.ReadPixels(0, 0, w, h, GL.RGBA, GL.FLOAT, k.AddrOfPinnedObject()); k.Free();
                double peak = 0; int nan = 0; for (int j = 0; j < q.Length; j++) if (j % 4 != 3) { if (float.IsNaN(q[j])) nan++; else peak = Math.Max(peak, q[j]); }
                Console.WriteLine("t=" + ts + "  " + r.RenderW + "x" + r.RenderH + "  " + ms.ToString("0.0") + " ms, peak " + Pq(peak).ToString("0") + " nits, NaN " + nan + ", GL error " + GL.GetError());
            }
            return 0;
        }
    }
}
