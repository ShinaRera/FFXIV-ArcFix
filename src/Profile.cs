using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using Microsoft.Win32;

namespace ArcFix {
    internal sealed class Profile {
        internal readonly string[] Apps;
        internal readonly bool On, DefaultSettings;

        internal Profile(string[] names, bool on, bool defaults) {
            Apps = names;
            On = on;
            DefaultSettings = defaults;
        }

        internal bool Empty => Apps.Length == 0 && !On;

        internal bool Only(string path) =>
            Apps.Length == 1 && String.Equals(Apps[0], path, StringComparison.OrdinalIgnoreCase);
    }

    internal interface ISettings {
        Profile Read();
        void VerifyEmpty();
        void Add(string path);
        void Remove(string path);
        void Switch(bool on);
    }

    // Make all changes through Windows D3DConfig. Read the Unicode registry values
    // to verify scope because redirected console output can truncate CJK paths.
    internal sealed class SystemSettings : ISettings {
        private static readonly string Tool = Path.Combine(Environment.SystemDirectory, "d3dconfig.exe");
        private const string Key = @"Software\Microsoft\Direct3D\ControlPanel";

        public Profile Read() {
            using (var k = Registry.CurrentUser.OpenSubKey(Key)) {
                if (k == null) return new Profile(Array.Empty<string>(), false, true);
                var apps = k.GetValueNames()
                    .Where(n => n.StartsWith("Application", StringComparison.OrdinalIgnoreCase)
                             && n.EndsWith("_Name", StringComparison.OrdinalIgnoreCase))
                    .Select(n => (string)k.GetValue(n, "")).ToArray();
                string raw = k.GetValue("D3DBehaviors", "") as string;
                if (raw == null) throw new InvalidOperationException("无法识别 Direct3D 配置 / Unknown profile format.");
                string[] flags = raw.Split(';');
                bool on = flags.Contains("UseD3D12=1");
                if (raw.Length > 0 && on == flags.Contains("UseD3D12=0"))
                    throw new InvalidOperationException("无法确定 DX11 转换选项 / Unknown D3D11On12 state.");
                bool defaults = flags.All(f => f == "" || f.EndsWith("=0", StringComparison.Ordinal)
                    || f == "D3D12SDKLayerFlagsAnd=-1" || f == "UseD3D12=1"
                    || f == "PipelineStateDatabasePath=" || f == "PrecompiledDatabasePath=");
                return new Profile(apps, on, defaults);
            }
        }

        private static string Run(params string[] args) {
            var start = new ProcessStartInfo(Tool) {
                CreateNoWindow = true,
                UseShellExecute = false,
                WorkingDirectory = Environment.SystemDirectory,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            };
            foreach (var arg in args) start.ArgumentList.Add(arg);
            using (var p = Process.Start(start)) {
                var output = p.StandardOutput.ReadToEndAsync();
                var errors = p.StandardError.ReadToEndAsync();
                if (!p.WaitForExit(12000)) {
                    // Do not leave an outstanding writer racing recovery.
                    if (!p.HasExited) p.Kill();
                    p.WaitForExit();
                    throw new IOException("D3DConfig 超时，请核对设置 / D3DConfig timed out. Check settings.");
                }
                if (p.ExitCode != 0 || !String.IsNullOrWhiteSpace(errors.Result))
                    throw new IOException($"D3DConfig 执行异常 / D3DConfig error ({p.ExitCode}).");
                return output.Result;
            }
        }

        public void VerifyEmpty() {
            if (!Run("apps").Contains("<no apps>") ||
                !Run("device", "force-d3d11on12").Contains("force-d3d11on12=false"))
                throw new InvalidOperationException("图形工具已有配置或状态不明 / Cannot confirm an empty profile.");
        }

        public void Add(string path) => Run("apps", "--add", path);
        public void Remove(string path) => Run("apps", "--remove", path);
        public void Switch(bool on) => Run("device", "force-d3d11on12=" + (on ? "true" : "false"));
    }

