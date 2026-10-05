param(
    [string]$GameRoot = 'D:\SteamLibrary\steamapps\common\The Binding of Isaac Rebirth'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$backup = Join-Path $repo 'build\lobby-character-test\backup'
$root = Join-Path $GameRoot 'Repentogon\zhlIMC.dll'
$profile = Join-Path $GameRoot 'REPENTOGONLauncher\IsaacMultiplayerCompatibility\zhlIMC.dll'
$marker = Join-Path $GameRoot 'Repentogon\imc_online_lobby_characters.test'
$rootBackup = Join-Path $backup 'game-zhlIMC.dll'
$profileBackup = Join-Path $backup 'profile-zhlIMC.dll'
$testHash = '8BB72400CE09910E26D98E713C5FECFCBC1D58AAD4B483E1E04C362280CCFDB8'
$stableHash = '2CD9207FBE57E8F1171598D560719528DE3E0A43720BCC3A18D7969400FFA59D'

if (Get-Process isaac-ng, REPENTOGONLauncher -ErrorAction SilentlyContinue) {
    throw 'Close Isaac and REPENTOGONLauncher before restoring the DLL.'
}
foreach ($path in @($rootBackup, $profileBackup)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing backup: $path" }
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $stableHash) {
        throw "Backup hash mismatch: $path"
    }
}
foreach ($path in @($root, $profile)) {
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $testHash) {
        throw "Installed DLL is not the known test build: $path"
    }
}

Copy-Item -LiteralPath $rootBackup -Destination $root -Force
Copy-Item -LiteralPath $profileBackup -Destination $profile -Force
if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker -Force }
Write-Output 'Stable IMC DLL restored in game and launcher profile.'
