namespace ArcFix {
    internal sealed class FakeSettings : ISettings {
        internal string selected = "";
        internal bool on, defaults = true;
        internal string failure = "";
        public Profile Read() => new Profile(selected == "" ? Array.Empty<string>() : selected.Split('|'), on, defaults);
        public void VerifyEmpty() { if (failure == "verify") throw new IOException(); }
        public void Add(string path) {
            selected = path;
            if (failure == "add") throw new IOException();
        }
        public void Remove(string path) {
            if (failure == "remove") throw new IOException();
            if (selected != path) throw new Exception("Wrong target");
            selected = "";
        }
        public void Switch(bool value) {
            on = value;
            if (value && failure == "switch") throw new IOException();
        }
    }

    public static class ProfileTests {
        static void Expect(bool ok, string name) {
            if (!ok) throw new Exception(name);
            Console.WriteLine("PASS " + name);
        }

        static void MustReject(Action action) {
            try { action(); }
            catch (InvalidOperationException) { return; }
            catch (IOException) { return; }
            throw new Exception("Unexpected success");
        }

        public static void Run(string target, string marker) {
            var f = new FakeSettings();
            var s = new Session(target, marker, f);
            foreach (string reason in new[] { "verify", "add", "switch" }) {
                f.failure = reason;
                MustReject(s.Enable);
                Expect(!s.Pending && s.Current.Empty, "rollback after failure in " + reason);
            }
            f.failure = "";
            f.selected = "foreign.exe";
            MustReject(s.Enable);
            Expect(!s.Pending && f.selected == "foreign.exe" && !f.on, "foreign app protected");
            f.selected = "";
            f.on = true;
            MustReject(s.Enable);
            Expect(!s.Pending && f.on, "foreign switch protected");
            f.on = false;
            f.defaults = false;
            MustReject(s.Enable);
            Expect(!s.Pending && s.Current.Empty, "non-default settings protected");
            f.defaults = true;
            foreach (string name in new[] { "dxgi.dll", "winhttp.dll", "d3d11.dll" }) {
                var dll = Path.Combine(Path.GetDirectoryName(target), name);
                File.WriteAllText(dll, "");
                MustReject(s.Enable);
                File.Delete(dll);
                Expect(!s.Pending && s.Current.Empty, "refuse " + name);
            }

            s.Enable();
            MustReject(s.Enable);
            Expect(s.Pending && f.on && f.selected == target, "single full path");
            new Session(target, marker, f).Restore();
            s.Restore();
            Expect(!s.Pending && s.Current.Empty, "recover previous session and restore twice");

            s.Enable();
            f.selected += "|other.exe";
            MustReject(s.Restore);
            Expect(s.Pending && f.on && f.selected.EndsWith("|other.exe"), "app list changed externally");
            f.selected = target;
            f.defaults = false;
            MustReject(s.Restore);
            Expect(s.Pending && f.on, "flags changed externally");
            f.defaults = true;
            f.failure = "remove";
            MustReject(s.Restore);
            Expect(s.Pending && !f.on, "partial restore keeps recovery information");
            f.failure = "";
            s.Restore();
            Expect(!s.Pending && s.Current.Empty, "retry cleanup");
            File.WriteAllText(marker, "different");
            MustReject(s.Restore);
            Expect(s.Pending && s.Current.Empty, "foreign marker protected");
            File.Delete(marker);
        }
    }
}
