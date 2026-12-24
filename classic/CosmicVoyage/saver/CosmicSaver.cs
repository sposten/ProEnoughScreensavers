// Cosmic Voyage screensaver for Windows 11, 2000-nit HDR10 - a science-fiction voyage in blue and steel.
// Native OpenGL 3.3 (P/Invoke, no dependencies); the Blender-built models are embedded as resources.
// Scenes: 1 star lanes (a convoy of rockets, saucers, robots and ships cruising curving lanes, surging to warp now and then),
//         2 orbits (tilted, precessing orbits of ships bloom round a waving robot and its ringed planet, drifting outward),
//         3 starfield quilt (a quilt with a giant ringed planet lifts into strands round an orbit that becomes a rocket).
// Motion is smooth: gentle banking, soft hovering, unhurried rolls and turns, no tumbling or shaking.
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

[assembly: AssemblyTitle("Cosmic Voyage Screensaver")]
[assembly: AssemblyVersion("1.0.0.0")]

namespace CosmicSaver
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
        const string KEY = @"Software\CosmicVoyageSaver";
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
    // A = per-object animation: robot wave (-1..1), star twinkle (0..1)
    // Tint = 2*code + amount (code 1 violet planet, 2 cyan ring, 3 steel-blue field, 4 gold star); Calm 0..1 damps the sway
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
        // robot, rocket, ringed planet, moon, star, ray gun, saucer, satellite, laser rifle, orb drone
        static readonly float[] KSIZE = { 1.25f, 1.15f, 1.0f, 0.72f, 0.75f, 0.95f, 1.0f, 1.08f, 1.15f, 0.85f };
        static readonly float[] KWEIGHT = { 0.09f, 0.12f, 0.09f, 0.08f, 0.16f, 0.09f, 0.10f, 0.09f, 0.08f, 0.10f };
        const float TRANS = 4.5f;
        public const float BAR = 2.0f;                         // one sweep of the scanner ping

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

        // the scanner ping: PING .. its echo .. a faint return, then quiet (soft attack, gentle fade)
        static float Env(float x) { return x < 0 ? 0f : Smooth(x / 0.08f) * (float)Math.Exp(-x / 0.32f); }
        public static float Beat(float t)
        {
            float ph = Mod(t, BAR);
            return Env(ph) + 0.45f * Env(ph - 0.36f) + 0.25f * Env(ph - 1.0f);
        }

        static int PickKind(float h)
        {
            float acc = 0;
            for (int k = 0; k < KINDS; k++) { acc += KWEIGHT[k]; if (h < acc) return k; }
            return KINDS - 1;
        }
        static bool Pointed(int k) { return k == 1 || k == 5 || k == 8; }
        // turns a pointed model's nose to +x (rocket noses point up in the model)
        static Q NoseX(int k) { return k == 1 ? Q.Axis(new V3(0, 0, 1), -1.5707963f) : Q.Id; }

        void Ensure(int n)
        {
            if (a.Length >= n) return;
            int m = Math.Max(n, a.Length * 2);
            Array.Resize(ref a, m); Array.Resize(ref b, m);
            int old = Kind.Length;
            Array.Resize(ref Kind, m);
            for (int i = old; i < m; i++) Kind[i] = PickKind(Hash(i, 1));
            Kind[0] = 0;                                        // the big robot at the heart of the orbits
            if (m > 1) Kind[1] = 2;                             // and its ringed planet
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
                new float[] { 0.10f, 0.45f, 1.0f,   0.05f, 1.0f, 0.90f,   0.008f, 0.020f, 0.060f },   // electric blue / cyan / navy
                new float[] { 0.22f, 0.32f, 1.0f,   0.65f, 0.25f, 1.0f,   0.010f, 0.016f, 0.060f },   // cobalt / violet / navy
                new float[] { 0.25f, 0.70f, 1.0f,   1.0f, 0.55f, 0.10f,   0.010f, 0.025f, 0.050f },   // steel cyan / amber / deep steel
            };
            float[] x = P[sc], y = P[(sc + 1) % 3], r = new float[9];
            for (int i = 0; i < 9; i++) r[i] = x[i] + (y[i] - x[i]) * bl;
            return r;
        }

        // ---- shapes: a rocket silhouette (nose up, swept fins), traced counter-clockwise from its right flank
        static Curve rocketShape;
        static void BuildCurves()
        {
            if (rocketShape != null) return;
            float[] right = { 0.24f, 0.35f,  0.23f, 0.60f,  0.19f, 0.80f,  0.13f, 0.97f,  0.06f, 1.10f,  0.0f, 1.17f };
            float[] lower = { 0.0f, -0.95f,  0.12f, -0.95f,  0.16f, -0.80f,  0.26f, -0.80f,  0.72f, -1.08f,  0.68f, -0.78f,  0.38f, -0.52f,  0.24f, -0.36f };
            List<float> p = new List<float>();
            p.Add(0.24f); p.Add(0.0f);
            p.AddRange(right);
            for (int k = right.Length / 2 - 2; k >= 0; k--) { p.Add(-right[2 * k]); p.Add(right[2 * k + 1]); }
            p.Add(-0.24f); p.Add(0.0f);
            for (int k = lower.Length / 2 - 1; k >= 1; k--) { p.Add(-lower[2 * k]); p.Add(lower[2 * k + 1]); }
            p.AddRange(lower);
            rocketShape = new Curve(p.ToArray(), 0.84f, 0.0f);
        }
        // the ringed planet laid into the starfield quilt: 0 open space, 1 planet, 2 ring, (stars picked per cell)
        static int PlanetCell(V3 g)
        {
            float ca = Cos(-0.32), sa = Sin(-0.32);
            float x = g.X * ca - g.Y * sa, y = g.X * sa + g.Y * ca;
            bool planet = g.X * g.X + g.Y * g.Y < 0.60f * 0.60f;
            float rr = (float)Math.Sqrt(x * x + (y / 0.27f) * (y / 0.27f));
            bool ring = rr > 0.86f && rr < 1.40f;
            if (ring && (!planet || y < 0)) return 2;
            if (planet) return 1;
            return 0;
        }

        // ---- scene 1: star lanes — a convoy of rockets, saucers, robots and starships cruising along gently
        //      curving space lanes, alternate lanes the other way, banking softly into each curve; every so often the
        //      whole convoy surges smoothly to warp speed and eases back, and each scanner ping ripples out from a
        //      wandering beacon
        int SceneLanes(bool toB, float t)
        {
            float W = Aspect;
            float lsp = 0.26f * dens, sp = 0.33f * dens;
            int lanes = (int)Math.Ceiling(2.3f / lsp) + 1;
            float span = 2 * W + 0.9f;
            int per = (int)Math.Ceiling(span / sp);
            int count = lanes * per;
            Ensure(count);
            Pose[] o = toB ? b : a;
            V3 src = new V3(0.65f * W * Sin(0.08 * t + 1), 0.45f * Sin(0.11 * t), 0);
            const float WP = 16f; float w = 6.2831853f / WP;
            float tw = t + 0.9f * (t - Sin(w * t) / w);                        // warp surges: speed x1 .. x2.8, smoothly
            float surge = 0.5f - 0.5f * Cos(w * t);
            for (int k = 0; k < lanes; k++)
            {
                float y0 = -1.15f + k * lsp;
                float dir = k % 2 == 0 ? 1f : -1f;
                float v = (0.10f + 0.05f * Hash(k, 3)) * dir;
                float sl = span / per;
                float zl = 0.12f * Sin(k * 2.1) - 0.04f;
                for (int j = 0; j < per; j++)
                {
                    int i = k * per + j;
                    float x = Mod(j * sl + tw * v + Hash(k, 5) * span, span) - span / 2;
                    float ph = x * 1.8f + k * 1.3f + t * 0.10f;
                    float y = y0 + 0.07f * Sin(ph) + 0.025f * Sin(x * 3.7 - k);
                    float slope = 0.126f * Cos(ph);
                    float hover = Sin(t * 1.1 + i * 0.9);
                    V3 p = new V3(x, y + 0.018f * hover, zl);
                    float pulse = Beat(t - (p - src).Len * 0.5f);
                    p = p + new V3(0, 0, 0.11f * pulse + 0.03f * Sin(t * 0.4 + i) + 0.06f * surge);
                    int kd = Kind[i];
                    Q head = Pointed(kd) ? (dir < 0 ? Q.Axis(new V3(0, 1, 0), 3.14159265f) : Q.Id) * NoseX(kd)
                                         : Q.Axis(new V3(0, 1, 0), dir * 0.30f + 0.15f * Sin(t * 0.3 + i * 0.7));
                    Q r = Q.Axis(new V3(0, 0, 1), (float)Math.Atan(slope) * (Pointed(kd) ? 1f : 0.5f)) *
                          Q.Axis(new V3(1, 0, 0), 0.28f * Sin(ph) * dir + 0.08f * Cos(t * 0.37 + i) - 0.10f * pulse) * head;
                    o[i].P = p; o[i].R = r;
                    o[i].S = 0.105f / dens * (1 + 0.08f * pulse) * (0.92f + 0.16f * Hash(i, 9));
                    o[i].Glow = 0.9f * pulse + 0.5f * surge; o[i].Calm = Pointed(kd) ? 0.7f : 0.4f;
                }
            }
            return count;
        }

        // ---- scene 2: orbits — tilted elliptical orbits bloom round a waving robot and its ringed planet and drift
        //      outward; ships glide round each orbit (alternate orbits the other way), passing in front of and behind
        //      the robot, every orbit slowly precessing like an atom's shells
        int SceneOrbits(bool toB, float t)
        {
            float W = Aspect;
            V3 c = new V3(0.16f * W * Sin(0.07 * t), 0.07f * Sin(0.11 * t + 1.0), 0);
            float r0 = 0.50f, rmax = (float)Math.Sqrt(W * W + 1) + 0.25f * W + 0.30f;
            const int K = 7;
            float rmid = r0 + 0.55f * (rmax - r0);
            int m = Math.Max(8, (int)Math.Round(2 * Math.PI * rmid * 0.82f / (0.27f * dens)));
            int count = 2 + K * m;
            Ensure(count);
            Pose[] o = toB ? b : a;
            float bc = Beat(t);
            o[0].P = c + new V3(-0.10f, -0.04f, 0.25f);
            o[0].R = Q.Axis(new V3(0, 1, 0), 0.26f * Sin(t * 0.4)) * Q.Axis(new V3(1, 0, 0), 0.05f * Sin(t * 0.3));
            o[0].S = 0.34f * (1 + 0.03f * bc); o[0].Glow = bc; o[0].Calm = 1f;
            o[1].P = c + new V3(0.55f, 0.30f, -0.45f);
            o[1].R = Q.Axis(new V3(0, 0, 1), 0.12f * Sin(t * 0.21)) * Q.Axis(new V3(0, 1, 0), 0.35f * Sin(t * 0.15));
            o[1].S = 0.24f * (1 + 0.04f * bc); o[1].Glow = 0.5f + bc; o[1].Calm = 1f;
            const float LIFE = 16f;
            for (int k = 0; k < K; k++)
            {
                float age = Mod(t + k * LIFE / K, LIFE), f = age / LIFE;
                int gen = (int)Math.Floor((t + k * LIFE / K) / LIFE);
                float e = 1f - (float)Math.Pow(1 - f, 1.6);
                float r = r0 + (rmax - r0) * e;
                float dir = (gen + k) % 2 == 0 ? 1f : -1f;
                float tilt = 0.55f * Sin(k * 1.9 + gen * 2.3) * (0.4f + 0.6f * Math.Min(1f, 1.4f / r));
                float prec = 0.5f * Sin(k * 2.7 + gen) + 0.05f * t;
                float ct = Cos(tilt), st = Sin(tilt), cp = Cos(prec), spc = Sin(prec);
                float glide = dir * 0.05f * t * (rmid / r) + Hash(gen * 7 + k, 7);
                float g = Beat(t - 0.25f * r);
                float grow = Smooth(f / 0.12f) * (1 - Smooth((f - 0.82f) / 0.18f));
                for (int j = 0; j < m; j++)
                {
                    int idx = 2 + k * m + j;
                    float th = ((float)j / m + glide) * 6.2831853f;
                    float rr = r * (1 + 0.02f * g);
                    // ellipse in its own plane, tilted about x, then precessed about z
                    float lx = rr * Cos(th), ly = rr * 0.72f * Sin(th);
                    float tx = -rr * Sin(th) * dir, ty = rr * 0.72f * Cos(th) * dir;
                    V3 q = new V3(lx, ly * ct, ly * st);
                    V3 tq = new V3(tx, ty * ct, ty * st);
                    q = new V3(q.X * cp - q.Y * spc, q.X * spc + q.Y * cp, q.Z);
                    tq = new V3(tq.X * cp - tq.Y * spc, tq.X * spc + tq.Y * cp, tq.Z);
                    float bob = Sin(t * 0.9 + j * 0.9 + k);
                    o[idx].P = c + q + new V3(0, 0.015f * bob, 0.12f * Sin(Math.PI * e) + 0.08f * g);
                    int kd = Kind[idx];
                    if (Pointed(kd))
                        o[idx].R = Q.Axis(new V3(0, 0, 1), (float)Math.Atan2(tq.Y, tq.X)) * Q.Axis(new V3(1, 0, 0), 0.35f * Sin(th + t * 0.3)) * NoseX(kd);
                    else
                        o[idx].R = Q.Axis(new V3(0, 0, 1), 0.18f * dir * Sin(th + t * 0.25)) *
                                   Q.Axis(new V3(1, 0, 0), tilt * 0.6f - 0.08f * g) *
                                   Q.Axis(new V3(0, 1, 0), dir * 0.25f + 0.2f * Sin(t * 0.45 + j * 1.3 + k));
                    o[idx].S = 0.105f / dens * grow * (0.78f + 0.32f * e) * (1 + 0.08f * g) * (0.92f + 0.16f * Hash(idx, 9));
                    o[idx].Glow = g + 0.5f * (1 - Smooth(f / 0.2f)); o[idx].Calm = Pointed(kd) ? 0.7f : 0.55f;
                }
            }
            return count;
        }

        // ---- scene 3: starfield quilt — a steel-blue quilt with a giant ringed planet laid into it (violet globe,
        //      cyan ring, gold stars twinkling in the field), rippling like a solar wind, lifts into two strands
        //      spiralling round an orbit loop; the loop settles into a rocket's silhouette, then the quilt lands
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
            V3 h = rocketShape.At(th / 6.2831853f);
            V3 shape = new V3(h.X, h.Y, 0.12f * Sin(3 * th));
            V3 p = V3.Lerp(orbit, shape, morph);
            Q R = Q.Axis(new V3(0.3f, 1, 0.1f), 0.30f * Sin(t * 0.17) * (1 - 0.7f * morph)) *
                  Q.Axis(new V3(1, 0, 0), 0.20f * Sin(t * 0.13 + 1) * (1 - 0.7f * morph)) *
                  Q.Axis(new V3(0, 0, 1), 0.08f * Sin(t * 0.15) * morph);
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
                int cell = PlanetCell(g);
                bool inShape = cell > 0;
                bool star = cell == 0 && Hash(i, 61) > 0.86f;
                float beat = Beat(t - g.Len * 0.6f);
                // a solar wind rolling across from the left
                float u = (g.X + W) / (2 * W);
                float wv = Sin(u * 6.0 - t * 1.2 + g.Y * 1.7), wd = Cos(u * 6.0 - t * 1.2 + g.Y * 1.7);
                float tw = star ? (float)Math.Pow(0.5 + 0.5 * Math.Sin(t * 1.6 + Hash(i, 12) * 40), 4) : 0f;
                Pose plane;
                plane.P = g + new V3(0, 0.02f * wv, (inShape ? 0.12f : 0f) + 0.09f * wv + 0.05f * beat);
                plane.R = Q.Axis(new V3(0, 1, 0), -0.30f * wd) * Q.Axis(new V3(1, 0, 0), 0.10f * Sin(t * 0.5 + i));
                plane.S = 0.105f / dens * (inShape ? 1.06f + 0.08f * beat : 0.92f + 0.12f * tw);
                plane.Glow = inShape ? 0.45f + 0.5f * beat : 0.15f + 0.9f * tw;
                plane.A = 0;
                float code = cell == 1 ? 1f : cell == 2 ? 2f : star ? 4f : 3f;
                plane.Tint = 2f * code + 0.85f;

                int s = i % S; float uu = (float)(i / S) / perS;
                float th = (float)(uu * 2 * Math.PI + t * 0.16f);
                V3 kp = Loop(th, morph, t), kf = Loop(th + 0.01f, morph, t) - kp;
                V3 T = kf.Norm, Nn = V3.Cross(T, new V3(0, 0, 1)).Norm, B = V3.Cross(T, Nn);
                if (s < 2)
                {
                    float twa = th * 6f + t * 0.8f + s * 3.14159f;
                    kp = kp + (Nn * Cos(twa) + B * Sin(twa)) * (0.18f - 0.15f * morph);
                }
                Pose sw;
                sw.P = new V3(kp.X * 1.05f, kp.Y, kp.Z - 0.15f);
                int kd = Kind[i];
                if (Pointed(kd))
                    sw.R = Q.Axis(new V3(0, 0, 1), (float)Math.Atan2(T.Y, T.X)) * Q.Axis(new V3(1, 0, 0), 0.4f * Sin(th * 2 + t * 0.4)) * NoseX(kd);
                else
                    sw.R = Q.Axis(new V3(0, 0, 1), -0.2f * (float)Math.Atan2(T.Y, T.X) * (1 - morph)) *
                           Q.Axis(new V3(0, 1, 0), 0.4f * Sin(th * 2 + t * 0.4)) * Q.Axis(new V3(1, 0, 0), 0.15f * Sin(t * 0.5 + i));
                sw.S = (s < 2 ? 0.12f : 0.105f) * (1 - 0.28f * morph) / dens;
                sw.Glow = 0.35f + 0.65f * (float)Math.Pow(0.5 + 0.5 * Math.Sin(th * 4 - t * 1.6 + s), 4);
                sw.A = 0; sw.Tint = 0;

                float bi;
                if (c < 2.5f) bi = 0;
                else if (c < 13.5f) bi = Smooth((c - 2.5f - 1.4f * dist) / 1.6f);
                else bi = 1 - Smooth((c - 13.5f - 1.3f * Hash(i, 13)) / 1.7f);
                o[i].P = V3.Lerp(plane.P, sw.P, bi) + new V3(0, 0, 0.6f * Sin(Math.PI * bi));
                o[i].R = Q.Slerp(plane.R, sw.R, bi);
                o[i].S = plane.S + (sw.S - plane.S) * bi;
                o[i].Glow = plane.Glow + (sw.Glow - plane.Glow) * bi;
                o[i].Calm = 0.45f;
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
            for (int i = 0; i < o.Length; i++) o[i].Tint = 0;
            if (id == 0) return SceneLanes(toB, t);
            if (id == 1) return SceneOrbits(toB, t);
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
            swoop = sc == 2 ? SwoopAmount(ltCur) * (1 - bl) : 0f;
            if (bl <= 0f) { Finish(na, t); outp = a; return na; }
            int nb = Scene(nx, true, t, ltNext);
            int n = Math.Max(na, nb);
            Ensure(n);
            for (int i = 0; i < n; i++)
            {
                Pose pa = i < na ? a[i] : b[i], pb = i < nb ? b[i] : a[i];
                float sa = i < na ? pa.S : 0f, sb = i < nb ? pb.S : 0f;
                float s = Smooth((bl - 0.35f * Hash(i, 17)) / 0.65f);
                // objects make one smooth hyperspace jump (a long arc towards you) on the way to their new place
                float hop = Sin(Math.PI * s);
                a[i].P = V3.Lerp(pa.P, pb.P, s) + new V3(0, 0.12f * hop * hop, 0.55f * hop);
                a[i].R = Q.Slerp(pa.R, pb.R, s);
                a[i].S = sa + (sb - sa) * s;
                a[i].Glow = pa.Glow + (pb.Glow - pa.Glow) * s + 0.8f * hop * hop;
                a[i].Calm = pa.Calm + (pb.Calm - pa.Calm) * s;
                float ta = i < na ? pa.Tint : 0f, tb = i < nb ? pb.Tint : 0f;
                a[i].Tint = s < 0.5f ? TintScale(ta, 1 - 2 * s) : TintScale(tb, 2 * s - 1);
            }
            Finish(n, t);
            outp = a;
            return n;
        }

        // Per-object sway on top of every scene: slow and smooth, plus now and then an unhurried full turn about
        // the model's own up axis (rockets roll about their length); no tumbling or shaking.
        static Q Spin(int i, float t)
        {
            Q q = Q.Axis(new V3(0, 1, 0), 0.34f * Sin(t * (0.40 + 0.30 * Hash(i, 21)) + i)) *
                  Q.Axis(new V3(1, 0, 0), 0.10f * Sin(t * (0.36 + 0.26 * Hash(i, 22)) + 2 * i)) *
                  Q.Axis(new V3(0, 0, 1), 0.07f * Sin(t * (0.31 + 0.26 * Hash(i, 31)) + 3 * i));
            float P = 9f + 8f * Hash(i, 26);
            float ph = t / P + Hash(i, 27) * 7f;
            int ev = (int)Math.Floor(ph);
            float f = ph - ev;
            int key = ev * 7919 + i * 31;
            float dur = (3.0f + 1.5f * Hash(key, 28)) / P;
            if (Hash(key, 29) < 0.35f && f < dur)
            {
                float e = 0.5f - 0.5f * Cos(Math.PI * f / dur);
                q = q * Q.Axis(new V3(0, 1, 0), e * 6.2831853f * (Hash(key, 34) < 0.5f ? -1 : 1));
            }
            return q;
        }

        // the robot: a friendly hello, the forearm swinging side to side
        static float Wave(int i, float t)
        {
            float P = 4.5f + 3.0f * Hash(i, 46);
            float x = Mod(t + Hash(i, 47) * P, P);
            if (x > 2.6f) return 0f;
            float env = Smooth(x / 0.4f) * Smooth((2.6f - x) / 0.4f);
            return env * Sin(x * 6.0);
        }

        void Finish(int n, float t)
        {
            for (int i = 0; i < n; i++)
            {
                int k = Kind[i];
                Q sp = Spin(i, t);
                float calm = Math.Max(a[i].Calm, 0.3f);
                if (k == 0 || k == 9 || k == 4) calm = Math.Max(calm, 0.6f);      // faces and stars keep facing you
                else if (k == 2 || k == 6 || k == 7) calm = Math.Max(calm, 0.5f);
                sp = Q.Slerp(sp, Q.Id, calm);
                a[i].R = a[i].R * sp;
                if (k == 1) a[i].R = a[i].R * Q.Axis(new V3(0, 1, 0), t * (0.45f + 0.25f * Hash(i, 53)) + Hash(i, 54) * 6.28f);   // rockets roll
                else if (k == 3) a[i].R = a[i].R * Q.Axis(new V3(0, 1, 0), t * 0.22f + Hash(i, 55) * 6.28f);                     // moons turn
                else if (k == 4) a[i].R = a[i].R * Q.Axis(new V3(0, 0, 1), 0.35f * Sin(t * 0.5 + Hash(i, 56) * 6.28));         // stars rock
                else if (k == 6) a[i].R = a[i].R * Q.Axis(new V3(0, 0, 1), 0.10f * Sin(t * 0.8 + Hash(i, 58) * 6.28));         // saucers wobble softly
                if (k == 0) a[i].A = Wave(i, t);
                else if (k == 4) a[i].A = (float)Math.Pow(0.5 + 0.5 * Math.Sin(t * 1.7 + Hash(i, 57) * 40), 6);
                else a[i].A = 0f;
            }
        }

        public float KindSize(int k) { return KSIZE[k]; }
    }
    // ------------------------------------------------------------------ renderer
    class Mesh { public uint Vao, Vbo, Ibo; public int Verts; public float Norm; }

    class Renderer
    {
        static readonly string[] NAMES = { "robot", "rocket", "planet", "moon", "star", "raygun", "saucer", "satellite", "rifle", "drone" };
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
        // robot (kind 0): aux = morph offset (forearm wave A -1..1).  rocket (1): the exhaust flame flickers and
        // stretches.  planet/saucer: raw aux drives bands and chasing lights in the fragment shader.
        public const string ObjVS = @"#version 330 core
layout(location=0) in vec3 in_pos; layout(location=1) in vec3 in_nrm; layout(location=2) in vec3 in_aux; layout(location=3) in float in_mat;
layout(location=4) in vec4 i0; layout(location=5) in vec4 i1; layout(location=6) in vec4 i2; layout(location=7) in vec4 i3; layout(location=8) in vec4 i4;
uniform mat4 view, proj; uniform float norm, T; uniform int kind;
out vec3 v_nrm; out vec3 v_pos; out vec3 v_obj; out vec3 v_on; out vec3 v_aux; flat out float v_mat; out float v_hue; out float v_w; out float v_a; out float v_t;
void main(){
    vec3 p = in_pos, n = in_nrm;
    float A = i4.z, ph = i4.x*40.0;
    if (kind == 0) p += in_aux*A;
    if (kind == 1 && in_mat > 5.5 && in_mat < 6.5) {             // exhaust: a soft flicker along its length
        float y0 = -0.69, w = in_aux.x;
        float fl = 1.0 + 0.10*sin(T*13.0 + ph) + 0.06*sin(T*21.0 + ph*1.7) + 0.08*i4.y;
        p.y = y0 + (p.y - y0)*fl;
        p.xz *= 1.0 + 0.05*sin(T*17.0 + ph + w*6.0)*w;
    }
    mat4 M = view*mat4(i0, i1, i2, i3);
    vec4 q = M*vec4(p*norm, 1.0);
    v_pos = q.xyz; v_nrm = mat3(M)*n; v_obj = in_pos; v_on = in_nrm; v_aux = in_aux; v_mat = in_mat; v_hue = i4.x; v_w = i4.y; v_a = A; v_t = i4.w;
    gl_Position = proj*q;
}";

        public const string ObjFS = @"#version 330 core
#define PI 3.14159265
uniform float T, kick, camD, norm;
uniform vec3 c0, c1, c2;
in vec3 v_nrm; in vec3 v_pos; in vec3 v_obj; in vec3 v_on; in vec3 v_aux; flat in float v_mat; in float v_hue; in float v_w; in float v_a; in float v_t;
out vec4 frag;
const vec3 KEY = vec3(0.4472, 0.7454, 0.4969);
const vec3 KEY2 = vec3(-0.62, 0.45, 0.64);
const vec3 GLD = vec3(1.0, 0.74, 0.26);
// saturated space-age blues
vec3 blues(float s){
    int k = int(floor(fract(s)*5.0));
    if (k == 0) return vec3(0.02, 0.22, 1.0);
    if (k == 1) return vec3(0.0, 0.55, 1.0);
    if (k == 2) return vec3(0.22, 0.10, 1.0);
    if (k == 3) return vec3(0.0, 0.80, 0.95);
    return vec3(0.05, 0.38, 0.85);
}
// bright accents: tangerine, magenta, cyan, gold, violet
vec3 accent(float s){
    int k = int(floor(fract(s)*5.0));
    if (k == 0) return vec3(1.0, 0.32, 0.02);
    if (k == 1) return vec3(1.0, 0.08, 0.55);
    if (k == 2) return vec3(0.0, 0.92, 1.0);
    if (k == 3) return vec3(1.0, 0.72, 0.05);
    return vec3(0.62, 0.15, 1.0);
}
vec3 env(vec3 R){
    float y = R.y*0.5 + 0.5;
    vec3 e = mix(c2*0.3, mix(c0, vec3(0.7, 0.8, 1.0), 0.3)*0.7, smoothstep(0.2, 1.0, y)) + c1*0.5*pow(max(R.z, 0.0), 3.0);
    e += vec3(11.0, 12.0, 13.0)*pow(max(dot(R, KEY), 0.0), 300.0);
    e += vec3(1.0, 4.0, 12.0)*pow(max(dot(R, normalize(vec3(-0.8, 0.1, 0.5))), 0.0), 140.0);    // blue and cyan studio strips
    e += vec3(1.0, 8.0, 9.0)*pow(max(dot(R, normalize(vec3(0.8, -0.1, 0.5))), 0.0), 140.0);
    e += vec3(2.0, 2.4, 3.0)*smoothstep(0.97, 1.0, abs(sin(R.y*9.0 + 1.0)))*smoothstep(0.0, 0.4, R.z);   // hangar light bars
    e += c1*2.5*smoothstep(0.985, 1.0, abs(sin(atan(R.y, R.x)*3.0 + T*0.4)))*smoothstep(0.0, 0.3, R.z);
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
    col += light(N, V, KEY, vec3(1.55, 1.55, 1.6), alb, rough, metal);
    col += light(N, V, normalize(KEY2), vec3(0.85, 0.92, 1.05)*0.9, alb, rough, metal);
    col += light(N, V, normalize(vec3(-0.6, 0.1, -0.75)), c0*2.2*(1.0 + 1.2*v_w), alb, rough, metal);
    col += light(N, V, normalize(vec3(0.6, -0.4, -0.5)), c1*1.4, alb, rough, metal);
    vec3 F0 = mix(vec3(0.04), alb, metal);
    vec3 F = fresnel(F0, max(dot(N, V), 0.0));
    col += env(reflect(-V, N))*F*pow(1.0 - rough, 2.0);
    col += alb*(1.0 - metal)*mix(c2, c0, N.y*0.5 + 0.5)*0.16;
    return col;
}
float h13(vec3 p){ return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719)))*43758.5453); }
// a hot specular glint off the key lights that reaches the 2000-nit peak; tint keeps it coloured
vec3 glint(vec3 N, vec3 V, float pw, float salt, vec3 tint){
    vec3 R = reflect(-V, N);
    float sp = pow(max(dot(R, KEY), 0.0), pw) + 0.6*pow(max(dot(R, normalize(KEY2)), 0.0), pw);
    float tw = pow(0.5 + 0.5*sin(T*4.0 + dot(N, vec3(40.0, 23.0, 31.0)) + salt*50.0), 10.0);
    return tint*30.0*sp*(1.0 + tw);
}
vec3 glitter(vec3 p, float sc, float dens, vec3 tint){
    vec3 c = floor(p*sc);
    float h = h13(c);
    float on = step(1.0 - dens, h)*pow(0.5 + 0.5*sin(T*3.0 + h*80.0), 16.0);
    return tint*28.0*on;
}
vec3 metalSteel(vec3 N, vec3 V, vec3 alb, float rough, float gl, float rim, float pulse){
    float br = 0.5 + 0.5*sin(v_obj.y*260.0 + v_obj.x*15.0);                    // brushed grain
    vec3 c = shade(N, V, alb*(0.92 + 0.08*br), rough*(0.85 + 0.3*br), 1.0);
    return c + glint(N, V, 70.0, v_hue, mix(c0, vec3(1.0), 0.75))*gl + mix(c0, c1, 0.3)*rim*0.9*pulse;
}
// gas giant colours chosen per planet
void planetCols(float s, out vec3 a, out vec3 b, out vec3 d){
    int k = int(floor(fract(s)*4.0));
    if (k == 0) { a = vec3(0.45, 0.25, 1.0); b = vec3(0.10, 0.80, 1.0); d = vec3(1.0, 0.35, 0.80); }
    else if (k == 1) { a = vec3(0.05, 0.35, 1.0); b = vec3(0.55, 0.95, 1.0); d = vec3(0.10, 1.0, 0.75); }
    else if (k == 2) { a = vec3(1.0, 0.45, 0.10); b = vec3(1.0, 0.85, 0.45); d = vec3(0.70, 0.18, 0.05); }
    else { a = vec3(0.0, 0.75, 0.70); b = vec3(0.20, 0.30, 1.0); d = vec3(0.85, 1.0, 1.0); }
}
void main(){
    vec3 N = normalize(v_nrm); if (!gl_FrontFacing) N = -N;
    vec3 V = normalize(-v_pos);
    float m = v_mat, nv = max(dot(N, V), 0.0);
    float pulse = 1.0 + 0.8*kick + 0.8*v_w;
    float rim = pow(1.0 - nv, 2.5);
    vec3 glowC = mix(vec3(0.0, 0.50, 1.0), c1, 0.2);
    vec3 col;
    if (m < 0.5) {                                   // brushed steel
        col = metalSteel(N, V, vec3(0.64, 0.69, 0.78), 0.30, 0.55, rim, pulse);
    } else if (m < 1.5) {                            // dark gunmetal
        col = metalSteel(N, V, vec3(0.20, 0.23, 0.29), 0.36, 0.35, rim*0.6, pulse);
    } else if (m < 2.5) {                            // mirror chrome with HDR glints
        col = shade(N, V, vec3(0.95, 0.97, 1.0), 0.06, 1.0) + glint(N, V, 160.0, v_hue, vec3(0.9, 0.95, 1.0))*1.1 + c0*rim*0.8*pulse;
    } else if (m < 3.5) {                            // candy-blue metal-flake paint, clear-coated
        vec3 bc = blues(v_hue*3.0);
        vec3 fl = vec3(h13(floor(v_obj*70.0)), h13(floor(v_obj*70.0) + 3.1), h13(floor(v_obj*70.0) + 7.7)) - 0.5;
        vec3 Nf = normalize(N + 0.18*fl);
        col = shade(Nf, V, bc, 0.30, 0.55)*0.8 + shade(N, V, bc*0.2, 0.04, 0.0)*0.6 + bc*rim*2.2*pulse;
        col += glint(N, V, 220.0, v_hue, mix(bc, vec3(1.0), 0.55))*0.9 + glitter(v_obj, 80.0, 0.05, mix(bc, vec3(1.0), 0.5))*0.2;
    } else if (m < 4.5) {                            // glowing lights and visors, with a scanning sweep
        float scan = pow(0.5 + 0.5*sin(v_obj.x*9.0 - T*2.4 + v_hue*20.0), 8.0);
        col = glowC*(1.8 + 1.8*kick + 1.2*v_w + 2.2*scan) + glint(N, V, 120.0, v_hue, vec3(0.8, 1.0, 1.0))*0.4;
    } else if (m < 5.5) {                            // tinted glass: deep blue, strong reflections, a faint inner glow
        vec3 F = fresnel(vec3(0.06), nv);
        col = c2*0.6 + c0*0.12*(1.0 + kick) + env(reflect(-V, N))*(F + 0.08) + glint(N, V, 260.0, v_hue, vec3(0.9, 0.97, 1.0))*1.2 + c1*rim*1.2;
    } else if (m < 6.5) {                            // rocket exhaust: blue-white core, orange plume, red tip
        float w = v_aux.x;
        vec3 hot = vec3(0.55, 0.80, 1.0), mid = vec3(1.0, 0.48, 0.06), tip = vec3(1.0, 0.12, 0.02);
        vec3 fc = w < 0.35 ? mix(hot, mid, smoothstep(0.0, 0.35, w)) : mix(mid, tip, smoothstep(0.35, 1.0, w));
        if (v_aux.y > 0.5) fc = mix(vec3(0.5, 0.75, 1.0), vec3(0.2, 0.45, 1.0), w);
        float fl = 0.85 + 0.15*sin(T*19.0 + v_obj.y*30.0 + v_hue*60.0);
        col = fc*(9.0*(1.0 - w)*(1.0 - w) + 1.2)*fl*(0.55 + 0.45*pow(nv, 0.6))*(1.0 + 0.5*v_w);
    } else if (m < 7.5) {                            // gas giant: swirling bands, a storm, an atmosphere rim
        vec3 pa, pb, pd; planetCols(v_hue*2.0, pa, pb, pd);
        vec3 q = v_aux;
        float lon = atan(q.y, q.x) + T*0.06;
        float lat = q.z;
        float turb = 0.35*sin(lon*3.0 + lat*8.0) + 0.2*sin(lon*7.0 - lat*13.0 + T*0.2);
        float band = 0.5 + 0.5*sin(lat*16.0 + turb + v_hue*10.0);
        vec3 c = mix(pa, pb, smoothstep(0.2, 0.8, band));
        c = mix(c, pd, smoothstep(0.85, 1.0, sin(lat*7.0 + 2.0*turb))*0.6);
        float storm = length(vec2(mod(lon + 1.0, 2.0*PI) - PI, (lat + 0.35)*3.0));
        c = mix(c, pd, smoothstep(0.55, 0.15, storm));
        col = shade(N, V, c, 0.55, 0.0) + c*0.22 + mix(c, vec3(0.3, 0.7, 1.0), 0.3)*rim*1.1*pulse + glint(N, V, 40.0, v_hue, c)*0.08;
    } else if (m < 8.5) {                            // planetary ring: banded ice with sparkle
        float r = v_aux.x;
        float bands = 0.55 + 0.25*sin(r*70.0) + 0.20*sin(r*23.0 + 1.0);
        bands *= smoothstep(0.0, 0.05, r)*smoothstep(1.0, 0.92, r)*(1.0 - 0.85*smoothstep(0.05, 0.0, abs(r - 0.58)));
        vec3 pa, pb, pd; planetCols(v_hue*2.0, pa, pb, pd);
        vec3 c = mix(vec3(0.75, 0.88, 1.0), pb, 0.45)*bands;
        col = shade(N, V, c, 0.35, 0.0) + c*(0.35 + 0.4*kick) + glitter(vec3(v_aux.x*40.0, v_aux.y*400.0, 0.0), 1.0, 0.04, vec3(0.8, 0.95, 1.0))*0.8;
    } else if (m < 9.5) {                            // moon regolith: blue-grey, mottled maria, a cool rim
        float mot = h13(floor(v_obj*9.0))*0.5 + h13(floor(v_obj*23.0))*0.3 + h13(floor(v_obj*61.0))*0.2;
        float maria = smoothstep(0.35, 0.65, 0.5 + 0.5*sin(v_obj.x*3.1 + 1.0)*sin(v_obj.y*2.7 - 0.5)*sin(v_obj.z*3.3 + 2.0) * 2.0);
        vec3 c = mix(vec3(0.52, 0.58, 0.70), vec3(0.22, 0.28, 0.42), maria)*(0.82 + 0.25*mot);
        col = shade(N, V, c, 0.85, 0.0) + mix(c0, vec3(0.6, 0.8, 1.0), 0.3)*rim*0.6*pulse;
    } else if (m < 10.5) {                           // faceted glowing star
        vec3 sc = fract(v_hue*5.0) < 0.6 ? vec3(1.0, 0.70, 0.08) : fract(v_hue*5.0) < 0.8 ? vec3(0.10, 0.85, 1.0) : vec3(1.0, 0.25, 0.75);
        col = sc*(1.4 + 1.6*v_a + 1.0*kick + 0.8*v_w) + shade(N, V, sc, 0.12, 0.6) + glint(N, V, 60.0, v_hue, mix(sc, vec3(1.0), 0.4))*0.9;
    } else if (m < 11.5) {                           // plasma energy cells, flowing
        vec3 ec = fract(v_hue*3.0) < 0.5 ? vec3(1.0, 0.08, 0.80) : vec3(0.05, 0.95, 1.0);
        float flow = 0.65 + 0.35*sin(v_obj.x*30.0 + v_obj.y*12.0 - T*5.0);
        col = ec*(3.0 + 2.5*kick + 1.5*v_w)*flow + vec3(1.0)*0.6*pow(flow, 8.0);
    } else if (m < 12.5) {                           // solar panels: deep blue cells, silver grid, rainbow sheen
        vec2 g = fract(v_obj.xy*vec2(16.0, 16.0));
        float line = max(step(0.92, g.x), step(0.92, g.y));
        vec3 iri = 0.5 + 0.5*cos(6.2831*(nv*1.5 + vec3(0.0, 0.33, 0.67)));
        vec3 c = mix(vec3(0.02, 0.06, 0.38), vec3(0.75, 0.8, 0.9), line);
        col = shade(N, V, c, mix(0.08, 0.3, line), line) + iri*0.25*rim + glint(N, V, 140.0, v_hue, vec3(0.6, 0.8, 1.0))*0.8;
    } else if (m < 13.5) {                           // crinkled gold insulation foil
        vec3 Nc = normalize(N + 0.30*(vec3(h13(floor(v_obj*45.0)), h13(floor(v_obj*45.0) + 3.1), h13(floor(v_obj*45.0) + 7.7)) - 0.5));
        col = shade(Nc, V, GLD, 0.15, 1.0) + glint(Nc, V, 80.0, v_hue, vec3(1.0, 0.78, 0.35)) + vec3(1.4, 0.9, 0.2)*rim*0.6*pulse;
        col += glitter(v_obj, 50.0, 0.10, vec3(1.0, 0.85, 0.5));
    } else if (m < 14.5) {                           // bright accent paint (fins, rings)
        vec3 ac = accent(v_hue*4.0);
        col = shade(N, V, ac, 0.20, 0.0) + ac*rim*2.0*pulse + glint(N, V, 150.0, v_hue, mix(ac, vec3(1.0), 0.5))*0.8 + ac*0.12;
    } else if (m < 15.5) {
        col = shade(N, V, vec3(0.02, 0.022, 0.03), 0.5, 0.0) + c0*rim*0.3;
    } else if (m < 16.5) {                           // saucer rim lights chasing round
        float on = pow(0.5 + 0.5*cos(6.2831853*(v_aux.x*3.0 - T*0.7)), 6.0);
        vec3 lc = fract(v_aux.x*9.0 + 0.01) < 0.34 ? vec3(1.0, 0.75, 0.1) : fract(v_aux.x*9.0 + 0.01) < 0.67 ? vec3(0.1, 0.9, 1.0) : vec3(1.0, 0.15, 0.6);
        col = lc*(0.8 + 10.0*on)*(1.0 + 0.5*kick) + glint(N, V, 100.0, v_hue, vec3(1.0))*0.3;
    } else {                                         // drone halo: chrome ring with chasing light dashes
        float ang = atan(v_obj.z, v_obj.x)/(2.0*PI);
        float dash = smoothstep(0.35, 0.5, abs(fract(ang*12.0 - T*0.6) - 0.5)*2.0);
        col = shade(N, V, vec3(0.85, 0.92, 1.0), 0.1, 1.0) + glowC*dash*(4.0 + 3.0*kick) + glint(N, V, 120.0, v_hue, vec3(0.9, 1.0, 1.0))*0.6;
    }
    float tcode = floor(v_t*0.5), tamt = v_t - tcode*2.0;
    if (tcode > 0.5) {                               // starfield quilt: each object washed in its quilt colour
        vec3 tc = tcode < 1.5 ? vec3(0.80, 0.28, 1.0) : tcode < 2.5 ? vec3(0.10, 0.95, 1.0) : tcode < 3.5 ? vec3(0.22, 0.42, 0.95) : vec3(1.0, 0.78, 0.10);
        float lum = dot(col, vec3(0.2627, 0.6780, 0.0593));
        tc = tc*tc;
        col = mix(col, tc*(0.12 + 1.1*lum) + tc*rim*(1.4 + 1.5*v_w), 0.92*tamt);
    }
    float depth = -v_pos.z;
    col *= mix(1.0, 0.35, smoothstep(camD + 0.8, camD + 3.0, depth));
    frag = vec4(max(col, 0.0), 1.0);     // linear scene light; the post pass grades for SDR or HDR10
}";

        public const string BgVS = @"#version 330 core
