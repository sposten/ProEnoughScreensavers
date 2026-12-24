// The Windows screensaver shell shared by all PC 2.0 savers: window, HDR10 swapchain, settings, /s /p /c.
// The HDR10 output comes from the original savers (NeonHorizon/saver/SynthSaver.cs).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;

namespace Saver2
{
    static class Wgl
    {
        const string LIB = "opengl32.dll";
        [DllImport(LIB)] public static extern IntPtr wglCreateContext(IntPtr hdc);
        [DllImport(LIB)] public static extern bool wglMakeCurrent(IntPtr hdc, IntPtr ctx);
        [DllImport(LIB)] public static extern bool wglDeleteContext(IntPtr ctx);
        delegate IntPtr D_CreateAttribs(IntPtr hdc, IntPtr share, int[] attribs);
        /// A core-profile 4.1+ context. (Compatibility contexts may refuse to draw without vertex arrays, and this engine has none.)
        public static IntPtr Create(IntPtr dc)
        {
            IntPtr old = wglCreateContext(dc); if (old == IntPtr.Zero || !wglMakeCurrent(dc, old)) throw new Exception("cannot create an OpenGL context");
            D_CreateAttribs make = Opt<D_CreateAttribs>("wglCreateContextAttribsARB");
            IntPtr c = make == null ? IntPtr.Zero : make(dc, IntPtr.Zero, new[] { 0x2091, 4, 0x2092, 1, 0x9126, 1, 0 });
            if (c == IntPtr.Zero) return old;            // GL.Load explains it if the driver is too old
            wglMakeCurrent(dc, c); wglDeleteContext(old); return c;
        }
        [DllImport(LIB)] static extern IntPtr wglGetProcAddress(string name);
        [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string name);
        [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr mod, string name);
        public delegate bool D_SwapInterval(int i);
        public delegate IntPtr D_DXOpenDevice(IntPtr dxDevice);
        public delegate IntPtr D_DXRegisterObject(IntPtr hDevice, IntPtr dxObject, uint name, uint type, uint access);
        public delegate bool D_DXLockObjects(IntPtr hDevice, int count, IntPtr[] objs);
        public static D_SwapInterval SwapInterval; public static D_DXOpenDevice DXOpenDevice; public static D_DXRegisterObject DXRegisterObject; public static D_DXLockObjects DXLockObjects, DXUnlockObjects;

        static IntPtr Find(string name)
        {
            IntPtr p = wglGetProcAddress(name); long v = p.ToInt64();
            return v >= -1 && v <= 3 ? GetProcAddress(GetModuleHandle(LIB), name) : p;
        }
        static T Opt<T>(string name) where T : class { IntPtr p = Find(name); return p == IntPtr.Zero ? null : (T)(object)Marshal.GetDelegateForFunctionPointer(p, typeof(T)); }
        public static void Load()
        {
            GL.Load(Find); SwapInterval = Opt<D_SwapInterval>("wglSwapIntervalEXT"); DXOpenDevice = Opt<D_DXOpenDevice>("wglDXOpenDeviceNV"); DXRegisterObject = Opt<D_DXRegisterObject>("wglDXRegisterObjectNV");
            DXLockObjects = Opt<D_DXLockObjects>("wglDXLockObjectsNV"); DXUnlockObjects = Opt<D_DXLockObjects>("wglDXUnlockObjectsNV");
        }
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
        [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern IntPtr SetParent(IntPtr child, IntPtr parent);
        [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int idx, int v);
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v);
        [DllImport("gdi32.dll")] public static extern int GetDeviceCaps(IntPtr dc, int i);
        [DllImport("gdi32.dll")] public static extern int ChoosePixelFormat(IntPtr dc, ref PFD p);
        [DllImport("gdi32.dll")] public static extern bool SetPixelFormat(IntPtr dc, int f, ref PFD p);
        [DllImport("gdi32.dll")] public static extern bool SwapBuffers(IntPtr dc);
    }

