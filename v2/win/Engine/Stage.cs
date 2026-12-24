// Stage: a small world renderer for savers built from real geometry. Instanced meshes, two-cascade soft shadows, a mirror pass,
// point lights, ambient occlusion, fog with light shafts. Ported from Engine/Stage.swift; the shaders are Engine/stage.metal.
using System;
using System.Collections.Generic;

namespace Saver2
{
    struct F2 { public float x, y; public F2(float a, float b) { x = a; y = b; } public float Len { get { return M.Sqrt(x * x + y * y); } } }

    /// Column-major 4x4 matrices, same names as in the Swift engine.
    static class X
    {
        public static float[] Id() { return new float[] { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }; }
        public static float[] T(float x, float y, float z) { float[] m = Id(); m[12] = x; m[13] = y; m[14] = z; return m; }
        public static float[] T(F3 p) { return T(p.x, p.y, p.z); }
        public static float[] S(float x, float y, float z) { float[] m = Id(); m[0] = x; m[5] = y; m[10] = z; return m; }
        public static float[] S(float k) { return S(k, k, k); }
        public static float[] R(float a, F3 u)
        {
            u = M.Norm(u); float c = M.Cos(a), s = M.Sin(a), k = 1 - c;
            return new float[] { c + u.x * u.x * k, u.x * u.y * k + u.z * s, u.x * u.z * k - u.y * s, 0, u.x * u.y * k - u.z * s, c + u.y * u.y * k, u.y * u.z * k + u.x * s, 0, u.x * u.z * k + u.y * s, u.y * u.z * k - u.x * s, c + u.z * u.z * k, 0, 0, 0, 0, 1 };
        }
        public static float[] RX(float a) { return R(a, new F3(1, 0, 0)); }
        public static float[] RY(float a) { return R(a, new F3(0, 1, 0)); }
        public static float[] RZ(float a) { return R(a, new F3(0, 0, 1)); }
        public static float[] Mul(params float[][] m) { float[] r = m[0]; for (int i = 1; i < m.Length; i++) r = M.Mul(r, m[i]); return r; }
        /// Places an object at `p` with its -z axis along `d`.
        public static float[] Facing(F3 p, F3 d, float roll = 0)
        {
            F3 f = M.Norm(d), r = M.Norm(M.Cross(f, new F3(0, 1, 0))), u = M.Cross(r, f);
            float[] m = { r.x, r.y, r.z, 0, u.x, u.y, u.z, 0, -f.x, -f.y, -f.z, 0, p.x, p.y, p.z, 1 }; return roll == 0 ? m : M.Mul(m, RZ(roll));
        }
        public static float Len(F3 a) { return M.Sqrt(M.Dot(a, a)); }
        public static float Hash1(float n) { float s = M.Sin(n * 127.1f + 11.7f) * 43758.5453f; return s - M.Floor(s); }
        /// Smooth looping curve through rows of (time, values...); the last row's time is the loop length and repeats the first row's values.
        public static float[] Spline(float[][] k, float t)
        {
            int n = k.Length - 1, i = 0; float L = k[n][0], s = t % L; while (i < n - 1 && k[i + 1][0] <= s) i++;
            float[] Row(int j) { int q = ((j % n) + n) % n; float[] r = (float[])k[q].Clone(); r[0] += L * ((j - q) / n); return r; }
            float[] a = Row(i - 1), b = Row(i), c = Row(i + 1), d = Row(i + 2); float h = c[0] - b[0], u = (s - b[0]) / h, u2 = u * u, u3 = u2 * u; float[] o = new float[b.Length - 1];
            for (int j = 1; j < b.Length; j++) { float m0 = (c[j] - a[j]) / (c[0] - a[0]) * h, m1 = (d[j] - b[j]) / (d[0] - b[0]) * h; o[j - 1] = (2 * u3 - 3 * u2 + 1) * b[j] + (u3 - 2 * u2 + u) * m0 + (3 * u2 - 2 * u3) * c[j] + (u3 - u2) * m1; }
            return o;
        }
    }

