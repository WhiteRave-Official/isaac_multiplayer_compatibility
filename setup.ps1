param([string]$LauncherPath, [switch]$Deferred)

$mutex = [Threading.Mutex]::new($false, "Local\IsaacMultiplayerCompatibilitySetup")
if (-not $mutex.WaitOne(0)) { Write-Host "IMC bootstrap is already running."; exit 0 }

$ErrorActionPreference = "Stop"
$modRoot = $PSScriptRoot
$gameRoot = Split-Path -Parent (Split-Path -Parent $modRoot)
$profileSource = Join-Path $modRoot "installer\profile"

function Test-PatchedBytes([string]$Path, [int64]$Offset, [byte[]]$Expected) {
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try {
            $null = $stream.Seek($Offset, [IO.SeekOrigin]::Begin)
            $actual = New-Object byte[] $Expected.Length
            if ($stream.Read($actual, 0, $actual.Length) -ne $actual.Length) { return $false }
            for ($i = 0; $i -lt $Expected.Length; $i++) {
                if ($actual[$i] -ne $Expected[$i]) { return $false }
            }
            return $true
        } finally { $stream.Dispose() }
    } catch { return $false }
}
function Resolve-Launcher([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $expanded = [Environment]::ExpandEnvironmentVariables($Path.Trim('"'))
    if (Test-Path -LiteralPath $expanded -PathType Container) { $expanded = Join-Path $expanded "REPENTOGONLauncher.exe" }
    if (Test-Path -LiteralPath $expanded -PathType Leaf) {
        if ([IO.Path]::GetFileName($expanded) -ieq "REPENTOGONLauncher.exe") { return [IO.Path]::GetFullPath($expanded) }
    }
    return $null
}

if (-not (Test-Path -LiteralPath (Join-Path $gameRoot "isaac-ng.exe"))) {
    throw "IMC must be installed under <Isaac>\mods\isaac_multiplayer_compatibility. Detected root: $gameRoot"
}

$candidates = [Collections.Generic.List[string]]::new()
function Add-Candidate([string]$Path) {
    $resolved = Resolve-Launcher $Path
    if ($resolved -and -not $candidates.Contains($resolved)) { $candidates.Add($resolved) }
}

Add-Candidate $LauncherPath
Add-Candidate (Join-Path $gameRoot "REPENTOGONLauncher\REPENTOGONLauncher.exe")
Add-Candidate "C:\REPENTOGONLauncher\REPENTOGONLauncher.exe"

Get-Process -Name "REPENTOGONLauncher" -ErrorAction SilentlyContinue | ForEach-Object {
    try { Add-Candidate $_.Path } catch { }
}

if ($candidates.Count -eq 0) {
    $shortcutRoots = @(
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("CommonDesktopDirectory"),
        [Environment]::GetFolderPath("StartMenu"),
        [Environment]::GetFolderPath("CommonStartMenu")
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($root in $shortcutRoots) {
            Get-ChildItem -LiteralPath $root -Filter "*.lnk" -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                try { Add-Candidate ($shell.CreateShortcut($_.FullName).TargetPath) } catch { }
            }
        }
    } catch { }

    try {
        $steamPath = (Get-ItemProperty -LiteralPath "HKCU:\Software\Valve\Steam" -ErrorAction Stop).SteamPath
        $userData = Join-Path $steamPath "userdata"
        if (Test-Path -LiteralPath $userData) {
            Get-ChildItem -LiteralPath $userData -Filter "localconfig.vdf" -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                $content = [IO.File]::ReadAllText($_.FullName)
                foreach ($match in [regex]::Matches($content, '(?i)[A-Z]:\\\\[^"\r\n]*?REPENTOGONLauncher\.exe')) {
                    Add-Candidate ($match.Value -replace '\\\\', '\')
                }
            }
        }
    } catch { }

}

if ($candidates.Count -eq 0) {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = [Windows.Forms.OpenFileDialog]::new()
    $dialog.Title = "Select REPENTOGONLauncher.exe"
    $dialog.Filter = "REPENTOGON Launcher|REPENTOGONLauncher.exe"
    $dialog.CheckFileExists = $true
    if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { throw "REPENTOGON Launcher was not selected." }
    Add-Candidate $dialog.FileName
}

$launcherExe = $candidates[0]
$launcherDir = Split-Path -Parent $launcherExe
$profileTarget = Join-Path $launcherDir "IsaacMultiplayerCompatibility"
Write-Host "REPENTOGON Launcher: $launcherExe"
Write-Host "Isaac directory: $gameRoot"

New-Item -ItemType Directory -Path $profileTarget -Force | Out-Null
Copy-Item -Path (Join-Path $profileSource "*") -Destination $profileTarget -Recurse -Force
Write-Host "IMC profile installed: $profileTarget"

$dllPath = Join-Path $gameRoot "Repentogon\zhlREPENTOGON.dll"
$exePath = Join-Path $gameRoot "Repentogon\isaac-ng.exe"
if ((Test-Path -LiteralPath $dllPath) -and (Test-Path -LiteralPath $exePath)) {
    $patchPresent =
        (Test-PatchedBytes $dllPath 0x1DDD30 ([byte[]](0xC3,0x90,0x90,0x90,0x90,0x90,0x90,0x90,0x90,0x90))) -and
        (Test-PatchedBytes $dllPath 0x2DB40 ([byte[]](0xC3,0x90))) -and
        (Test-PatchedBytes $dllPath 0x2DB60 ([byte[]](0xC3,0x90))) -and
        (Test-PatchedBytes $dllPath 0x2DB80 ([byte[]](0xC3,0x90))) -and
        (Test-PatchedBytes $dllPath 0x2DBE0 ([byte[]](0xC3,0x90))) -and
        (Test-PatchedBytes $dllPath 0x2F3455 ([byte[]](0x90,0x90,0x90,0x90,0x90,0x90,0x90))) -and
        (Test-PatchedBytes $exePath 0x4E9E65 ([byte[]](0x83,0xE8,0x02,0x90,0x90,0x83,0xE8,0x01,0x90,0x90,0x83,0xE8,0x01,0x90,0x90))) -and
        (Test-PatchedBytes $exePath 0x4E2370 ([byte[]](0xC3,0x8B,0xEC,0x83,0xEC,0x10,0x53,0x56,0x57,0xFF,0x15)))
    if ($patchPresent) {
        Write-Host "IMC Online patch is already installed."
        exit 0
    }
}

$running = Get-Process -Name "isaac-ng", "REPENTOGONLauncher" -ErrorAction SilentlyContinue
if ($running -and -not $Deferred) { throw "Close Isaac and REPENTOGON Launcher, then run IMC Online Patch.exe again." }
if ($running) {
    Write-Host "Isaac or REPENTOGON Launcher is running; patching is deferred until both processes close."
    do {
        Start-Sleep -Seconds 2
        $running = Get-Process -Name "isaac-ng", "REPENTOGONLauncher" -ErrorAction SilentlyContinue
    } while ($running)
}

if (-not (Test-Path -LiteralPath (Join-Path $gameRoot "Repentogon\zhlREPENTOGON.dll"))) {
    throw "IMC profile was installed to '$profileTarget', but the REPENTOGON runtime is absent. Use Update/Repair Installation in the official launcher, close it, and run IMC Online Patch.exe again."
}

& (Join-Path $profileTarget "patch_repentogon.ps1") apply -GameRoot $gameRoot
& (Join-Path $profileTarget "patch_repentogon.ps1") status -GameRoot $gameRoot

