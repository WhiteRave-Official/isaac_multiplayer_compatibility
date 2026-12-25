param(
    [ValidateSet("apply", "restore", "status")]
    [string]$Action = "status",
    [Parameter(Mandatory = $true)]
    [string]$GameRoot
)

$ErrorActionPreference = "Stop"
$DllOriginalHash = "366665d6f770ecde06ac774444075f52ffe4416706e30835da966ff8ce94d031"
$DllPatchedHash = "7cc093322280466f84ca258b02e6e49131a08779c80e177242ce79051a9cd246"
$ExeOriginalHash = "ceb598b4e5e03dabbd2da6ea322a9aa6ffc66fcc377aeea4391f008403b7faa4"
$ExePatchedHash = "5452d0c4d8cd05296f16667c5bd56caed58fca2abefcc985ff75d8a7244f37c8"

function Convert-Hex([string]$Hex) {
    $clean = $Hex -replace "\s", ""
    $bytes = New-Object byte[] ($clean.Length / 2)
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bytes[$i] = [Convert]::ToByte($clean.Substring($i * 2, 2), 16)
    }
    return $bytes
}

function Get-BytesHash([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace("-", "").ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Assert-Bytes([byte[]]$Data, [int]$Offset, [byte[]]$Expected, [string]$Label) {
    for ($i = 0; $i -lt $Expected.Length; $i++) {
        if ($Data[$Offset + $i] -ne $Expected[$i]) {
            throw "Unexpected bytes for $Label at 0x$($Offset.ToString('X'))."
        }
    }
}

function Set-Bytes([byte[]]$Data, [int]$Offset, [byte[]]$Replacement) {
    [Array]::Copy($Replacement, 0, $Data, $Offset, $Replacement.Length)
}

function Find-Pattern([byte[]]$Data, [byte[]]$Pattern, [string]$Label) {
    $matches = [Collections.Generic.List[int]]::new()
    for ($i = 0; $i -le $Data.Length - $Pattern.Length; $i++) {
        if ($Data[$i] -ne $Pattern[0]) { continue }
        $equal = $true
        for ($j = 1; $j -lt $Pattern.Length; $j++) {
            if ($Data[$i + $j] -ne $Pattern[$j]) { $equal = $false; break }
        }
        if ($equal) { $matches.Add($i) }
    }
    if ($matches.Count -ne 1) { throw "Expected exactly one $Label pattern, found $($matches.Count)." }
    return $matches[0]
}

function Save-Result([string]$Label, [string]$Target, [string]$Backup, [string]$PatchedCopy, [byte[]]$Original, [byte[]]$Result, [string]$OriginalHash, [string]$PatchedHash) {
    if ((Get-BytesHash $Result) -ne $PatchedHash) { throw "$Label generated hash is not verified." }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Backup),(Split-Path -Parent $PatchedCopy) -Force | Out-Null
    if (Test-Path -LiteralPath $Backup) {
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Backup).Hash.ToLowerInvariant() -ne $OriginalHash) { throw "$Label backup is invalid." }
    } else {
        [IO.File]::WriteAllBytes($Backup, $Original)
    }
    [IO.File]::WriteAllBytes($PatchedCopy, $Result)
    [IO.File]::WriteAllBytes($Target, $Result)
    Write-Host "${Label}: patch enabled"
}

$game = [IO.Path]::GetFullPath($GameRoot)
$rgon = Join-Path $game "Repentogon"
$dll = Join-Path $rgon "zhlREPENTOGON.dll"
$exe = Join-Path $rgon "isaac-ng.exe"
$dllBackup = Join-Path $PSScriptRoot "backup\zhlREPENTOGON.1.1.3a.original.dll"
$exeBackup = Join-Path $PSScriptRoot "backup\isaac-ng.J273.original.exe"
$dllPatched = Join-Path $PSScriptRoot "patched\zhlREPENTOGON.1.1.3a.multiplayer.dll"
$exePatched = Join-Path $PSScriptRoot "patched\isaac-ng.J273.multiplayer.exe"

if (-not (Test-Path -LiteralPath $dll) -or -not (Test-Path -LiteralPath $exe)) {
    throw "REPENTOGON installation was not found under: $rgon"
}

