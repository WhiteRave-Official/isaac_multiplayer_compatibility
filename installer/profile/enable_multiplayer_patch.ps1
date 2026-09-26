param([string]$GameRoot)
$ErrorActionPreference = "Stop"

Write-Host "[IMC] Searching for The Binding of Isaac Rebirth and REPENTOGON..."

function Resolve-GameRoot([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $expanded = [Environment]::ExpandEnvironmentVariables($Path.Trim('"'))
    if (Test-Path -LiteralPath $expanded -PathType Leaf) { $expanded = Split-Path -Parent $expanded }
    if (-not (Test-Path -LiteralPath $expanded -PathType Container)) { return $null }
    $expanded = [IO.Path]::GetFullPath($expanded)
    if ((Test-Path -LiteralPath (Join-Path $expanded "isaac-ng.exe")) -and
        (Test-Path -LiteralPath (Join-Path $expanded "Repentogon\zhlREPENTOGON.dll")) -and
        (Test-Path -LiteralPath (Join-Path $expanded "Repentogon\isaac-ng.exe"))) {
        return $expanded
    }
    return $null
}

$candidates = [Collections.Generic.List[string]]::new()
function Add-Candidate([string]$Path) {
    $resolved = Resolve-GameRoot $Path
    if ($resolved -and -not $candidates.Contains($resolved)) { $candidates.Add($resolved) }
}

Write-Host "[IMC] Checking explicit and local installation paths..."
Add-Candidate $GameRoot
Add-Candidate (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
Add-Candidate "C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth"
Add-Candidate "C:\Program Files\Steam\steamapps\common\The Binding of Isaac Rebirth"

try {
    $steamPath = (Get-ItemProperty -LiteralPath "HKCU:\Software\Valve\Steam" -ErrorAction Stop).SteamPath
    Add-Candidate (Join-Path $steamPath "steamapps\common\The Binding of Isaac Rebirth")
    $librariesFile = Join-Path $steamPath "steamapps\libraryfolders.vdf"
    if (Test-Path -LiteralPath $librariesFile) {
        $content = [IO.File]::ReadAllText($librariesFile)
        foreach ($match in [regex]::Matches($content, '(?im)^\s*"path"\s*"([^"]+)"')) {
            $library = $match.Groups[1].Value -replace '\\\\', '\'
            Add-Candidate (Join-Path $library "steamapps\common\The Binding of Isaac Rebirth")
        }
    }
} catch { }

if ($candidates.Count -eq 0) {
    Write-Host "[IMC] Automatic detection failed. Select the game folder in the dialog."
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = [Windows.Forms.FolderBrowserDialog]::new()
    $dialog.Description = "Select the The Binding of Isaac Rebirth folder"
    $dialog.ShowNewFolderButton = $false
    $owner = [Windows.Forms.Form]::new()
    $owner.Text = "Isaac Multiplayer Compatibility"
    $owner.ShowInTaskbar = $false
    $owner.TopMost = $true
    $owner.Opacity = 0
    try {
        $owner.Show()
        $owner.Activate()
        if ($dialog.ShowDialog($owner) -ne [Windows.Forms.DialogResult]::OK) {
            throw "Isaac directory was not selected."
        }
        Add-Candidate $dialog.SelectedPath
    } finally {
        $owner.Close()
        $owner.Dispose()
        $dialog.Dispose()
    }
}

if ($candidates.Count -eq 0) {
    throw "Could not find a valid Isaac installation with REPENTOGON."
}

Write-Host "[IMC] Installation detection completed."
$GameRoot = $candidates[0]
Write-Host "Isaac directory: $GameRoot"

$running = Get-Process -Name "isaac-ng", "REPENTOGONLauncher" -ErrorAction SilentlyContinue
if ($running) { throw "Close Isaac and REPENTOGON Launcher before applying the multiplayer patch." }
Write-Host "[IMC] Applying verified REPENTOGON patch..."
& "$PSScriptRoot\patch_repentogon.ps1" apply -GameRoot $GameRoot
& "$PSScriptRoot\patch_repentogon.ps1" status -GameRoot $GameRoot