    /// Same generator as the Swift one, so scattered objects land in the same places.
    struct Rng
    {
        ulong s; public Rng(ulong seed) { s = unchecked(seed * 0x9E3779B97F4A7C15UL) | 1; }
        public float F() { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return (float)(s >> 40) / (1 << 24); }
        public float F(float a, float b) { return a + (b - a) * F(); }
        public int I(int n) { return Math.Min(n - 1, (int)(F() * n)); }
    }

    sealed class Inst
    {
        public readonly float[] m; public readonly F4 a; public readonly float scale;
        public Inst(float[] m, F4 a) { this.m = m; this.a = a; float q(int c) { return m[c] * m[c] + m[c + 1] * m[c + 1] + m[c + 2] * m[c + 2]; } scale = M.Sqrt(M.Max(q(0), M.Max(q(4), q(8)))); }
        public Inst(float[] m) : this(m, new F4(1, 1, 1, 0)) { }
    }

    /// The per-frame world settings, laid out as `struct StageU` in stage.metal.
    sealed class StageU
    {
        public float[] lvp0 = X.Id(), lvp1 = X.Id();
        public F4 sun = new F4(0.4f, 0.8f, 0.3f, 1), sunCol = new F4(3, 2.6f, 2.1f, 0), skyT, skyH, gnd, fog = new F4(0.004f, 0.02f, 0, 1), fogCol = new F4(0.6f, 0.7f, 0.9f, 120), misc = new F4(0, -1000, 1, 0), dof = new F4(10, 0, 0, 0);
        readonly F4[] L = new F4[32];
        public void Lights(List<Lamp> l) { int n = Math.Min(16, l.Count); misc.x = n; for (int i = 0; i < n; i++) { L[i * 2] = new F4(l[i].p, l[i].r); L[i * 2 + 1] = new F4(l[i].c, 0); } }
        public float[] Data()
        {
            float[] o = new float[196]; lvp0.CopyTo(o, 0); lvp1.CopyTo(o, 16); int i = 32;
            foreach (F4 v in new[] { sun, sunCol, skyT, skyH, gnd, fog, fogCol, misc, dof }) v.Put(o, ref i); foreach (F4 v in L) v.Put(o, ref i); return o;
        }
    }
    struct Lamp { public F3 p, c; public float r; public Lamp(F3 p, float r, F3 c) { this.p = p; this.r = r; this.c = c; } }