if ($Action -eq "status") {
    $dllHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $dll).Hash.ToLowerInvariant()
    $exeHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash.ToLowerInvariant()
    $dllStatus = if ($dllHash -eq $DllOriginalHash) { "original" } elseif ($dllHash -eq $DllPatchedHash) { "multiplayer-patched" } else { "unknown:$dllHash" }
    $exeStatus = if ($exeHash -eq $ExeOriginalHash) { "original" } elseif ($exeHash -eq $ExePatchedHash) { "multiplayer-patched" } else { "unknown:$exeHash" }
    Write-Host "dll=$dllStatus"
    Write-Host "exe=$exeStatus"
    exit 0
}

if ($Action -eq "restore") {
    foreach ($entry in @(
        @("REPENTOGON DLL", $dll, $dllBackup, $DllOriginalHash, $DllPatchedHash),
        @("REPENTOGON J273 executable", $exe, $exeBackup, $ExeOriginalHash, $ExePatchedHash)
    )) {
        $label, $target, $backup, $originalHash, $patchedHash = $entry
        $current = (Get-FileHash -Algorithm SHA256 -LiteralPath $target).Hash.ToLowerInvariant()
        if ($current -eq $originalHash) { Write-Host "${label}: already original"; continue }
        if ($current -ne $patchedHash) { throw "$label is an unknown build; refusing to overwrite it." }
        if (-not (Test-Path -LiteralPath $backup)) { throw "$label backup was not found." }
        if ((Get-FileHash -Algorithm SHA256 -LiteralPath $backup).Hash.ToLowerInvariant() -ne $originalHash) { throw "$label backup is invalid." }
        Copy-Item -LiteralPath $backup -Destination $target -Force
        Write-Host "${label}: original restored"
    }
    exit 0
}

$dllData = [IO.File]::ReadAllBytes($dll)
$dllHash = Get-BytesHash $dllData
if ($dllHash -eq $DllPatchedHash) {
    Write-Host "REPENTOGON DLL: already patched"
} elseif ($dllHash -eq $DllOriginalHash) {
    $dllResult = [byte[]]$dllData.Clone()
    $patches = @(
        @(0x1DDD30, "e8 0b 00 00 00 e9 26 f7 ff ff", "c3 90 90 90 90 90 90 90 90 90", "online menu selection lock"),
        @(0x2DB40, "6a 00", "c3 90", "online warning render hook"),
        @(0x2DB60, "6a 00", "c3 90", "daily multiplayer render hook"),
        @(0x2DB80, "6a 00", "c3 90", "join lobby blocker hook"),
        @(0x2DBE0, "6a 00", "c3 90", "local modded online status hook"),
        @(0x2F3455, "c7 42 40 01 00 00 00", "90 90 90 90 90 90 90", "forced Online menu redirect")
    )
    foreach ($patch in $patches) {
        $offset = [int]$patch[0]; $expected = Convert-Hex $patch[1]; $replacement = Convert-Hex $patch[2]
        Assert-Bytes $dllResult $offset $expected $patch[3]
        Set-Bytes $dllResult $offset $replacement
    }
    Save-Result "REPENTOGON DLL" $dll $dllBackup $dllPatched $dllData $dllResult $DllOriginalHash $DllPatchedHash
} else { throw "REPENTOGON DLL is unsupported: $dllHash" }

$exeData = [IO.File]::ReadAllBytes($exe)
$exeHash = Get-BytesHash $exeData
if ($exeHash -eq $ExePatchedHash) {
    Write-Host "REPENTOGON J273 executable: already patched"
} elseif ($exeHash -eq $ExeOriginalHash) {
    $exeResult = [byte[]]$exeData.Clone()
    $patterns = @(
        @("83 E8 02 74 2A 83 E8 01 74 1E 83 E8 01 74 12 32 C0 8B 4D F4 64 89 0D 00 00 00 00", "83 E8 02 90 90 83 E8 01 90 90 83 E8 01 90 90 32 C0 8B 4D F4 64 89 0D 00 00 00 00", "vanilla modded Online restriction"),
        @("55 8B EC 83 EC 10 53 56 57 FF 15", "C3 8B EC 83 EC 10 53 56 57 FF 15", "Online analytics routine")
    )
    foreach ($pattern in $patterns) {
        $expected = Convert-Hex $pattern[0]; $replacement = Convert-Hex $pattern[1]
        $offset = Find-Pattern $exeResult $expected $pattern[2]
        Set-Bytes $exeResult $offset $replacement
    }
    Save-Result "REPENTOGON J273 executable" $exe $exeBackup $exePatched $exeData $exeResult $ExeOriginalHash $ExePatchedHash
} else { throw "REPENTOGON J273 executable is unsupported: $exeHash" }