void main(){ vec2 p = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0); gl_Position = vec4(p, 0.0, 1.0); }";

        // deep space: a steel-blue gradient, glowing nebula clouds, three layers of drifting stars (a few HDR-bright
        // with soft spikes), a giant banded planet rising at the bottom with a blue atmosphere rim, a faint orbital
        // grid, and now and then a comet streaking across
        public const string BgFS = @"#version 330 core
#define PI 3.14159265
uniform vec2 res; uniform float T; uniform vec3 c0, c1, c2;
uniform vec2 off;
out vec4 frag;
float h21(vec2 p){ p = fract(p*vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x*p.y); }
float noise(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.0 - 2.0*f);
    return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }
float fbm(vec2 p){ float a = 0.5, s = 0.0; for (int i = 0; i < 5; i++){ s += a*noise(p); p = p*2.03 + 17.1; a *= 0.5; } return s; }
vec3 stars(vec2 q, float sc, float spd, float bright, float dens){
    vec2 g = (q + vec2(T*spd, 0.0))*sc; vec2 c = floor(g);
    float h = h21(c);
    if (h < 1.0 - dens) return vec3(0.0);
    vec2 j = vec2(h21(c + 4.1), h21(c + 7.7))*0.6 + 0.2;
    vec2 d = fract(g) - j;
    float r = length(d);
    float tw = 0.65 + 0.35*sin(T*(1.0 + 2.0*h) + h*90.0);
    vec3 sc3 = h > 1.0 - dens*0.15 ? vec3(0.6, 0.8, 1.0) : h > 1.0 - dens*0.3 ? vec3(1.0, 0.85, 0.6) : vec3(0.85, 0.9, 1.0);
    float core = exp(-r*r*900.0/ (1.0 + bright));
    float spike = (exp(-abs(d.x)*90.0)*exp(-abs(d.y)*9.0) + exp(-abs(d.y)*90.0)*exp(-abs(d.x)*9.0))*step(0.985, h)*0.5;
    return sc3*(core + spike)*bright*tw;
}
void main(){
    vec2 fc = gl_FragCoord.xy - off;
    vec2 q = (fc - 0.5*res)/res.y;
    float ar = res.x/res.y;
    // steel-blue space gradient
    vec3 col = mix(c2*1.3 + vec3(0.004, 0.010, 0.022), c2*0.45, smoothstep(-0.5, 0.6, q.y));
    // nebula: two warped cloud layers in the scene colours, with darker dust lanes
    vec2 w = vec2(fbm(q*1.6 + T*0.008), fbm(q*1.6 + 7.3 - T*0.006));
    float n1 = fbm(q*2.2 + w*1.4 + vec2(T*0.004, 0.0));
    float n2 = fbm(q*3.5 - w*1.1 + 11.0);
    vec3 neb = c0*0.16*smoothstep(0.45, 0.85, n1) + c1*0.10*smoothstep(0.55, 0.9, n2);
    neb *= 1.0 - 0.6*smoothstep(0.55, 0.75, fbm(q*6.0 + w*2.0 + 3.0));
    col += neb*(0.7 + 0.3*sin(T*0.05));
    // drifting starfield: far, middle, near
    col += stars(q, 90.0, 0.004, 0.35, 0.10);
    col += stars(q + 3.1, 45.0, 0.009, 0.9, 0.07);
    col += stars(q + 7.7, 22.0, 0.018, 3.0, 0.035);
    // a giant banded planet rising at the bottom right, its atmosphere glowing blue at the limb
    vec2 pc = vec2(0.55*ar, -1.22);
    float pr = 0.95;
    float d = length(q - pc);
    if (d < pr) {
        vec2 lq = (q - pc)/pr;
        float lat = lq.y + 0.15*lq.x;
        float bands = 0.5 + 0.5*sin(lat*28.0 + 2.0*fbm(lq*vec2(3.0, 12.0) + T*0.01));
        vec3 pcol = mix(vec3(0.015, 0.035, 0.09), mix(c0, vec3(0.5, 0.6, 0.75), 0.6)*0.22, bands);
        float lit = clamp(dot(normalize(vec3(lq, sqrt(max(0.0, 1.0 - dot(lq, lq))))), normalize(vec3(-0.5, 0.7, 0.4))), 0.0, 1.0);
        col = pcol*(0.15 + 0.85*lit);
        col += mix(c0, vec3(0.5, 0.9, 1.0), 0.4)*0.5*pow(d/pr, 12.0)*(0.3 + 0.7*lit);
    } else {
        col += mix(c0, vec3(0.4, 0.8, 1.0), 0.4)*0.35*exp(-(d - pr)*14.0);
    }
    // a faint orbital ring arc round that planet
    float ra = abs(length((q - pc)*vec2(1.0, 2.6)) - 1.75);
    col += mix(c0, c1, 0.3)*0.05*exp(-ra*80.0)*step(pr, d);
    // a comet now and then, streaking slowly across the upper sky
    float cp = mod(T, 23.0)/23.0;
    vec2 ch = vec2(mix(-0.9, 1.1, cp)*ar, 0.42 - 0.25*cp);
    vec2 dir = normalize(vec2(1.0, -0.25*ar*0.5));
    vec2 rel = q - ch;
    float along = dot(rel, dir), across = dot(rel, vec2(-dir.y, dir.x));
    float tail = step(along, 0.0)*exp(along*6.0)*exp(-across*across*9000.0/(1.0 + along*along*60.0))*smoothstep(0.0, 0.1, cp)*smoothstep(1.0, 0.85, cp);
    col += mix(vec3(0.6, 0.85, 1.0), c1, 0.3)*(1.2*tail + 4.0*exp(-dot(rel, rel)*8000.0)*smoothstep(0.0, 0.1, cp)*smoothstep(1.0, 0.85, cp));
    col *= 1.0 - 0.30*dot(q*0.8, q*0.8);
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
            Text = "Cosmic Voyage";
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
            Text = "Cosmic Voyage Screensaver";
            FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = SystemFonts.MessageBoxFont;
            AutoSize = true; AutoSizeMode = AutoSizeMode.GrowAndShrink;
            Padding = new Padding(14);

            TableLayoutPanel g = new TableLayoutPanel { ColumnCount = 2, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Dock = DockStyle.Fill };
            g.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            g.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

            Label title = new Label { Text = "Cosmic Voyage", Font = new Font(Font.FontFamily, Font.Size * 1.6f, FontStyle.Bold), AutoSize = true, Margin = new Padding(0, 0, 0, 12) };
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
            try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "cosmic_saver.log"), DateTime.Now + " " + msg + Environment.NewLine); } catch { }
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
                if (mode == "/s") MessageBox.Show("Cosmic Voyage could not start:\n\n" + e.Message, "Screensaver", MessageBoxButtons.OK, MessageBoxIcon.Error);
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