    sealed class Mesh
    {
        public float[] v = new float[4096]; public int n; float[] x = X.Id(); F4 col = new F4(1, 1, 1, 0); float mat, ex; public int Count { get { return n / 12; } }
        public void With(float[] m, Action f) { float[] k = x; x = M.Mul(x, m); f(); x = k; }
        public Mesh Paint(float r, float g, float b, float m = 0, float ex = 0, float w = 0) { col = new F4(r, g, b, w); mat = m; this.ex = ex; return this; }
        F3 Nrm(F3 q)
        {
            F3 a = new F3(x[0], x[1], x[2]), b = new F3(x[4], x[5], x[6]), c = new F3(x[8], x[9], x[10]);
            F3 r = a * (q.x / M.Max(M.Dot(a, a), 1e-12f)) + b * (q.y / M.Max(M.Dot(b, b), 1e-12f)) + c * (q.z / M.Max(M.Dot(c, c), 1e-12f)); float l = X.Len(r); return l > 0 ? r * (1 / l) : new F3(0, 1, 0);
        }
        public void Add(F3 p, F3 nn)
        {
            if (n + 12 > v.Length) Array.Resize(ref v, v.Length * 2); F3 q = Nrm(nn);
            v[n++] = x[0] * p.x + x[4] * p.y + x[8] * p.z + x[12]; v[n++] = x[1] * p.x + x[5] * p.y + x[9] * p.z + x[13]; v[n++] = x[2] * p.x + x[6] * p.y + x[10] * p.z + x[14]; v[n++] = mat;
            v[n++] = q.x; v[n++] = q.y; v[n++] = q.z; v[n++] = ex; v[n++] = col.x; v[n++] = col.y; v[n++] = col.z; v[n++] = col.w;
        }
        public void Tri(F3 a, F3 b, F3 c) { F3 k = M.Cross(b - a, c - a); float l = X.Len(k); k = l > 0 ? k * (1 / l) : new F3(0, 1, 0); Add(a, k); Add(b, k); Add(c, k); }
        public void Quad(F3 a, F3 b, F3 c, F3 d) { Tri(a, b, c); Tri(a, c, d); }
        public void Box(F3 s, F3 p = new F3())
        {
            F3 P(float a, float b, float c) { return p + new F3(a * s.x / 2, b * s.y / 2, c * s.z / 2); }
            Quad(P(-1, -1, 1), P(1, -1, 1), P(1, 1, 1), P(-1, 1, 1)); Quad(P(1, -1, -1), P(-1, -1, -1), P(-1, 1, -1), P(1, 1, -1));
            Quad(P(1, -1, 1), P(1, -1, -1), P(1, 1, -1), P(1, 1, 1)); Quad(P(-1, -1, -1), P(-1, -1, 1), P(-1, 1, 1), P(-1, 1, -1));
            Quad(P(-1, 1, 1), P(1, 1, 1), P(1, 1, -1), P(-1, 1, -1)); Quad(P(-1, -1, -1), P(1, -1, -1), P(1, -1, 1), P(-1, -1, 1));
        }
        /// Surface of revolution about y. prof: (radius, height)
        public void Lathe(F2[] prof, int seg = 16, Func<float, float, float> shape = null)
        {
            F3 pt(int i, int j) { float a = (i % seg) / (float)seg * 2 * M.PI, r = prof[j].x * (shape == null ? 1 : shape(a, prof[j].y)); return new F3(M.Cos(a) * r, prof[j].y, -M.Sin(a) * r); }
            F3 nr(int i, int j) { F3 a = pt(i + 1, j) - pt((i + seg - 1) % seg, j), b = pt(i, Math.Min(j + 1, prof.Length - 1)) - pt(i, Math.Max(j - 1, 0)), q = M.Cross(a, b); return X.Len(q) < 1e-9f ? new F3(0, prof[j].y > prof[0].y ? 1 : -1, 0) : M.Norm(q); }
            for (int j = 0; j < prof.Length - 1; j++) for (int i = 0; i < seg; i++)
                {
                    F3 a = pt(i, j), b = pt(i + 1, j), c = pt(i + 1, j + 1), d = pt(i, j + 1), na = nr(i, j), nb = nr(i + 1, j), nc = nr(i + 1, j + 1), nd = nr(i, j + 1);
                    Add(a, na); Add(b, nb); Add(c, nc); Add(a, na); Add(c, nc); Add(d, nd);
                }
        }
        public void Ball(float r, F3 p, int seg = 12) { With(X.T(p), () => { F2[] q = new F2[seg / 2 + 1]; for (int i = 0; i < q.Length; i++) { float a = i / (float)(seg / 2) * M.PI - M.PI / 2; q[i] = new F2(M.Max(M.Cos(a), 0) * r, M.Sin(a) * r); } Lathe(q, seg); }); }
        /// Cylinder between two points
        public void Rod(F3 a, F3 b, float r0, float r1, int seg = 8)
        {
            F3 d = b - a; float l = X.Len(d); if (l < 1e-6f) return; d = d * (1 / l); F3 ax = M.Cross(new F3(0, 1, 0), d); float s = X.Len(ax);
            float[] q = s < 1e-6f ? (d.y > 0 ? X.Id() : X.RX(M.PI)) : X.R((float)Math.Atan2(s, d.y), ax);
            With(M.Mul(X.T(a), q), () => Lathe(new[] { new F2(0, 0), new F2(r0, 0), new F2(r0, 0), new F2(r1, l), new F2(r1, l), new F2(0, l) }, seg));
        }
        /// Height field y = h(x, z)
        public void Field(float x0, float x1, float z0, float z1, int nx, int nz, Func<float, float, float> h)
        {
            float dx = (x1 - x0) / nx, dz = (z1 - z0) / nz; int w = nx + 3; float[] y = new float[w * (nz + 3)];
            System.Threading.Tasks.Parallel.For(0, nz + 3, j => { for (int i = 0; i < w; i++) y[j * w + i] = h(x0 + (i - 1) * dx, z0 + (j - 1) * dz); });
            void put(int i, int j) { int k = (j + 1) * w + i + 1; Add(new F3(x0 + i * dx, y[k], z0 + j * dz), new F3((y[k - 1] - y[k + 1]) / dx, 2, (y[k - w] - y[k + w]) / dz)); }
            for (int j = 0; j < nz; j++) for (int i = 0; i < nx; i++) { put(i, j + 1); put(i + 1, j + 1); put(i + 1, j); put(i, j + 1); put(i + 1, j); put(i, j); }
        }
    }

