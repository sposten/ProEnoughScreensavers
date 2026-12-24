// Firefly Summer Night setup: one-click installer / uninstaller for the Firefly Summer Night screensaver.
//
// Why an installer: Windows only lists screensavers that live in C:\Windows\System32, and a .scr run
// straight from Downloads keeps the "downloaded from the internet" mark and breaks if the file is moved.
// This setup copies the screensaver into System32 (one admin prompt), makes it the current screensaver
// for the signed-in user, and registers an uninstaller under Settings > Apps.
//
// Modes:  (none) show the setup window      /uninstall  show the window in uninstall mode
//         /elevated-install <tmp.scr> <setup.exe>      /elevated-uninstall   (internal, run as admin)
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Firefly Summer Night Screensaver Setup")]
[assembly: AssemblyProduct("Firefly Summer Night Screensaver")]
[assembly: AssemblyCompany("navesink.net")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace FireflySetup
{
    static class Paths
    {
        public const string ScrName = "FireflySummerNight.scr";
        public const string Version = "1.0.0";
        public static string SystemScr { get { return Path.Combine(Environment.SystemDirectory, ScrName); } }
        public static string AppDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "FireflySummerNightSaver"); } }
        public static string AppSetup { get { return Path.Combine(AppDir, "FireflySummerNightSetup.exe"); } }
        public const string UninstallKey = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\FireflySummerNightSaver";
        public const string DesktopKey = @"Control Panel\Desktop";
        public const string SettingsKey = @"Software\FireflySummerNightSaver";
    }

    static class Log
    {
        // the parent passes its own path to the elevated step so both halves write to the same file
        public static string FilePath = Path.Combine(Path.GetTempPath(), "firefly_setup.log");
        public static void Write(string msg)
        {
            try { File.AppendAllText(FilePath, DateTime.Now.ToString("HH:mm:ss") + (Program.Elevated ? " [admin] " : " ") + msg + Environment.NewLine); } catch { }
        }
    }

    static class Native
    {
        [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint action, uint param, IntPtr pv, uint winIni);
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern bool MoveFileEx(string from, string to, int flags);
        public const uint SPI_SETSCREENSAVEACTIVE = 0x0011, SPI_SETSCREENSAVETIMEOUT = 0x000F, SPIF_UPDATE = 0x3;
    }

    // ---------------------------------------------------------------- privileged steps (run elevated)
    static class Admin
    {
        // Replace a file that may be locked (a running screensaver or settings preview) or read-only:
        // try a straight copy, else move the old one aside (allowed even while it runs) and delete it at reboot.
        static void Replace(string src, string dst)
        {
            if (File.Exists(dst)) File.SetAttributes(dst, FileAttributes.Normal);
            try { File.Copy(src, dst, true); return; }
            catch (Exception e) { Log.Write("copy over " + dst + " failed (" + e.GetType().Name + ": " + e.Message + "), moving old copy aside"); }
            string old = dst + ".old-" + DateTime.Now.Ticks;
            File.Move(dst, old);
            Native.MoveFileEx(old, null, 4 /*DELAY_UNTIL_REBOOT*/);
            File.Copy(src, dst, true);
        }

        public static void Install(string tmpScr, string setupExe)
        {
            string dst = Paths.SystemScr;
            Log.Write("copying " + tmpScr + " -> " + dst);
            Replace(tmpScr, dst);
            Log.Write("copying setup -> " + Paths.AppSetup);
            Directory.CreateDirectory(Paths.AppDir);
            if (!string.Equals(Path.GetFullPath(setupExe), Path.GetFullPath(Paths.AppSetup), StringComparison.OrdinalIgnoreCase))
                Replace(setupExe, Paths.AppSetup);
            Log.Write("writing uninstall entry");
            using (RegistryKey k = Registry.LocalMachine.CreateSubKey(Paths.UninstallKey))
            {
                k.SetValue("DisplayName", "Firefly Summer Night Screensaver");
                k.SetValue("DisplayVersion", Paths.Version);
                k.SetValue("Publisher", "Sam Posten (navesink.net)");
                k.SetValue("URLInfoAbout", "https://www.navesink.net/fireflysummernight/");
                k.SetValue("DisplayIcon", Paths.AppSetup);
                k.SetValue("InstallLocation", Paths.AppDir);
                k.SetValue("UninstallString", "\"" + Paths.AppSetup + "\" /uninstall");
                k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                k.SetValue("EstimatedSize", (int)(new FileInfo(dst).Length / 1024 + 600), RegistryValueKind.DWord);
                k.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"));
            }
            Log.Write("admin step done");
        }

        public static void Uninstall()
        {
            string dst = Paths.SystemScr;
            if (File.Exists(dst))
            {
                try { File.Delete(dst); }
                catch (Exception)
                {
                    string old = dst + ".old-" + DateTime.Now.Ticks;
                    File.Move(dst, old);
                    Native.MoveFileEx(old, null, 4);
                }
            }
            Registry.LocalMachine.DeleteSubKeyTree(Paths.UninstallKey, false);
            // the setup copy in Program Files may be the program running right now: remove it after we exit
            if (Directory.Exists(Paths.AppDir))
            {
                ProcessStartInfo psi = new ProcessStartInfo("cmd.exe",
                    "/c ping -n 3 127.0.0.1 >nul & rmdir /s /q \"" + Paths.AppDir + "\"");
                psi.CreateNoWindow = true; psi.UseShellExecute = false;
                Process.Start(psi);
            }
        }
    }

    // ---------------------------------------------------------------- per-user steps (run as the user)
    static class User
    {
        public static void MakeCurrent(string scrPath, int minutes)
        {
            Native.SystemParametersInfo(Native.SPI_SETSCREENSAVETIMEOUT, (uint)(minutes * 60), IntPtr.Zero, Native.SPIF_UPDATE);
            Native.SystemParametersInfo(Native.SPI_SETSCREENSAVEACTIVE, 1, IntPtr.Zero, Native.SPIF_UPDATE);
            // the path goes in last and is read back, so nothing above can leave an older path behind
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(Paths.DesktopKey))
            {
                k.SetValue("SCRNSAVE.EXE", scrPath);
                Log.Write("screensaver path now: " + k.GetValue("SCRNSAVE.EXE") + ", wait " + minutes + " min");
            }
        }

        public static bool IsCurrent()
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(Paths.DesktopKey))
            {
                string v = k == null ? null : k.GetValue("SCRNSAVE.EXE") as string;
                return v != null && v.IndexOf("FIREFLYSUMMERNIGHT", StringComparison.OrdinalIgnoreCase) >= 0;
            }
        }

        public static void Remove()
        {
            if (IsCurrent())
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(Paths.DesktopKey))
                    k.DeleteValue("SCRNSAVE.EXE", false);
                Native.SystemParametersInfo(Native.SPI_SETSCREENSAVEACTIVE, 0, IntPtr.Zero, Native.SPIF_UPDATE);
            }
            Registry.CurrentUser.DeleteSubKeyTree(Paths.SettingsKey, false);
        }
    }

    // ---------------------------------------------------------------- window
    class SetupForm : Form
    {
        readonly bool uninstallMode;
        Label status;
        CheckBox makeCurrent;
        NumericUpDown wait;
        Button primary, preview, settings, close;

        public SetupForm(bool uninstall)
        {
            uninstallMode = uninstall;
            Text = uninstall ? "Uninstall Firefly Summer Night" : "Firefly Summer Night Screensaver Setup";
            FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = SystemFonts.MessageBoxFont;
            AutoSize = true; AutoSizeMode = AutoSizeMode.GrowAndShrink;
            Padding = new Padding(16);
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }

            TableLayoutPanel g = new TableLayoutPanel { ColumnCount = 1, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Dock = DockStyle.Fill };
            Label title = new Label { Text = "Firefly Summer Night", Font = new Font(Font.FontFamily, Font.Size * 1.8f, FontStyle.Bold), AutoSize = true };
            Label sub = new Label
            {
                AutoSize = true, MaximumSize = new Size(440, 0), Margin = new Padding(3, 6, 3, 12),
                Text = uninstall
                    ? "This removes the Firefly Summer Night screensaver from this PC."
                    : "Fireflies blinking their yellow-green lanterns, mason jars of captured light, a frog on a lily pad, cattails, water lilies, dandelions, luna moths, crickets, glowing toadstools and watermelon slices drift over a moonlit meadow, dance above a pond in waves of synchronized light and gather into a crescent moon, with 2000-nit HDR10 firefly flashes on HDR screens.\n\nSetup copies the screensaver into Windows and makes it your screensaver. Windows will ask once for permission."
            };
            g.Controls.Add(title); g.Controls.Add(sub);

            if (!uninstall)
            {
                makeCurrent = new CheckBox { Text = "Make it my screensaver", Checked = true, AutoSize = true };
                FlowLayoutPanel w = new FlowLayoutPanel { AutoSize = true, Margin = new Padding(20, 2, 3, 6) };
                Label wl = new Label { Text = "Start after", AutoSize = true, Margin = new Padding(0, 6, 4, 0) };
                wait = new NumericUpDown { Minimum = 1, Maximum = 120, Value = 5, Width = 60 };
                Label wm = new Label { Text = "minutes of idle time", AutoSize = true, Margin = new Padding(4, 6, 0, 0) };
                w.Controls.Add(wl); w.Controls.Add(wait); w.Controls.Add(wm);
                makeCurrent.CheckedChanged += delegate { w.Enabled = makeCurrent.Checked; };
                g.Controls.Add(makeCurrent); g.Controls.Add(w);
            }

            status = new Label { AutoSize = true, MaximumSize = new Size(440, 0), Margin = new Padding(3, 8, 3, 8), ForeColor = Color.FromArgb(0, 110, 50) };
            g.Controls.Add(status);

            FlowLayoutPanel buttons = new FlowLayoutPanel { FlowDirection = FlowDirection.RightToLeft, AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 8, 0, 0) };
            close = new Button { Text = "Close", AutoSize = true, MinimumSize = new Size(84, 0), DialogResult = DialogResult.Cancel };
            primary = new Button { Text = uninstall ? "Uninstall" : (File.Exists(Paths.SystemScr) ? "Reinstall" : "Install"), AutoSize = true, MinimumSize = new Size(100, 0) };
            buttons.Controls.Add(close); buttons.Controls.Add(primary);
            if (!uninstall)
            {
                settings = new Button { Text = "Screen saver settings", AutoSize = true, Visible = false };
                preview = new Button { Text = "Preview", AutoSize = true, Visible = false };
                buttons.Controls.Add(settings); buttons.Controls.Add(preview);
                preview.Click += delegate { Launch(Paths.SystemScr, "/s"); };
                settings.Click += delegate { Launch("control.exe", "desk.cpl,,@screensaver"); };
            }
            g.Controls.Add(buttons);
            Controls.Add(g);
            AcceptButton = primary; CancelButton = close;
            primary.Click += delegate { if (uninstallMode) DoUninstall(); else DoInstall(); };
        }

        static void Launch(string file, string args)
        {
            try { ProcessStartInfo p = new ProcessStartInfo(file, args); p.UseShellExecute = false; Process.Start(p); } catch { }
        }

        // True when this exe sits in a OneDrive-synced folder, where Windows refuses to start an elevated
        // program ("Access is denied").
        static bool InOneDrive(string path)
        {
            string full = Path.GetFullPath(path);
            foreach (string v in new[] { "OneDrive", "OneDriveConsumer", "OneDriveCommercial" })
            {
                string root = Environment.GetEnvironmentVariable(v);
                if (!string.IsNullOrEmpty(root) && full.StartsWith(Path.GetFullPath(root).TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase))
                    return true;
            }
            return false;
        }

        // Runs this exe elevated, straight from where it is. Only when it sits in a OneDrive folder does it
        // run a temporary copy in %TEMP% instead (see InOneDrive). Returns false if the user said No to UAC.
        bool RunElevated(string mode, string extraArgs)
        {
            string self = Application.ExecutablePath;
            string staged = null;
            if (InOneDrive(self))
            {
                staged = Path.Combine(Path.GetTempPath(), "FireflySummerNightSetup-" + Guid.NewGuid().ToString("N") + ".exe");
                File.Copy(self, staged, true);
                Log.Write("in OneDrive, running a copy from " + staged);
            }
            string exe = staged ?? self;
            string args = mode + " \"" + Log.FilePath + "\" \"" + exe + "\"" + extraArgs;
            ProcessStartInfo psi = new ProcessStartInfo(exe, args);
            psi.Verb = "runas"; psi.UseShellExecute = true;
            psi.WorkingDirectory = Path.GetTempPath();      // never the folder an uninstall will remove
            try
            {
                Log.Write("asking for admin: " + mode);
                using (Process p = Process.Start(psi))
                {
                    p.WaitForExit();
                    Log.Write("admin step exit code " + p.ExitCode);
                    if (p.ExitCode != 0) throw new Exception("the admin step failed (code " + p.ExitCode + "). Details are in " + Log.FilePath);
                }
                return true;
            }
            catch (Win32Exception e)
            {
                Log.Write("elevation error " + e.NativeErrorCode + ": " + e.Message);
                if (e.NativeErrorCode == 1223) return false;
                throw;
            }
            finally
            {
                if (staged != null) try { File.Delete(staged); } catch { }
            }
        }

        void Busy(bool on) { UseWaitCursor = on; primary.Enabled = !on; Application.DoEvents(); }

        void DoInstall()
        {
            Busy(true);
            string tmp = Path.Combine(Path.GetTempPath(), "FireflySummerNight-" + Guid.NewGuid().ToString("N") + ".scr");
            try
            {
                Log.Write("install from " + Application.ExecutablePath);
                using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(Paths.ScrName))
                using (FileStream f = File.Create(tmp)) s.CopyTo(f);
                if (!RunElevated("/elevated-install", " \"" + tmp + "\""))
                {
                    status.ForeColor = Color.DarkRed;
                    status.Text = "Setup needs your permission to copy the screensaver into Windows. Click Install again and choose Yes.";
                    return;
                }
                if (makeCurrent.Checked) User.MakeCurrent(Paths.SystemScr, (int)wait.Value);
                Log.Write("install complete");
                status.ForeColor = Color.FromArgb(0, 110, 50);
                status.Text = makeCurrent.Checked
                    ? "Installed. Firefly Summer Night is your screensaver and starts after " + wait.Value + " idle minute" + (wait.Value == 1 ? "" : "s") + ". Click Preview to see it now."
                    : "Installed. Pick \"FireflySummerNight\" in Screen saver settings whenever you like.";
                primary.Text = "Reinstall";
                preview.Visible = true; settings.Visible = true;
            }
            catch (Exception e)
            {
                Log.Write("install failed: " + e);
                status.ForeColor = Color.DarkRed;
                status.Text = "Install failed: " + e.Message + "\nDetails: " + Log.FilePath;
            }
            finally
            {
                try { File.Delete(tmp); } catch { }
                Busy(false);
            }
        }

        void DoUninstall()
        {
            Busy(true);
            try
            {
                Log.Write("uninstall from " + Application.ExecutablePath);
                if (!RunElevated("/elevated-uninstall", ""))
                {
                    status.ForeColor = Color.DarkRed;
                    status.Text = "Uninstall needs your permission to remove the screensaver from Windows. Click Uninstall again and choose Yes.";
                    return;
                }
                User.Remove();
                status.ForeColor = Color.FromArgb(0, 110, 50);
                status.Text = "Firefly Summer Night has been removed.";
                primary.Enabled = false;
                primary.Visible = false;
            }
            catch (Exception e)
            {
                Log.Write("uninstall failed: " + e);
                status.ForeColor = Color.DarkRed;
                status.Text = "Uninstall failed: " + e.Message + "\nDetails: " + Log.FilePath;
            }
            finally { UseWaitCursor = false; }
        }
    }

    static class Program
    {
        public static bool Elevated;

        // elevated modes: /elevated-install <log> <setup.exe> <tmp.scr>   /elevated-uninstall <log> <setup.exe>
        [STAThread]
        static int Main(string[] args)
        {
            string mode = args.Length > 0 ? args[0].ToLowerInvariant() : "";
            if (mode.StartsWith("/elevated-"))
            {
                Elevated = true;
                if (args.Length > 1) Log.FilePath = args[1];
                try
                {
                    Log.Write("started " + mode);
                    if (mode == "/elevated-install") { Admin.Install(args[3], args[2]); return 0; }
                    if (mode == "/elevated-uninstall") { Admin.Uninstall(); return 0; }
                    return 3;
                }
                catch (Exception e)
                {
                    Log.Write("FAILED: " + e);
                    return 2;
                }
            }
            try { Native.SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.Run(new SetupForm(mode == "/uninstall"));
            return 0;
        }
    }
}
