// OpenGL 4.1 bindings. Every entry point goes through GL.Load(loader), so the same engine runs on Windows (opengl32 / wgl)
// and, for checking pictures, on a Mac (OpenGL.framework).
using System;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;

namespace Saver2
{
    static class GL
    {
        public delegate void D_v(); public delegate void D_u(uint a); public delegate void D_uu(uint a, uint b); public delegate void D_uuu(uint a, uint b, uint c);
        public delegate void D_ui(uint a, int b); public delegate void D_uui(uint a, uint b, int c);
        public delegate void D_iiii(int a, int b, int c, int d); public delegate void D_ffff(float a, float b, float c, float d); public delegate void D_d(double a); public delegate void D_i(int a);
        public delegate void D_gen(int n, out uint id); public delegate void D_del(int n, ref uint id); public delegate void D_b(byte a);
        public delegate IntPtr D_str(uint n); public delegate void D_geti(uint n, out int v); public delegate uint D_retu(uint a); public delegate uint D_ret(); public delegate void D_getid(uint s, uint p, out int v);
        public delegate void D_tex2(uint tg, int lv, int ifmt, int w, int h, int bd, uint fmt, uint ty, IntPtr d);
        public delegate void D_tex3(uint tg, int lv, int ifmt, int w, int h, int dp, int bd, uint fmt, uint ty, IntPtr d);
        public delegate void D_read(int x, int y, int w, int h, uint fmt, uint ty, IntPtr d);
        public delegate void D_src(uint s, int n, [MarshalAs(UnmanagedType.LPArray, ArraySubType = UnmanagedType.LPStr)] string[] src, int[] len);
        public delegate void D_log(uint s, int max, out int len, StringBuilder b);
        public delegate int D_loc(uint p, string n); public delegate uint D_blk(uint p, string n);
        public delegate void D_1i(int l, int a); public delegate void D_2f(int l, float a, float b); public delegate void D_3i(int l, int a, int b, int c);
        public delegate void D_data(uint tg, IntPtr size, float[] d, uint use);
        public delegate void D_rbms(uint tg, int s, uint fmt, int w, int h); public delegate void D_fbrb(uint tg, uint at, uint rt, uint rb);
        public delegate void D_fbt2(uint tg, uint at, uint tt, uint t, int lv); public delegate void D_fbtl(uint tg, uint at, uint t, int lv, int layer);
        public delegate void D_blit(int a, int b, int c, int d, int e, int f, int g, int h, uint mask, uint filter);
        public delegate void D_draw(uint mode, int first, int n); public delegate void D_drawi(uint mode, int first, int n, int inst);

        public delegate void D_vap(uint i, int n, uint type, byte norm, int stride, IntPtr off); public delegate void D_uuuu(uint a, uint b, uint c, uint d); public delegate void D_ff(float a, float b);

        // field name = GL name without "gl"
#pragma warning disable 0649
        public static D_v Finish, Flush; public static D_u Enable, Disable, DepthFunc, Clear, CompileShader, LinkProgram, UseProgram, BindVertexArray, ActiveTexture, DeleteProgram, DeleteShader;
        public static D_uu BindTexture, AttachShader, BindFramebuffer, BindBuffer, BindRenderbuffer, BlendFunc; public static D_uuu BindBufferBase, UniformBlockBinding;
        public static D_ui PixelStorei; public static D_uui TexParameteri; public static D_iiii Viewport, Scissor; public static D_ffff ClearColor; public static D_d ClearDepth; public static D_b DepthMask;
        public static D_gen GenTextures, GenBuffers, GenVertexArrays, GenFramebuffers, GenRenderbuffers; public static D_del DeleteTextures, DeleteFramebuffers, DeleteRenderbuffers;
        public static D_str GetString; public static D_geti GetIntegerv; public static D_retu CreateShader, CheckFramebufferStatus; public static D_ret CreateProgram, GetError; public static D_getid GetShaderiv, GetProgramiv;
        public static D_tex2 TexImage2D; public static D_tex3 TexImage3D; public static D_read ReadPixels; public static D_src ShaderSource; public static D_log GetShaderInfoLog, GetProgramInfoLog;
        public static D_loc GetUniformLocation; public static D_blk GetUniformBlockIndex; public static D_1i Uniform1i; public static D_2f Uniform2f; public static D_3i Uniform3i;
        public static D_data BufferData; public static D_rbms RenderbufferStorageMultisample; public static D_fbrb FramebufferRenderbuffer; public static D_fbt2 FramebufferTexture2D; public static D_fbtl FramebufferTextureLayer;
        public static D_blit BlitFramebuffer; public static D_draw DrawArrays; public static D_drawi DrawArraysInstanced;
        public static D_u EnableVertexAttribArray, DrawBuffer, ReadBuffer; public static D_uu VertexAttribDivisor; public static D_vap VertexAttribPointer; public static D_uuuu BlendFuncSeparate; public static D_ff PolygonOffset; public static D_del DeleteBuffers;
        public static D_uu ClipControl;                                   // optional (GL 4.5): keeps full reversed-depth precision
#pragma warning restore 0649

