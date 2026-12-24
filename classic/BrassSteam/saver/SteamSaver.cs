// Brass & Steam screensaver for Windows 11, 2000-nit HDR10 - airships, clockwork and a steampunk city at dusk.
// Native OpenGL 3.3 (P/Invoke, no dependencies); the Blender-built models are embedded as resources.
// Scenes: 1 sky armada (airships and clockwork birds sweep past trailing cogs, keys, watches and gauges),
//         2 grand orrery (three tilted rings of treasures tick round a great pocket watch, airships circling),
//         3 gearworks quilt (two meshing gears turn in a quilt that lifts into strands that become an airship).
// Beat = a great clockwork: CLANK ... tock.
// Args: /s fullscreen, /p <hwnd> preview, /c config, /shot <dir> <w> <h> <t1,t2,..> offline frames.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Brass & Steam Screensaver")]
[assembly: AssemblyVersion("1.0.0.0")]

namespace SteamSaver
{
    // ------------------------------------------------------------------ math
    struct V3
    {
        public float X, Y, Z;
        public V3(float x, float y, float z) { X = x; Y = y; Z = z; }
        public static V3 operator +(V3 a, V3 b) { return new V3(a.X + b.X, a.Y + b.Y, a.Z + b.Z); }
        public static V3 operator -(V3 a, V3 b) { return new V3(a.X - b.X, a.Y - b.Y, a.Z - b.Z); }
        public static V3 operator *(V3 a, float s) { return new V3(a.X * s, a.Y * s, a.Z * s); }
        public float Len { get { return (float)Math.Sqrt(X * X + Y * Y + Z * Z); } }
        public V3 Norm { get { float l = Len; return l > 1e-8f ? this * (1f / l) : new V3(0, 0, 1); } }
        public static float Dot(V3 a, V3 b) { return a.X * b.X + a.Y * b.Y + a.Z * b.Z; }
        public static V3 Cross(V3 a, V3 b) { return new V3(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X); }
        public static V3 Lerp(V3 a, V3 b, float t) { return a + (b - a) * t; }
    }

    struct Q
    {
        public float X, Y, Z, W;
        public Q(float x, float y, float z, float w) { X = x; Y = y; Z = z; W = w; }
        public static readonly Q Id = new Q(0, 0, 0, 1);
        public static Q Axis(V3 a, float ang)
        {
            a = a.Norm; float s = (float)Math.Sin(ang * 0.5);
            return new Q(a.X * s, a.Y * s, a.Z * s, (float)Math.Cos(ang * 0.5));
        }
        public static Q operator *(Q a, Q b)
        {
            return new Q(a.W * b.X + a.X * b.W + a.Y * b.Z - a.Z * b.Y,
                         a.W * b.Y - a.X * b.Z + a.Y * b.W + a.Z * b.X,
                         a.W * b.Z + a.X * b.Y - a.Y * b.X + a.Z * b.W,
                         a.W * b.W - a.X * b.X - a.Y * b.Y - a.Z * b.Z);
        }
        public static Q Slerp(Q a, Q b, float t)
        {
            float d = a.X * b.X + a.Y * b.Y + a.Z * b.Z + a.W * b.W;
            if (d < 0) { b = new Q(-b.X, -b.Y, -b.Z, -b.W); d = -d; }
            float wa, wb;
            if (d > 0.9995f) { wa = 1 - t; wb = t; }
            else
            {
                float th = (float)Math.Acos(d), s = (float)Math.Sin(th);
                wa = (float)Math.Sin((1 - t) * th) / s; wb = (float)Math.Sin(t * th) / s;
            }
            Q r = new Q(a.X * wa + b.X * wb, a.Y * wa + b.Y * wb, a.Z * wa + b.Z * wb, a.W * wa + b.W * wb);
            float l = (float)Math.Sqrt(r.X * r.X + r.Y * r.Y + r.Z * r.Z + r.W * r.W);
            return new Q(r.X / l, r.Y / l, r.Z / l, r.W / l);
        }
        // rotation whose +Z (model front) points along f
        public static Q Look(V3 f)
        {
            f = f.Norm;
            V3 up = Math.Abs(f.Y) > 0.98f ? new V3(0, 0, 1) : new V3(0, 1, 0);
            V3 x = V3.Cross(up, f).Norm, y = V3.Cross(f, x);
            float m00 = x.X, m01 = y.X, m02 = f.X, m10 = x.Y, m11 = y.Y, m12 = f.Y, m20 = x.Z, m21 = y.Z, m22 = f.Z;
            float tr = m00 + m11 + m22;
            if (tr > 0) { float s = (float)Math.Sqrt(tr + 1) * 2; return new Q((m21 - m12) / s, (m02 - m20) / s, (m10 - m01) / s, 0.25f * s); }
            if (m00 > m11 && m00 > m22) { float s = (float)Math.Sqrt(1 + m00 - m11 - m22) * 2; return new Q(0.25f * s, (m01 + m10) / s, (m02 + m20) / s, (m21 - m12) / s); }
            if (m11 > m22) { float s = (float)Math.Sqrt(1 + m11 - m00 - m22) * 2; return new Q((m01 + m10) / s, 0.25f * s, (m12 + m21) / s, (m02 - m20) / s); }
            { float s = (float)Math.Sqrt(1 + m22 - m00 - m11) * 2; return new Q((m02 + m20) / s, (m12 + m21) / s, 0.25f * s, (m10 - m01) / s); }
        }
    }

    static class M4
    {
        public static float[] Perspective(float fovy, float aspect, float n, float f)
        {
            float c = 1f / (float)Math.Tan(fovy / 2);
            return new float[] { c / aspect, 0, 0, 0, 0, c, 0, 0, 0, 0, (f + n) / (n - f), -1, 0, 0, 2 * f * n / (n - f), 0 };
        }
        public static float[] LookAt(V3 eye, V3 at, V3 up)
        {
            V3 f = (at - eye).Norm, s = V3.Cross(f, up).Norm, u = V3.Cross(s, f);
            return new float[] { s.X, u.X, -f.X, 0, s.Y, u.Y, -f.Y, 0, s.Z, u.Z, -f.Z, 0,
                                 -V3.Dot(s, eye), -V3.Dot(u, eye), V3.Dot(f, eye), 1 };
        }
        public static float[] Mul(float[] a, float[] b)
        {
            float[] r = new float[16];
            for (int c = 0; c < 4; c++)
                for (int rr = 0; rr < 4; rr++)
                {
                    float s = 0;
                    for (int k = 0; k < 4; k++) s += a[k * 4 + rr] * b[c * 4 + k];
                    r[c * 4 + rr] = s;
                }
            return r;
        }
    }

    // ------------------------------------------------------------------ OpenGL bindings
    static class GL
    {
        const string LIB = "opengl32.dll";
        [DllImport(LIB, EntryPoint = "glClear")] public static extern void Clear(uint mask);
        [DllImport(LIB, EntryPoint = "glClearColor")] public static extern void ClearColor(float r, float g, float b, float a);
        [DllImport(LIB, EntryPoint = "glViewport")] public static extern void Viewport(int x, int y, int w, int h);
        [DllImport(LIB, EntryPoint = "glScissor")] public static extern void Scissor(int x, int y, int w, int h);
        [DllImport(LIB, EntryPoint = "glEnable")] public static extern void Enable(uint cap);
        [DllImport(LIB, EntryPoint = "glDisable")] public static extern void Disable(uint cap);
        [DllImport(LIB, EntryPoint = "glDepthFunc")] public static extern void DepthFunc(uint f);
        [DllImport(LIB, EntryPoint = "glGetString")] public static extern IntPtr GetString(uint name);
        [DllImport(LIB, EntryPoint = "glGetIntegerv")] public static extern void GetIntegerv(uint name, out int v);
        [DllImport(LIB, EntryPoint = "glGenTextures")] public static extern void GenTextures(int n, out uint t);
        [DllImport(LIB, EntryPoint = "glDeleteTextures")] public static extern void DeleteTextures(int n, ref uint t);
        [DllImport(LIB, EntryPoint = "glFlush")] public static extern void Flush();
        [DllImport(LIB, EntryPoint = "glBindTexture")] public static extern void BindTexture(uint target, uint t);
        [DllImport(LIB, EntryPoint = "glTexParameteri")] public static extern void TexParameteri(uint target, uint p, int v);
        [DllImport(LIB, EntryPoint = "glTexParameterf")] public static extern void TexParameterf(uint target, uint p, float v);
        [DllImport(LIB, EntryPoint = "glTexImage2D")] public static extern void TexImage2D(uint target, int level, int ifmt, int w, int h, int border, uint fmt, uint type, IntPtr data);
        [DllImport(LIB, EntryPoint = "glPixelStorei")] public static extern void PixelStorei(uint p, int v);
        [DllImport(LIB, EntryPoint = "glReadPixels")] public static extern void ReadPixels(int x, int y, int w, int h, uint fmt, uint type, IntPtr data);
        [DllImport(LIB, EntryPoint = "glDrawArrays")] public static extern void DrawArrays(uint mode, int first, int count);
        [DllImport(LIB, EntryPoint = "glFinish")] public static extern void Finish();
        [DllImport(LIB)] public static extern IntPtr wglCreateContext(IntPtr hdc);
        [DllImport(LIB)] public static extern bool wglMakeCurrent(IntPtr hdc, IntPtr ctx);
        [DllImport(LIB)] public static extern bool wglDeleteContext(IntPtr ctx);
        [DllImport(LIB)] public static extern IntPtr wglGetProcAddress(string name);
        [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string name);
        [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr mod, string name);

        public delegate void D_GenBuffers(int n, out uint b);
        public delegate void D_BindBuffer(uint target, uint b);
        public delegate void D_BufferData(uint target, IntPtr size, IntPtr data, uint usage);
        public delegate void D_GenVertexArrays(int n, out uint a);
        public delegate void D_BindVertexArray(uint a);
        public delegate void D_EnableVertexAttribArray(uint i);
        public delegate void D_VertexAttribPointer(uint i, int size, uint type, bool norm, int stride, IntPtr off);
        public delegate void D_VertexAttribDivisor(uint i, uint d);
        public delegate uint D_CreateShader(uint type);
        public delegate void D_ShaderSource(uint s, int count, [MarshalAs(UnmanagedType.LPArray, ArraySubType = UnmanagedType.LPStr)] string[] src, int[] len);
        public delegate void D_CompileShader(uint s);
        public delegate void D_GetShaderiv(uint s, uint p, out int v);
        public delegate void D_GetShaderInfoLog(uint s, int max, out int len, StringBuilder log);
        public delegate uint D_CreateProgram();
        public delegate void D_AttachShader(uint p, uint s);
        public delegate void D_LinkProgram(uint p);
        public delegate void D_UseProgram(uint p);
        public delegate int D_GetUniformLocation(uint p, string name);
        public delegate void D_Uniform1f(int l, float v);
        public delegate void D_Uniform1i(int l, int v);
        public delegate void D_Uniform2f(int l, float a, float b);
        public delegate void D_Uniform3f(int l, float a, float b, float c);
        public delegate void D_UniformMatrix4fv(int l, int count, bool transpose, float[] v);
        public delegate void D_ActiveTexture(uint t);
        public delegate void D_GenerateMipmap(uint target);
        public delegate void D_DrawArraysInstanced(uint mode, int first, int count, int inst);
        public delegate void D_GenFramebuffers(int n, out uint f);
        public delegate void D_BindFramebuffer(uint target, uint f);
        public delegate void D_DeleteFramebuffers(int n, ref uint f);
        public delegate void D_GenRenderbuffers(int n, out uint r);
        public delegate void D_BindRenderbuffer(uint target, uint r);
        public delegate void D_DeleteRenderbuffers(int n, ref uint r);
        public delegate void D_RenderbufferStorageMultisample(uint target, int samples, uint fmt, int w, int h);
        public delegate void D_FramebufferRenderbuffer(uint target, uint att, uint rbt, uint rb);
        public delegate uint D_CheckFramebufferStatus(uint target);
        public delegate void D_BlitFramebuffer(int sx0, int sy0, int sx1, int sy1, int dx0, int dy0, int dx1, int dy1, uint mask, uint filter);
        public delegate bool D_SwapInterval(int i);
        public delegate void D_FramebufferTexture2D(uint target, uint att, uint textarget, uint tex, int level);
        public delegate IntPtr D_DXOpenDevice(IntPtr dxDevice);
        public delegate IntPtr D_DXRegisterObject(IntPtr hDevice, IntPtr dxObject, uint name, uint type, uint access);
        public delegate bool D_DXLockObjects(IntPtr hDevice, int count, IntPtr[] objs);
        public static D_FramebufferTexture2D FramebufferTexture2D;
        public static D_DXOpenDevice DXOpenDevice; public static D_DXRegisterObject DXRegisterObject;
        public static D_DXLockObjects DXLockObjects, DXUnlockObjects;

        public static D_GenBuffers GenBuffers; public static D_BindBuffer BindBuffer; public static D_BufferData BufferData;
        public static D_GenVertexArrays GenVertexArrays; public static D_BindVertexArray BindVertexArray;
        public static D_EnableVertexAttribArray EnableVertexAttribArray; public static D_VertexAttribPointer VertexAttribPointer;
        public static D_VertexAttribDivisor VertexAttribDivisor; public static D_CreateShader CreateShader;
        public static D_ShaderSource ShaderSource; public static D_CompileShader CompileShader; public static D_GetShaderiv GetShaderiv;
        public static D_GetShaderInfoLog GetShaderInfoLog; public static D_CreateProgram CreateProgram; public static D_AttachShader AttachShader;
        public static D_LinkProgram LinkProgram; public static D_GetShaderiv GetProgramiv; public static D_GetShaderInfoLog GetProgramInfoLog;
        public static D_UseProgram UseProgram; public static D_GetUniformLocation GetUniformLocation;
        public static D_Uniform1f Uniform1f; public static D_Uniform1i Uniform1i; public static D_Uniform2f Uniform2f; public static D_Uniform3f Uniform3f;
        public static D_UniformMatrix4fv UniformMatrix4fv; public static D_ActiveTexture ActiveTexture; public static D_GenerateMipmap GenerateMipmap;
        public static D_DrawArraysInstanced DrawArraysInstanced; public static D_GenFramebuffers GenFramebuffers; public static D_BindFramebuffer BindFramebuffer;
        public static D_DeleteFramebuffers DeleteFramebuffers; public static D_GenRenderbuffers GenRenderbuffers; public static D_BindRenderbuffer BindRenderbuffer;
        public static D_DeleteRenderbuffers DeleteRenderbuffers; public static D_RenderbufferStorageMultisample RenderbufferStorageMultisample;
        public static D_FramebufferRenderbuffer FramebufferRenderbuffer; public static D_CheckFramebufferStatus CheckFramebufferStatus;
        public static D_BlitFramebuffer BlitFramebuffer; public static D_SwapInterval SwapInterval;

        static T Load<T>(string name, bool optional) where T : class
        {
            IntPtr p = wglGetProcAddress(name);
            long v = p.ToInt64();
            if (v == 0 || v == 1 || v == 2 || v == 3 || v == -1) p = GetProcAddress(GetModuleHandle(LIB), name);
            if (p == IntPtr.Zero)
            {
                if (optional) return null;
                throw new Exception("OpenGL function missing: " + name + " (needs an OpenGL 3.3 driver)");
            }
            return (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T));
        }