    class Settings
    {
        static readonly string KEY = @"Software\" + Info.Name + "Saver";
        public bool Hdr = true; public int PeakNits = 0;      // 0 = automatic
        public int Quality = 1;                               // 0 battery saver, 1 full
        public static Settings Load()
        {
            Settings s = new Settings();
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(KEY))
                    if (k != null)
                    {
                        s.Hdr = (int)k.GetValue("Hdr", 1) != 0; s.Quality = Math.Max(0, Math.Min(1, (int)k.GetValue("Quality", 1)));
                        int p = (int)k.GetValue("PeakNits", 0); s.PeakNits = p <= 0 ? 0 : Math.Max(400, Math.Min(10000, p));
                    }
            }
            catch { }
            return s;
        }
        public void Save()
        {
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(KEY)) { k.SetValue("Hdr", Hdr ? 1 : 0, RegistryValueKind.DWord); k.SetValue("PeakNits", PeakNits, RegistryValueKind.DWord); k.SetValue("Quality", Quality, RegistryValueKind.DWord); }
        }
    }

    // Windows only shows HDR from a DXGI flip-model swapchain, so OpenGL renders the PQ-encoded frame into a D3D11 texture
    // (WGL_NV_DX_interop2, or a pixel readback when the driver lacks it) that is copied to an R10G10B10A2 HDR10 swapchain.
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
        public string Info = ""; public float Peak = 1000; public uint Interval = 1;
        public bool UsesInterop { get { return interop; } }

        // Returns true when at least one display is in HDR mode (desc1.ColorSpace == HDR10)
        public bool Init(IntPtr hwnd, int w, int h, int peakSetting, Renderer r, bool force)
        {
            W = w; H = h;
            int lvl;
            Check(D3D11CreateDevice(IntPtr.Zero, 1, IntPtr.Zero, 0x20, IntPtr.Zero, 0, 7, out dev, out lvl, out ctx), "D3D11CreateDevice");
            IntPtr dxgiDev = QI(dev, "54ec77fa-1377-44e6-8c32-88fd5f44c84c"), adapter;
            Check(Fn<GetPtrFn>(dxgiDev, 7)(dxgiDev, out adapter), "GetAdapter");
            Rel(ref dxgiDev);
            bool anyHdr = false; float panel = 0;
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
                    if (cs == CS_HDR10) { anyHdr = true; panel = Math.Max(panel, maxL); }
                }
                Rel(ref o6); Rel(ref outp);
            }
            Marshal.FreeHGlobal(desc);
            if (!anyHdr && !force) { Rel(ref adapter); Info += "no display has Windows HDR on -> SDR\n"; return false; }

            // Automatic: master to what the display says it can reach, within reason
            float peak = peakSetting > 0 ? peakSetting : panel < 100 ? 1000 : Math.Max(600, Math.Min(2000, panel)); Peak = peak;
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
            if (Wgl.DXOpenDevice != null && Wgl.DXRegisterObject != null)
            {
                glDev = Wgl.DXOpenDevice(dev);
                if (glDev != IntPtr.Zero)
                {
                    GL.GenTextures(1, out glTex);
                    glObj = Wgl.DXRegisterObject(glDev, tex, glTex, GL.TEXTURE_2D, 2 /*WRITE_DISCARD*/);
                    interop = glObj != IntPtr.Zero;
                    if (!interop) { GL.DeleteTextures(1, ref glTex); glTex = 0; }
                }
            }
            if (!interop)
            {
                Tex x = r.g.Texture(w, h, GL.RGB10_A2); glTex = x.id;
                staging = Marshal.AllocHGlobal(w * h * 4);
            }
            if (interop) Wgl.DXLockObjects(glDev, 1, new IntPtr[] { glObj });
            GL.GenFramebuffers(1, out fbo); GL.BindFramebuffer(GL.FRAMEBUFFER, fbo); GL.FramebufferTexture2D(GL.FRAMEBUFFER, GL.COLOR0, GL.TEXTURE_2D, glTex, 0); Gfx.CheckFbo("HDR10 target");
            if (interop) Wgl.DXUnlockObjects(glDev, 1, new IntPtr[] { glObj });
            Info += "HDR10 swapchain " + w + "x" + h + " (BT.2020 PQ, peak " + peak + " nits), " + (interop ? "GL/D3D interop" : "readback copy") + "\n";
            return true;
        }

        public uint Begin()
        {
            if (interop) Wgl.DXLockObjects(glDev, 1, new IntPtr[] { glObj });
            return fbo;
        }

        public void End()
        {
            if (interop) Wgl.DXUnlockObjects(glDev, 1, new IntPtr[] { glObj });
            else
            {
                GL.BindFramebuffer(GL.READ_FB, fbo);
                GL.PixelStorei(GL.PACK_ALIGNMENT, 4);
                GL.ReadPixels(0, 0, W, H, GL.RGBA, GL.UINT_2_10_10_10_REV, staging);
                update(ctx, tex, 0, IntPtr.Zero, staging, (uint)(W * 4), 0);
            }
            copy(ctx, back, tex);
            present(sc, Interval, 0);
        }

        public void Dispose()
        {
            Rel(ref back); Rel(ref tex); Rel(ref sc); Rel(ref ctx); Rel(ref dev);
            if (staging != IntPtr.Zero) { Marshal.FreeHGlobal(staging); staging = IntPtr.Zero; }
        }
    }

    class SaverForm : Form
    {
        public bool Running = true, Fullscreen; public IntPtr PreviewParent = IntPtr.Zero; public string Report = "";
        IntPtr dc, ctx; Renderer r; Hdr10 hdr; Form glHost; Point? mouseStart; List<View> views = new List<View>(); Settings st;
        readonly Stopwatch watch = new Stopwatch(); double clock, last, accum, worst, total; int frames, count; float scale = 1; double target = 1.0 / 60;

        public SaverForm()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.Opaque | ControlStyles.UserPaint, true);
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; BackColor = Color.Black; StartPosition = FormStartPosition.Manual; KeyPreview = true; Text = Info.Title;
        }
        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }
        public void SetViews(List<View> v) { views = v; }

        // tryHdr: the visible window gets a DXGI HDR10 swapchain and OpenGL lives on a hidden helper window; if no display has
        // HDR on (or anything fails) OpenGL moves onto the visible window as plain SDR.
        public void Start(Settings s, bool tryHdr)
        {
            st = s; IntPtr wnd = Handle; if (tryHdr) { glHost = new Form { ShowInTaskbar = false }; wnd = glHost.Handle; }
            dc = Win.GetDC(wnd); Win.PFD p = new Win.PFD { nVersion = 1, dwFlags = 0x4 | 0x20 | 0x1, cColorBits = 32, cDepthBits = 24, cAlphaBits = 8 }; p.nSize = (ushort)Marshal.SizeOf(typeof(Win.PFD));
            int fmt = Win.ChoosePixelFormat(dc, ref p); if (fmt == 0 || !Win.SetPixelFormat(dc, fmt, ref p)) throw new Exception("no OpenGL pixel format");
            ctx = Wgl.Create(dc);
            Wgl.Load(); Stopwatch w = Stopwatch.StartNew(); r = new Renderer(); GL.Finish();
            Report += GL.Str(GL.VERSION) + " | " + GL.Str(GL.RENDERER) + (r.g.Weak ? " (integrated: smaller renders)" : "") + ", ready in " + w.ElapsedMilliseconds + " ms\n";
            if (tryHdr)
            {
                Hdr10 h = new Hdr10(); bool ok = false;
                try { ok = h.Init(Handle, ClientSize.Width, ClientSize.Height, st.PeakNits, r, false); } catch (Exception e) { h.Info += "HDR init error: " + e.Message + "\n"; }
                Report += h.Info;
                if (ok) { hdr = h; r.PeakNits = h.Peak; }
                else
                {
                    h.Dispose(); IntPtr vdc = Win.GetDC(Handle);
                    if (!Win.SetPixelFormat(vdc, fmt, ref p) || !Wgl.wglMakeCurrent(vdc, ctx)) throw new Exception("SDR fallback failed"); dc = vdc;
                }
            }
            // fast displays: show each frame for several refreshes, so a 144 or 240 Hz monitor doesn't keep the GPU flat out
            int hz = Win.GetDeviceCaps(dc, 116); if (hz < 30) hz = 60; int n = Math.Max(1, Math.Min(4, (int)Math.Round(hz / 60.0))); target = n / (double)hz;
            if (hdr != null) hdr.Interval = (uint)n; else if (Wgl.SwapInterval != null) Wgl.SwapInterval(n);
            Report += hz + " Hz display, one frame every " + n + " refresh" + (n > 1 ? "es" : "") + "\n"; watch.Start();
        }

        void Exit() { Running = false; }
        protected override void OnKeyDown(KeyEventArgs e) { if (Fullscreen) Exit(); base.OnKeyDown(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (Fullscreen) Exit(); base.OnMouseDown(e); }
        protected override void OnMouseWheel(MouseEventArgs e) { if (Fullscreen) Exit(); base.OnMouseWheel(e); }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (Fullscreen)
            {
                if (!mouseStart.HasValue) mouseStart = e.Location;
                else if (Math.Abs(e.X - mouseStart.Value.X) + Math.Abs(e.Y - mouseStart.Value.Y) > 10) Exit();
            }
            base.OnMouseMove(e);
        }
        protected override void OnFormClosing(FormClosingEventArgs e) { Running = false; base.OnFormClosing(e); }

        public void Frame()
        {
            int w = ClientSize.Width, h = ClientSize.Height;
            if (PreviewParent != IntPtr.Zero)
            {
                Win.RECT rc; Win.GetClientRect(PreviewParent, out rc); w = rc.R - rc.L; h = rc.B - rc.T;
                if (ClientSize.Width != w || ClientSize.Height != h) ClientSize = new Size(w, h);
            }
            if (w < 2 || h < 2) { System.Threading.Thread.Sleep(50); return; }
            List<View> v = views.Count > 0 ? views : new List<View> { new View(0, 0, w, h) };
            double now = watch.Elapsed.TotalSeconds, real = last == 0 ? target : now - last; last = now;
            double dt = Math.Min(Math.Max(real, 1.0 / 240), 1.0 / 24); clock += dt;        // simulations stay stable through hiccups
            r.Step(clock, dt); float s = scale * (st.Quality == 0 ? 0.6f : 1);
            if (hdr != null) { uint fb = hdr.Begin(); r.Draw(fb, w, h, v, true, clock, dt, s, true); hdr.End(); }
            else { r.Draw(0, w, h, v, false, clock, dt, s, false); Win.SwapBuffers(dc); }
            // adaptive resolution: averaging clearly under the target rate steps the render scale down (never back up)
            if (clock > 2 && real < 0.5)
            {
                total += real; count++; worst = Math.Max(worst, real); accum += real; frames++;
                if (accum > 1.5) { if (accum / frames > target * 1.2 && scale > 0.45f) scale = Math.Max(0.45f, scale * 0.85f); accum = 0; frames = 0; }
            }
        }
        public string Summary() { return count == 0 ? "stopped before timing began" : (count / total).ToString("0.0") + " fps average over " + total.ToString("0") + " s, slowest frame " + (worst * 1000).ToString("0") + " ms, rendering at " + r.RenderW + "x" + r.RenderH + " (" + (scale * 100).ToString("0") + "%)"; }
    }

    class ConfigForm : Form
    {
        static readonly int[] Peaks = { 0, 600, 1000, 1600, 2000, 4000 };
        public ConfigForm(Settings s)
        {
            Text = Info.Title + " Screensaver"; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false; StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi; Font = SystemFonts.MessageBoxFont; AutoSize = true; AutoSizeMode = AutoSizeMode.GrowAndShrink; Padding = new Padding(14);
            TableLayoutPanel g = new TableLayoutPanel { ColumnCount = 2, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Dock = DockStyle.Fill };
            g.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize)); g.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            Label title = new Label { Text = Info.Title, Font = new Font(Font.FontFamily, Font.Size * 1.6f, FontStyle.Bold), AutoSize = true, Margin = new Padding(0, 0, 0, 12) }; g.Controls.Add(title, 0, 0); g.SetColumnSpan(title, 2);
            ComboBox quality = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 190, Anchor = AnchorStyles.Left }; quality.Items.AddRange(new object[] { "Battery saver", "Full" }); quality.SelectedIndex = s.Quality; Row(g, 1, "Quality:", quality);
            CheckBox hdr = new CheckBox { Text = "HDR10 output (when Windows HDR is on)", Checked = s.Hdr, AutoSize = true, Margin = new Padding(3, 10, 3, 6) }; g.Controls.Add(hdr, 0, 2); g.SetColumnSpan(hdr, 2);
            ComboBox peak = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 190, Anchor = AnchorStyles.Left }; foreach (int p in Peaks) peak.Items.Add(p == 0 ? "Automatic (match display)" : p + " nits");
            int at = Array.IndexOf(Peaks, s.PeakNits); peak.SelectedIndex = at < 0 ? 0 : at; Row(g, 3, "HDR peak brightness:", peak); peak.Enabled = hdr.Checked; hdr.CheckedChanged += delegate { peak.Enabled = hdr.Checked; };
            FlowLayoutPanel b = new FlowLayoutPanel { FlowDirection = FlowDirection.RightToLeft, AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 14, 0, 0) };
            Button cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, AutoSize = true, MinimumSize = new Size(80, 0) }, ok = new Button { Text = "OK", DialogResult = DialogResult.OK, AutoSize = true, MinimumSize = new Size(80, 0) };
            b.Controls.Add(cancel); b.Controls.Add(ok); g.Controls.Add(b, 0, 4); g.SetColumnSpan(b, 2); Controls.Add(g); AcceptButton = ok; CancelButton = cancel;
            ok.Click += delegate { s.Quality = quality.SelectedIndex; s.Hdr = hdr.Checked; s.PeakNits = Peaks[peak.SelectedIndex]; s.Save(); };
        }
        static void Row(TableLayoutPanel g, int row, string label, Control c)
        {
            g.Controls.Add(new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(3, 6, 12, 6) }, 0, row); c.Margin = new Padding(3, 4, 3, 4); g.Controls.Add(c, 1, row);
        }
    }

    static class Program
    {
        static void Log(string m) { try { File.AppendAllText(Path.Combine(Path.GetTempPath(), Info.Name + ".log"), DateTime.Now + " " + m.TrimEnd() + Environment.NewLine); } catch { } }

        [STAThread]
        static int Main(string[] args)
        {
            try { if (!Win.SetProcessDpiAwarenessContext(new IntPtr(-4))) Win.SetProcessDPIAware(); } catch { try { Win.SetProcessDPIAware(); } catch { } }
            Application.EnableVisualStyles();
            string mode = "/c", arg = null;
            if (args.Length > 0)
            {
                string a = args[0].Trim(); int c = a.IndexOf(':'); mode = (c > 0 ? a.Substring(0, c) : a).ToLowerInvariant().Replace('-', '/');
                arg = c > 0 ? a.Substring(c + 1) : args.Length > 1 ? args[1] : null;
            }
            Settings st = Settings.Load();
            try
            {
                if (mode == "/s") return Full(st);
                if (mode == "/p") return Preview(st, new IntPtr(long.Parse(arg)));
                using (ConfigForm f = new ConfigForm(st)) f.ShowDialog();
                return 0;
            }
            catch (Exception e)
            {
                Log(e.ToString()); Cursor.Show();
                if (mode == "/s") MessageBox.Show(Info.Title + " could not start:\n\n" + e.Message, "Screensaver", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
        static void Loop(SaverForm f)
        {
            while (f.Running && !f.IsDisposed)
            {
                Application.DoEvents(); if (!f.Running || f.IsDisposed) break;
                if (f.PreviewParent != IntPtr.Zero && !Win.IsWindow(f.PreviewParent)) break;
                f.Frame();
            }
        }
        static int Full(Settings st)
        {
            Rectangle vs = SystemInformation.VirtualScreen; SaverForm f = new SaverForm { Fullscreen = true, TopMost = true, Bounds = vs }; List<View> v = new List<View>();
            foreach (Screen s in Screen.AllScreens) v.Add(new View(s.Bounds.X - vs.X, s.Bounds.Y - vs.Y, s.Bounds.Width, s.Bounds.Height));
            f.SetViews(v); f.Show(); f.Bounds = vs; f.Activate(); Cursor.Hide(); f.Start(st, st.Hdr); Log(f.Report); Loop(f); Log(f.Summary()); f.Close(); return 0;
        }
        static int Preview(Settings st, IntPtr parent)
        {
            SaverForm f = new SaverForm { PreviewParent = parent }; IntPtr h = f.Handle; Win.SetParent(h, parent); Win.SetWindowLong(h, -16, 0x40000000 | 0x10000000);   // WS_CHILD | WS_VISIBLE
            Win.RECT rc; Win.GetClientRect(parent, out rc); f.Location = new Point(0, 0); f.ClientSize = new Size(rc.R - rc.L, rc.B - rc.T); f.Show(); f.Start(st, false); Loop(f); return 0;
        }
    }
}