        public const uint TEXTURE_2D = 0x0DE1, TEXTURE_3D = 0x806F, RGBA = 0x1908, UBYTE = 0x1401, FLOAT = 0x1406, HALF = 0x140B, BGRA = 0x80E1,
            RGBA16F = 0x881A, RGBA32F = 0x8814, RG16F = 0x822F, RGBA8 = 0x8058, RGB10_A2 = 0x8059, UINT_2_10_10_10_REV = 0x8368, DEPTH32F = 0x8CAC,
            MIN_FILTER = 0x2801, MAG_FILTER = 0x2800, LINEAR = 0x2601, NEAREST = 0x2600, WRAP_S = 0x2802, WRAP_T = 0x2803, WRAP_R = 0x8072, REPEAT = 0x2901, CLAMP = 0x812F,
            FRAMEBUFFER = 0x8D40, READ_FB = 0x8CA8, DRAW_FB = 0x8CA9, RENDERBUFFER = 0x8D41, COLOR0 = 0x8CE0, DEPTH_AT = 0x8D00, FB_COMPLETE = 0x8CD5,
            UNIFORM_BUFFER = 0x8A11, STREAM_DRAW = 0x88E0, VERTEX_SHADER = 0x8B31, FRAGMENT_SHADER = 0x8B30, COMPILE_STATUS = 0x8B81, LINK_STATUS = 0x8B82,
            TEXTURE0 = 0x84C0, DEPTH_TEST = 0x0B71, BLEND = 0x0BE2, SCISSOR_TEST = 0x0C11, CULL_FACE = 0x0B44, FB_SRGB = 0x8DB9, ONE = 1, GREATER = 0x0204, ALWAYS = 0x0207,
            TEXTURE_2D_ARRAY = 0x8C1A, DEPTH_COMPONENT = 0x1902, COMPARE_MODE = 0x884C, COMPARE_FUNC = 0x884D, COMPARE_REF = 0x884E, LEQUAL = 0x0203, LESS = 0x0201, DEPTH_CLAMP = 0x864F, POLYGON_OFFSET_FILL = 0x8037, ARRAY_BUFFER = 0x8892, STATIC_DRAW = 0x88E4, R16F = 0x822D, RED = 0x1903, ZERO = 0,
            COLOR_BIT = 0x4000, DEPTH_BIT = 0x100, TRIANGLES = 4, VERSION = 0x1F02, RENDERER = 0x1F01, PACK_ALIGNMENT = 0x0D05, MAJOR = 0x821B, MINOR = 0x821C;

        public static void Load(Func<string, IntPtr> find)
        {
            GetString = (D_str)Marshal.GetDelegateForFunctionPointer(find("glGetString"), typeof(D_str));
            string v = Str(VERSION); int major, minor; string[] q = v.Split('.', ' ');
            if (q.Length < 2 || !int.TryParse(q[0], out major) || !int.TryParse(q[1], out minor)) { major = 0; minor = 0; }
            if (major * 10 + minor < 41)
                throw new Exception("this screensaver needs a graphics driver with OpenGL 4.1 or newer, and this PC reports " + v + " (" + Str(RENDERER) + "). Installing the latest driver from NVIDIA, AMD or Intel usually fixes it.");
            foreach (FieldInfo f in typeof(GL).GetFields(BindingFlags.Public | BindingFlags.Static))
            {
                if (f.IsLiteral || !typeof(Delegate).IsAssignableFrom(f.FieldType)) continue;
                IntPtr p = find("gl" + f.Name);
                if (p != IntPtr.Zero) f.SetValue(null, Marshal.GetDelegateForFunctionPointer(p, f.FieldType));
                else if (f.Name != "ClipControl") throw new Exception("OpenGL function missing: gl" + f.Name);
            }
        }
        public static string Str(uint n) { IntPtr p = GetString(n); return p == IntPtr.Zero ? "?" : Marshal.PtrToStringAnsi(p); }
    }
}