        public static void LoadAll()
        {
            GenBuffers = Load<D_GenBuffers>("glGenBuffers", false); BindBuffer = Load<D_BindBuffer>("glBindBuffer", false);
            BufferData = Load<D_BufferData>("glBufferData", false); GenVertexArrays = Load<D_GenVertexArrays>("glGenVertexArrays", false);
            BindVertexArray = Load<D_BindVertexArray>("glBindVertexArray", false);
            EnableVertexAttribArray = Load<D_EnableVertexAttribArray>("glEnableVertexAttribArray", false);
            VertexAttribPointer = Load<D_VertexAttribPointer>("glVertexAttribPointer", false);
            VertexAttribDivisor = Load<D_VertexAttribDivisor>("glVertexAttribDivisor", false);
            CreateShader = Load<D_CreateShader>("glCreateShader", false); ShaderSource = Load<D_ShaderSource>("glShaderSource", false);
            CompileShader = Load<D_CompileShader>("glCompileShader", false); GetShaderiv = Load<D_GetShaderiv>("glGetShaderiv", false);
            GetShaderInfoLog = Load<D_GetShaderInfoLog>("glGetShaderInfoLog", false); CreateProgram = Load<D_CreateProgram>("glCreateProgram", false);
            AttachShader = Load<D_AttachShader>("glAttachShader", false); LinkProgram = Load<D_LinkProgram>("glLinkProgram", false);
            GetProgramiv = Load<D_GetShaderiv>("glGetProgramiv", false); GetProgramInfoLog = Load<D_GetShaderInfoLog>("glGetProgramInfoLog", false);
            UseProgram = Load<D_UseProgram>("glUseProgram", false); GetUniformLocation = Load<D_GetUniformLocation>("glGetUniformLocation", false);
            Uniform1f = Load<D_Uniform1f>("glUniform1f", false); Uniform1i = Load<D_Uniform1i>("glUniform1i", false);
            Uniform2f = Load<D_Uniform2f>("glUniform2f", false); Uniform3f = Load<D_Uniform3f>("glUniform3f", false);
            UniformMatrix4fv = Load<D_UniformMatrix4fv>("glUniformMatrix4fv", false); ActiveTexture = Load<D_ActiveTexture>("glActiveTexture", false);
            GenerateMipmap = Load<D_GenerateMipmap>("glGenerateMipmap", false);
            DrawArraysInstanced = Load<D_DrawArraysInstanced>("glDrawArraysInstanced", false);
            GenFramebuffers = Load<D_GenFramebuffers>("glGenFramebuffers", false); BindFramebuffer = Load<D_BindFramebuffer>("glBindFramebuffer", false);
            DeleteFramebuffers = Load<D_DeleteFramebuffers>("glDeleteFramebuffers", false);
            GenRenderbuffers = Load<D_GenRenderbuffers>("glGenRenderbuffers", false); BindRenderbuffer = Load<D_BindRenderbuffer>("glBindRenderbuffer", false);
            DeleteRenderbuffers = Load<D_DeleteRenderbuffers>("glDeleteRenderbuffers", false);
            RenderbufferStorageMultisample = Load<D_RenderbufferStorageMultisample>("glRenderbufferStorageMultisample", false);
            FramebufferRenderbuffer = Load<D_FramebufferRenderbuffer>("glFramebufferRenderbuffer", false);
            CheckFramebufferStatus = Load<D_CheckFramebufferStatus>("glCheckFramebufferStatus", false);
            BlitFramebuffer = Load<D_BlitFramebuffer>("glBlitFramebuffer", false);
            SwapInterval = Load<D_SwapInterval>("wglSwapIntervalEXT", true);
            FramebufferTexture2D = Load<D_FramebufferTexture2D>("glFramebufferTexture2D", false);
            DXOpenDevice = Load<D_DXOpenDevice>("wglDXOpenDeviceNV", true);
            DXRegisterObject = Load<D_DXRegisterObject>("wglDXRegisterObjectNV", true);
            DXLockObjects = Load<D_DXLockObjects>("wglDXLockObjectsNV", true);
            DXUnlockObjects = Load<D_DXLockObjects>("wglDXUnlockObjectsNV", true);
        }

        public const uint RGBA16F = 0x881A, RGB10_A2 = 0x8059, UINT_2_10_10_10_REV = 0x8368, CLAMP_EDGE = 0x812F;

        public const uint TRIANGLES = 4, DEPTH_TEST = 0x0B71, LEQUAL = 0x0203, COLOR_BIT = 0x4000, DEPTH_BIT = 0x100,
            TEXTURE_2D = 0x0DE1, RGBA = 0x1908, RGBA8 = 0x8058, BGRA = 0x80E1, UBYTE = 0x1401, FLOAT = 0x1406,
            MIN_FILTER = 0x2801, MAG_FILTER = 0x2800, LINEAR = 0x2601, NEAREST = 0x2600, LINEAR_MIPMAP_LINEAR = 0x2703,
            WRAP_S = 0x2802, WRAP_T = 0x2803, REPEAT = 0x2901, ARRAY_BUFFER = 0x8892, STATIC_DRAW = 0x88E4, STREAM_DRAW = 0x88E0,
            VERTEX_SHADER = 0x8B31, FRAGMENT_SHADER = 0x8B30, COMPILE_STATUS = 0x8B81, LINK_STATUS = 0x8B82,
            TEXTURE0 = 0x84C0, FRAMEBUFFER = 0x8D40, READ_FRAMEBUFFER = 0x8CA8, DRAW_FRAMEBUFFER = 0x8CA9, RENDERBUFFER = 0x8D41,
            COLOR_ATTACHMENT0 = 0x8CE0, DEPTH_ATTACHMENT = 0x8D00, DEPTH24 = 0x81A6, FRAMEBUFFER_COMPLETE = 0x8CD5,
            SCISSOR_TEST = 0x0C11, MAX_ANISOTROPY = 0x84FE, PACK_ALIGNMENT = 0x0D05, MAX_SAMPLES = 0x8D57,
            VERSION = 0x1F02, RENDERER = 0x1F01;

