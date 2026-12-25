using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Windows.Forms;
using Microsoft.Win32;

internal static class Program
{
    const string DllOriginal = "366665d6f770ecde06ac774444075f52ffe4416706e30835da966ff8ce94d031";
    const string DllPatched = "7cc093322280466f84ca258b02e6e49131a08779c80e177242ce79051a9cd246";
    const string ExeOriginal = "ceb598b4e5e03dabbd2da6ea322a9aa6ffc66fcc377aeea4391f008403b7faa4";
    const string ExePatched = "5452d0c4d8cd05296f16667c5bd56caed58fca2abefcc985ff75d8a7244f37c8";
    const string NativeProductName = "Isaac Multiplayer Compatibility Native Core";
    const string NativeOriginalFilename = "zhlIMC.dll";
    const string NativeAbi = "3";
    const string LobbyCharactersMarker = "imc_online_lobby_characters.test";
    static readonly HashSet<string> LegacyUnsignedNativeCoreHashes = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "74c61ff953347d7d90c7fa4abfc31ea99aaa0f54bb2a3dc9dd2e7ada8b5e3c82",
        "e46ffdefeb8c01ff997c88fd47c7a2a5548de8838660a69ec003b27be4ddcdbb"
    };

    [DllImport("version.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFileVersionInfoSizeW(string fileName, out uint handle);
    [DllImport("version.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool GetFileVersionInfoW(string fileName, uint handle, uint length, IntPtr data);
    [DllImport("version.dll", CharSet = CharSet.Unicode)]
    static extern bool VerQueryValueW(IntPtr block, string subBlock, out IntPtr value, out uint length);
    sealed class FixedPatch
    {
        public int Offset; public byte[] Expected; public byte[] Replacement; public string Label;
        public FixedPatch(int offset, string expected, string replacement, string label)
        { Offset = offset; Expected = Hex(expected); Replacement = Hex(replacement); Label = label; }
    }

    sealed class PatternPatch
    {
        public byte[] Expected; public byte[] Replacement; public string Label;
        public PatternPatch(string expected, string replacement, string label)
        { Expected = Hex(expected); Replacement = Hex(replacement); Label = label; }
    }


    sealed class NativeDescription
    {
        public string Path;
        public string Hash;
        public long Size;
        public DateTime ModifiedUtc;
        public string BuildId;
        public string Abi;
        public string Error;
        public bool Identified;
        public bool Compatible;
    }
    static readonly FixedPatch[] DllPatches = {
        new FixedPatch(0x1DDD30, "e80b000000e926f7ffff", "c3909090909090909090", "online menu selection lock"),
        new FixedPatch(0x2DB40, "6a00", "c390", "online warning render hook"),
        new FixedPatch(0x2DB60, "6a00", "c390", "daily multiplayer render hook"),
        new FixedPatch(0x2DB80, "6a00", "c390", "join lobby blocker hook"),
        new FixedPatch(0x2DBE0, "6a00", "c390", "local modded online status hook"),
        new FixedPatch(0x2F3455, "c7424001000000", "90909090909090", "forced Online menu redirect")
    };

    static readonly PatternPatch[] ExePatches = {
        new PatternPatch("83e802742a83e801741e83e801741232c08b4df464890d00000000",
                         "83e802909083e801909083e801909032c08b4df464890d00000000",
                         "vanilla modded Online restriction"),
        new PatternPatch("558bec83ec10535657ff15", "c38bec83ec10535657ff15", "Online analytics routine")
    };

    [STAThread]
    static int Main(string[] args)
    {
        try {
            string action = args.Length > 0 ? args[0].ToLowerInvariant() : "apply";
            string explicitRoot = args.Length > 1 ? args[1] : null;
            if (action != "apply" && action != "restore" && action != "status")
                throw new InvalidOperationException("Unknown action: " + action);

            Console.WriteLine("[IMC] Native patch helper started.");
            string root = FindGameRoot(explicitRoot);
            if (root == null) throw new InvalidOperationException("A valid Isaac installation with REPENTOGON was not selected.");
            Console.WriteLine("[IMC] Isaac directory: " + root);

            if (action == "apply" && (Process.GetProcessesByName("isaac-ng").Length > 0 ||
                                      Process.GetProcessesByName("REPENTOGONLauncher").Length > 0))
                throw new InvalidOperationException("Close Isaac and REPENTOGON Launcher before applying the patch.");

            string profile = AppDomain.CurrentDomain.BaseDirectory;
            string dll = Path.Combine(root, "Repentogon", "zhlREPENTOGON.dll");
            string exe = Path.Combine(root, "Repentogon", "isaac-ng.exe");
            string nativeCore = Path.Combine(root, "Repentogon", "zhlIMC.dll");
            string nativePayload = Path.Combine(profile, "zhlIMC.dll");
            string lobbyCharactersMarker = Path.Combine(root, "Repentogon", LobbyCharactersMarker);

            if (action == "status") {
                PrintStatus("dll", dll, DllOriginal, DllPatched);
                PrintStatus("exe", exe, ExeOriginal, ExePatched);
                PrintNativeStatus(nativeCore);
                PrintLobbyCharactersStatus(lobbyCharactersMarker);
            } else if (action == "restore") {
                Restore("REPENTOGON DLL", dll, Path.Combine(profile, "backup", "zhlREPENTOGON.1.1.3a.original.dll"), DllOriginal, DllPatched);
                Restore("REPENTOGON J273 executable", exe, Path.Combine(profile, "backup", "isaac-ng.J273.original.exe"), ExeOriginal, ExePatched);
                RestoreNativeCore(nativeCore);
                RemoveLobbyCharactersMarker(lobbyCharactersMarker);
            } else {
                ApplyFixed("REPENTOGON DLL", dll, Path.Combine(profile, "backup", "zhlREPENTOGON.1.1.3a.original.dll"),
                    Path.Combine(profile, "patched", "zhlREPENTOGON.1.1.3a.multiplayer.dll"), DllOriginal, DllPatched, DllPatches);
                ApplyPatterns("REPENTOGON J273 executable", exe, Path.Combine(profile, "backup", "isaac-ng.J273.original.exe"),
                    Path.Combine(profile, "patched", "isaac-ng.J273.multiplayer.exe"), ExeOriginal, ExePatched, ExePatches);
                InstallNativeCore(nativePayload, nativeCore);
                InstallLobbyCharactersMarker(lobbyCharactersMarker, exe);
                PrintStatus("dll", dll, DllOriginal, DllPatched);
                PrintStatus("exe", exe, ExeOriginal, ExePatched);
                PrintNativeStatus(nativeCore);
                PrintLobbyCharactersStatus(lobbyCharactersMarker);
            }
            return 0;
        } catch (Exception ex) {
            Console.Error.WriteLine("[IMC] ERROR: " + ex.Message);
            return 1;
        }
    }

    static string FindGameRoot(string explicitRoot)
    {
        var candidates = new List<string>();
        AddCandidate(candidates, explicitRoot);
        string profile = AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar);
        DirectoryInfo dir = Directory.GetParent(profile);
        if (dir != null && dir.Parent != null) AddCandidate(candidates, dir.Parent.FullName);
        AddCandidate(candidates, @"C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth");
        AddCandidate(candidates, @"C:\Program Files\Steam\steamapps\common\The Binding of Isaac Rebirth");

        try {
            using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam")) {
                string steam = key == null ? null : key.GetValue("SteamPath") as string;
                if (!String.IsNullOrWhiteSpace(steam)) {
                    AddCandidate(candidates, Path.Combine(steam, @"steamapps\common\The Binding of Isaac Rebirth"));
                    string vdf = Path.Combine(steam, @"steamapps\libraryfolders.vdf");
                    if (File.Exists(vdf)) {
                        foreach (Match match in Regex.Matches(File.ReadAllText(vdf), @"(?im)^\s*""path""\s*""([^""]+)"""))
                            AddCandidate(candidates, Path.Combine(match.Groups[1].Value.Replace(@"\\", @"\"), @"steamapps\common\The Binding of Isaac Rebirth"));
                    }
                }
            }
        } catch { }

        if (candidates.Count > 0) return candidates[0];

        Console.WriteLine("[IMC] Automatic detection failed. Select the game folder.");
        using (var dialog = new FolderBrowserDialog()) {
            dialog.Description = "Select the The Binding of Isaac Rebirth folder";
            dialog.ShowNewFolderButton = false;
            if (dialog.ShowDialog() == DialogResult.OK && IsGameRoot(dialog.SelectedPath))
                return Path.GetFullPath(dialog.SelectedPath);
        }
        return null;
    }

    static void AddCandidate(List<string> candidates, string path)
    {
        if (String.IsNullOrWhiteSpace(path)) return;
        path = Environment.ExpandEnvironmentVariables(path.Trim('"'));
        if (File.Exists(path)) path = Path.GetDirectoryName(path);
        if (!IsGameRoot(path)) return;
        path = Path.GetFullPath(path);
        if (!candidates.Any(x => String.Equals(x, path, StringComparison.OrdinalIgnoreCase))) candidates.Add(path);
    }

    static bool IsGameRoot(string path)
    {
        return !String.IsNullOrWhiteSpace(path) && Directory.Exists(path) &&
            File.Exists(Path.Combine(path, "isaac-ng.exe")) &&
            File.Exists(Path.Combine(path, "Repentogon", "zhlREPENTOGON.dll")) &&
            File.Exists(Path.Combine(path, "Repentogon", "isaac-ng.exe"));
    }

    static void ApplyFixed(string label, string target, string backup, string patched, string originalHash, string patchedHash, FixedPatch[] patches)
    {
        byte[] original = ReadSupported(target, label, originalHash, patchedHash);
        if (Hash(original) == patchedHash) { Console.WriteLine(label + ": already patched"); return; }
        byte[] result = (byte[])original.Clone();
        foreach (FixedPatch patch in patches) {
            AssertBytes(result, patch.Offset, patch.Expected, patch.Label);
            Buffer.BlockCopy(patch.Replacement, 0, result, patch.Offset, patch.Replacement.Length);
        }
        SaveResult(label, target, backup, patched, original, result, originalHash, patchedHash);
    }

    static void ApplyPatterns(string label, string target, string backup, string patched, string originalHash, string patchedHash, PatternPatch[] patches)
    {
        byte[] original = ReadSupported(target, label, originalHash, patchedHash);
        if (Hash(original) == patchedHash) { Console.WriteLine(label + ": already patched"); return; }
        byte[] result = (byte[])original.Clone();
        foreach (PatternPatch patch in patches) {
            int offset = FindUnique(result, patch.Expected, patch.Label);
            Buffer.BlockCopy(patch.Replacement, 0, result, offset, patch.Replacement.Length);
        }
        SaveResult(label, target, backup, patched, original, result, originalHash, patchedHash);
    }

    static byte[] ReadSupported(string target, string label, string originalHash, string patchedHash)
    {
        if (!File.Exists(target)) throw new FileNotFoundException(label + " was not found.", target);
        byte[] data = File.ReadAllBytes(target);
        string hash = Hash(data);
        if (hash != originalHash && hash != patchedHash) throw new InvalidOperationException(label + ": unsupported SHA-256 " + hash);
        return data;
    }

    static void SaveResult(string label, string target, string backup, string patched, byte[] original, byte[] result, string originalHash, string patchedHash)
    {
        if (Hash(result) != patchedHash) throw new InvalidOperationException(label + ": generated hash is not verified.");
        Directory.CreateDirectory(Path.GetDirectoryName(backup));
        Directory.CreateDirectory(Path.GetDirectoryName(patched));
        if (File.Exists(backup)) {
            if (Hash(File.ReadAllBytes(backup)) != originalHash) throw new InvalidOperationException(label + ": existing backup is invalid.");
        } else File.WriteAllBytes(backup, original);
        File.WriteAllBytes(patched, result);
        File.WriteAllBytes(target, result);
        Console.WriteLine(label + ": patch enabled");
    }

    static void Restore(string label, string target, string backup, string originalHash, string patchedHash)
    {
        string current = Hash(File.ReadAllBytes(target));
        if (current == originalHash) { Console.WriteLine(label + ": already original"); return; }
        if (current != patchedHash) throw new InvalidOperationException(label + ": installed file is unknown; refusing to overwrite it.");
        if (!File.Exists(backup) || Hash(File.ReadAllBytes(backup)) != originalHash)
            throw new InvalidOperationException(label + ": valid original backup was not found.");
        File.Copy(backup, target, true);
        Console.WriteLine(label + ": original restored");
    }

    static void InstallNativeCore(string source, string target)
    {
        // Inspect the installed DLL before consulting the replacement payload.
        NativeDescription installed = File.Exists(target) ? DescribeNativeCore(target) : null;
        NativeDescription payload = DescribeNativeCore(source);
        if (!payload.Compatible)
            throw new InvalidOperationException("zhlIMC payload is missing or invalid: " + FormatNativeDescription(payload));

        if (installed != null) {
            if (installed.Hash == payload.Hash && installed.BuildId == payload.BuildId) {
                Console.WriteLine("native=installed:" + payload.BuildId);
                return;
            }
            if (!installed.Identified && !LegacyUnsignedNativeCoreHashes.Contains(installed.Hash))
                throw new InvalidOperationException("zhlIMC.dll is not an identified IMC build; refusing to overwrite it: " + FormatNativeDescription(installed));
        }

        File.Copy(source, target, true);
        NativeDescription copied = DescribeNativeCore(target);
        if (!copied.Compatible || copied.Hash != payload.Hash || copied.BuildId != payload.BuildId)
            throw new IOException("zhlIMC.dll failed verification after copy: " + FormatNativeDescription(copied));
        Console.WriteLine(installed == null ? "native=installed:" + copied.BuildId : "native=updated:" + copied.BuildId);
    }

    static void RestoreNativeCore(string target)
    {
        if (!File.Exists(target)) {
            Console.WriteLine("native=missing");
            return;
        }
        NativeDescription installed = DescribeNativeCore(target);
        if (!installed.Identified && !LegacyUnsignedNativeCoreHashes.Contains(installed.Hash))
            throw new InvalidOperationException("zhlIMC.dll is not an identified IMC build; refusing to delete it: " + FormatNativeDescription(installed));
        File.Delete(target);
        Console.WriteLine("native=removed:" + (installed.BuildId ?? "legacy-unsigned"));
    }

    static void PrintNativeStatus(string path)
    {
        if (!File.Exists(path)) {
            Console.WriteLine("native=missing");
            return;
        }
        NativeDescription installed = DescribeNativeCore(path);
        if (installed.Compatible)
            Console.WriteLine("native=installed:" + installed.BuildId);
        else if (installed.Identified)
            Console.WriteLine("native=incompatible:" + installed.BuildId);
        else if (LegacyUnsignedNativeCoreHashes.Contains(installed.Hash))
            Console.WriteLine("native=outdated:legacy-unsigned");
        else
            Console.WriteLine("native=unknown:" + FormatNativeDescription(installed));
    }

    static NativeDescription DescribeNativeCore(string path)
    {
        var result = new NativeDescription { Path = path };
        if (!File.Exists(path)) {
            result.Error = "file-not-found";
            return result;
        }

        var file = new FileInfo(path);
        result.Size = file.Length;
        result.ModifiedUtc = file.LastWriteTimeUtc;
        result.Hash = Hash(File.ReadAllBytes(path));

        uint ignored;
        uint size = GetFileVersionInfoSizeW(path, out ignored);
        if (size == 0) {
            result.Error = "version-resource-unavailable:" + Marshal.GetLastWin32Error();
            return result;
        }

        IntPtr data = Marshal.AllocHGlobal((int)size);
        try {
            if (!GetFileVersionInfoW(path, 0, size, data)) {
                result.Error = "version-resource-read-failed:" + Marshal.GetLastWin32Error();
                return result;
            }

            IntPtr translations;
            uint translationLength;
            if (!VerQueryValueW(data, @"\VarFileInfo\Translation", out translations, out translationLength) || translationLength < 4) {
                result.Error = "version-translation-missing";
                return result;
            }

            ushort language = unchecked((ushort)Marshal.ReadInt16(translations, 0));
            ushort codePage = unchecked((ushort)Marshal.ReadInt16(translations, 2));
            string product = QueryVersionString(data, language, codePage, "ProductName");
            string original = QueryVersionString(data, language, codePage, "OriginalFilename");
            result.BuildId = QueryVersionString(data, language, codePage, "IMC_BuildId");
            result.Abi = QueryVersionString(data, language, codePage, "IMC_ABI");
            result.Identified = String.Equals(product, NativeProductName, StringComparison.Ordinal) &&
                String.Equals(original, NativeOriginalFilename, StringComparison.OrdinalIgnoreCase) &&
                !String.IsNullOrWhiteSpace(result.BuildId);
            result.Compatible = result.Identified && String.Equals(result.Abi, NativeAbi, StringComparison.Ordinal);
            if (!result.Identified) result.Error = "native-identity-mismatch";
            else if (!result.Compatible) result.Error = "native-abi-mismatch";
            return result;
        } finally {
            Marshal.FreeHGlobal(data);
        }
    }

    static string QueryVersionString(IntPtr data, ushort language, ushort codePage, string key)
    {
        string path = String.Format(@"\StringFileInfo\{0:X4}{1:X4}\{2}", language, codePage, key);
        IntPtr value;
        uint length;
        if (!VerQueryValueW(data, path, out value, out length) || value == IntPtr.Zero || length == 0)
            return null;
        // VerQueryValueW returns UTF-16. PtrToStringUni performs the decode explicitly.
        return Marshal.PtrToStringUni(value, (int)length).TrimEnd('\0');
    }

    static string FormatNativeDescription(NativeDescription value)
    {
        if (value == null) return "missing";
        return String.Format("path={0}, sha256={1}, size={2}, mtimeUtc={3:o}, buildId={4}, abi={5}, error={6}",
            value.Path, value.Hash ?? "unavailable", value.Size, value.ModifiedUtc,
            value.BuildId ?? "unavailable", value.Abi ?? "unavailable", value.Error ?? "none");
    }
    static void PrintStatus(string label, string path, string originalHash, string patchedHash)
    {
        string hash = Hash(File.ReadAllBytes(path));
        string status = hash == originalHash ? "original" : hash == patchedHash ? "multiplayer-patched" : "unknown:" + hash;
        Console.WriteLine(label + "=" + status);
    }

    static void InstallLobbyCharactersMarker(string marker, string executable)
    {
        if (Hash(File.ReadAllBytes(executable)) != ExePatched)
            throw new InvalidOperationException("Online lobby characters require the verified patched game executable.");
        if (File.Exists(marker)) {
            if (new FileInfo(marker).Length != 0)
                throw new InvalidOperationException("Online lobby character marker has unexpected contents: " + marker);
            Console.WriteLine("lobby-characters=enabled");
            return;
        }
        using (File.Create(marker)) { }
        Console.WriteLine("lobby-characters=enabled");
    }

    static void RemoveLobbyCharactersMarker(string marker)
    {
        if (!File.Exists(marker)) return;
        if (new FileInfo(marker).Length != 0)
            throw new InvalidOperationException("Online lobby character marker has unexpected contents: " + marker);
        File.Delete(marker);
        Console.WriteLine("lobby-characters=disabled");
    }

    static void PrintLobbyCharactersStatus(string marker)
    {
        Console.WriteLine("lobby-characters=" + (File.Exists(marker) ? "enabled" : "disabled"));
    }

    static void AssertBytes(byte[] data, int offset, byte[] expected, string label)
    {
        if (offset < 0 || offset + expected.Length > data.Length) throw new InvalidOperationException("Invalid offset for " + label);
        for (int i = 0; i < expected.Length; i++)
            if (data[offset + i] != expected[i]) throw new InvalidOperationException("Unexpected bytes for " + label + " at 0x" + offset.ToString("X"));
    }

    static int FindUnique(byte[] data, byte[] pattern, string label)
    {
        int found = -1, count = 0;
        for (int i = 0; i <= data.Length - pattern.Length; i++) {
            bool equal = true;
            for (int j = 0; j < pattern.Length; j++) if (data[i + j] != pattern[j]) { equal = false; break; }
            if (equal) { found = i; count++; }
        }
        if (count != 1) throw new InvalidOperationException("Expected exactly one " + label + " pattern, found " + count);
        return found;
    }

    static string Hash(byte[] data)
    {
        using (SHA256 sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "").ToLowerInvariant();
    }

    static byte[] Hex(string value)
    {
        byte[] bytes = new byte[value.Length / 2];
        for (int i = 0; i < bytes.Length; i++) bytes[i] = Convert.ToByte(value.Substring(i * 2, 2), 16);
        return bytes;
    }
}
