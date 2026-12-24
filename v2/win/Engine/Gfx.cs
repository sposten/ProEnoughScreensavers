// Vector math, textures, shader programs and passes. Mirrors Engine/Gfx.swift so scenes port line by line.
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Text;

namespace Saver2
{
    struct F3
    {
        public float x, y, z;
        public F3(float a, float b, float c) { x = a; y = b; z = c; }
        public static F3 operator +(F3 a, F3 b) { return new F3(a.x + b.x, a.y + b.y, a.z + b.z); }
        public static F3 operator -(F3 a, F3 b) { return new F3(a.x - b.x, a.y - b.y, a.z - b.z); }
        public static F3 operator -(F3 a) { return new F3(-a.x, -a.y, -a.z); }
        public static F3 operator *(F3 a, float k) { return new F3(a.x * k, a.y * k, a.z * k); }
        public static F3 operator *(float k, F3 a) { return a * k; }
    }
    struct F4
    {
        public float x, y, z, w;
        public F4(float a, float b, float c, float d) { x = a; y = b; z = c; w = d; }
        public F4(F3 v, float d) { x = v.x; y = v.y; z = v.z; w = d; }
        public F3 xyz { get { return new F3(x, y, z); } }
        public void Put(float[] o, ref int i) { o[i++] = x; o[i++] = y; o[i++] = z; o[i++] = w; }
    }