    sealed class Group
    {
        public readonly uint vb; public readonly int count; public readonly float radius; public List<Inst> inst; public bool shadow = true, mirror = true;
        public Group low; public float lowAt = 1e9f;          // a simpler mesh for instances past lowAt, for reflections and for the wide shadow map
        internal readonly List<Inst>[] vis = { new List<Inst>(), new List<Inst>(), new List<Inst>(), new List<Inst>() }; internal readonly int[] at = new int[4];   // main, mirror, near shadow, wide shadow
        public Group(Mesh m, List<Inst> inst)
        {
            count = m.Count; this.inst = inst; for (int i = 0; i < m.n; i += 12) radius = M.Max(radius, X.Len(new F3(m.v[i], m.v[i + 1], m.v[i + 2])));
            Array.Resize(ref m.v, Math.Max(12, m.n)); GL.GenBuffers(1, out vb); GL.BindBuffer(GL.ARRAY_BUFFER, vb); GL.BufferData(GL.ARRAY_BUFFER, new IntPtr(m.v.Length * 4), m.v, GL.STATIC_DRAW);
        }
    }

    sealed class Stage
    {
        readonly Gfx g; public StageU u = new StageU(); public readonly List<Group> groups = new List<Group>();
        readonly Prog main, sh, skyP, half, comp, glowP, boltP; readonly uint vaoMesh, vaoSpr, ib, sb, shTex, shFbo; readonly int shSize; const int MAIN = 0, MIR = 1, SH0 = 2, SH1 = 3;
        Tex hdr, low, mir; MSTarget ms; uint mdp; float[] data = new float[1 << 16], spr = new float[4096]; int nGlow, nBolt; readonly List<float> glows = new List<float>(), bolts = new List<float>();
        public bool useMirror; public float shadowR0 = 30, shadowR1 = 160, shadowDepth = 400; public F3 focus;

