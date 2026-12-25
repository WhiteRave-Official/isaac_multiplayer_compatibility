using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

internal static class Program
{
    const string ProfileName = "IsaacMultiplayerCompatibility";
    const string HelperName = "imc_patch_helper.exe";
    const string PayloadManifestName = "imc_payload.sha256";

    sealed class HelperResult
    {
        public int ExitCode;
        public string Output;
    }

    sealed class Options
    {
        public string Action = "apply";
        public string GameRoot;
        public string LauncherDirectory;
        public bool Elevated;
        public bool Quiet;
    }

    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Console.Title = "Isaac Multiplayer Compatibility";

        string logPath = null;
        try {
            Options options = ParseOptions(args);
            string modRoot = AppDomain.CurrentDomain.BaseDirectory.TrimEnd(
                Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            string payload = Path.Combine(modRoot, "installer", "profile");
            if (!File.Exists(Path.Combine(payload, HelperName)))
                throw new InvalidOperationException(
                    "Installer payload is missing. Verify the IMC Workshop download.");

            string gameRoot = FindGameRoot(options.GameRoot, modRoot);
            if (gameRoot == null)
                throw new InvalidOperationException(
                    "The Binding of Isaac with REPENTOGON was not found.");

            if (options.Action == "apply" && IsRunning())
                throw new InvalidOperationException(
                    "Close Isaac and REPENTOGON Launcher before applying the patch.");

            if (options.Action == "apply" && !CanWriteRuntime(gameRoot)) {
                if (options.Elevated)
                    throw new UnauthorizedAccessException(
                        "REPENTOGON files are not writable even with administrator rights.");
                return RelaunchElevated(options, gameRoot);
            }

            string launcherDirectory = FindLauncherDirectory(
                options.LauncherDirectory, gameRoot);
            string profile = Path.Combine(launcherDirectory, ProfileName);
            Directory.CreateDirectory(profile);

            logPath = Path.Combine(profile, "imc_setup.log");
            var log = new StringBuilder();
            log.AppendLine("[IMC] Action: " + options.Action);
            log.AppendLine("[IMC] Mod: " + modRoot);
            log.AppendLine("[IMC] Game: " + gameRoot);
            log.AppendLine("[IMC] Launcher profile: " + profile);

            string sourceHelper = Path.Combine(payload, HelperName);
            string installedHelper = Path.Combine(profile, HelperName);
            string sourceHash = ComputeSha256(sourceHelper);
            string installedHash = File.Exists(installedHelper)
                ? ComputeSha256(installedHelper)
                : null;
            string sourcePayloadHash = ComputePayloadHash(payload, payload);
            string installedPayloadHash = ComputePayloadHash(profile, payload);
            string manifestPayloadHash = ReadManifestValue(
                Path.Combine(profile, PayloadManifestName), "payload_hash");

            log.AppendLine("[IMC] Source helper: " + sourceHash);
            log.AppendLine("[IMC] Installed helper: "
                + (installedHash ?? "not-installed"));
            log.AppendLine("[IMC] Source payload: " + sourcePayloadHash);
            log.AppendLine("[IMC] Installed payload: "
                + (installedPayloadHash ?? "incomplete"));
            log.AppendLine("[IMC] Manifest payload: "
                + (manifestPayloadHash ?? "missing"));

            Console.Write(log.ToString());
            File.WriteAllText(logPath, log.ToString());

            if (options.Action == "apply") {
                PreparePayloadUpgrade(profile, installedHelper, installedHash,
                    sourceHelper, sourceHash, gameRoot, logPath);
                InstallPayload(payload, profile, sourcePayloadHash, sourceHash,
                    installedPayloadHash, manifestPayloadHash, logPath);
            } else if (!File.Exists(installedHelper)) {
                if (options.Action == "restore")
                    throw new InvalidOperationException(
                        "No installed IMC profile exists to restore.");

                InstallPayload(payload, profile, sourcePayloadHash, sourceHash,
                    installedPayloadHash, manifestPayloadHash, logPath);
            }

            int exitCode = RunHelper(installedHelper, profile, options.Action,
                gameRoot, logPath);
            if (exitCode != 0)
                throw new InvalidOperationException(
                    "The native patch helper failed. See: " + logPath);

            string message = options.Action == "restore"
                ? "Original REPENTOGON files were restored."
                : options.Action == "status"
                    ? "REPENTOGON status check completed."
                    : "IMC Online patch installed successfully.";

            message += Environment.NewLine + Environment.NewLine
                + "Profile: " + profile
                + Environment.NewLine + "Log: " + logPath;
            if (!options.Quiet)
                MessageBox.Show(message, "Isaac Multiplayer Compatibility",
                    MessageBoxButtons.OK, MessageBoxIcon.Information);
            return 0;
        }
        catch (Exception ex) {
            string message = "[IMC] ERROR: " + ex.Message;
            Console.Error.WriteLine(message);
            if (!String.IsNullOrWhiteSpace(logPath)) {
                try { File.AppendAllText(logPath, message + Environment.NewLine); }
                catch { }
            }
            if (!args.Any(x => String.Equals(x, "--quiet", StringComparison.OrdinalIgnoreCase)))
                MessageBox.Show(message, "Isaac Multiplayer Compatibility",
                    MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    static Options ParseOptions(string[] args)
    {
        var options = new Options();
        for (int i = 0; i < args.Length; i++) {
            string value = args[i];
            if (String.Equals(value, "apply", StringComparison.OrdinalIgnoreCase)
                || String.Equals(value, "restore", StringComparison.OrdinalIgnoreCase)
                || String.Equals(value, "status", StringComparison.OrdinalIgnoreCase)) {
                options.Action = value.ToLowerInvariant();
            } else if (String.Equals(value, "--game", StringComparison.OrdinalIgnoreCase)
                       && i + 1 < args.Length) {
                options.GameRoot = args[++i];
            } else if (String.Equals(value, "--launcher", StringComparison.OrdinalIgnoreCase)
                       && i + 1 < args.Length) {
                options.LauncherDirectory = args[++i];
            } else if (String.Equals(value, "--elevated", StringComparison.OrdinalIgnoreCase)) {
                options.Elevated = true;
            } else if (String.Equals(value, "--quiet", StringComparison.OrdinalIgnoreCase)) {
                options.Quiet = true;
            }
        }
        return options;
    }

    static int RelaunchElevated(Options options, string gameRoot)
    {
        string executable = Process.GetCurrentProcess().MainModule.FileName;
        string arguments = Quote(options.Action)
            + " --game " + Quote(gameRoot)
            + " --elevated";
        if (!String.IsNullOrWhiteSpace(options.LauncherDirectory))
            arguments += " --launcher " + Quote(options.LauncherDirectory);

        var start = new ProcessStartInfo {
            FileName = executable,
            Arguments = arguments,
            UseShellExecute = true,
            Verb = "runas",
            WorkingDirectory = AppDomain.CurrentDomain.BaseDirectory
        };
        Process process = Process.Start(start);
        if (process == null) return 1;
        return 0;
    }

    static string FindGameRoot(string explicitRoot, string modRoot)
    {
        var candidates = new List<string>();
        AddGameCandidate(candidates, explicitRoot);

        DirectoryInfo mod = new DirectoryInfo(modRoot);
        if (mod.Parent != null && mod.Parent.Parent != null)
            AddGameCandidate(candidates, mod.Parent.Parent.FullName);

        AddGameCandidate(candidates,
            @"C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth");
        AddGameCandidate(candidates,
            @"C:\Program Files\Steam\steamapps\common\The Binding of Isaac Rebirth");

        foreach (string steam in SteamRoots()) {
            AddGameCandidate(candidates,
                Path.Combine(steam, @"steamapps\common\The Binding of Isaac Rebirth"));
            string libraries = Path.Combine(steam, @"steamapps\libraryfolders.vdf");
            if (!File.Exists(libraries)) continue;
            foreach (Match match in Regex.Matches(
                File.ReadAllText(libraries), @"(?im)^\s*""path""\s*""([^""]+)""")) {
                string library = match.Groups[1].Value.Replace(@"\\", @"\");
                AddGameCandidate(candidates,
                    Path.Combine(library,
                        @"steamapps\common\The Binding of Isaac Rebirth"));
            }
        }

        if (candidates.Count > 0) return candidates[0];

        using (var dialog = new FolderBrowserDialog()) {
            dialog.Description =
                "Select the The Binding of Isaac Rebirth folder with REPENTOGON";
            dialog.ShowNewFolderButton = false;
            if (dialog.ShowDialog() == DialogResult.OK && IsGameRoot(dialog.SelectedPath))
                return Path.GetFullPath(dialog.SelectedPath);
        }
        return null;
    }

    static IEnumerable<string> SteamRoots()
    {
        var roots = new List<string>();
        try {
            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(
                @"Software\Valve\Steam")) {
                string path = key == null ? null : key.GetValue("SteamPath") as string;
                if (!String.IsNullOrWhiteSpace(path)) roots.Add(path);
            }
        } catch { }
        return roots;
    }

    static void AddGameCandidate(List<string> candidates, string path)
    {
        if (String.IsNullOrWhiteSpace(path)) return;
        path = Environment.ExpandEnvironmentVariables(path.Trim('"'));
        if (File.Exists(path)) path = Path.GetDirectoryName(path);
        if (!IsGameRoot(path)) return;
        path = Path.GetFullPath(path);
        if (!candidates.Any(x => String.Equals(
            x, path, StringComparison.OrdinalIgnoreCase)))
            candidates.Add(path);
    }

    static bool IsGameRoot(string path)
    {
        return !String.IsNullOrWhiteSpace(path)
            && File.Exists(Path.Combine(path, "isaac-ng.exe"))
            && File.Exists(Path.Combine(path, "Repentogon", "zhlREPENTOGON.dll"))
            && File.Exists(Path.Combine(path, "Repentogon", "isaac-ng.exe"));
    }

    static string FindLauncherDirectory(string explicitDirectory, string gameRoot)
    {
        var candidates = new List<string>();
        AddLauncherCandidate(candidates, explicitDirectory);
        AddLauncherCandidate(candidates, Path.Combine(gameRoot, "REPENTOGONLauncher"));
        AddLauncherCandidate(candidates, Path.Combine(gameRoot, "REPERTOGONLauncher"));
        AddLauncherCandidate(candidates,
            Path.Combine(Directory.GetParent(gameRoot).FullName, "REPENTOGONLauncher"));
        AddLauncherCandidate(candidates,
            Path.Combine(Directory.GetParent(gameRoot).FullName, "REPERTOGONLauncher"));
        AddLauncherCandidate(candidates, @"C:\REPENTOGONLauncher");
        AddLauncherCandidate(candidates, @"C:\REPERTOGONLauncher");

        foreach (Process process in Process.GetProcessesByName("REPENTOGONLauncher")) {
            try { AddLauncherCandidate(candidates, Path.GetDirectoryName(process.MainModule.FileName)); }
            catch { }
        }

        if (candidates.Count > 0) return candidates[0];

        string fallback = Path.Combine(gameRoot, "REPENTOGONLauncher");
        Directory.CreateDirectory(fallback);
        return fallback;
    }

    static void AddLauncherCandidate(List<string> candidates, string path)
    {
        if (String.IsNullOrWhiteSpace(path)) return;
        path = Environment.ExpandEnvironmentVariables(path.Trim('"'));
        if (File.Exists(path)) path = Path.GetDirectoryName(path);
        if (!Directory.Exists(path)) return;

        string launcher = Path.Combine(path, "REPENTOGONLauncher.exe");
        if (!File.Exists(launcher)) return;

        path = Path.GetFullPath(path);
        if (!candidates.Any(x => String.Equals(
            x, path, StringComparison.OrdinalIgnoreCase)))
            candidates.Add(path);
    }

    static bool IsRunning()
    {
        return Process.GetProcessesByName("isaac-ng").Length > 0
            || Process.GetProcessesByName("REPENTOGONLauncher").Length > 0;
    }

    static bool CanWriteRuntime(string gameRoot)
    {
        string directory = Path.Combine(gameRoot, "Repentogon");
        string probe = Path.Combine(directory, ".imc_write_test_" + Guid.NewGuid().ToString("N"));
        try {
            File.WriteAllText(probe, "test");
            File.Delete(probe);
            return true;
        } catch {
            try { if (File.Exists(probe)) File.Delete(probe); } catch { }
            return false;
        }
    }

    static void CopyDirectory(string source, string destination)
    {
        Directory.CreateDirectory(destination);
        foreach (string file in Directory.GetFiles(source)) {
            string target = Path.Combine(destination, Path.GetFileName(file));
            File.Copy(file, target, true);
        }
        foreach (string directory in Directory.GetDirectories(source)) {
            string name = Path.GetFileName(directory);
            if (String.Equals(name, "backup", StringComparison.OrdinalIgnoreCase)
                || String.Equals(name, "patched", StringComparison.OrdinalIgnoreCase))
                continue;
            CopyDirectory(directory, Path.Combine(destination, name));
        }
    }

    static void PreparePayloadUpgrade(string profile, string installedHelper,
        string installedHash, string sourceHelper, string sourceHash, string gameRoot, string logPath)
    {
        if (!File.Exists(installedHelper)
            || String.Equals(installedHash, sourceHash,
                StringComparison.OrdinalIgnoreCase))
            return;

        AppendLog(logPath, "[IMC] PAYLOAD_UPGRADE old=" + installedHash
            + " new=" + sourceHash + Environment.NewLine);

        HelperResult status = ExecuteHelper(installedHelper, profile, "status", gameRoot);
        AppendHelperResult(logPath, "old-helper status", status);
        if (status.ExitCode != 0)
            throw new InvalidOperationException("The old IMC helper status check failed. See: " + logPath);

        if (ContainsUnknownState(status.Output)) {
            HelperResult updatedStatus = ExecuteHelper(sourceHelper, profile, "status", gameRoot);
            AppendHelperResult(logPath, "new-helper status", updatedStatus);
            if (updatedStatus.ExitCode == 0 && !ContainsUnknownState(updatedStatus.Output))
                return;
            throw new InvalidOperationException(
                "The installed REPENTOGON state is unknown. The old IMC payload was not overwritten. See: "
                + logPath);
        }

        if (status.Output.IndexOf("multiplayer-patched",
                StringComparison.OrdinalIgnoreCase) >= 0) {
            HelperResult restore = ExecuteHelper(installedHelper, profile,
                "restore", gameRoot);
            AppendHelperResult(logPath, "old-helper restore", restore);
            if (restore.ExitCode != 0)
                throw new InvalidOperationException(
                    "The old IMC payload could not restore REPENTOGON. The update was cancelled. See: "
                    + logPath);
        }
    }

    static void InstallPayload(string source, string profile,
        string expectedPayloadHash, string helperHash, string installedPayloadHash,
        string manifestPayloadHash, string logPath)
    {
        RemoveObsoletePayloadFiles(profile, logPath);

        bool filesMatch = String.Equals(installedPayloadHash, expectedPayloadHash,
            StringComparison.OrdinalIgnoreCase);
        bool manifestMatches = String.Equals(manifestPayloadHash, expectedPayloadHash,
            StringComparison.OrdinalIgnoreCase);

        if (filesMatch) {
            AppendLog(logPath, "[IMC] Payload files already match; copy skipped."
                + Environment.NewLine);
        } else {
            AppendLog(logPath, "[IMC] Payload differs or is incomplete; updating."
                + Environment.NewLine);
            CopyDirectory(source, profile);

            string copiedHash = ComputePayloadHash(profile, source);
            if (!String.Equals(copiedHash, expectedPayloadHash,
                    StringComparison.OrdinalIgnoreCase))
                throw new IOException(
                    "Payload verification failed after copying. The native helper was not started.");

            AppendLog(logPath, "[IMC] Payload copy verified: " + copiedHash
                + Environment.NewLine);
        }

        if (!manifestMatches || !filesMatch)
            WritePayloadManifest(profile, expectedPayloadHash, helperHash);
    }

    static void RemoveObsoletePayloadFiles(string profile, string logPath)
    {
        string[] obsoleteFiles = {
            "enable_multiplayer_patch.cmd",
            "restore_repentogon.cmd"
        };

        foreach (string name in obsoleteFiles) {
            string path = Path.Combine(profile, name);
            if (!File.Exists(path)) continue;
            File.Delete(path);
            AppendLog(logPath, "[IMC] Removed obsolete payload file: " + name
                + Environment.NewLine);
        }
    }

    static string ComputePayloadHash(string root, string layoutRoot)
    {
        string fullRoot = Path.GetFullPath(root).TrimEnd(
            Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        string fullLayout = Path.GetFullPath(layoutRoot).TrimEnd(
            Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

        string[] relativePaths = Directory.GetFiles(
                fullLayout, "*", SearchOption.AllDirectories)
            .Select(path => path.Substring(fullLayout.Length)
                .TrimStart(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar))
            .OrderBy(path => path, StringComparer.Ordinal)
            .ToArray();

        using (var records = new MemoryStream())
        using (var writer = new BinaryWriter(records, Encoding.UTF8, true)) {
            foreach (string relativePath in relativePaths) {
                string file = Path.Combine(fullRoot, relativePath);
                if (!File.Exists(file)) return null;

                string normalizedPath = relativePath.Replace(
                    Path.DirectorySeparatorChar, '/');
                byte[] pathBytes = Encoding.UTF8.GetBytes(normalizedPath);
                byte[] fileHash;
                using (var sha256 = SHA256.Create())
                using (var stream = File.OpenRead(file))
                    fileHash = sha256.ComputeHash(stream);

                writer.Write(pathBytes.Length);
                writer.Write(pathBytes);
                writer.Write(fileHash.Length);
                writer.Write(fileHash);
            }
            writer.Flush();
            records.Position = 0;
            using (var sha256 = SHA256.Create())
                return BitConverter.ToString(sha256.ComputeHash(records))
                    .Replace("-", String.Empty);
        }
    }

    static string ReadManifestValue(string path, string key)
    {
        if (!File.Exists(path)) return null;
        foreach (string line in File.ReadAllLines(path)) {
            int separator = line.IndexOf('=');
            if (separator <= 0) continue;
            if (String.Equals(line.Substring(0, separator).Trim(), key,
                    StringComparison.OrdinalIgnoreCase))
                return line.Substring(separator + 1).Trim();
        }
        return null;
    }

    static void WritePayloadManifest(string profile, string payloadHash,
        string helperHash)
    {
        string content = "payload_hash=" + payloadHash + Environment.NewLine
            + "helper_hash=" + helperHash + Environment.NewLine;
        File.WriteAllText(Path.Combine(profile, PayloadManifestName), content);
    }

    static bool ContainsUnknownState(string output)
    {
        return !String.IsNullOrEmpty(output)
            && output.IndexOf("unknown:", StringComparison.OrdinalIgnoreCase) >= 0;
    }

    static string ComputeSha256(string path)
    {
        using (var sha256 = SHA256.Create())
        using (var stream = File.OpenRead(path))
            return BitConverter.ToString(sha256.ComputeHash(stream))
                .Replace("-", String.Empty);
    }

    static void AppendLog(string logPath, string value)
    {
        Console.Write(value);
        File.AppendAllText(logPath, value);
    }

    static void AppendHelperResult(string logPath, string label, HelperResult result)
    {
        string header = "[IMC] " + label + " exit=" + result.ExitCode
            + Environment.NewLine;
        AppendLog(logPath, header + result.Output);
    }

    static int RunHelper(string helper, string profile, string action,
        string gameRoot, string logPath)
    {
        HelperResult result = ExecuteHelper(helper, profile, action, gameRoot);
        Console.Write(result.Output);
        File.AppendAllText(logPath, result.Output);
        return result.ExitCode;
    }

    static HelperResult ExecuteHelper(string helper, string profile,
        string action, string gameRoot)
    {
        var start = new ProcessStartInfo {
            FileName = helper,
            Arguments = Quote(action) + " " + Quote(gameRoot),
            WorkingDirectory = profile,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            CreateNoWindow = true
        };

        using (Process process = Process.Start(start)) {
            string output = process.StandardOutput.ReadToEnd();
            string error = process.StandardError.ReadToEnd();
            process.WaitForExit();

            return new HelperResult {
                ExitCode = process.ExitCode,
                Output = output + error
            };
        }
    }

    static string Quote(string value)
    {
        string quote = ((char)34).ToString();
        string slash = ((char)92).ToString();
        return quote + (value ?? String.Empty).Replace(quote, slash + quote) + quote;
    }
}