        public static string Str(uint name) { IntPtr p = GetString(name); return p == IntPtr.Zero ? "?" : Marshal.PtrToStringAnsi(p); }
    }

    static class Win
    {
        [StructLayout(LayoutKind.Sequential)]
        public struct PFD
        {
            public ushort nSize, nVersion; public uint dwFlags; public byte iPixelType, cColorBits, cRedBits, cRedShift, cGreenBits, cGreenShift,
            cBlueBits, cBlueShift, cAlphaBits, cAlphaShift, cAccumBits, cAccumRedBits, cAccumGreenBits, cAccumBlueBits, cAccumAlphaBits,
            cDepthBits, cStencilBits, cAuxBuffers, iLayerType, bReserved; public uint dwLayerMask, dwVisibleMask, dwDamageMask;
        }
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr h);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
        [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern IntPtr SetParent(IntPtr child, IntPtr parent);
        [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int idx, int v);
        [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v);
        [DllImport("gdi32.dll")] public static extern int ChoosePixelFormat(IntPtr dc, ref PFD p);
        [DllImport("gdi32.dll")] public static extern bool SetPixelFormat(IntPtr dc, int f, ref PFD p);
        [DllImport("gdi32.dll")] public static extern bool SwapBuffers(IntPtr dc);
    }

    // ------------------------------------------------------------------ settings
    class Settings
    {
        const string KEY = @"Software\BrassSteamSaver";
        public int Density = 1;        // 0 sparse, 1 normal, 2 dense
        public int SceneSeconds = 45;
        public bool Hdr = true;        // HDR10 output when Windows HDR is on
        public int PeakNits = 2000;
        public float DensityScale { get { return Density == 0 ? 1.3f : Density == 2 ? 0.82f : 1.0f; } }
        public static Settings Load()
        {
            Settings s = new Settings();
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(KEY))
                {
                    if (k != null)
                    {
                        s.Density = Math.Max(0, Math.Min(2, (int)k.GetValue("Density", 1)));
                        s.SceneSeconds = Math.Max(15, Math.Min(300, (int)k.GetValue("SceneSeconds", 45)));
                        s.Hdr = (int)k.GetValue("Hdr", 1) != 0;
                        s.PeakNits = Math.Max(400, Math.Min(10000, (int)k.GetValue("PeakNits", 2000)));
                    }
                }
            }
            catch { }
            return s;
        }
        public void Save()
        {
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(KEY))
            {
                k.SetValue("Density", Density, RegistryValueKind.DWord);
                k.SetValue("SceneSeconds", SceneSeconds, RegistryValueKind.DWord);
                k.SetValue("Hdr", Hdr ? 1 : 0, RegistryValueKind.DWord);
                k.SetValue("PeakNits", PeakNits, RegistryValueKind.DWord);
            }
        }
    }

    // ------------------------------------------------------------------ choreography
    // A = per-object animation: bird wings, propellers, watch hands, gauge needle
    // Tint = 2*code + amount (code 1 brass gear, 2 copper hub, 3 dark field, 4 spark); Calm 0..1 damps the sway
    struct Pose { public V3 P; public Q R; public float S, Glow, A, Calm, Tint; }

    // a closed curve with an arc-length table, so objects can be spaced evenly along it
    class Curve
    {
        const int N = 1440;
        readonly float[] x = new float[N + 1], y = new float[N + 1], s = new float[N + 1];
        public readonly float Len;
        // a closed polyline (x0, y0, x1, y1, ...), resampled evenly
        public Curve(float[] pts, float sc, float oy)
        {
            int n = pts.Length / 2;
            float[] cum = new float[n + 1];
            for (int i = 0; i < n; i++)
            {
                int j = (i + 1) % n;
                cum[i + 1] = cum[i] + (float)Math.Sqrt((pts[2 * j] - pts[2 * i]) * (pts[2 * j] - pts[2 * i]) + (pts[2 * j + 1] - pts[2 * i + 1]) * (pts[2 * j + 1] - pts[2 * i + 1]));
            }
            int seg = 0;
            for (int i = 0; i <= N; i++)
            {
                float d = cum[n] * i / N;
                while (seg < n - 1 && cum[seg + 1] < d) seg++;
                int j = (seg + 1) % n;
                float f = (d - cum[seg]) / Math.Max(1e-6f, cum[seg + 1] - cum[seg]);
                x[i] = sc * (pts[2 * seg] + (pts[2 * j] - pts[2 * seg]) * f);
                y[i] = sc * (pts[2 * seg + 1] + (pts[2 * j + 1] - pts[2 * seg + 1]) * f) + oy;
            }
            s[0] = 0;
            for (int i = 1; i <= N; i++) s[i] = s[i - 1] + (float)Math.Sqrt((x[i] - x[i - 1]) * (x[i] - x[i - 1]) + (y[i] - y[i - 1]) * (y[i] - y[i - 1]));
            Len = s[N];
        }
        public V3 At(float u)
        {
            float f0 = u - (float)Math.Floor(u), ss = f0 * Len;
            int lo = 0, hi = N;
            while (hi - lo > 1) { int m = (lo + hi) >> 1; if (s[m] <= ss) lo = m; else hi = m; }
            float f = (ss - s[lo]) / Math.Max(1e-6f, s[hi] - s[lo]);
            return new V3(x[lo] + (x[hi] - x[lo]) * f, y[lo] + (y[hi] - y[lo]) * f, 0);
        }
    }

    class Choreo
    {
        public const float CAM_D = 3.0f;                       // camera distance; plane z=0 spans y in [-1,1]
        public const int KINDS = 10;
        // airship, cog gear, pocket watch, top hat, clockwork bird, hot-air balloon, tesla coil, spyglass, skeleton key, pressure gauge
        static readonly float[] KSIZE = { 1.50f, 0.75f, 0.70f, 0.70f, 0.80f, 0.90f, 0.80f, 0.85f, 0.75f, 0.65f };
        static readonly float[] KWEIGHT = { 0.08f, 0.14f, 0.11f, 0.09f, 0.10f, 0.09f, 0.08f, 0.09f, 0.11f, 0.11f };
        const float TRANS = 4.5f;
        public const float BAR = 2.0f;                         // a great clockwork: CLANK ... tock

        public float Aspect;
        readonly float dens;
        readonly float sceneLen;
        Pose[] a = new Pose[0], b = new Pose[0];
        public int[] Kind = new int[0];

        public Choreo(float aspect, Settings st) { Aspect = aspect; dens = st.DensityScale; sceneLen = st.SceneSeconds; BuildCurves(); }

        static float Hash(int i, int salt)
        {
            double v = Math.Sin(i * 12.9898 + salt * 78.233) * 43758.5453;
            return (float)(v - Math.Floor(v));
        }
        static float Smooth(float x) { x = Math.Max(0, Math.Min(1, x)); return x * x * (3 - 2 * x); }
        static float Sin(double x) { return (float)Math.Sin(x); }
        static float Cos(double x) { return (float)Math.Cos(x); }
        static float Mod(float x, float m) { float r = x % m; return r < 0 ? r + m : r; }

        static float Env(float x) { return x < 0 ? 0f : Smooth(x / 0.04f) * (float)Math.Exp(-x / 0.20f); }
        static float Env2(float x) { return x < 0 ? 0f : Smooth(x / 0.6f) * (float)Math.Exp(-x / 1.1f); }
        public static float Beat(float t)
        {
            float ph = Mod(t, BAR);
            return Env(ph) + 0.5f * Env(ph - 1.0f);
        }

        static int PickKind(float h)
        {
            float acc = 0;
            for (int k = 0; k < KINDS; k++) { acc += KWEIGHT[k]; if (h < acc) return k; }
            return KINDS - 1;
        }
        static bool Facing(int k) { return k == 0 || k == 4 || k == 7 || k == 8; }             // airships, birds, spyglasses, keys: front along +x
        static bool Upright(int k) { return k == 3 || k == 5 || k == 6; }                       // hats, balloons, tesla coils

        void Ensure(int n)
        {
            if (a.Length >= n) return;
            int m = Math.Max(n, a.Length * 2);
            Array.Resize(ref a, m); Array.Resize(ref b, m);
            int old = Kind.Length;
            Array.Resize(ref Kind, m);
            for (int i = old; i < m; i++) Kind[i] = PickKind(Hash(i, 1));
            Kind[0] = 2;                                        // the great pocket watch at the heart of the orrery
        }

        public void Timeline(double t, out int scene, out float local, out float blend)
        {
            float L = sceneLen;
            double cyc = t / L;
            scene = (int)Math.Floor(cyc) % 3;
            local = (float)(t - Math.Floor(cyc) * L);
            blend = local > L - TRANS ? Smooth((local - (L - TRANS)) / TRANS) : 0f;
        }

        public float[] Palette(double t)
        {
            int sc; float lo, bl; Timeline(t, out sc, out lo, out bl);
            float[][] P = {
                new float[] { 1.0f, 0.60f, 0.20f,   0.20f, 0.70f, 0.65f,   0.030f, 0.018f, 0.010f },  // amber / verdigris / sepia dusk
                new float[] { 0.95f, 0.40f, 0.20f,  0.45f, 0.35f, 0.95f,   0.014f, 0.010f, 0.030f },  // copper / violet / smoky night
                new float[] { 1.0f, 0.78f, 0.30f,   0.15f, 0.75f, 0.70f,   0.006f, 0.016f, 0.022f },   // gold / teal / deep sea-green night
            };
            float[] x = P[sc], y = P[(sc + 1) % 3], r = new float[9];
            for (int i = 0; i < 9; i++) r[i] = x[i] + (y[i] - x[i]) * bl;
            return r;
        }

        // ---- shapes: an airship in profile (nose right, tail fins, gondola below), traced as a closed outline
        static Curve airshipShape;
        static void BuildCurves()
        {
            if (airshipShape != null) return;
            float[] p = { 1.35f, 0.20f,  1.20f, 0.45f,  0.80f, 0.62f,  0.20f, 0.70f,  -0.40f, 0.66f,  -0.85f, 0.52f,  -1.05f, 0.85f,
                          -1.40f, 0.90f,  -1.35f, 0.40f,  -1.25f, 0.20f,  -1.40f, -0.05f,  -1.35f, -0.45f,  -1.05f, -0.35f,
                          -0.85f, -0.12f,  -0.40f, -0.25f,  -0.25f, -0.32f,  -0.30f, -0.65f,  0.45f, -0.65f,  0.40f, -0.30f,
                          0.80f, -0.20f,  1.20f, -0.05f };
            airshipShape = new Curve(p, 0.82f, -0.05f);
        }

        // a great gear laid into the quilt, turning: 1 brass rim, teeth and spokes, 2 copper hub
        static int SunCell(V3 g, float t)
        {
            float r = (float)Math.Sqrt(g.X * g.X + g.Y * g.Y);
            float a = (float)Math.Atan2(g.Y, g.X) - t * 0.30f;
            if (r < 0.26f) return 2;
            if (r > 0.55f && r < 0.80f) return 1;
            if (r >= 0.80f && r < 1.06f && Math.Cos(6 * a) > 0.25f) return 1;
            if (r < 0.55f)
            {
                float d = Mod(a + 1.0471976f, 2.0943951f) - 1.0471976f;
                if (Math.Abs(r * Math.Sin(d)) < 0.11f) return 1;
            }
            return 0;
        }

        // ---- flight helpers: a flyer faces its velocity and banks into its turns (airships only gently); birds flap when climbing, glide in a dive
        static Q FromBasis(V3 x, V3 y, V3 z)
        {
            float m00 = x.X, m10 = x.Y, m20 = x.Z, m01 = y.X, m11 = y.Y, m21 = y.Z, m02 = z.X, m12 = z.Y, m22 = z.Z;
            float tr = m00 + m11 + m22, q;
            if (tr > 0) { q = (float)Math.Sqrt(tr + 1) * 2; return new Q((m21 - m12) / q, (m02 - m20) / q, (m10 - m01) / q, 0.25f * q); }
            if (m00 > m11 && m00 > m22) { q = (float)Math.Sqrt(1 + m00 - m11 - m22) * 2; return new Q(0.25f * q, (m01 + m10) / q, (m02 + m20) / q, (m21 - m12) / q); }
            if (m11 > m22) { q = (float)Math.Sqrt(1 + m11 - m00 - m22) * 2; return new Q((m01 + m10) / q, 0.25f * q, (m12 + m21) / q, (m02 - m20) / q); }
            q = (float)Math.Sqrt(1 + m22 - m00 - m11) * 2; return new Q((m02 + m20) / q, (m12 + m21) / q, 0.25f * q, (m10 - m01) / q);
        }
        static Q Fly(V3 pm, V3 p0, V3 pp, float e, out V3 T, out float flap) { return Fly(pm, p0, pp, e, out T, out flap, false); }
        static Q Fly(V3 pm, V3 p0, V3 pp, float e, out V3 T, out float flap, bool level)
        {
            T = (pp - pm).Norm;
            if (level) T = new V3(T.X, T.Y * 0.35f, T.Z).Norm;
            V3 acc = (pp - p0 * 2f + pm) * (1f / (e * e));
            V3 U0 = new V3(0, 1, 0) - T * T.Y;
            U0 = U0.Len < 0.2f ? new V3(0, 0, 1) : U0.Norm;
            V3 Sd = V3.Cross(T, U0);
            float bank = Math.Max(-1.1f, Math.Min(1.1f, (float)Math.Atan(V3.Dot(acc, Sd) / 1.1f))) * (level ? 0.35f : 1f);
            V3 U = U0 * Cos(bank) + Sd * Sin(bank);
            flap = 0.30f + 0.70f * Smooth((T.Y + 0.10f) / 0.35f);
            return FromBasis(T, U, V3.Cross(T, U));
        }
        // the clockwork drives the flyers: on every CLANK they lunge forward, then settle back to cruising speed
        static float Surge(float t)
        {
            float n = (float)Math.Floor(t / BAR), f = t - n * BAR;
            return n * 1.15f + 0.8f * Smooth(f / 0.8f) + 0.35f * Smooth((f - 0.6f) / 0.6f);
        }
        static void PickHeroes(int[] Kind, int from, int count, int[] hero, int[] want)
        {
            int h = 0;
            for (int i = from; i < count && h < hero.Length; i++)
            {
                if (Kind[i] != want[h]) continue;
                bool used = false; for (int q = 0; q < h; q++) if (hero[q] == i) used = true;
                if (!used) { hero[h++] = i; i = from - 1; }
            }
            for (int i = from; h < hero.Length; i++) hero[h++] = i;           // (never short in practice)
        }

        // ---- scene 1: sky armada — great airships cruise the dusk on wide sweeping circuits, passing close by and away
        //      behind the clock tower, propellers whirring, while clockwork birds dart and dive between them; every
        //      CLANK of the clockwork drives them forward, and each trails a spiralling wake of cogs, keys and watches
        const int ND1 = 5;
        static readonly int[] HERO1 = { 0, 0, 0, 4, 4 };
        static V3 HeroPath(int d, float s, float W)
        {
            float a = Hash(d, 71) * 6.28f, b = Hash(d, 72) * 6.28f;
            float ax = (1.05f + 0.35f * Hash(d, 74)) * W;
            return new V3(ax * Sin(s + a),
                          d < 3 ? 0.20f + 0.25f * Sin(2 * s + b) + 0.40f * (Hash(d, 75) - 0.5f) : 0.10f + 0.55f * Sin(2 * s + b) + 0.20f * Sin(3 * s + a),
                          -0.40f + 1.20f * Cos(s + a));
        }
        static float HeroS(int d, float t)
        {
            float v = (d < 3 ? 0.12f + 0.05f * Hash(d, 73) : 0.24f + 0.08f * Hash(d, 73)) * (Hash(d, 76) < 0.5f ? -1f : 1f);
            return v * (t + Surge(t + Hash(d, 77) * 0.3f)) + Hash(d, 78) * 6.28f;
        }
        int SceneLanes(bool toB, float t)
        {
            float W = Aspect;
            int count = Math.Max(90, (int)Math.Round(170f / dens));
            Ensure(count);
            Pose[] o = toB ? b : a;
            int[] hero = new int[ND1];
            PickHeroes(Kind, 0, count, hero, HERO1);
            const float e = 0.004f;
            for (int d = 0; d < ND1; d++)
            {
                int i = hero[d];
                float sd = HeroS(d, t);
                V3 T; float flap;
                o[i].P = HeroPath(d, sd, W);
                o[i].R = Fly(HeroPath(d, sd - e, W), o[i].P, HeroPath(d, sd + e, W), e, out T, out flap, d < 3);
                o[i].S = d < 3 ? 0.40f + 0.06f * Hash(d, 79) : 0.26f;
                o[i].Glow = 0.4f + 1.0f * Beat(t); o[i].Calm = 1f; o[i].A = flap;
            }
            int nonHero = count - ND1, wakeTotal = (int)(nonHero * 0.7f), w = 0;
            for (int i = 0; i < count; i++)
            {
                bool isHero = false;
                for (int d = 0; d < ND1; d++) if (hero[d] == i) isHero = true;
                if (isHero) continue;
                int kd = Kind[i];
                float h1 = Hash(i, 81), h2 = Hash(i, 82), h3 = Hash(i, 83);
                if (w < wakeTotal)
                {
                    int d = w % 4; if (d == 3) d = 3 + (w / 4) % 2; int k = w / 4 + 1;
                    float sd = HeroS(d, t), dir = Hash(d, 76) < 0.5f ? -1f : 1f;
                    float sl = sd - dir * (0.13f + 0.05f * k + 0.02f * h1);
                    V3 c = HeroPath(d, sl, W), cf = HeroPath(d, sl + dir * 0.004f, W) - c;
                    V3 T = cf.Norm, N = V3.Cross(T, new V3(0, 1, 0)).Norm, B = V3.Cross(N, T);
                    float phi = h2 * 6.28f + t * (1.2f + 1.3f * h3) * (h3 < 0.5f ? -1f : 1f);
                    float rad = 0.04f + 0.020f * k * (0.7f + 0.6f * h1);
                    o[i].P = c + (N * Cos(phi) + B * Sin(phi)) * rad;
                    if (Facing(kd))
                    {
                        V3 Tw; float fl;
                        o[i].R = Fly(c - cf, c, c + cf, 0.004f, out Tw, out fl, kd == 0); o[i].A = fl;
                    }
                    else
                        o[i].R = Q.Axis(new V3(h1 - 0.5f, h2 - 0.5f, h3 - 0.5f).Norm, t * (1.0f + 1.6f * h2) + h3 * 6f);
                    o[i].S = 0.10f / dens * Math.Max(0.35f, 1.05f - 0.035f * k) * (0.85f + 0.3f * h3);
                    o[i].Glow = 0.3f + 1.1f * Beat(t - 0.07f * k); o[i].Calm = 0.15f;
                    w++;
                }
                else
                {
                    float z = -2.2f - 1.2f * h1;
                    float half = W * (CAM_D - z) / CAM_D + 0.3f, span = 2 * half;
                    float x = Mod(h2 * span + t * (0.03f + 0.05f * h3), span) - half;
                    o[i].P = new V3(x, (2 * h3 - 1) * (CAM_D - z) / CAM_D * 0.95f + 0.1f * Sin(t * 0.3 + i), z);
                    o[i].R = Q.Axis(new V3(0, 1, 0), t * 0.3f + i) * Q.Axis(new V3(0, 0, 1), 0.3f * Sin(t * 0.4 + i));
                    o[i].S = 0.08f / dens * (0.8f + 0.4f * h2);
                    o[i].Glow = 0.2f + 0.6f * Beat(t - 0.3f * h1); o[i].Calm = 0.6f;
                }
            }
            return count;
        }

        // ---- scene 2: grand orrery — a great pocket watch hangs in the sky while three tilted rings of treasures turn round
        //      it in clockwork ticks (each ring its own pace and direction), swelling on the CLANK; airships and a
        //      clockwork bird circle the whole machine
        const int ND2 = 3;
        static readonly int[] HERO2 = { 0, 0, 4 };
        static V3 Orbit(int d, float t, float W)
        {
            float tt = t + Surge(t + 0.2f * d);
            float sp = d == 2 ? 0.55f : 0.22f + 0.05f * d;
            float ph = -tt * sp + d * 2.1f;
            float R = (1.55f + 0.25f * Sin(tt * 0.31 + d * 2.0)) * Math.Min(1.2f, W / 1.3f);
            float y = d == 2 ? 0.1f + 0.6f * Sin(2 * ph + 1.0) : (d == 0 ? 0.55f : -0.45f) + 0.12f * Sin(tt * 0.4 + d);
            return new V3(R * Cos(ph), y, 0.9f * R * Sin(ph) - 0.3f);
        }
        // the escapement: a ring jumps forward a notch every half second, easing in like a ticking hand
        static float Tick(float t, float step)
        {
            float n = (float)Math.Floor(t / 0.5f), f = t - n * 0.5f;
            return (n + Smooth(f / 0.16f)) * step;
        }
        int SceneDance(bool toB, float t)
        {
            float W = Aspect;
            int n = Math.Max(60, (int)Math.Round(120f / dens));
            int count = 1 + n;
            Ensure(count);
            Pose[] o = toB ? b : a;
            float bc = Beat(t);
            o[0].P = new V3(0f, 0.02f, -0.25f);
            o[0].R = Q.Axis(new V3(0, 1, 0), 0.25f * Sin(t * 0.21)) * Q.Axis(new V3(1, 0, 0), 0.10f * Sin(t * 0.17));
            o[0].S = 0.50f; o[0].Glow = 0.3f + bc; o[0].Calm = 1f;
            int[] hero = new int[ND2];
            PickHeroes(Kind, 1, count, hero, HERO2);
            const float e = 0.01f;
            for (int d = 0; d < ND2; d++)
            {
                int i = hero[d];
                V3 T; float flap;
                o[i].P = Orbit(d, t, W);
                o[i].R = Fly(Orbit(d, t - e, W), o[i].P, Orbit(d, t + e, W), e, out T, out flap, d < 2);
                o[i].S = d < 2 ? 0.30f : 0.20f; o[i].Glow = 0.4f + 1.0f * bc; o[i].Calm = 1f; o[i].A = flap;
            }
            float sc = Math.Min(1.2f, W / 1.3f);
            float[] RR = { 0.78f, 1.12f, 1.46f }, TX = { 1.20f, 1.30f, 1.10f }, TZ = { 0.30f, -0.35f, 0.05f }, ST = { 0.16f, -0.12f, 0.09f };
            float tot = RR[0] + RR[1] + RR[2];
            int m = n - ND2, j = 0;
            for (int idx = 1; idx < count; idx++)
            {
                bool isHero = false;
                for (int d = 0; d < ND2; d++) if (hero[d] == idx) isHero = true;
                if (isHero) continue;
                float u = (float)j / m; j++;
                int r = u < RR[0] / tot ? 0 : u < (RR[0] + RR[1]) / tot ? 1 : 2;
                float u0 = r == 0 ? 0 : r == 1 ? RR[0] / tot : (RR[0] + RR[1]) / tot, u1 = r == 0 ? RR[0] / tot : r == 1 ? (RR[0] + RR[1]) / tot : 1f;
                float fr = (u - u0) / (u1 - u0);
                float R = RR[r] * sc * (1f + 0.08f * Beat(t - 0.25f * r));
                float th = fr * 6.2831853f + Tick(t + 0.11f * r, ST[r]);
                Q ring = Q.Axis(new V3(0, 0, 1), TZ[r]) * Q.Axis(new V3(1, 0, 0), TX[r]);
                V3 p = Rot(ring, new V3(R * Cos(th), R * Sin(th), 0)) + new V3(0, 0.02f, -0.25f);
                V3 tan = Rot(ring, new V3(-Sin(th), Cos(th), 0)) * (ST[r] < 0 ? -1f : 1f);
                int kd = Kind[idx];
                o[idx].P = p;
                if (Facing(kd))
                {
                    V3 T; float flap;
                    o[idx].R = Fly(p - tan * 0.01f, p, p + tan * 0.01f, 0.01f, out T, out flap, true); o[idx].A = flap;
                }
                else
                    o[idx].R = Q.Axis(new V3(0, 1, 0), 0.4f * Sin(th + t * 0.3)) * Q.Axis(new V3(0, 0, 1), 0.15f * Sin(t * 0.5 + idx));
                o[idx].S = 0.10f / dens;
                o[idx].Glow = 0.3f + 1.2f * Beat(t - 0.25f * r - 0.3f * fr); o[idx].Calm = 0.6f;
            }
            return count;
        }

        // ---- scene 3: gearworks quilt — a quilt with a great gear laid into it, turning on its hub,
        //      steam-blast shockwaves flipping the tiles on each CLANK, lifts into two strands spiralling round a loop;
        //      the loop settles into an airship, then the quilt lands
        const float CYC = 19f;
        public static V3 Rot(Q q, V3 v)
        {
            V3 u = new V3(q.X, q.Y, q.Z);
            V3 t = V3.Cross(u, v) * 2f;
            return v + t * q.W + V3.Cross(u, t);
        }

        static V3 Loop(float th, float morph, float t)
        {
            float s = Sin(th), c = Cos(th);
            V3 orbit = new V3(1.55f * c, 0.62f * s * (1 + 0.20f * Sin(2 * th + t * 0.6)) + 0.10f * Sin(3 * th - t * 0.8),
                              0.42f * Sin(2 * th) + 0.15f * Cos(3 * th + t * 0.5));
            V3 h = airshipShape.At(th / 6.2831853f);
            V3 shape = new V3(h.X, h.Y, 0.12f * Sin(3 * th));
            V3 p = V3.Lerp(orbit, shape, morph);
            Q R = Q.Axis(new V3(0.3f, 1, 0.1f), 0.30f * Sin(t * 0.17) * (1 - 0.7f * morph)) *
                  Q.Axis(new V3(1, 0, 0), 0.20f * Sin(t * 0.13 + 1) * (1 - 0.7f * morph)) *
                  Q.Axis(new V3(0, 0, 1), 0.06f * Sin(t * 0.8) * morph);            // the airship rides the air
            return Rot(R, p);
        }

        static float Morph(float c)
        {
            if (c < 8f) return 0f;
            if (c < 10.5f) return Smooth((c - 8f) / 2.5f);
            return 1f;
        }

        public float SwoopAmount(float lt)
        {
            float c = Mod(lt, CYC);
            if (c < 2.5f) return 0f;
            if (c < 5.5f) return Smooth((c - 2.5f) / 3f);
            if (c < 13.5f) return 1f;
            if (c < 16.5f) return 1f - Smooth((c - 13.5f) / 3f);
            return 0f;
        }

        // each BOOM sends a shockwave out from a new spot: tiles leap and flip over as it passes (a whole turn, so they land
        // as they were); the previous bar's wave is still finishing far away while the next one starts
        static Q Shock(V3 g, float t, float W, out float lift)
        {
            float n = (float)Math.Floor(t / BAR), ph = t - n * BAR;
            Q q = Q.Id; lift = 0f;
            for (int k = 0; k < 2; k++)
            {
                int bar = (int)n - k;
                float pk = ph + k * BAR;
                V3 src = new V3((2 * Hash(bar, 91) - 1) * 0.8f * W, (2 * Hash(bar, 92) - 1) * 0.6f, 0);
                V3 dlt = g - src;
                float f = Smooth((pk * 1.7f - dlt.Len) / 0.55f);
                V3 ax = dlt.Len < 1e-3f ? new V3(1, 0, 0) : new V3(-dlt.Y, dlt.X, 0).Norm;
                q = q * Q.Axis(ax, f * 6.2831853f);
                lift += 0.28f * Sin(Math.PI * f);
            }
            return q;
        }

        int SceneQuilt(bool toB, float t, float lt)
        {
            float W = Aspect, H = 1f, gs = 0.235f * dens;
            int cols = (int)Math.Ceiling(2 * W / gs), rows = (int)Math.Ceiling(2 * H / gs);
            int count = cols * rows;
            Ensure(count);
            Pose[] o = toB ? b : a;
            const int S = 3;
            int perS = (count + S - 1) / S;
            float c = Mod(lt, CYC), morph = Morph(c);
            float maxD = (float)Math.Sqrt(W * W + H * H);
            for (int i = 0; i < count; i++)
            {
                int cx = i % cols, cy = i / cols;
                V3 g = new V3((cx - (cols - 1) * 0.5f) * gs, (cy - (rows - 1) * 0.5f) * gs, 0);
                float dist = g.Len / maxD;
                int cell = SunCell(g, t);
                bool inShape = cell > 0;
                bool spark = cell == 0 && Hash(i, 61) > 0.86f;
                float beat = Beat(t - g.Len * 0.6f);
                float u = (g.X + W) / (2 * W);
                float wv = Sin(u * 6.0 - t * 1.0 + g.Y * 1.7), wd = Cos(u * 6.0 - t * 1.0 + g.Y * 1.7);
                float tw = spark ? (float)Math.Pow(0.5 + 0.5 * Math.Sin(t * 1.6 + Hash(i, 12) * 40), 4) : 0f;
                int kd = Kind[i];
                Pose plane;
                float lift; Q flip = Shock(g, t, W, out lift);
                plane.P = g + new V3(0, 0.02f * wv, (inShape ? 0.12f : 0f) + 0.08f * wv + 0.05f * beat + lift);
                plane.R = flip * Q.Axis(new V3(0, 1, 0), -0.30f * wd + (Facing(kd) ? 0.35f : 0f)) * Q.Axis(new V3(1, 0, 0), 0.10f * Sin(t * 0.5 + i));
                plane.S = 0.105f / dens * (inShape ? 1.04f + 0.08f * beat : 0.92f + 0.12f * tw);
                plane.Glow = inShape ? 0.45f + 0.5f * beat : 0.15f + 0.9f * tw;
                plane.A = 1;
                float code = cell == 1 ? 1f : cell == 2 ? 2f : spark ? 4f : 3f;
                plane.Tint = 2f * code + 0.85f;

                int s = i % S; float uu = (float)(i / S) / perS;
                float th = (float)(uu * 2 * Math.PI + t * 0.30f);
                V3 kp = Loop(th, morph, t), kf = Loop(th + 0.01f, morph, t) - kp;
                V3 T = kf.Norm, Nn = V3.Cross(T, new V3(0, 0, 1)).Norm, B = V3.Cross(T, Nn);
                if (s < 2)
                {
                    float twa = th * 6f + t * 0.8f + s * 3.14159f;
                    kp = kp + (Nn * Cos(twa) + B * Sin(twa)) * (0.18f - 0.15f * morph);
                }
                Pose sw;
                sw.P = new V3(kp.X * 1.05f, kp.Y, kp.Z - 0.15f);
                if (Facing(kd))
                {
                    float tilt = Math.Max(-0.6f, Math.Min(0.6f, (float)Math.Atan2(T.Y, Math.Abs(T.X))));
                    sw.R = Q.Axis(new V3(0, 0, 1), T.X < 0 ? -tilt : tilt) * Q.Axis(new V3(0, 1, 0), T.X < 0 ? 3.14159265f : 0f);
                }
                else
                    sw.R = Q.Axis(new V3(0, 0, 1), -0.2f * (float)Math.Atan2(T.Y, T.X) * (1 - morph)) *
                           Q.Axis(new V3(0, 1, 0), 0.4f * Sin(th * 2 + t * 0.4)) * Q.Axis(new V3(1, 0, 0), 0.15f * Sin(t * 0.5 + i));
                sw.S = (s < 2 ? 0.12f : 0.105f) * (1 - 0.28f * morph) / dens;
                sw.Glow = 0.35f + 0.65f * (float)Math.Pow(0.5 + 0.5 * Math.Sin(th * 4 - t * 1.6 + s), 4);
                sw.A = 1; sw.Tint = 0;

                float bi;
                if (c < 2.5f) bi = 0;
                else if (c < 13.5f) bi = Smooth((c - 2.5f - 1.4f * dist) / 1.6f);
                else bi = 1 - Smooth((c - 13.5f - 1.3f * Hash(i, 13)) / 1.7f);
                o[i].P = V3.Lerp(plane.P, sw.P, bi) + new V3(0, 0, 0.6f * Sin(Math.PI * bi));
                o[i].R = Q.Slerp(plane.R, sw.R, bi);
                o[i].S = plane.S + (sw.S - plane.S) * bi;
                o[i].Glow = plane.Glow + (sw.Glow - plane.Glow) * bi;
                o[i].Calm = 0.5f;
                o[i].Tint = TintScale(plane.Tint, 1 - bi);
            }
            return count;
        }

        public static float TintScale(float w, float k)
        {
            float code = (float)Math.Floor(w / 2);
            return code <= 0 ? 0f : code * 2 + (w - code * 2) * Math.Max(0f, Math.Min(1f, k));
        }

        int Scene(int id, bool toB, float t, float lt)
        {
            Pose[] o = toB ? b : a;
            for (int i = 0; i < o.Length; i++) { o[i].Tint = 0; o[i].A = 1; }
            if (id == 0) return SceneLanes(toB, t);
            if (id == 1) return SceneDance(toB, t);
            return SceneQuilt(toB, t, lt);
        }

        public int Evaluate(double time, out Pose[] outp, out float swoop)
        {
            int sc; float local, bl;
            Timeline(time, out sc, out local, out bl);
            float t = (float)time;
            int nx = (sc + 1) % 3;
            float ltCur = sc == 2 ? local + TRANS : 0f;
            float ltNext = nx == 2 ? Math.Max(0f, local - (sceneLen - TRANS)) : 0f;
            int na = Scene(sc, false, t, ltCur);
            float swA = sc == 2 ? SwoopAmount(ltCur) : 0.55f, swB = nx == 2 ? SwoopAmount(ltNext) : 0.55f;
            swoop = swA + (swB - swA) * bl;                     // the camera drifts in every scene
            if (bl <= 0f) { Finish(na, t); outp = a; return na; }
            int nb = Scene(nx, true, t, ltNext);
            int n = Math.Max(na, nb);
            Ensure(n);
            for (int i = 0; i < n; i++)
            {
                Pose pa = i < na ? a[i] : b[i], pb = i < nb ? b[i] : a[i];
                float sa = i < na ? pa.S : 0f, sb = i < nb ? pb.S : 0f;
                float s = Smooth((bl - 0.35f * Hash(i, 17)) / 0.65f);
                // objects are swept up in one arc towards you on the way to their new place, as if by a spell
                float hop = Sin(Math.PI * s);
                a[i].P = V3.Lerp(pa.P, pb.P, s) + new V3(0, 0.16f * hop * hop, 0.50f * hop);
                a[i].R = Q.Slerp(pa.R, pb.R, s);
                a[i].S = sa + (sb - sa) * s;
                a[i].Glow = pa.Glow + (pb.Glow - pa.Glow) * s + 0.6f * hop * hop;
                a[i].Calm = pa.Calm + (pb.Calm - pa.Calm) * s;
                a[i].A = pa.A + (pb.A - pa.A) * s;
                float ta = i < na ? pa.Tint : 0f, tb = i < nb ? pb.Tint : 0f;
                a[i].Tint = s < 0.5f ? TintScale(ta, 1 - 2 * s) : TintScale(tb, 2 * s - 1);
            }
            Finish(n, t);
            outp = a;
            return n;
        }

        static Q Spin(int i, float t)
        {
            Q q = Q.Axis(new V3(0, 1, 0), 0.32f * Sin(t * (0.40 + 0.30 * Hash(i, 21)) + i)) *
                  Q.Axis(new V3(1, 0, 0), 0.10f * Sin(t * (0.36 + 0.26 * Hash(i, 22)) + 2 * i)) *
                  Q.Axis(new V3(0, 0, 1), 0.07f * Sin(t * (0.31 + 0.26 * Hash(i, 31)) + 3 * i));
            float P = 12f + 10f * Hash(i, 26);
            float ph = t / P + Hash(i, 27) * 7f;
            int ev = (int)Math.Floor(ph);
            float f = ph - ev;
            int key = ev * 7919 + i * 31;
            float dur = (3.0f + 1.5f * Hash(key, 28)) / P;
            if (Hash(key, 29) < 0.30f && f < dur)
            {
                float e = 0.5f - 0.5f * Cos(Math.PI * f / dur);
                q = q * Q.Axis(new V3(0, 1, 0), e * 6.2831853f * (Hash(key, 34) < 0.5f ? -1 : 1));
            }
            return q;
        }

        void Finish(int n, float t)
        {
            for (int i = 0; i < n; i++)
            {
                int k = Kind[i];
                float calm = Math.Max(a[i].Calm, 0.3f);
                if (Upright(k) || Facing(k)) calm = Math.Max(calm, 0.75f);
                if (i == 0 && k == 0) calm = 1f;
                a[i].R = a[i].R * Q.Slerp(Spin(i, t), Q.Id, calm);
                float ph = Hash(i, 61) * 6.28f;
                const float WRAP = 75.398224f;                                                   // 24 pi: every spin rate lands whole
                if (k == 1) a[i].R = a[i].R * Q.Axis(new V3(0, 0, 1), Tick(t + ph, Hash(i, 62) < 0.5f ? 0.26f : -0.26f));   // gears tick round
                if (k == 4) a[i].A = a[i].A * Sin(t * 7.0 + ph);                                // clockwork bird wings
                else if (k == 0) a[i].A = Mod(t * 14f + ph, WRAP);                              // propellers
                else if (k == 2) a[i].A = Mod(t * 0.9f + ph * 4f, WRAP);                        // watch hands
                else if (k == 9) a[i].A = Mod(t * 1.7f + ph, WRAP);                             // gauge needle
                else a[i].A = 0f;
            }
        }

        public float KindSize(int k) { return KSIZE[k]; }
    }
    // ------------------------------------------------------------------ renderer
    class Mesh { public uint Vao, Vbo, Ibo; public int Verts; public float Norm; }

    class Renderer
    {
        static readonly string[] NAMES = { "airship", "gear", "watch", "tophat", "bird", "balloon", "tesla", "spyglass", "key", "gauge" };
        const int NK = Choreo.KINDS;
        Mesh[] meshes = new Mesh[NK];
        uint objProg, bgProg, bgVao;
        uint msFbo, msColor, msDepth; int fbW, fbH, samples;
        Dictionary<string, int> uni = new Dictionary<string, int>();
        float[][] inst = new float[NK][];
        int[] instN = new int[NK];
        readonly Settings st;
        Dictionary<int, Choreo> choreos = new Dictionary<int, Choreo>();

        public Renderer(Settings s) { st = s; for (int i = 0; i < NK; i++) inst[i] = new float[20 * 64]; }

        static Stream Res(string name)
        {
            Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name);
            if (s == null) throw new Exception("missing resource " + name);
            return s;
        }

        uint Shader(uint type, string src)
        {
            uint s = GL.CreateShader(type);
            GL.ShaderSource(s, 1, new string[] { src }, null);
            GL.CompileShader(s);
            int ok; GL.GetShaderiv(s, GL.COMPILE_STATUS, out ok);
            if (ok == 0)
            {
                StringBuilder sb = new StringBuilder(8192); int len;
                GL.GetShaderInfoLog(s, 8192, out len, sb);
                throw new Exception("shader compile failed:\n" + sb);
            }
            return s;
        }
        uint Program(string vs, string fs)
        {
            uint p = GL.CreateProgram();
            GL.AttachShader(p, Shader(GL.VERTEX_SHADER, vs));
            GL.AttachShader(p, Shader(GL.FRAGMENT_SHADER, fs));
            GL.LinkProgram(p);
            int ok; GL.GetProgramiv(p, GL.LINK_STATUS, out ok);
            if (ok == 0)
            {
                StringBuilder sb = new StringBuilder(8192); int len;
                GL.GetProgramInfoLog(p, 8192, out len, sb);
                throw new Exception("shader link failed:\n" + sb);
            }
            return p;
        }
        int U(uint prog, string name)
        {
            string key = prog + ":" + name; int l;
            if (!uni.TryGetValue(key, out l)) { l = GL.GetUniformLocation(prog, name); uni[key] = l; }
            return l;
        }

        uint Texture(Bitmap bmp)
        {
            uint t; GL.GenTextures(1, out t);
            GL.BindTexture(GL.TEXTURE_2D, t);
            Rectangle r = new Rectangle(0, 0, bmp.Width, bmp.Height);
            BitmapData d = bmp.LockBits(r, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            GL.TexImage2D(GL.TEXTURE_2D, 0, (int)GL.RGBA8, bmp.Width, bmp.Height, 0, GL.BGRA, GL.UBYTE, d.Scan0);
            bmp.UnlockBits(d);
            GL.GenerateMipmap(GL.TEXTURE_2D);
            GL.TexParameteri(GL.TEXTURE_2D, GL.MIN_FILTER, (int)GL.LINEAR_MIPMAP_LINEAR);
            GL.TexParameteri(GL.TEXTURE_2D, GL.MAG_FILTER, (int)GL.LINEAR);
            GL.TexParameteri(GL.TEXTURE_2D, GL.WRAP_S, (int)GL.REPEAT);
            GL.TexParameteri(GL.TEXTURE_2D, GL.WRAP_T, (int)GL.REPEAT);
            GL.TexParameterf(GL.TEXTURE_2D, GL.MAX_ANISOTROPY, 8f);
            return t;
        }

        public void Init()
        {
            GL.LoadAll();
            objProg = Program(Shaders.ObjVS, Shaders.ObjFS);
            bgProg = Program(Shaders.BgVS, Shaders.BgFS);
            postProg = Program(Shaders.BgVS, Shaders.PostFS);
            GL.GenVertexArrays(1, out bgVao);
                        for (int k = 0; k < NK; k++)
            {
                Mesh m = new Mesh();
                using (Stream s = new GZipStream(Res(NAMES[k] + ".mesh"), CompressionMode.Decompress))
                using (BinaryReader br = new BinaryReader(s))
                {
                    if (Encoding.ASCII.GetString(br.ReadBytes(4)) != "LOVM") throw new Exception("bad mesh " + NAMES[k]);
                    m.Verts = br.ReadInt32(); m.Norm = br.ReadSingle();
                    byte[] raw = br.ReadBytes(m.Verts * 40);
                    GL.GenVertexArrays(1, out m.Vao); GL.BindVertexArray(m.Vao);
                    GL.GenBuffers(1, out m.Vbo); GL.BindBuffer(GL.ARRAY_BUFFER, m.Vbo);
                    GCHandle h = GCHandle.Alloc(raw, GCHandleType.Pinned);
                    GL.BufferData(GL.ARRAY_BUFFER, new IntPtr(raw.Length), h.AddrOfPinnedObject(), GL.STATIC_DRAW);
                    h.Free();
                }
                GL.EnableVertexAttribArray(0); GL.VertexAttribPointer(0, 3, GL.FLOAT, false, 40, new IntPtr(0));
                GL.EnableVertexAttribArray(1); GL.VertexAttribPointer(1, 3, GL.FLOAT, false, 40, new IntPtr(12));
                GL.EnableVertexAttribArray(2); GL.VertexAttribPointer(2, 3, GL.FLOAT, false, 40, new IntPtr(24));
                GL.EnableVertexAttribArray(3); GL.VertexAttribPointer(3, 1, GL.FLOAT, false, 40, new IntPtr(36));
                GL.GenBuffers(1, out m.Ibo); GL.BindBuffer(GL.ARRAY_BUFFER, m.Ibo);
                for (uint a = 0; a < 5; a++)
                {
                    GL.EnableVertexAttribArray(4 + a);
                    GL.VertexAttribPointer(4 + a, 4, GL.FLOAT, false, 80, new IntPtr(a * 16));
                    GL.VertexAttribDivisor(4 + a, 1);
                }
                meshes[k] = m;
            }
            GL.BindVertexArray(0);
            int maxS; GL.GetIntegerv(GL.MAX_SAMPLES, out maxS);
            samples = Math.Max(0, Math.Min(4, maxS));
        }

        uint hdrFbo, hdrTex, postProg;
        public float PeakNits = 2000f;

        void EnsureTargets(int w, int h)
        {
            if (w == fbW && h == fbH && msFbo != 0) return;
            if (msFbo != 0)
            {
                GL.DeleteFramebuffers(1, ref msFbo); GL.DeleteFramebuffers(1, ref hdrFbo);
                GL.DeleteRenderbuffers(1, ref msColor); GL.DeleteRenderbuffers(1, ref msDepth); GL.DeleteTextures(1, ref hdrTex);
            }
            fbW = w; fbH = h;
            int s = samples;
            if ((long)w * h > 9000000L) s = Math.Min(s, 2);
            GL.GenRenderbuffers(1, out msColor); GL.BindRenderbuffer(GL.RENDERBUFFER, msColor);
            GL.RenderbufferStorageMultisample(GL.RENDERBUFFER, s, GL.RGBA16F, w, h);
            GL.GenRenderbuffers(1, out msDepth); GL.BindRenderbuffer(GL.RENDERBUFFER, msDepth);
            GL.RenderbufferStorageMultisample(GL.RENDERBUFFER, s, GL.DEPTH24, w, h);
            GL.GenFramebuffers(1, out msFbo); GL.BindFramebuffer(GL.FRAMEBUFFER, msFbo);
            GL.FramebufferRenderbuffer(GL.FRAMEBUFFER, GL.COLOR_ATTACHMENT0, GL.RENDERBUFFER, msColor);
            GL.FramebufferRenderbuffer(GL.FRAMEBUFFER, GL.DEPTH_ATTACHMENT, GL.RENDERBUFFER, msDepth);
            if (GL.CheckFramebufferStatus(GL.FRAMEBUFFER) != GL.FRAMEBUFFER_COMPLETE) throw new Exception("MSAA framebuffer incomplete");
            GL.GenTextures(1, out hdrTex); GL.BindTexture(GL.TEXTURE_2D, hdrTex);
            GL.TexImage2D(GL.TEXTURE_2D, 0, (int)GL.RGBA16F, w, h, 0, GL.RGBA, GL.FLOAT, IntPtr.Zero);
            GL.GenerateMipmap(GL.TEXTURE_2D);
            GL.TexParameteri(GL.TEXTURE_2D, GL.MIN_FILTER, (int)GL.LINEAR_MIPMAP_LINEAR);
            GL.TexParameteri(GL.TEXTURE_2D, GL.MAG_FILTER, (int)GL.LINEAR);
            GL.TexParameteri(GL.TEXTURE_2D, GL.WRAP_S, (int)GL.CLAMP_EDGE);
            GL.TexParameteri(GL.TEXTURE_2D, GL.WRAP_T, (int)GL.CLAMP_EDGE);
            hdrFbo = FboForTexture(hdrTex);
        }

        public uint FboForTexture(uint tex)
        {
            uint f; GL.GenFramebuffers(1, out f); GL.BindFramebuffer(GL.FRAMEBUFFER, f);
            GL.FramebufferTexture2D(GL.FRAMEBUFFER, GL.COLOR_ATTACHMENT0, GL.TEXTURE_2D, tex, 0);
            if (GL.CheckFramebufferStatus(GL.FRAMEBUFFER) != GL.FRAMEBUFFER_COMPLETE) throw new Exception("output framebuffer incomplete");
            GL.BindFramebuffer(GL.FRAMEBUFFER, 0);
            return f;
        }

        public static uint MakeTexture(int w, int h, uint ifmt, uint fmt, uint type)
        {
            uint t; GL.GenTextures(1, out t); GL.BindTexture(GL.TEXTURE_2D, t);
            GL.TexImage2D(GL.TEXTURE_2D, 0, (int)ifmt, w, h, 0, fmt, type, IntPtr.Zero);
            GL.TexParameteri(GL.TEXTURE_2D, GL.MIN_FILTER, (int)GL.LINEAR);
            GL.TexParameteri(GL.TEXTURE_2D, GL.MAG_FILTER, (int)GL.LINEAR);
            return t;
        }

        // vps: viewports in GL coordinates (x, y from bottom, w, h)
        // scale < 1 renders at reduced resolution and upscales (keeps slow GPUs smooth)
        public void Draw(int w, int h, List<Rectangle> vps, double t, uint target, float scale, bool hdr, bool flipY)
        {
            int iw = Math.Max(2, (int)(w * scale)), ih = Math.Max(2, (int)(h * scale));
            EnsureTargets(iw, ih);
            GL.BindFramebuffer(GL.FRAMEBUFFER, msFbo);
            GL.Viewport(0, 0, iw, ih);
            GL.ClearColor(0, 0, 0, 1);
            GL.Clear(GL.COLOR_BIT | GL.DEPTH_BIT);
            GL.Enable(GL.SCISSOR_TEST);
            foreach (Rectangle v in vps)
            {
                int x0 = (int)(v.X * scale), y0 = (int)(v.Y * scale);
                int x1 = (int)((v.X + v.Width) * scale), y1 = (int)((v.Y + v.Height) * scale);
                GL.Viewport(x0, y0, x1 - x0, y1 - y0);
                GL.Scissor(x0, y0, x1 - x0, y1 - y0);
                DrawView(x0, y0, x1 - x0, y1 - y0, t);
            }
            GL.Disable(GL.SCISSOR_TEST);
            // resolve MSAA -> HDR texture, build its mip chain for bloom, then grade into the target
            GL.BindFramebuffer(GL.READ_FRAMEBUFFER, msFbo);
            GL.BindFramebuffer(GL.DRAW_FRAMEBUFFER, hdrFbo);
            GL.BlitFramebuffer(0, 0, iw, ih, 0, 0, iw, ih, GL.COLOR_BIT, GL.NEAREST);
            GL.ActiveTexture(GL.TEXTURE0);
            GL.BindTexture(GL.TEXTURE_2D, hdrTex);
            GL.GenerateMipmap(GL.TEXTURE_2D);
            GL.BindFramebuffer(GL.FRAMEBUFFER, target);
            GL.Viewport(0, 0, w, h);
            GL.Disable(GL.DEPTH_TEST);
            GL.UseProgram(postProg);
            GL.Uniform1i(U(postProg, "hdr"), 0);
            GL.Uniform2f(U(postProg, "outRes"), w, h);
            GL.Uniform1i(U(postProg, "sdr"), hdr ? 0 : 1);
            GL.Uniform1i(U(postProg, "flipY"), flipY ? 1 : 0);
            GL.Uniform1f(U(postProg, "peak"), PeakNits);
            GL.Uniform1f(U(postProg, "sat"), 1.28f);
            GL.Uniform1f(U(postProg, "bloomAmt"), 0.08f + 0.05f * Choreo.Beat((float)t));
            GL.BindVertexArray(bgVao);
            GL.DrawArrays(GL.TRIANGLES, 0, 3);
            GL.BindVertexArray(0);
        }

        void DrawView(int ox, int oy, int w, int h, double t)
        {
            float aspect = (float)w / Math.Max(1, h);
            int key = (int)Math.Round(aspect * 1000) * 1000 + Math.Min(999, h / 8);
            Choreo ch;
            if (!choreos.TryGetValue(key, out ch)) { ch = new Choreo(aspect, st); choreos[key] = ch; }
            // small views (settings preview) are sparser so they stay readable
            float[] pal = ch.Palette(t);
            Pose[] poses; float swoop;
            int n = ch.Evaluate(t, out poses, out swoop);

            // background
            GL.Disable(GL.DEPTH_TEST);
            GL.UseProgram(bgProg);
            GL.Uniform2f(U(bgProg, "res"), w, h);
            GL.Uniform2f(U(bgProg, "off"), ox, oy);
            GL.Uniform1f(U(bgProg, "T"), (float)(t % 10000));
            GL.Uniform3f(U(bgProg, "c0"), pal[0], pal[1], pal[2]);
            GL.Uniform3f(U(bgProg, "c1"), pal[3], pal[4], pal[5]);
            GL.Uniform3f(U(bgProg, "c2"), pal[6], pal[7], pal[8]);
            GL.BindVertexArray(bgVao);
            GL.DrawArrays(GL.TRIANGLES, 0, 3);

            // camera (sways a little only while scene 3 is out in 3D)
            float tf = (float)t, D = Choreo.CAM_D;
            V3 eye = new V3(1.1f * swoop * (float)Math.Sin(tf * 0.23), 0.6f * swoop * (float)Math.Sin(tf * 0.17 + 1), D + 0.3f * swoop);
            float[] view = M4.LookAt(eye, new V3(0, 0, 0), new V3(0, 1, 0));
            float fov = 2f * (float)Math.Atan(1.0 / D);
            float[] proj = M4.Perspective(fov, aspect, 0.1f, 30f);
            float[] vp = M4.Mul(proj, view);

            for (int k = 0; k < NK; k++) instN[k] = 0;
            for (int i = 0; i < n; i++)
            {
                Pose p = poses[i];
                if (p.S < 1e-3f) continue;
                int k = ch.Kind[i];
                float sc = p.S * ch.KindSize(k);
                // frustum cull on the object's centre with a size margin
                float cx = vp[0] * p.P.X + vp[4] * p.P.Y + vp[8] * p.P.Z + vp[12];
                float cy = vp[1] * p.P.X + vp[5] * p.P.Y + vp[9] * p.P.Z + vp[13];
                float cw = vp[3] * p.P.X + vp[7] * p.P.Y + vp[11] * p.P.Z + vp[15];
                if (cw < 0.15f) continue;
                float mx = 1f + 2.6f * sc * 1.6f / cw * D / aspect, my = 1f + 2.6f * sc * 1.6f / cw * D;
                if (Math.Abs(cx / cw) > mx || Math.Abs(cy / cw) > my) continue;
                if (inst[k].Length < (instN[k] + 1) * 20) Array.Resize(ref inst[k], inst[k].Length * 2);
                float[] o = inst[k]; int b = instN[k] * 20;
                Q q = p.R;
                float xx = q.X * q.X, yy = q.Y * q.Y, zz = q.Z * q.Z, xy = q.X * q.Y, xz = q.X * q.Z, yz = q.Y * q.Z, wx = q.W * q.X, wy = q.W * q.Y, wz = q.W * q.Z;
                o[b + 0] = (1 - 2 * (yy + zz)) * sc; o[b + 1] = 2 * (xy + wz) * sc; o[b + 2] = 2 * (xz - wy) * sc; o[b + 3] = 0;
                o[b + 4] = 2 * (xy - wz) * sc; o[b + 5] = (1 - 2 * (xx + zz)) * sc; o[b + 6] = 2 * (yz + wx) * sc; o[b + 7] = 0;
                o[b + 8] = 2 * (xz + wy) * sc; o[b + 9] = 2 * (yz - wx) * sc; o[b + 10] = (1 - 2 * (xx + yy)) * sc; o[b + 11] = 0;
                o[b + 12] = p.P.X; o[b + 13] = p.P.Y; o[b + 14] = p.P.Z; o[b + 15] = 1;
                o[b + 16] = (i * 0.618f) % 1f; o[b + 17] = p.Glow; o[b + 18] = p.A; o[b + 19] = p.Tint;
                instN[k]++;
            }

            GL.Enable(GL.DEPTH_TEST);
            GL.DepthFunc(GL.LEQUAL);
            GL.UseProgram(objProg);
            GL.UniformMatrix4fv(U(objProg, "view"), 1, false, view);
            GL.UniformMatrix4fv(U(objProg, "proj"), 1, false, proj);
            GL.Uniform1f(U(objProg, "T"), (float)(t % 10000));
            GL.Uniform1f(U(objProg, "kick"), 0.3f * Choreo.Beat((float)t));
            GL.Uniform1f(U(objProg, "camD"), D);
            GL.Uniform3f(U(objProg, "c0"), pal[0], pal[1], pal[2]);
            GL.Uniform3f(U(objProg, "c1"), pal[3], pal[4], pal[5]);
            GL.Uniform3f(U(objProg, "c2"), pal[6], pal[7], pal[8]);
            for (int k = 0; k < NK; k++)
            {
                if (instN[k] == 0) continue;
                Mesh m = meshes[k];
                GL.BindVertexArray(m.Vao);
                GL.BindBuffer(GL.ARRAY_BUFFER, m.Ibo);
                GCHandle hnd = GCHandle.Alloc(inst[k], GCHandleType.Pinned);
                GL.BufferData(GL.ARRAY_BUFFER, new IntPtr(instN[k] * 80), hnd.AddrOfPinnedObject(), GL.STREAM_DRAW);
                hnd.Free();
                GL.Uniform1i(U(objProg, "kind"), k);
                GL.Uniform1f(U(objProg, "norm"), m.Norm);
                GL.DrawArraysInstanced(GL.TRIANGLES, 0, m.Verts, instN[k]);
            }
            GL.BindVertexArray(0);
        }

        public Bitmap ReadBack(uint fbo, int w, int h)
        {
            GL.BindFramebuffer(GL.READ_FRAMEBUFFER, fbo);
            GL.PixelStorei(GL.PACK_ALIGNMENT, 1);
            Bitmap bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
            BitmapData d = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            GL.ReadPixels(0, 0, w, h, GL.BGRA, GL.UBYTE, d.Scan0);
            bmp.UnlockBits(d);
            bmp.RotateFlip(RotateFlipType.RotateNoneFlipY);
            return bmp;
        }
    }

    // ------------------------------------------------------------------ shaders
    static class Shaders
    {
        // bird (4): the wings beat by A. airship (0), watch (2), gauge (9): raw aux spins parts - (mode, pivot a, pivot b):
        // 1 propeller round x through (y, z) by A; 2 hour hand, 3 minute hand, 4 gauge needle round z through (x, y)
        public const string ObjVS = @"#version 330 core
layout(location=0) in vec3 in_pos; layout(location=1) in vec3 in_nrm; layout(location=2) in vec3 in_aux; layout(location=3) in float in_mat;
layout(location=4) in vec4 i0; layout(location=5) in vec4 i1; layout(location=6) in vec4 i2; layout(location=7) in vec4 i3; layout(location=8) in vec4 i4;
uniform mat4 view, proj; uniform float norm, T; uniform int kind;
out vec3 v_nrm; out vec3 v_pos; out vec3 v_obj; out vec3 v_on; out vec3 v_aux; flat out float v_mat; out float v_hue; out float v_w; out float v_a; out float v_t;
vec2 rot2(vec2 v, float a){ float c = cos(a), s = sin(a); return vec2(c*v.x - s*v.y, s*v.x + c*v.y); }
void main(){
    vec3 p = in_pos, n = in_nrm;
    float A = i4.z;
    if (kind == 4) p += in_aux*A;
    else if ((kind == 0 || kind == 2 || kind == 9) && in_aux.x > 0.5) {
        float mode = in_aux.x;
        float ang = mode < 1.5 ? A : mode < 2.5 ? -A/12.0 : mode < 3.5 ? -A : 0.5 - (0.9*sin(A) + 0.2*sin(4.0*A));
        if (mode < 1.5) { p.yz = in_aux.yz + rot2(p.yz - in_aux.yz, ang); n.yz = rot2(n.yz, ang); }
        else { p.xy = in_aux.yz + rot2(p.xy - in_aux.yz, ang); n.xy = rot2(n.xy, ang); }
    }
    mat4 M = view*mat4(i0, i1, i2, i3);
    vec4 q = M*vec4(p*norm, 1.0);
    v_pos = q.xyz; v_nrm = mat3(M)*n; v_obj = in_pos; v_on = in_nrm; v_aux = in_aux; v_mat = in_mat; v_hue = i4.x; v_w = i4.y; v_a = A; v_t = i4.w;
    gl_Position = proj*q;
}";

        public const string ObjFS = @"#version 330 core
#define PI 3.14159265
uniform float T, kick, camD, norm;
uniform int kind;
uniform vec3 c0, c1, c2;
in vec3 v_nrm; in vec3 v_pos; in vec3 v_obj; in vec3 v_on; in vec3 v_aux; flat in float v_mat; in float v_hue; in float v_w; in float v_a; in float v_t;
out vec4 frag;
const vec3 KEY = vec3(-0.45, 0.70, 0.55);
const vec3 SUN = vec3(1.0, 0.78, 0.50);
const vec3 BRASS = vec3(1.0, 0.70, 0.30);
const vec3 COPPER = vec3(0.95, 0.45, 0.28);
vec3 env(vec3 R){
    float y = R.y*0.5 + 0.5;
    vec3 e = mix(c0*1.2, mix(c1*0.35, c2*3.0, smoothstep(0.6, 1.0, y)), smoothstep(0.30, 0.65, y));
    e += SUN*8.0*pow(max(dot(R, normalize(KEY)), 0.0), 200.0);
    e += c0*3.0*pow(max(dot(R, normalize(vec3(0.8, 0.0, 0.5))), 0.0), 50.0);
    e += c1*2.0*pow(max(dot(R, normalize(vec3(-0.8, -0.1, 0.5))), 0.0), 50.0);
    return e;
}
vec3 fresnel(vec3 F0, float c){ return F0 + (1.0 - F0)*pow(1.0 - c, 5.0); }
float ggx(float NdH, float a){ float a2 = a*a; float d = NdH*NdH*(a2 - 1.0) + 1.0; return a2/(PI*d*d + 1e-6); }
vec3 light(vec3 N, vec3 V, vec3 L, vec3 lc, vec3 alb, float rough, float metal){
    vec3 H = normalize(L + V);
    float NdL = max(dot(N, L), 0.0), NdV = max(dot(N, V), 1e-3), NdH = max(dot(N, H), 0.0);
    vec3 F0 = mix(vec3(0.04), alb, metal);
    float a = max(rough*rough, 0.002);
    vec3 F = fresnel(F0, max(dot(H, V), 0.0));
    float k = a*0.5;
    float G = (NdL/(NdL*(1.0 - k) + k))*(NdV/(NdV*(1.0 - k) + k));
    vec3 spec = ggx(NdH, a)*F*G/(4.0*NdL*NdV + 1e-4);
    vec3 diff = alb*(1.0 - metal)*(1.0 - F)/PI;
    return (diff + spec)*lc*NdL*PI;
}
vec3 shade(vec3 N, vec3 V, vec3 alb, float rough, float metal){
    vec3 col = vec3(0.0);
    col += light(N, V, normalize(KEY), SUN*1.5, alb, rough, metal);
    col += light(N, V, normalize(vec3(0.7, 0.2, 0.6)), c0*1.5*(1.0 + 0.8*v_w), alb, rough, metal);
    col += light(N, V, normalize(vec3(-0.6, 0.1, -0.75)), c1*1.4, alb, rough, metal);
    vec3 F0 = mix(vec3(0.04), alb, metal);
    vec3 F = fresnel(F0, max(dot(N, V), 0.0));
    col += env(reflect(-V, N))*F*pow(1.0 - rough, 2.0)*(metal > 0.5 ? 1.0 : 0.6);
    col += alb*(1.0 - metal)*mix(c0*0.6, c2*3.0, N.y*0.5 + 0.5)*0.35;
    return col;
}
float h13(vec3 p){ return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719)))*43758.5453); }
float n3(vec3 p){ vec3 i = floor(p), f = fract(p); f = f*f*(3.0 - 2.0*f);
    return mix(mix(mix(h13(i), h13(i + vec3(1,0,0)), f.x), mix(h13(i + vec3(0,1,0)), h13(i + vec3(1,1,0)), f.x), f.y),
               mix(mix(h13(i + vec3(0,0,1)), h13(i + vec3(1,0,1)), f.x), mix(h13(i + vec3(0,1,1)), h13(i + vec3(1,1,1)), f.x), f.y), f.z); }