        public Stage(Gfx g)
        {
            this.g = g; main = g.Program("stage_vs", "stage_fs"); sh = g.Program("stage_shadow_vs", "depth_fs"); skyP = g.Program("fsq_vs", "stage_sky"); half = g.Program("fsq_vs", "stage_half"); comp = g.Program("fsq_vs", "stage_comp");
            glowP = g.Program("spr_glow_vs", "spr_glow_fs"); boltP = g.Program("spr_bolt_vs", "bolt_fs"); GL.GenBuffers(1, out ib); GL.GenBuffers(1, out sb);
            GL.GenVertexArrays(1, out vaoMesh); GL.BindVertexArray(vaoMesh); for (uint i = 0; i < 8; i++) { GL.EnableVertexAttribArray(i); GL.VertexAttribDivisor(i, i < 3 ? 0u : 1u); }
            GL.GenVertexArrays(1, out vaoSpr); GL.BindVertexArray(vaoSpr); for (uint i = 0; i < 3; i++) { GL.EnableVertexAttribArray(i); GL.VertexAttribDivisor(i, 1); }
            GL.BindVertexArray(g.vao); shSize = g.Weak ? 1536 : 3072;
            GL.GenTextures(1, out shTex); GL.ActiveTexture(GL.TEXTURE0); GL.BindTexture(GL.TEXTURE_2D_ARRAY, shTex); GL.TexImage3D(GL.TEXTURE_2D_ARRAY, 0, (int)GL.DEPTH32F, shSize, shSize, 2, 0, GL.DEPTH_COMPONENT, GL.FLOAT, IntPtr.Zero);
            foreach (uint[] p in new[] { new[] { GL.MIN_FILTER, GL.LINEAR }, new[] { GL.MAG_FILTER, GL.LINEAR }, new[] { GL.WRAP_S, GL.CLAMP }, new[] { GL.WRAP_T, GL.CLAMP }, new[] { GL.COMPARE_MODE, GL.COMPARE_REF }, new[] { GL.COMPARE_FUNC, GL.LEQUAL }, new[] { 0x813Du, 0u } }) GL.TexParameteri(GL.TEXTURE_2D_ARRAY, p[0], (int)p[1]);
            GL.GenFramebuffers(1, out shFbo); GL.BindFramebuffer(GL.FRAMEBUFFER, shFbo); GL.DrawBuffer(0); GL.ReadBuffer(0); GL.FramebufferTextureLayer(GL.FRAMEBUFFER, GL.DEPTH_AT, shTex, 0, 0); Gfx.CheckFbo("shadow map");
        }
        static void Put(List<float> l, F3 a, float aw, F4 b, F3 c) { l.Add(a.x); l.Add(a.y); l.Add(a.z); l.Add(aw); l.Add(b.x); l.Add(b.y); l.Add(b.z); l.Add(b.w); l.Add(M.Max(c.x, 0)); l.Add(M.Max(c.y, 0)); l.Add(M.Max(c.z, 0)); l.Add(0); }
        public void Glow(F3 p, float r, F3 c, float kind = 0, float age = 0, float seed = 0) { Put(glows, p, r, new F4(kind, age, seed, 0), c); }
        public void Bolt(F3 a, F3 b, float r, F3 c) { Put(bolts, a, r, new F4(b, 0), c); }
        public Group Add(Mesh m, List<Inst> i = null) { Group q = new Group(m, i ?? new List<Inst> { new Inst(X.Id()) }); groups.Add(q); return q; }

        float[] Cascade(float r)
        {
            F3 s = M.Norm(u.sun.xyz), up = M.Abs(s.y) > 0.95f ? new F3(1, 0, 0) : new F3(0, 1, 0), a = M.Norm(M.Cross(up, s)), b = M.Cross(s, a);
            float px = 2 * r / shSize, cx = (float)Math.Round(M.Dot(focus, a) / px, MidpointRounding.AwayFromZero) * px, cy = (float)Math.Round(M.Dot(focus, b) / px, MidpointRounding.AwayFromZero) * px, cz = M.Dot(focus, s), D = shadowDepth;   // snapped to texels so edges don't crawl
            return new float[] { a.x / r, b.x / r, -s.x / D, 0, a.y / r, b.y / r, -s.y / D, 0, a.z / r, b.z / r, -s.z / D, 0, -cx / r, -cy / r, 0.5f + cz / D, 1 };
        }
        static F4[] Planes(float[] m)
        {
            F4[] o = new F4[4]; for (int k = 0; k < 4; k++) { int row = k / 2; float s = k % 2 == 0 ? 1 : -1; F4 q = new F4(m[3] + s * m[row], m[7] + s * m[4 + row], m[11] + s * m[8 + row], m[15] + s * m[12 + row]); float l = 1 / X.Len(q.xyz); o[k] = new F4(q.xyz * l, q.w * l); }
            return o;
        }
        static bool Vis(F4[] p, F3 c, float r) { foreach (F4 a in p) if (a.x * c.x + a.y * c.y + a.z * c.z + a.w < -r) return false; return true; }