    internal sealed class Session {
        internal readonly string Target, Marker;
        private readonly ISettings settings;

        internal Session(string target, string marker, ISettings config) {
            if (!Path.IsPathFullyQualified(target) || target.IndexOf('"') >= 0 || target.Any(Char.IsControl))
                throw new ArgumentException("无效的目标路径 / Invalid target path.");
            Target = Path.GetFullPath(target);
            Marker = marker;
            settings = config;
        }

        internal bool Pending => File.Exists(Marker);
        internal Profile Current => settings.Read();

        private static bool HasConflict(string game) {
            string dir = Path.GetDirectoryName(game);
            return new[] { "winhttp.dll", "dxgi.dll", "d3d11.dll" }
                .Any(name => File.Exists(Path.Combine(dir, name)));
        }

        private void RequireEmpty() {
            Profile state = Current;
            if (!state.Empty || !state.DefaultSettings)
                throw new InvalidOperationException("已有其他 Direct3D 设置 / Existing Direct3D settings detected.");
        }

        internal void Enable() {
            if (Pending) throw new InvalidOperationException("请先还原上一次设置 / Recover the previous session first.");
            if (!File.Exists(Target)) throw new FileNotFoundException("找不到游戏 / Game not found.");
            if (HasConflict(Target))
                throw new InvalidOperationException("游戏目录存在可能冲突的 DLL / Possible proxy DLL conflict. See README.");
            RequireEmpty();
            settings.VerifyEmpty();

            // Persist the exact path before touching Direct3D, even if Windows shuts down mid-launch.
            Directory.CreateDirectory(Path.GetDirectoryName(Marker));
            using (var w = new FileStream(Marker, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                byte[] bytes = Encoding.UTF8.GetBytes(Target);
                w.Write(bytes, 0, bytes.Length);
                w.Flush(true);
            }
            try {
                RequireEmpty();
                settings.Add(Target);
                Profile added = Current;
                if (!added.Only(Target) || added.On || !added.DefaultSettings)
                    throw new IOException("未能核实应用范围 / Cannot verify application scope.");
                settings.Switch(true);
                Profile active = Current;
                if (!active.On || !active.Only(Target) || !active.DefaultSettings)
                    throw new IOException("设置回读失败 / Could not verify D3D11On12.");
            } catch (Exception e) {
                try { Restore(); }
                catch (Exception r) { throw new IOException(e.Message + "  " + r.Message); }
                throw;
            }
        }

        internal void Restore() {
            if (!Pending) return;
            if (File.ReadAllText(Marker) != Target)
                throw new InvalidOperationException("还原记录不匹配 / Recovery record mismatch.");
            Profile profile = Current;
            if (!profile.Empty) {
                if (!profile.Only(Target) || !profile.DefaultSettings)
                    throw new InvalidOperationException("配置已变化，请核对 Direct3D 控制面板 / Profile changed. Check Direct3D Control Panel.");
                if (profile.On) settings.Switch(false);
                Profile disabled = Current;
                if (!disabled.Only(Target) || disabled.On || !disabled.DefaultSettings)
                    throw new IOException("未能确认关闭转换 / Could not verify D3D11On12 was disabled.");
                settings.Remove(Target);
            }
            if (!Current.Empty) throw new IOException("还原尚未完成 / Restore incomplete. Retry recovery.");
            File.Delete(Marker);
        }
    }

    public sealed class ShortcutSession {
        private readonly Session session;

        public ShortcutSession(string target, string marker) {
            session = new Session(target, marker, new SystemSettings());
        }

        public static string Status() {
            Profile p = new SystemSettings().Read();
            return $"Registered apps = {p.Apps.Length}, force-d3d11on12 = {p.On}, other flags default = {p.DefaultSettings}";
        }

        public void Enable() => session.Enable();
        public void Restore() => session.Restore();
    }
}