vec3 glint(vec3 N, vec3 V, float pw, float salt, vec3 tint){
    vec3 R = reflect(-V, N);
    float sp = pow(max(dot(R, normalize(KEY)), 0.0), pw) + 0.5*pow(max(dot(R, normalize(vec3(0.7, 0.2, 0.6))), 0.0), pw);
    float tw = pow(0.5 + 0.5*sin(T*4.0 + dot(N, vec3(40.0, 23.0, 31.0)) + salt*50.0), 10.0);
    return tint*26.0*sp*(1.0 + tw);
}
// clock / gauge dial ticks round a centre: d = offset from the centre, R = dial radius
float ticks(vec2 d, float R, float n, float len, float w){
    float r = length(d), a = atan(d.x, d.y);
    float k = abs(fract(a*n/(2.0*PI) + 0.5) - 0.5)*2.0*PI/n*r;
    return smoothstep(w, w*0.4, k)*step(R - len, r)*step(r, R - 0.012);
}
void main(){
    vec3 N = normalize(v_nrm); if (!gl_FrontFacing) N = -N;
    vec3 V = normalize(-v_pos);
    float m = v_mat, nv = max(dot(N, V), 0.0);
    float pulse = 1.0 + 0.8*kick + 0.8*v_w;
    float rim = pow(1.0 - nv, 2.2);
    vec3 col;
    if (m < 0.5) {                                   // polished brass
        float tar = 0.85 + 0.15*n3(v_obj*9.0);
        col = shade(N, V, BRASS*tar, 0.24, 1.0) + glint(N, V, 110.0, v_hue + v_obj.x*5.0, vec3(1.0, 0.85, 0.55))*0.8 + c0*rim*0.35*pulse;
    } else if (m < 1.5) {                            // copper with verdigris in the hollows
        float pat = smoothstep(0.62, 0.80, n3(v_obj*14.0 + 3.0));
        vec3 alb = mix(COPPER, vec3(0.25, 0.65, 0.55), pat*0.8);
        col = shade(N, V, alb, mix(0.28, 0.7, pat), 1.0 - pat) + glint(N, V, 90.0, v_hue, vec3(1.0, 0.7, 0.5))*0.5*(1.0 - pat) + c0*rim*0.3*pulse;
    } else if (m < 2.5) {                            // dark iron
        col = shade(N, V, vec3(0.28, 0.28, 0.30)*(0.8 + 0.3*n3(v_obj*20.0)), 0.45, 1.0) + c1*rim*0.25;
    } else if (m < 3.5) {                            // leather
        col = shade(N, V, vec3(0.36, 0.18, 0.08)*(0.85 + 0.2*n3(v_obj*40.0)), 0.6, 0.0);
    } else if (m < 4.5) {                            // varnished wood
        float gr = 0.8 + 0.2*sin(v_obj.x*70.0 + 5.0*n3(v_obj*vec3(2.0, 18.0, 18.0)));
        col = shade(N, V, vec3(0.42, 0.22, 0.10)*gr, 0.35, 0.0) + glint(N, V, 60.0, v_hue, vec3(1.0, 0.8, 0.6))*0.15;
    } else if (m < 5.5) {                            // glass: drawn only where it reflects
        vec3 refl = env(reflect(-V, N))*(fresnel(vec3(0.04), nv) + 0.03) + glint(N, V, 300.0, v_hue, vec3(1.0))*1.2;
        if (dot(refl, vec3(0.33)) < 0.05) discard;
        col = refl;
    } else if (m < 6.5) {                            // envelope canvas: striped gores, glowing where the light comes through
        float g = kind == 5 ? atan(v_obj.z, v_obj.x)*12.0/(2.0*PI) : atan(v_obj.z, v_obj.y)*8.0/(2.0*PI);
        float st = step(0.5, fract(g));
        int pal = int(floor(fract(v_hue*5.0)*4.0));
        vec3 ca = pal == 0 ? vec3(0.40, 0.05, 0.04) : pal == 1 ? vec3(0.05, 0.22, 0.24) : pal == 2 ? vec3(0.50, 0.32, 0.05) : vec3(0.45, 0.33, 0.20);
        vec3 cb = kind == 5 ? vec3(0.85, 0.68, 0.35) : ca*0.75 + vec3(0.02);
        vec3 alb = mix(ca, cb, st);
        float seam = smoothstep(0.03, 0.0, abs(fract(g) - 0.5) - 0.47);
        col = shade(N, V, alb*(1.0 - 0.3*seam), 0.65, 0.0)*0.8 + alb*(0.06 + 0.35*rim)*pulse;
    } else if (m < 7.5) {                            // enamel clock dial: hour ticks, minute ticks, a gilt ring
        vec2 d = v_obj.xy - vec2(0.0, -0.245);
        float r = length(d);
        float tk = ticks(d, 0.385, 12.0, 0.06, 0.016) + 0.6*ticks(d, 0.385, 60.0, 0.025, 0.005);
        float ring = smoothstep(0.006, 0.0, abs(r - 0.30));
        vec3 alb = vec3(0.95, 0.92, 0.82)*(0.92 + 0.08*n3(v_obj*30.0));
        col = shade(N, V, alb, 0.3, 0.0)*(1.0 - 0.85*min(tk, 1.0)) + BRASS*ring*(1.5 + kick) + vec3(1.0, 0.85, 0.55)*0.25*(1.0 + kick);
    } else if (m < 8.5) {                            // blued steel hands
        col = shade(N, V, vec3(0.08, 0.12, 0.35), 0.25, 1.0) + glint(N, V, 120.0, v_hue, vec3(0.5, 0.7, 1.0))*0.6;
    } else if (m < 9.5) {                            // goggle and spyglass lenses: tinted glass with a glow behind
        col = mix(c1, vec3(1.0, 0.6, 0.2), 0.4)*(0.6 + 0.8*kick)*0.8 + env(reflect(-V, N))*fresnel(vec3(0.04), nv)*1.2 + glint(N, V, 300.0, v_hue, vec3(1.0))*1.2;
    } else if (m < 10.5) {                           // lit portholes
        col = vec3(1.0, 0.68, 0.30)*(2.6 + kick)*(0.9 + 0.1*sin(T*5.0 + v_hue*30.0 + v_obj.x*10.0));
    } else if (m < 11.5) {                           // tesla sphere and arcs: crackling electric light
        float fl = pow(n3(vec3(T*9.0, v_hue*40.0, v_obj.y*30.0)), 3.0);
        col = mix(vec3(0.55, 0.65, 1.0), vec3(0.85, 0.55, 1.0), fl)*(2.0 + 9.0*fl + 2.0*kick);
    } else if (m < 12.5) {                           // black felt
        col = shade(N, V, vec3(0.05, 0.04, 0.045), 0.8, 0.0) + mix(c0, c1, 0.5)*pow(rim, 1.3)*0.7;
    } else if (m < 13.5) {                           // ruby
        col = vec3(1.0, 0.08, 0.05)*(1.2 + 1.5*kick) + glint(N, V, 220.0, v_hue, vec3(1.0, 0.6, 0.6))*1.3;
    } else if (m < 14.5) {                           // rope
        col = shade(N, V, vec3(0.60, 0.50, 0.35)*(0.8 + 0.2*sin(v_obj.y*200.0 + v_obj.z*200.0)), 0.8, 0.0);
    } else if (m < 15.5) {                           // burner flame
        float fl = 0.8 + 0.2*sin(T*13.0 + v_hue*30.0) + 0.1*sin(T*31.0);
        col = mix(vec3(1.0, 0.35, 0.05), vec3(1.0, 0.85, 0.4), 0.5 + 0.5*N.y)*(3.0 + 2.0*kick)*fl;
    } else if (m < 16.5) {                           // pressure gauge face: ticks over a 270-degree arc with a red zone
        vec2 d = v_obj.xy - vec2(0.0, 0.145);
        float r = length(d), a = atan(d.x, d.y);
        float arc = step(abs(a), 2.36);
        float tk = (ticks(d, 0.31, 20.0, 0.05, 0.012) + 0.5*ticks(d, 0.31, 60.0, 0.025, 0.004))*arc;
        float red = step(1.3, a)*arc*smoothstep(0.30, 0.29, r)*step(0.24, r);
        vec3 alb = mix(vec3(0.94, 0.90, 0.80), vec3(0.8, 0.1, 0.05), red);
        col = shade(N, V, alb, 0.3, 0.0)*(1.0 - 0.85*min(tk, 1.0)) + vec3(1.0, 0.85, 0.55)*0.2*(1.0 + kick) + vec3(1.0, 0.1, 0.05)*red*kick*2.0;
    } else if (m < 17.5) {                           // bright steel
        col = shade(N, V, vec3(0.82, 0.84, 0.88), 0.15, 1.0) + glint(N, V, 180.0, v_hue + v_obj.x*3.0, vec3(0.9, 0.95, 1.0))*0.8;
    } else {                                         // woven wicker
        float wv = 0.75 + 0.25*sin(atan(v_obj.z, v_obj.x)*40.0)*sin(v_obj.y*160.0);
        col = shade(N, V, vec3(0.65, 0.48, 0.25)*wv, 0.75, 0.0);
    }
    float tcode = floor(v_t*0.5), tamt = v_t - tcode*2.0;
    if (tcode > 0.5) {                               // gear quilt: each object washed in its quilt colour
        vec3 tc = tcode < 1.5 ? vec3(1.0, 0.72, 0.30) : tcode < 2.5 ? vec3(0.95, 0.42, 0.22) : tcode < 3.5 ? vec3(0.14, 0.11, 0.09) : vec3(1.0, 0.90, 0.70);
        float lum = dot(col, vec3(0.2627, 0.6780, 0.0593));
        tc = tc*tc;
        float gain = tcode < 1.5 ? 2.0 : tcode < 2.5 ? 2.0 : tcode < 3.5 ? 0.30 : 1.6;
        col = mix(col, (tc*(0.12 + 1.0*lum) + tc*rim*(1.3 + 1.3*v_w))*gain, min(1.0, 1.05*tamt));
    }
    float depth = -v_pos.z;
    col *= mix(1.0, 0.35, smoothstep(camD + 0.8, camD + 3.0, depth));
    frag = vec4(max(col, 0.0), 1.0);     // linear scene light; the post pass grades for SDR or HDR10
}";

        public const string BgVS = @"#version 330 core