    static class M
    {
        public const float PI = 3.14159265358979f;
        public static float Sin(float a) { return (float)Math.Sin(a); }
        public static float Cos(float a) { return (float)Math.Cos(a); }
        public static float Tan(float a) { return (float)Math.Tan(a); }
        public static float Atan(float a) { return (float)Math.Atan(a); }
        public static float Exp(float a) { return (float)Math.Exp(a); }
        public static float Pow(float a, float b) { return (float)Math.Pow(a, b); }
        public static float Sqrt(float a) { return (float)Math.Sqrt(a); }
        public static float Cbrt(float a) { return a < 0 ? -(float)Math.Pow(-a, 1.0 / 3) : (float)Math.Pow(a, 1.0 / 3); }
        public static float Floor(float a) { return (float)Math.Floor(a); }
        public static float Abs(float a) { return Math.Abs(a); }
        public static float Max(float a, float b) { return Math.Max(a, b); }
        public static float Min(float a, float b) { return Math.Min(a, b); }
        public static float Smooth(float a, float b, float x) { float k = Min(Max((x - a) / (b - a), 0), 1); return k * k * (3 - 2 * k); }
        public static float Mix(float a, float b, float k) { return a + (b - a) * k; }
        public static F3 Mix(F3 a, F3 b, float k) { return a + (b - a) * k; }
        public static float Dot(F3 a, F3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
        public static F3 Cross(F3 a, F3 b) { return new F3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x); }
        public static F3 Norm(F3 a) { return a * (1 / Sqrt(Dot(a, a))); }
        // column-major 4x4
        public static float[] Mul(float[] a, float[] b)
        {
            float[] r = new float[16];
            for (int c = 0; c < 4; c++) for (int i = 0; i < 4; i++) { double s = 0; for (int k = 0; k < 4; k++) s += (double)a[k * 4 + i] * b[c * 4 + k]; r[c * 4 + i] = (float)s; }
            return r;
        }
        public static float[] Inverse(float[] m)
        {
            double[,] a = new double[4, 8];
            for (int i = 0; i < 4; i++) { for (int j = 0; j < 4; j++) a[i, j] = m[j * 4 + i]; a[i, 4 + i] = 1; }
            for (int c = 0; c < 4; c++)
            {
                int p = c; for (int i = c + 1; i < 4; i++) if (Math.Abs(a[i, c]) > Math.Abs(a[p, c])) p = i;
                for (int j = 0; j < 8; j++) { double t = a[c, j]; a[c, j] = a[p, j]; a[p, j] = t; }
                double d = a[c, c]; for (int j = 0; j < 8; j++) a[c, j] /= d;
                for (int i = 0; i < 4; i++) if (i != c) { double f = a[i, c]; for (int j = 0; j < 8; j++) a[i, j] -= f * a[c, j]; }
            }
            float[] r = new float[16]; for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) r[j * 4 + i] = (float)a[i, 4 + j];
            return r;
        }
    }

    /// Per-frame constants, laid out exactly as `struct Frame` in common.metal (std140).
    class FrameU
    {
        public float[] vp = new float[16], ivp = new float[16];
        public F4 eye, right, up, fwd; public float resX = 1, resY = 1, t, dt, aspect = 1, seed, frame;
        public F4 p0, p1, p2, p3, p4, p5, p6, p7;   // seed and frame stay 0 unless a scene sets them
        float[] o = new float[88];
        public FrameU Copy() { FrameU c = (FrameU)MemberwiseClone(); c.o = new float[88]; return c; }

        public void Camera(F3 e, F3 look, F3 u, float fovY, float a, float near)
        {
            F3 f = M.Norm(look - e), r = M.Norm(M.Cross(f, u)), v = M.Cross(r, f); float k = M.Tan(fovY / 2);
            float[] view = { r.x, v.x, -f.x, 0, r.y, v.y, -f.y, 0, r.z, v.z, -f.z, 0, -M.Dot(r, e), -M.Dot(v, e), M.Dot(f, e), 1 };
            float[] proj = { 1 / (k * a), 0, 0, 0, 0, 1 / k, 0, 0, 0, 0, 0, -1, 0, 0, near, 0 };      // infinite far plane, reversed depth
            vp = M.Mul(proj, view); ivp = M.Inverse(vp);
            eye = new F4(e, 1); right = new F4(r * (k * a), 0); up = new F4(v * k, 0); fwd = new F4(f, 0); aspect = a;
        }
        public float[] Data()
        {
            vp.CopyTo(o, 0); ivp.CopyTo(o, 16); int i = 32;
            eye.Put(o, ref i); right.Put(o, ref i); up.Put(o, ref i); fwd.Put(o, ref i);
            o[i++] = resX; o[i++] = resY; o[i++] = t; o[i++] = dt; o[i++] = aspect; o[i++] = seed; o[i++] = frame; o[i++] = 0;
            p0.Put(o, ref i); p1.Put(o, ref i); p2.Put(o, ref i); p3.Put(o, ref i); p4.Put(o, ref i); p5.Put(o, ref i); p6.Put(o, ref i); p7.Put(o, ref i);
            return o;
        }
    }

    class Tex
    {
        public uint id, fbo, target = GL.TEXTURE_2D; public int w, h, d = 1;
        public void Free() { if (fbo != 0) GL.DeleteFramebuffers(1, ref fbo); if (id != 0) GL.DeleteTextures(1, ref id); fbo = id = 0; }
    }

    /// Multisampled colour + depth, resolved into a texture.
    class MSTarget
    {
        public int w, h; uint fbo, col, dep;
        public MSTarget(int w, int h, int samples)
        {
            this.w = w; this.h = h;
            GL.GenFramebuffers(1, out fbo); GL.BindFramebuffer(GL.FRAMEBUFFER, fbo);
            GL.GenRenderbuffers(1, out col); GL.BindRenderbuffer(GL.RENDERBUFFER, col); GL.RenderbufferStorageMultisample(GL.RENDERBUFFER, samples, GL.RGBA16F, w, h); GL.FramebufferRenderbuffer(GL.FRAMEBUFFER, GL.COLOR0, GL.RENDERBUFFER, col);
            GL.GenRenderbuffers(1, out dep); GL.BindRenderbuffer(GL.RENDERBUFFER, dep); GL.RenderbufferStorageMultisample(GL.RENDERBUFFER, samples, GL.DEPTH32F, w, h); GL.FramebufferRenderbuffer(GL.FRAMEBUFFER, GL.DEPTH_AT, GL.RENDERBUFFER, dep);
            Gfx.CheckFbo("multisample target");
        }
        public void Begin()
        {
            GL.BindFramebuffer(GL.FRAMEBUFFER, fbo); GL.Viewport(0, 0, w, h); GL.Disable(GL.SCISSOR_TEST); GL.DepthMask(1); GL.ClearColor(0, 0, 0, 1); GL.ClearDepth(0); GL.Clear(GL.COLOR_BIT | GL.DEPTH_BIT);
        }
        public void Resolve(Tex to)
        {
            GL.BindFramebuffer(GL.READ_FB, fbo); GL.BindFramebuffer(GL.DRAW_FB, to.fbo); GL.BlitFramebuffer(0, 0, w, h, 0, 0, w, h, GL.COLOR_BIT, GL.NEAREST);
        }
        public void Free() { GL.DeleteFramebuffers(1, ref fbo); GL.DeleteRenderbuffers(1, ref col); GL.DeleteRenderbuffers(1, ref dep); }
    }

    class Prog { public uint id; public int clip, size, layer; public string name; }

    class Gfx
    {
        public readonly bool Weak; public readonly bool ZeroToOne;
        public readonly uint vao; readonly uint[] ubo = new uint[5]; readonly Dictionary<string, uint> shaders = new Dictionary<string, uint>();
        public static readonly StringBuilder Log = new StringBuilder();

        public Gfx()
        {
            string r = GL.Str(GL.RENDERER).ToLowerInvariant();
            // integrated graphics start with smaller renders (Arc and "RX" cards are discrete)
            Weak = (r.Contains("intel") && !r.Contains("arc")) || r.Contains("radeon(tm) graphics") || r.Contains("vega") && !r.Contains("rx ") || r.Contains("llvmpipe") || r.Contains("microsoft") || r.Contains("adreno");
            GL.GenVertexArrays(1, out vao); GL.BindVertexArray(vao);
            for (uint i = 0; i < ubo.Length; i++) { GL.GenBuffers(1, out ubo[i]); GL.BindBufferBase(GL.UNIFORM_BUFFER, i, ubo[i]); }
            ZeroToOne = GL.ClipControl != null; if (ZeroToOne) GL.ClipControl(0x8CA1, 0x935F);
            GL.Disable(GL.CULL_FACE); GL.Disable(GL.FB_SRGB);
        }

        static string Source(string file)
        {
            using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(file))
            {
                if (s == null) throw new Exception("missing shader " + file);
                return new StreamReader(s, Encoding.UTF8).ReadToEnd();
            }
        }
        uint Shader(string file, uint type, List<string> meta)
        {
            string src = Source(file);
            foreach (string l in src.Split('\n')) if (l.StartsWith("//@")) meta.Add(l.Substring(3).Trim());
            uint s; if (shaders.TryGetValue(file, out s)) return s;
            s = GL.CreateShader(type); GL.ShaderSource(s, 1, new[] { src }, null); GL.CompileShader(s);
            int ok; GL.GetShaderiv(s, GL.COMPILE_STATUS, out ok);
            if (ok == 0) { int n; StringBuilder b = new StringBuilder(4096); GL.GetShaderInfoLog(s, 4096, out n, b); throw new Exception("shader " + file + ": " + b); }
            shaders[file] = s; return s;
        }
        public Prog Program(string vs, string fs)
        {
            List<string> meta = new List<string>(); Prog p = new Prog { name = vs + "+" + fs, id = GL.CreateProgram() };
            GL.AttachShader(p.id, Shader(vs + ".vert", GL.VERTEX_SHADER, meta)); GL.AttachShader(p.id, Shader(fs + ".frag", GL.FRAGMENT_SHADER, meta)); GL.LinkProgram(p.id);
            int ok; GL.GetProgramiv(p.id, GL.LINK_STATUS, out ok);
            if (ok == 0) { int n; StringBuilder b = new StringBuilder(4096); GL.GetProgramInfoLog(p.id, 4096, out n, b); throw new Exception("link " + p.name + ": " + b); }
            GL.UseProgram(p.id); p.clip = GL.GetUniformLocation(p.id, "uClip"); p.size = GL.GetUniformLocation(p.id, "uSize"); p.layer = GL.GetUniformLocation(p.id, "uLayer");
            foreach (string m in meta)
            {
                string[] q = m.Split(' ');
                if (q[0] == "tex") { int l = GL.GetUniformLocation(p.id, q[1]); if (l >= 0) GL.Uniform1i(l, int.Parse(q[2])); }
                else { uint b = GL.GetUniformBlockIndex(p.id, q[1]); if (b != 0xFFFFFFFF) GL.UniformBlockBinding(p.id, b, uint.Parse(q[2])); }
            }
            return p;
        }

        public Tex Texture(int w, int h, uint fmt = GL.RGBA16F, uint wrapS = GL.CLAMP, uint wrapT = GL.CLAMP)
        {
            Tex t = new Tex { w = Math.Max(1, w), h = Math.Max(1, h) }; GL.GenTextures(1, out t.id); GL.ActiveTexture(GL.TEXTURE0); GL.BindTexture(GL.TEXTURE_2D, t.id);
            bool half = fmt == GL.RGBA16F || fmt == GL.RG16F || fmt == GL.RGBA32F;
            GL.TexImage2D(GL.TEXTURE_2D, 0, (int)fmt, t.w, t.h, 0, GL.RGBA, half ? GL.FLOAT : fmt == GL.RGB10_A2 ? GL.UINT_2_10_10_10_REV : GL.UBYTE, IntPtr.Zero);
            Params(GL.TEXTURE_2D, wrapS, wrapT); GL.GenFramebuffers(1, out t.fbo); GL.BindFramebuffer(GL.FRAMEBUFFER, t.fbo);
            GL.FramebufferTexture2D(GL.FRAMEBUFFER, GL.COLOR0, GL.TEXTURE_2D, t.id, 0); CheckFbo("texture " + w + "x" + h); return t;
        }
        public Tex Volume(int w, int h, int d, uint fmt)
        {
            Tex t = new Tex { w = w, h = h, d = d, target = GL.TEXTURE_3D }; GL.GenTextures(1, out t.id); GL.ActiveTexture(GL.TEXTURE0); GL.BindTexture(GL.TEXTURE_3D, t.id);
            GL.TexImage3D(GL.TEXTURE_3D, 0, (int)fmt, w, h, d, 0, GL.RGBA, GL.FLOAT, IntPtr.Zero); Params(GL.TEXTURE_3D, GL.REPEAT, GL.REPEAT); GL.TexParameteri(GL.TEXTURE_3D, GL.WRAP_R, (int)GL.REPEAT);
            GL.GenFramebuffers(1, out t.fbo); return t;
        }
        static void Params(uint target, uint s, uint t)
        {
            GL.TexParameteri(target, GL.MIN_FILTER, (int)GL.LINEAR); GL.TexParameteri(target, GL.MAG_FILTER, (int)GL.LINEAR); GL.TexParameteri(target, GL.WRAP_S, (int)s); GL.TexParameteri(target, GL.WRAP_T, (int)t);
            GL.TexParameteri(target, 0x813D, 0);     // TEXTURE_MAX_LEVEL
        }
        public static void CheckFbo(string what) { uint s = GL.CheckFramebufferStatus(GL.FRAMEBUFFER); if (s != GL.FB_COMPLETE) throw new Exception(what + " not renderable (0x" + s.ToString("X") + ")"); }

        public void Uni(int slot, float[] d) { GL.BindBuffer(GL.UNIFORM_BUFFER, ubo[slot]); GL.BufferData(GL.UNIFORM_BUFFER, new IntPtr(d.Length * 4), d, GL.STREAM_DRAW); }
        public void Uni(int slot, float v) { Uni(slot, new[] { v, 0f, 0f, 0f }); }
        public void UniInt(int slot, int v) { Uni(slot, new[] { BitConverter.ToSingle(BitConverter.GetBytes(v), 0), 0f, 0f, 0f }); }
        public void Bind(int unit, Tex t) { GL.ActiveTexture(GL.TEXTURE0 + (uint)unit); GL.BindTexture(t.target, t.id); }

        /// flip: true when drawing into a texture (row 0 = top), false for the window
        public void Use(Prog p, bool flip = true) { GL.UseProgram(p.id); GL.Uniform2f(p.clip, flip ? -1 : 1, ZeroToOne ? 1 : 0); }
        public void Blend(bool add) { if (add) { GL.Enable(GL.BLEND); GL.BlendFunc(GL.ONE, GL.ONE); } else GL.Disable(GL.BLEND); }
        public void Depth(uint func, bool write) { GL.Enable(GL.DEPTH_TEST); GL.DepthFunc(func); GL.DepthMask((byte)(write ? 1 : 0)); }

        /// Full-screen triangle into a texture. Set uniforms and textures first.
        public void Full(Prog p, Tex to, bool add = false)
        {
            GL.BindFramebuffer(GL.FRAMEBUFFER, to.fbo); GL.Viewport(0, 0, to.w, to.h); GL.Disable(GL.DEPTH_TEST); GL.Disable(GL.SCISSOR_TEST); Blend(add); Use(p); GL.DrawArrays(GL.TRIANGLES, 0, 3); GL.Disable(GL.BLEND);
        }
        public void Copy(Tex a, Tex b) { GL.BindFramebuffer(GL.READ_FB, a.fbo); GL.BindFramebuffer(GL.DRAW_FB, b.fbo); GL.BlitFramebuffer(0, 0, a.w, a.h, 0, 0, b.w, b.h, GL.COLOR_BIT, GL.NEAREST); }

        /// Runs a translated compute kernel: once per layer, in tiles so a slow GPU never looks hung to Windows.
        public void Bake(string kernel, Tex to)
        {
            Prog p = Program("fsq_vs", kernel); GL.BindFramebuffer(GL.FRAMEBUFFER, to.fbo); GL.Disable(GL.DEPTH_TEST); Blend(false); GL.Enable(GL.SCISSOR_TEST);
            for (int z = 0; z < to.d; z++)
            {
                if (to.target == GL.TEXTURE_3D) { GL.FramebufferTextureLayer(GL.FRAMEBUFFER, GL.COLOR0, to.id, 0, z); if (z == 0) CheckFbo("volume"); }
                GL.Viewport(0, 0, to.w, to.h); Use(p); GL.Uniform3i(p.size, to.w, to.h, to.d); GL.Uniform1i(p.layer, z);
                for (int y = 0; y < to.h; y += 256) for (int x = 0; x < to.w; x += 512) { GL.Scissor(x, y, 512, 256); GL.DrawArrays(GL.TRIANGLES, 0, 3); if (to.d == 1) GL.Flush(); }
            }
            GL.Disable(GL.SCISSOR_TEST); GL.DeleteProgram(p.id);
        }
    }

    /// Grading knobs a scene can animate.
    class Look { public float exposure = 1, bloom = 0.12f, saturation = 1.05f, vignette = 0.35f, aberration = 0.0015f, grain = 0.012f; }

    abstract class Scene
    {
        protected readonly Gfx g; protected Scene(Gfx g) { this.g = g; }
        public Look look = new Look(); public abstract int MaxPixels { get; }      // render budget; anything above is upscaled
        public virtual void Step(float t, float dt) { }
        public abstract void Draw(Tex o, float t, float dt);
    }
}