        void Ensure(int w, int h)
        {
            if (hdr != null && hdr.w == w && hdr.h == h) return;
            if (hdr != null) { hdr.Free(); low.Free(); mir.Free(); ms.Free(); GL.DeleteRenderbuffers(1, ref mdp); }
            hdr = g.Texture(w, h); ms = new MSTarget(w, h, 4); low = g.Texture(w / 2, h / 2); mir = g.Texture(useMirror ? w / 2 : 4, useMirror ? h / 2 : 4);
            GL.BindFramebuffer(GL.FRAMEBUFFER, mir.fbo); GL.GenRenderbuffers(1, out mdp); GL.BindRenderbuffer(GL.RENDERBUFFER, mdp); GL.RenderbufferStorageMultisample(GL.RENDERBUFFER, 0, GL.DEPTH32F, mir.w, mir.h); GL.FramebufferRenderbuffer(GL.FRAMEBUFFER, GL.DEPTH_AT, GL.RENDERBUFFER, mdp); Gfx.CheckFbo("mirror");
        }
        void Each(int slot)
        {
            GL.BindVertexArray(vaoMesh);
            foreach (Group q in groups)
            {
                int c = q.vis[slot].Count; if (c == 0) continue;
                GL.BindBuffer(GL.ARRAY_BUFFER, q.vb); for (uint i = 0; i < 3; i++) GL.VertexAttribPointer(i, 4, GL.FLOAT, 0, 48, new IntPtr(i * 16));
                GL.BindBuffer(GL.ARRAY_BUFFER, ib); for (uint i = 0; i < 5; i++) GL.VertexAttribPointer(3 + i, 4, GL.FLOAT, 0, 80, new IntPtr(q.at[slot] * 80L + i * 16));
                GL.DrawArraysInstanced(GL.TRIANGLES, 0, q.count, c);
            }
            GL.BindVertexArray(g.vao);
        }
        void Sprites()
        {
            if (nGlow + nBolt == 0) return;
            g.Depth(GL.GREATER, false); GL.Enable(GL.BLEND); GL.BlendFuncSeparate(GL.ONE, GL.ONE, GL.ZERO, GL.ONE); GL.BindVertexArray(vaoSpr); GL.BindBuffer(GL.ARRAY_BUFFER, sb);
            if (nGlow > 0) { for (uint i = 0; i < 3; i++) GL.VertexAttribPointer(i, 4, GL.FLOAT, 0, 48, new IntPtr(i * 16)); g.Use(glowP); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 6, nGlow); }
            if (nBolt > 0) { for (uint i = 0; i < 3; i++) GL.VertexAttribPointer(i, 4, GL.FLOAT, 0, 48, new IntPtr(nGlow * 48L + i * 16)); g.Use(boltP); GL.DrawArraysInstanced(GL.TRIANGLES, 0, 6, nBolt); }
            GL.BindVertexArray(g.vao); GL.Disable(GL.BLEND);
        }
        void Shadow() { GL.ActiveTexture(GL.TEXTURE0); GL.BindTexture(GL.TEXTURE_2D_ARRAY, shTex); }