void main(){ vec2 p = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0); gl_Position = vec4(p, 0.0, 1.0); }";

        // a steampunk city at dusk: a smoky amber sky with a setting sun, a giant gear turning faintly in the clouds,
        // distant airship silhouettes, a clock tower whose lit face keeps time, rooftops and chimneys trailing smoke,
        // lit windows, and sparks drifting up from the stacks
        public const string BgFS = @"#version 330 core
#define PI 3.14159265
uniform vec2 res; uniform float T; uniform vec3 c0, c1, c2;
uniform vec2 off;
out vec4 frag;
float h21(vec2 p){ p = fract(p*vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x*p.y); }
float noise(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.0 - 2.0*f);
    return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p){ float a = 0.5, s = 0.0; for (int i = 0; i < 5; i++){ s += a*noise(p); p = p*2.03 + 17.1; a *= 0.5; } return s; }
float gearMask(vec2 d, float R, float n, float ang){
    float r = length(d), a = atan(d.y, d.x) - ang;
    float m = step(r, R + 0.07*R*clamp(cos(n*a)*2.5 + 0.4, -1.0, 1.0));
    if (r < 0.62*R && r > 0.2*R && abs(r*sin(mod(a + PI/6.0, PI/3.0) - PI/6.0)) > 0.05*R) m = 0.0;
    return m;
}
void main(){
    vec2 fc = gl_FragCoord.xy - off;
    vec2 q = (fc - 0.5*res)/res.y;
    float ar = res.x/res.y;
    vec3 col = mix(mix(c0, vec3(1.0, 0.55, 0.25), 0.5)*0.32, c2*2.2, smoothstep(-0.25, 0.50, q.y));
    // setting sun behind the haze
    vec2 sp = vec2(-0.15*ar, -0.02);
    float sd = length(q - sp);
    col += vec3(1.0, 0.62, 0.30)*(0.45*exp(-sd*5.0) + 2.6*smoothstep(0.075, 0.070, sd));
    // a giant gear turning slowly in the clouds
    float g = gearMask(q - vec2(0.30*ar, 0.30), 0.30, 14.0, T*0.03);
    col = mix(col, col*0.55 + c2*0.5, g*0.6);
    // drifting smoke-clouds, lit from below by the sun
    float cl = fbm(vec2(q.x*2.2 - T*0.012, q.y*5.0));
    float band = smoothstep(0.05, 0.40, q.y)*smoothstep(0.55, 0.20, q.y);
    col = mix(col, mix(c2*2.5, vec3(1.0, 0.6, 0.3)*0.35, smoothstep(0.35, -0.05, q.y)), smoothstep(0.45, 0.75, cl)*band*0.7);
    // two distant airships
    for (int k = 0; k < 2; k++) {
        float fk = float(k);
        vec2 c = vec2(mod(T*(0.010 + 0.006*fk) + 0.7*fk, 2.6*ar) - 1.3*ar, 0.34 - 0.10*fk);
        vec2 d = (q - c)/vec2(0.055 + 0.02*fk, 0.016 + 0.006*fk);
        float sh = step(dot(d, d), 1.0) + step(abs(d.x + 0.1), 0.35)*step(abs(d.y + 1.45), 0.25) + step(abs(d.x + 1.05), 0.08)*step(abs(d.y), 0.9);
        col = mix(col, c2*1.2, min(sh, 1.0)*0.8);
    }
    // the clock tower
    float tx = -0.55*ar;
    float tower = step(abs(q.x - tx), 0.045)*step(q.y, 0.18) + step(abs(q.x - tx), 0.045*(1.0 - (q.y - 0.18)/0.12))*step(0.18, q.y)*step(q.y, 0.30);
    tower += step(abs(q.x - tx), 0.065)*step(q.y, 0.02);
    // rooftops and chimneys
    float bx = floor(q.x*9.0), bh = -0.33 + 0.12*h21(vec2(bx, 3.0)) + 0.03*step(0.6, h21(vec2(bx, 5.0)));
    float chim = step(0.55, h21(vec2(bx, 7.0)))*step(abs(fract(q.x*9.0) - 0.3), 0.06)*step(q.y, bh + 0.08);
    float roofs = step(q.y, bh) + chim;
    float sil = min(1.0, roofs + tower);
    // chimney smoke
    for (int k = 0; k < 6; k++) {
        float fk = float(k);
        float cx = (floor(fk*2.7) - 6.0)/9.0 + 0.3/9.0;
        if (h21(vec2(floor(cx*9.0), 7.0)) < 0.55) continue;
        float top = -0.33 + 0.12*h21(vec2(floor(cx*9.0), 3.0)) + 0.03*step(0.6, h21(vec2(floor(cx*9.0), 5.0))) + 0.08;
        float hgt = q.y - top;
        if (hgt > 0.0 && hgt < 0.6 && abs(q.x - cx - hgt*0.35) < 0.06 + hgt*0.3) {
            float wob = q.x - cx - hgt*0.35 - 0.02*sin(hgt*12.0 - T*0.8);
            float sm = fbm(vec2(wob*14.0, hgt*6.0 - T*0.35))*exp(-abs(wob)/(0.015 + hgt*0.12))*smoothstep(0.6, 0.0, hgt);
            col = mix(col, mix(vec3(0.35, 0.30, 0.28), c0*0.6, 0.3)*0.35, min(1.0, sm*1.4));
        }
    }
    if (sil > 0.5) {
        col = c2*0.9 + vec3(0.012, 0.008, 0.005);
        vec2 wg = vec2(q.x*150.0, q.y*95.0), wc = floor(wg);
        if (roofs > 0.5 && q.y < bh - 0.015 && h21(wc) > 0.90 && fract(wg.x) < 0.55 && fract(wg.y) < 0.6) col = vec3(1.0, 0.62, 0.25)*(0.7 + 0.3*sin(T*0.5 + h21(wc)*40.0));
    }
    // the tower's lit clock face, keeping time
    vec2 cd = q - vec2(tx, 0.13);
    float cr = length(cd);
    if (cr < 0.034) {
        col = vec3(1.0, 0.85, 0.55)*1.6;
        float am = T*0.5, ah = T*0.5/12.0;
        vec2 mh = vec2(sin(am), cos(am)), hh = vec2(sin(ah), cos(ah));
        float hm = step(abs(cd.x*mh.y - cd.y*mh.x), 0.0025)*step(0.0, dot(cd, mh))*step(cr, 0.028);
        float hr = step(abs(cd.x*hh.y - cd.y*hh.x), 0.003)*step(0.0, dot(cd, hh))*step(cr, 0.018);
        col *= 1.0 - 0.9*min(1.0, hm + hr);
    }
    col += vec3(1.0, 0.75, 0.4)*0.25*exp(-cr*25.0);
    // sparks drifting up from the stacks
    vec2 gq = (q + vec2(0.03*sin(T*0.6 + q.y*7.0), -T*0.04))*vec2(30.0, 30.0); vec2 gc = floor(gq);
    float h = h21(gc);
    if (h > 0.95) col += mix(vec3(1.0, 0.55, 0.15), c0, 0.4)*exp(-dot(fract(gq) - 0.5, fract(gq) - 0.5)*120.0)*(0.5 + 1.2*pow(0.5 + 0.5*sin(T*3.0 + h*50.0), 4.0));
    col *= 1.0 - 0.28*dot(q*0.8, q*0.8);
    frag = vec4(col, 1.0);
}";

        // grade: bloom from the HDR mip chain, then either ACES/sRGB (SDR) or
        // 203-nit paper white -> soft roll-off -> 2000-nit peak clamp -> BT.2020 + saturation push -> PQ (HDR10).
        public const string PostFS = @"#version 330 core
