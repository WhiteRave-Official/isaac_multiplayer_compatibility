param(
    [string]$RepentogonSource = "D:\IsaacModding\tools\REPENTOGON-SDK",
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$sdkBuild = Join-Path $repo "build\repentogon-sdk"
$nativeBuild = Join-Path $repo "build\native"

function Invoke-Checked([scriptblock]$Command, [string]$Step) {
    & $Command
    if ($LASTEXITCODE -ne 0) {
        throw "$Step failed with exit code $LASTEXITCODE."
    }
}

Invoke-Checked { cmake -S $RepentogonSource -B $sdkBuild -A Win32 } "REPENTOGON configure"
Invoke-Checked { cmake --build $sdkBuild --config $Configuration --target libzhl Lua5.3.3r } "REPENTOGON dependencies build"
Invoke-Checked {
    cmake -S (Join-Path $repo "native") -B $nativeBuild -A Win32 `
        "-DREPENTOGON_SOURCE=$RepentogonSource" `
        "-DREPENTOGON_BUILD=$sdkBuild"
} "IMC native configure"
Invoke-Checked { cmake --build $nativeBuild --config $Configuration --target zhlIMC } "IMC native build"

$dll = Join-Path $nativeBuild "bin\$Configuration\zhlIMC.dll"
if (-not (Test-Path -LiteralPath $dll)) {
    throw "Native build completed without expected output: $dll"
}
Write-Output $dll