        /// `extra` draws inside the main pass (depth on, uniforms 0 and 1 set).
        public void Render(Tex o, FrameU f, Action extra)
        {
            Ensure(o.w, o.h); u.lvp0 = Cascade(shadowR0); u.lvp1 = Cascade(shadowR1);
            // the mirrored camera sees the world reflected about y = misc.y
            FrameU fm = f.Copy();
            if (useMirror) { float y = u.misc.y; fm.vp = M.Mul(f.vp, new float[] { 1, 0, 0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 0, 2 * y, 0, 1 }); fm.ivp = M.Inverse(fm.vp); fm.eye.y = 2 * y - f.eye.y; fm.right.y *= -1; fm.up.y *= -1; fm.fwd.y *= -1; fm.resX = mir.w; fm.resY = mir.h; }
            F4[] pm = Planes(f.vp), pr = Planes(fm.vp), p0 = Planes(u.lvp0), p1 = Planes(u.lvp1); F3 eye = f.eye.xyz; int total = 0;
            foreach (Group q in groups) foreach (List<Inst> l in q.vis) l.Clear();
            foreach (Group q in groups)
            {
                Group lo = q.low ?? q;
                foreach (Inst i in q.inst)
                {
                    F3 c = new F3(i.m[12], i.m[13], i.m[14]); float r = q.radius * i.scale, d = X.Len(c - eye) - r;
                    if (Vis(pm, c, r)) (d > q.lowAt ? lo : q).vis[MAIN].Add(i);
                    if (useMirror && q.mirror && Vis(pr, c, r)) lo.vis[MIR].Add(i);
                    if (q.shadow) { if (Vis(p0, c, r)) q.vis[SH0].Add(i); if (Vis(p1, c, r)) lo.vis[SH1].Add(i); }
                }
            }
            foreach (Group q in groups) for (int s = 0; s < 4; s++)
                {
                    q.at[s] = total; int need = (total + q.vis[s].Count) * 20; if (need > data.Length) Array.Resize(ref data, Math.Max(need, data.Length * 2));
                    int k = total * 20; foreach (Inst i in q.vis[s]) { Array.Copy(i.m, 0, data, k, 16); data[k + 16] = i.a.x; data[k + 17] = i.a.y; data[k + 18] = i.a.z; data[k + 19] = i.a.w; k += 20; } total += q.vis[s].Count;
                }
            if (total > 0) { GL.BindBuffer(GL.ARRAY_BUFFER, ib); GL.BufferData(GL.ARRAY_BUFFER, new IntPtr(total * 80L), data, GL.STREAM_DRAW); }
            nGlow = glows.Count / 12; nBolt = bolts.Count / 12; int ns = glows.Count + bolts.Count;
            if (ns > 0) { if (ns > spr.Length) spr = new float[ns * 2]; glows.CopyTo(spr, 0); bolts.CopyTo(spr, glows.Count); GL.BindBuffer(GL.ARRAY_BUFFER, sb); GL.BufferData(GL.ARRAY_BUFFER, new IntPtr(ns * 4L), spr, GL.STREAM_DRAW); glows.Clear(); bolts.Clear(); }

            float[] fd = (float[])f.Data().Clone(), ud = u.Data(); GL.Disable(GL.SCISSOR_TEST); GL.Disable(GL.BLEND); g.Uni(0, fd); g.Uni(1, ud);
            GL.BindFramebuffer(GL.FRAMEBUFFER, shFbo); GL.Viewport(0, 0, shSize, shSize); g.Depth(GL.LESS, true); GL.Enable(GL.DEPTH_CLAMP); GL.Enable(GL.POLYGON_OFFSET_FILL); GL.PolygonOffset(2.2f, 2); GL.ClearDepth(1); g.Use(sh);
            for (int i = 0; i < 2; i++) { GL.FramebufferTextureLayer(GL.FRAMEBUFFER, GL.DEPTH_AT, shTex, 0, i); GL.Clear(GL.DEPTH_BIT); g.UniInt(4, i); Each(SH0 + i); }
            GL.Disable(GL.DEPTH_CLAMP); GL.Disable(GL.POLYGON_OFFSET_FILL); GL.ClearDepth(0);
            if (useMirror)
            {
                float w = u.misc.w; u.misc.w = 1; g.Uni(1, u.Data()); u.misc.w = w; g.Uni(0, fm.Data()); g.Bind(1, low); Shadow();   // the mirror itself must not be bound while it is drawn
                GL.BindFramebuffer(GL.FRAMEBUFFER, mir.fbo); GL.Viewport(0, 0, mir.w, mir.h); g.Depth(GL.ALWAYS, true); GL.ClearColor(0, 0, 0, 1); GL.Clear(GL.COLOR_BIT | GL.DEPTH_BIT);
                g.Depth(GL.ALWAYS, false); g.Use(skyP); GL.DrawArrays(GL.TRIANGLES, 0, 3); g.Depth(GL.GREATER, true); g.Use(main); Each(MIR); g.Uni(0, fd); g.Uni(1, ud);
            }
            ms.Begin(); Shadow(); g.Bind(1, mir);
            g.Depth(GL.ALWAYS, false); g.Use(skyP); GL.DrawArrays(GL.TRIANGLES, 0, 3); g.Depth(GL.GREATER, true); g.Use(main); Each(MAIN);
            if (extra != null) extra(); Sprites(); GL.DepthMask(1); ms.Resolve(hdr);
            Shadow(); g.Bind(1, hdr); g.Full(half, low); g.Bind(0, hdr); g.Bind(1, low); g.Full(comp, o);
        }
    }
}