uniform sampler2D hdr; uniform vec2 outRes; uniform int sdr, flipY; uniform float peak, sat, bloomAmt;
out vec4 frag;
vec2 uv;
vec3 blur(float lod){            // 9-tap tent on a mip level, so the wide glow has no blocky texel edges
    vec2 ts = 1.0/vec2(textureSize(hdr, int(lod)));
    vec3 s = textureLod(hdr, uv, lod).rgb*0.25;
    s += (textureLod(hdr, uv + ts*vec2(1.0, 0.0), lod).rgb + textureLod(hdr, uv - ts*vec2(1.0, 0.0), lod).rgb +
          textureLod(hdr, uv + ts*vec2(0.0, 1.0), lod).rgb + textureLod(hdr, uv - ts*vec2(0.0, 1.0), lod).rgb)*0.125;
    s += (textureLod(hdr, uv + ts, lod).rgb + textureLod(hdr, uv - ts, lod).rgb +
          textureLod(hdr, uv + ts*vec2(1.0, -1.0), lod).rgb + textureLod(hdr, uv - ts*vec2(1.0, -1.0), lod).rgb)*0.0625;
    return s;
}
void main(){
    uv = gl_FragCoord.xy/outRes;
    if (flipY == 1) uv.y = 1.0 - uv.y;
    vec3 col = textureLod(hdr, uv, 0.0).rgb;
    vec3 bloom = blur(3.0)*0.25 + blur(4.5)*0.35 + blur(6.0)*0.40;
    col += bloomAmt*bloom;
    if (sdr == 1) {
        vec3 x = col*1.1;
        x = (x*(2.51*x + 0.03))/(x*(2.43*x + 0.59) + 0.14);
        frag = vec4(pow(clamp(x, 0.0, 1.0), vec3(1.0/2.2)), 1.0);
        return;
    }
    vec3 nits = col*203.0;
    nits = nits/(1.0 + nits/(peak*4.0));
    mat3 m = mat3(0.6274, 0.0691, 0.0164, 0.3293, 0.9195, 0.0880, 0.0433, 0.0114, 0.8956);
    vec3 c = m*nits;
    float Y = dot(c, vec3(0.2627, 0.6780, 0.0593));
    c = max(Y + (c - Y)*sat, 0.0);
    c = min(c, vec3(peak));
    vec3 L = clamp(c/10000.0, 0.0, 1.0);
    const float m1 = 0.1593017578125, m2 = 78.84375, c1 = 0.8359375, c2 = 18.8515625, c3 = 18.6875;
    vec3 Lm = pow(L, vec3(m1));
    frag = vec4(pow((c1 + c2*Lm)/(1.0 + c3*Lm), vec3(m2)), 1.0);
}";
    }
    // ------------------------------------------------------------------ HDR10 output
    // Windows only shows HDR from a DXGI flip-model swapchain, so OpenGL renders the PQ-encoded frame into a
    // D3D11 texture (WGL_NV_DX_interop2, or a pixel readback when the driver lacks it) that is copied to an
    // R10G10B10A2 swapchain tagged BT.2020 / ST.2084 (HDR10) and presented.
    class Hdr10 : IDisposable
    {
        [DllImport("d3d11.dll")]
        static extern int D3D11CreateDevice(IntPtr adapter, int driverType, IntPtr sw, uint flags, IntPtr levels, uint nLevels,
                                            uint sdk, out IntPtr device, out int level, out IntPtr context);
        [StructLayout(LayoutKind.Sequential)]
        struct SWAPDESC1 { public uint Width, Height, Format; public int Stereo; public uint SampleCount, SampleQuality, BufferUsage, BufferCount, Scaling, SwapEffect, AlphaMode, Flags; }
        [StructLayout(LayoutKind.Sequential)]
        struct TEXDESC { public uint Width, Height, MipLevels, ArraySize, Format, SampleCount, SampleQuality, Usage, BindFlags, CPUAccessFlags, MiscFlags; }

        delegate int QIFn(IntPtr self, ref Guid iid, out IntPtr ppv);
        delegate uint RelFn(IntPtr self);
        delegate int GetPtrFn(IntPtr self, out IntPtr p);
        delegate int GetParentFn(IntPtr self, ref Guid iid, out IntPtr p);
        delegate int EnumFn(IntPtr self, uint i, out IntPtr p);
        delegate int DescFn(IntPtr self, IntPtr desc);
        delegate int CreateSCFn(IntPtr self, IntPtr device, IntPtr hwnd, ref SWAPDESC1 d, IntPtr fs, IntPtr restrict, out IntPtr sc);
        delegate int MWAFn(IntPtr self, IntPtr hwnd, uint flags);
        delegate int CheckCSFn(IntPtr self, uint cs, out uint support);
        delegate int SetCSFn(IntPtr self, uint cs);
        delegate int MetaFn(IntPtr self, uint type, uint size, byte[] data);
        delegate int GetBufFn(IntPtr self, uint idx, ref Guid iid, out IntPtr surf);
        delegate int PresentFn(IntPtr self, uint sync, uint flags);
        delegate int CreateTexFn(IntPtr self, ref TEXDESC d, IntPtr init, out IntPtr tex);
        delegate void CopyFn(IntPtr self, IntPtr dst, IntPtr src);
        delegate void UpdateFn(IntPtr self, IntPtr dst, uint sub, IntPtr box, IntPtr data, uint rowPitch, uint depthPitch);

        static T Fn<T>(IntPtr obj, int slot) where T : class
        {
            IntPtr vt = Marshal.ReadIntPtr(obj);
            return (T)(object)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vt, slot * IntPtr.Size), typeof(T));
        }
        static IntPtr QI(IntPtr obj, string iid)
        {
            Guid g = new Guid(iid); IntPtr p;
            return Fn<QIFn>(obj, 0)(obj, ref g, out p) < 0 ? IntPtr.Zero : p;
        }
        static void Rel(ref IntPtr p) { if (p != IntPtr.Zero) { Fn<RelFn>(p, 2)(p); p = IntPtr.Zero; } }
        static void Check(int hr, string what) { if (hr < 0) throw new Exception(what + " failed (0x" + hr.ToString("X8") + ")"); }

        const uint FMT_R10G10B10A2 = 24, CS_HDR10 = 12;
        IntPtr dev, ctx, sc, back, tex, glDev, glObj;
        PresentFn present; CopyFn copy; UpdateFn update;
        uint glTex, fbo;
        bool interop;
        IntPtr staging;
        int W, H;
        public string Info = "";
        public bool UsesInterop { get { return interop; } }

        // Returns true when at least one display is in HDR mode (desc1.ColorSpace == HDR10)
        public bool Init(IntPtr hwnd, int w, int h, float peak, Renderer r, bool force)
        {
            W = w; H = h;
            int lvl;
            Check(D3D11CreateDevice(IntPtr.Zero, 1, IntPtr.Zero, 0x20, IntPtr.Zero, 0, 7, out dev, out lvl, out ctx), "D3D11CreateDevice");
            IntPtr dxgiDev = QI(dev, "54ec77fa-1377-44e6-8c32-88fd5f44c84c"), adapter;
            Check(Fn<GetPtrFn>(dxgiDev, 7)(dxgiDev, out adapter), "GetAdapter");
            Rel(ref dxgiDev);
            bool anyHdr = false;
            IntPtr desc = Marshal.AllocHGlobal(160);
            for (uint i = 0; ; i++)
            {
                IntPtr outp;
                if (Fn<EnumFn>(adapter, 7)(adapter, i, out outp) < 0) break;
                IntPtr o6 = QI(outp, "068346e8-aaec-4b84-add7-137f513f77a1");
                if (o6 != IntPtr.Zero && Fn<DescFn>(o6, 27)(o6, desc) >= 0)
                {
                    uint cs = (uint)Marshal.ReadInt32(desc, 100);
                    float maxL = BitConverter.ToSingle(BitConverter.GetBytes(Marshal.ReadInt32(desc, 140)), 0);
                    string name = Marshal.PtrToStringUni(desc, 32).TrimEnd('\0');
                    Info += "display " + name + ": " + (cs == CS_HDR10 ? "HDR on" : "SDR") + ", panel peak ~" + maxL.ToString("0") + " nits\n";
                    if (cs == CS_HDR10) anyHdr = true;
                }
                Rel(ref o6); Rel(ref outp);
            }
            Marshal.FreeHGlobal(desc);
            if (!anyHdr && !force) { Rel(ref adapter); Info += "no display has Windows HDR on -> SDR\n"; return false; }

            IntPtr factory; Guid gf = new Guid("50c83a1c-e072-4c48-87b0-3630fa36a6d0");
            Check(Fn<GetParentFn>(adapter, 6)(adapter, ref gf, out factory), "GetParent(IDXGIFactory2)");
            Rel(ref adapter);
            SWAPDESC1 d = new SWAPDESC1();
            d.Width = (uint)w; d.Height = (uint)h; d.Format = FMT_R10G10B10A2; d.SampleCount = 1;
            d.BufferUsage = 0x20; d.BufferCount = 2; d.Scaling = 0; d.SwapEffect = 4;   // FLIP_DISCARD
            IntPtr sc1;
            Check(Fn<CreateSCFn>(factory, 15)(factory, dev, hwnd, ref d, IntPtr.Zero, IntPtr.Zero, out sc1), "CreateSwapChainForHwnd");
            Fn<MWAFn>(factory, 8)(factory, hwnd, 3);
            Rel(ref factory);
            sc = QI(sc1, "94d99bdb-f1f8-4ab0-b236-7da0170edab1");
            Rel(ref sc1);
            if (sc == IntPtr.Zero) throw new Exception("IDXGISwapChain3 unavailable");
            uint sup; Fn<CheckCSFn>(sc, 37)(sc, CS_HDR10, out sup);
            if ((sup & 1) == 0) Info += "warning: swapchain reports no HDR10 present support\n";
            Check(Fn<SetCSFn>(sc, 38)(sc, CS_HDR10), "SetColorSpace1(HDR10)");
            IntPtr sc4 = QI(sc, "3d585d5a-bd4a-489e-b1f4-3dbcb6452ffb");
            if (sc4 != IntPtr.Zero)
            {
                byte[] md = new byte[28];
                ushort[] prim = { 35400, 14600, 8500, 39850, 6550, 2300, 15635, 16450 };   // BT.2020 + D65, units of 0.00002
                for (int i = 0; i < 8; i++) BitConverter.GetBytes(prim[i]).CopyTo(md, i * 2);
                BitConverter.GetBytes((uint)peak).CopyTo(md, 16);
                BitConverter.GetBytes((uint)50).CopyTo(md, 20);                          // 0.005 nits
                BitConverter.GetBytes((ushort)peak).CopyTo(md, 24);
                BitConverter.GetBytes((ushort)400).CopyTo(md, 26);
                Fn<MetaFn>(sc4, 40)(sc4, 1, 28, md);
                Rel(ref sc4);
            }
            Guid gt = new Guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c");
            Check(Fn<GetBufFn>(sc, 9)(sc, 0, ref gt, out back), "GetBuffer");
            TEXDESC td = new TEXDESC();
            td.Width = (uint)w; td.Height = (uint)h; td.MipLevels = 1; td.ArraySize = 1; td.Format = FMT_R10G10B10A2;
            td.SampleCount = 1; td.BindFlags = 0x20 | 0x8;
            Check(Fn<CreateTexFn>(dev, 5)(dev, ref td, IntPtr.Zero, out tex), "CreateTexture2D");
            present = Fn<PresentFn>(sc, 8); copy = Fn<CopyFn>(ctx, 47); update = Fn<UpdateFn>(ctx, 48);

            // GL side: share the D3D texture when the driver supports it, else read pixels back
            if (GL.DXOpenDevice != null && GL.DXRegisterObject != null)
            {
                glDev = GL.DXOpenDevice(dev);
                if (glDev != IntPtr.Zero)
                {
                    GL.GenTextures(1, out glTex);
                    glObj = GL.DXRegisterObject(glDev, tex, glTex, GL.TEXTURE_2D, 2 /*WRITE_DISCARD*/);
                    interop = glObj != IntPtr.Zero;
                    if (!interop) { GL.DeleteTextures(1, ref glTex); glTex = 0; }
                }
            }
            if (!interop)
            {
                glTex = Renderer.MakeTexture(w, h, GL.RGB10_A2, GL.RGBA, GL.UINT_2_10_10_10_REV);
                staging = Marshal.AllocHGlobal(w * h * 4);
            }
            if (interop) GL.DXLockObjects(glDev, 1, new IntPtr[] { glObj });
            fbo = r.FboForTexture(glTex);
            if (interop) GL.DXUnlockObjects(glDev, 1, new IntPtr[] { glObj });
            Info += "HDR10 swapchain " + w + "x" + h + " (BT.2020 PQ, peak " + peak + " nits), " + (interop ? "GL/D3D interop" : "readback copy") + "\n";
            return true;
        }

        public uint Begin()
        {
            if (interop) GL.DXLockObjects(glDev, 1, new IntPtr[] { glObj });
            return fbo;
        }

        public void End()
        {
            if (interop) GL.DXUnlockObjects(glDev, 1, new IntPtr[] { glObj });
            else
            {
                GL.BindFramebuffer(GL.READ_FRAMEBUFFER, fbo);
                GL.PixelStorei(GL.PACK_ALIGNMENT, 4);
                GL.ReadPixels(0, 0, W, H, GL.RGBA, GL.UINT_2_10_10_10_REV, staging);
                update(ctx, tex, 0, IntPtr.Zero, staging, (uint)(W * 4), 0);
            }
            copy(ctx, back, tex);
            present(sc, 1, 0);
        }

        public void Dispose()
        {
            Rel(ref back); Rel(ref tex); Rel(ref sc); Rel(ref ctx); Rel(ref dev);
            if (staging != IntPtr.Zero) { Marshal.FreeHGlobal(staging); staging = IntPtr.Zero; }
        }
    }

    // ------------------------------------------------------------------ windows
    class GLForm : Form
    {
        public IntPtr Dc, Ctx;
        public Renderer R;
        public bool Running = true;
        public bool Fullscreen;
        public IntPtr PreviewParent = IntPtr.Zero;
        Point? mouseStart;
        Stopwatch clock = Stopwatch.StartNew();
        List<Rectangle> viewports = new List<Rectangle>();

        public GLForm()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.Opaque | ControlStyles.UserPaint, true);
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            BackColor = Color.Black;
            StartPosition = FormStartPosition.Manual;
            KeyPreview = true;
            Text = "Brass & Steam";
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        public Hdr10 Hdr;
        public string HdrInfo = "";
        Form glHost;

        // tryHdr: the visible window gets a DXGI HDR10 swapchain and OpenGL lives on a hidden helper window;
        // if no display has HDR on (or anything fails) GL moves onto the visible window as plain SDR.
        public void InitGL(Settings st, bool tryHdr)
        {
            IntPtr glWnd = Handle;
            if (tryHdr) { glHost = new Form(); glHost.ShowInTaskbar = false; glWnd = glHost.Handle; }
            Dc = Win.GetDC(glWnd);
            Win.PFD pfd = new Win.PFD();
            pfd.nSize = (ushort)Marshal.SizeOf(typeof(Win.PFD)); pfd.nVersion = 1;
            pfd.dwFlags = 0x4 | 0x20 | 0x1;     // DRAW_TO_WINDOW | SUPPORT_OPENGL | DOUBLEBUFFER
            pfd.cColorBits = 32; pfd.cDepthBits = 24; pfd.cAlphaBits = 8;
            int fmt = Win.ChoosePixelFormat(Dc, ref pfd);
            if (fmt == 0 || !Win.SetPixelFormat(Dc, fmt, ref pfd)) throw new Exception("no OpenGL pixel format");
            Ctx = GL.wglCreateContext(Dc);
            if (Ctx == IntPtr.Zero || !GL.wglMakeCurrent(Dc, Ctx)) throw new Exception("cannot create OpenGL context");
            R = new Renderer(st);
            R.Init();
            R.PeakNits = st.PeakNits;
            if (tryHdr)
            {
                Hdr10 h = new Hdr10();
                bool ok = false;
                try { ok = h.Init(Handle, ClientSize.Width, ClientSize.Height, st.PeakNits, R, false); }
                catch (Exception e) { h.Info += "HDR init error: " + e.Message + "\n"; }
                HdrInfo = h.Info;
                if (ok) Hdr = h;
                else
                {
                    h.Dispose();
                    IntPtr vdc = Win.GetDC(Handle);
                    if (!Win.SetPixelFormat(vdc, fmt, ref pfd) || !GL.wglMakeCurrent(vdc, Ctx)) throw new Exception("SDR fallback failed");
                    Dc = vdc;
                }
            }
            if (GL.SwapInterval != null) GL.SwapInterval(1);
        }

        void Exit() { Running = false; }

        protected override void OnKeyDown(KeyEventArgs e) { if (Fullscreen) Exit(); base.OnKeyDown(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (Fullscreen) Exit(); base.OnMouseDown(e); }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (Fullscreen)
            {
                if (!mouseStart.HasValue) mouseStart = e.Location;
                else if (Math.Abs(e.X - mouseStart.Value.X) + Math.Abs(e.Y - mouseStart.Value.Y) > 10) Exit();
            }
            base.OnMouseMove(e);
        }
        protected override void OnDeactivate(EventArgs e) { base.OnDeactivate(e); }
        protected override void OnFormClosing(FormClosingEventArgs e) { Running = false; base.OnFormClosing(e); }

        public void SetViewports(List<Rectangle> v) { viewports = v; }

        public void Frame()
        {
            int w = ClientSize.Width, h = ClientSize.Height;
            if (PreviewParent != IntPtr.Zero)
            {
                Win.RECT rc; Win.GetClientRect(PreviewParent, out rc);
                w = rc.R - rc.L; h = rc.B - rc.T;
                if (ClientSize.Width != w || ClientSize.Height != h) ClientSize = new Size(w, h);
            }
            if (w < 2 || h < 2) return;
            List<Rectangle> vps = viewports.Count > 0 ? viewports : new List<Rectangle> { new Rectangle(0, 0, w, h) };
            double t0 = clock.Elapsed.TotalSeconds;
            if (Hdr != null)
            {
                uint fb = Hdr.Begin();
                R.Draw(w, h, vps, t0, fb, scale, true, true);
                Hdr.End();
            }
            else
            {
                R.Draw(w, h, vps, t0, 0, scale, false, false);
                Win.SwapBuffers(Dc);
            }
            // adaptive resolution: if we average under ~45 fps, step the render scale down (never back up)
            double dt = clock.Elapsed.TotalSeconds - lastFrame; lastFrame = clock.Elapsed.TotalSeconds;
            if (t0 > 2.0 && dt < 0.5)
            {
                accum += dt; frames++;
                if (accum > 2.0)
                {
                    double avg = accum / frames;
                    if (avg > 1.0 / 45 && scale > 0.55f) scale = Math.Max(0.55f, scale - 0.15f);
                    accum = 0; frames = 0;
                }
            }
        }
        float scale = 1f; double lastFrame, accum; int frames;
    }

    class ConfigForm : Form
    {
        Settings st;
        // Laid out with a TableLayoutPanel + AutoSize so it scales cleanly at any display scaling.
        public ConfigForm(Settings s)
        {
            st = s;
            Text = "Brass & Steam Screensaver";
            FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = SystemFonts.MessageBoxFont;
            AutoSize = true; AutoSizeMode = AutoSizeMode.GrowAndShrink;
            Padding = new Padding(14);

            TableLayoutPanel g = new TableLayoutPanel { ColumnCount = 2, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Dock = DockStyle.Fill };
            g.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            g.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

            Label title = new Label { UseMnemonic = false, Text = "Brass & Steam", Font = new Font(Font.FontFamily, Font.Size * 1.6f, FontStyle.Bold), AutoSize = true, Margin = new Padding(0, 0, 0, 12) };
            g.Controls.Add(title, 0, 0); g.SetColumnSpan(title, 2);

            ComboBox density = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 140, Anchor = AnchorStyles.Left };
            density.Items.AddRange(new object[] { "Sparse", "Normal", "Dense" });
            density.SelectedIndex = s.Density;
            AddRow(g, 1, "Crowd density:", density);

            NumericUpDown secs = new NumericUpDown { Minimum = 15, Maximum = 300, Value = s.SceneSeconds, Width = 90, Anchor = AnchorStyles.Left };
            AddRow(g, 2, "Seconds per scene:", secs);

            CheckBox hdr = new CheckBox { Text = "HDR10 output (when Windows HDR is on)", Checked = s.Hdr, AutoSize = true, Margin = new Padding(3, 10, 3, 6) };
            g.Controls.Add(hdr, 0, 3); g.SetColumnSpan(hdr, 2);

            NumericUpDown peak = new NumericUpDown { Minimum = 400, Maximum = 10000, Increment = 100, Value = s.PeakNits, Width = 90, Anchor = AnchorStyles.Left };
            AddRow(g, 4, "HDR peak (nits):", peak);
            hdr.CheckedChanged += delegate { peak.Enabled = hdr.Checked; };
            peak.Enabled = hdr.Checked;

            FlowLayoutPanel buttons = new FlowLayoutPanel { FlowDirection = FlowDirection.RightToLeft, AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 14, 0, 0) };
            Button cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, AutoSize = true, MinimumSize = new Size(80, 0) };
            Button ok = new Button { Text = "OK", DialogResult = DialogResult.OK, AutoSize = true, MinimumSize = new Size(80, 0) };
            buttons.Controls.Add(cancel); buttons.Controls.Add(ok);
            g.Controls.Add(buttons, 0, 5); g.SetColumnSpan(buttons, 2);

            Controls.Add(g);
            AcceptButton = ok; CancelButton = cancel;
            ok.Click += delegate
            {
                st.Density = density.SelectedIndex; st.SceneSeconds = (int)secs.Value;
                st.Hdr = hdr.Checked; st.PeakNits = (int)peak.Value; st.Save();
            };
        }

        static void AddRow(TableLayoutPanel g, int row, string label, Control c)
        {
            Label l = new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(3, 6, 12, 6) };
            c.Margin = new Padding(3, 4, 3, 4);
            g.Controls.Add(l, 0, row); g.Controls.Add(c, 1, row);
        }
    }

    static class Program
    {
        static void Log(string msg)
        {
            try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "steam_saver.log"), DateTime.Now + " " + msg + Environment.NewLine); } catch { }
        }

        [STAThread]
        static int Main(string[] args)
        {
            try { if (!Win.SetProcessDpiAwarenessContext(new IntPtr(-4))) Win.SetProcessDPIAware(); }
            catch { try { Win.SetProcessDPIAware(); } catch { } }
            Application.EnableVisualStyles();

            string mode = "/c"; string arg = null;
            List<string> rest = new List<string>();
            if (args.Length > 0)
            {
                string a0 = args[0].Trim();
                int colon = a0.IndexOf(':');
                mode = (colon > 0 ? a0.Substring(0, colon) : a0).ToLowerInvariant();
                if (colon > 0) arg = a0.Substring(colon + 1);
                else if (args.Length > 1) arg = args[1];
                for (int i = 1; i < args.Length; i++) rest.Add(args[i]);
            }
            Settings st = Settings.Load();
            try
            {
                if (mode == "/s") return RunFullscreen(st);
                if (mode == "/p") return RunPreview(st, new IntPtr(long.Parse(arg)));
                if (mode == "/shot") return RunShots(st, rest);
                if (mode == "/probe") return RunProbe(st);
                using (ConfigForm f = new ConfigForm(st)) f.ShowDialog();
                return 0;
            }
            catch (Exception e)
            {
                Log(e.ToString());
                if (mode == "/s") MessageBox.Show("Brass & Steam could not start:\n\n" + e.Message, "Screensaver", MessageBoxButtons.OK, MessageBoxIcon.Error);
                if (mode == "/shot") Console.Error.WriteLine(e);
                return 1;
            }
        }

        static void Loop(GLForm f)
        {
            while (f.Running && !f.IsDisposed)
            {
                Application.DoEvents();
                if (!f.Running) break;
                if (f.PreviewParent != IntPtr.Zero && !Win.IsWindow(f.PreviewParent)) break;
                f.Frame();
            }
        }

        static int RunFullscreen(Settings st)
        {
            Rectangle vs = SystemInformation.VirtualScreen;
            GLForm f = new GLForm();
            f.Fullscreen = true;
            f.TopMost = true;
            f.Bounds = vs;
            List<Rectangle> vps = new List<Rectangle>();
            foreach (Screen s in Screen.AllScreens)
            {
                Rectangle b = s.Bounds;
                vps.Add(new Rectangle(b.X - vs.X, vs.Bottom - b.Bottom, b.Width, b.Height));
            }
            f.SetViewports(vps);
            f.Show();
            f.Bounds = vs;
            f.Activate();
            f.InitGL(st, st.Hdr);
            Log(f.HdrInfo.Length > 0 ? f.HdrInfo.TrimEnd() : "SDR (HDR disabled in settings)");
            Cursor.Hide();
            Loop(f);
            f.Close();
            return 0;
        }

        static int RunPreview(Settings st, IntPtr parent)
        {
            GLForm f = new GLForm();
            f.PreviewParent = parent;
            IntPtr h = f.Handle;
            Win.SetParent(h, parent);
            Win.SetWindowLong(h, -16, (int)(0x40000000 | 0x10000000));   // WS_CHILD | WS_VISIBLE
            Win.RECT rc; Win.GetClientRect(parent, out rc);
            f.Location = new Point(0, 0);
            f.ClientSize = new Size(rc.R - rc.L, rc.B - rc.T);
            f.Show();
            f.InitGL(st, false);
            Loop(f);
            return 0;
        }

        // /probe — reports display HDR state and whether the HDR10 output path initialises (hidden window)
        static int RunProbe(Settings st)
        {
            GLForm f = new GLForm();
            f.ClientSize = new Size(256, 144);
            IntPtr hh = f.Handle;
            f.InitGL(st, true);
            Console.WriteLine("GL " + GL.Str(GL.VERSION) + " | " + GL.Str(GL.RENDERER));
            Console.WriteLine("interop functions: " + (GL.DXOpenDevice != null ? "present" : "missing"));
            Console.Write(f.HdrInfo);
            if (f.Hdr != null)
            {
                Stopwatch sw = Stopwatch.StartNew();
                for (int i = 0; i < 30; i++)
                {
                    uint fb = f.Hdr.Begin();
                    f.R.Draw(256, 144, new List<Rectangle> { new Rectangle(0, 0, 256, 144) }, 10 + i / 60.0, fb, 1f, true, true);
                    f.Hdr.End();
                }
                Console.WriteLine("30 HDR10 frames presented OK (" + (sw.Elapsed.TotalMilliseconds / 30).ToString("0.0") + " ms each)");
            }
            return 0;
        }

        // /shot <outdir> <w> <h> <t1,t2,...>  — renders frames to PNG for checking
        static int RunShots(Settings st, List<string> a)
        {
            string dir = a[0]; int w = int.Parse(a[1]), h = int.Parse(a[2]);
            st = new Settings();      // shots always use the out-of-the-box settings, not this PC's saved ones
            Directory.CreateDirectory(dir);
            GLForm f = new GLForm();
            f.ClientSize = new Size(64, 64);
            IntPtr hh = f.Handle;
            f.InitGL(st, false);
            Console.WriteLine("GL " + GL.Str(GL.VERSION) + " | " + GL.Str(GL.RENDERER));
            uint sdrFbo = f.R.FboForTexture(Renderer.MakeTexture(w, h, GL.RGBA8, GL.RGBA, GL.UBYTE));
            uint pqFbo = f.R.FboForTexture(Renderer.MakeTexture(w, h, GL.RGBA16F, GL.RGBA, GL.FLOAT));
            List<Rectangle> vp = new List<Rectangle> { new Rectangle(0, 0, w, h) };
            float[] px = new float[w * h * 4];
            foreach (string ts in a[3].Split(','))
            {
                double t = double.Parse(ts, System.Globalization.CultureInfo.InvariantCulture);
                f.R.Draw(w, h, vp, t, sdrFbo, 1f, false, false);
                GL.Finish();
                Stopwatch sw = Stopwatch.StartNew();
                for (int i = 0; i < 5; i++) f.R.Draw(w, h, vp, t + i / 60.0, sdrFbo, 1f, false, false);
                GL.Finish();
                double ms = sw.Elapsed.TotalMilliseconds / 5;
                f.R.Draw(w, h, vp, t, sdrFbo, 1f, false, false);
                using (Bitmap b = f.R.ReadBack(sdrFbo, w, h))
                    b.Save(Path.Combine(dir, "t" + ts.Replace('.', '_') + ".png"), ImageFormat.Png);
                // HDR10 grade: decode the PQ signal back to nits and report the light levels
                f.R.Draw(w, h, vp, t, pqFbo, 1f, true, false);
                GL.BindFramebuffer(GL.READ_FRAMEBUFFER, pqFbo);
                GCHandle hnd = GCHandle.Alloc(px, GCHandleType.Pinned);
                GL.ReadPixels(0, 0, w, h, GL.RGBA, GL.FLOAT, hnd.AddrOfPinnedObject());
                hnd.Free();
                float[] Y = new float[w * h]; double sum = 0; float maxC = 0; int over1k = 0;
                for (int i = 0; i < w * h; i++)
                {
                    float r = Pq(px[i * 4]), g = Pq(px[i * 4 + 1]), bl = Pq(px[i * 4 + 2]);
                    maxC = Math.Max(maxC, Math.Max(r, Math.Max(g, bl)));
                    Y[i] = 0.2627f * r + 0.6780f * g + 0.0593f * bl; sum += Y[i];
                    if (Y[i] > 1000) over1k++;
                }
                Array.Sort(Y);
                Console.WriteLine("t=" + ts + "  frame " + ms.ToString("0.0") + " ms | HDR10: peak channel " + maxC.ToString("0") +
                    " nits, 99.9% luminance " + Y[(int)(Y.Length * 0.999)].ToString("0") + " nits, median " + Y[Y.Length / 2].ToString("0.0") +
                    ", mean " + (sum / Y.Length).ToString("0.0") + ", >1000 nits " + (100.0 * over1k / Y.Length).ToString("0.00") + "% of pixels");
            }
            return 0;
        }

        static float Pq(float e)
        {
            const double m1 = 0.1593017578125, m2 = 78.84375, c1 = 0.8359375, c2 = 18.8515625, c3 = 18.6875;
            double p = Math.Pow(Math.Max(e, 0), 1 / m2);
            return (float)(10000 * Math.Pow(Math.Max(p - c1, 0) / (c2 - c3 * p), 1 / m1));
        }
    }
}
