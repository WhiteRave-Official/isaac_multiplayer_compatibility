$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repo "installer\bootstrap\imc_online_patch_setup.cs"
$output = Join-Path $repo "IMC Online Patch.exe"
$helperSource = Join-Path $repo "installer\profile\imc_patch_helper.cs"
$helperOutput = Join-Path $repo "installer\profile\imc_patch_helper.exe"
$csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path -LiteralPath $csc)) {
    throw "The .NET Framework C# compiler was not found: $csc"
}

& $csc /nologo /target:exe /platform:anycpu /optimize+ /out:"$helperOutput" /reference:System.dll /reference:System.Core.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "$helperSource"
if ($LASTEXITCODE -ne 0) {
    throw "IMC helper compilation failed."
}

& $csc /nologo /target:exe /platform:anycpu /optimize+ /out:"$output" /reference:System.dll /reference:System.Core.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "$source"
if ($LASTEXITCODE -ne 0) {
    throw "IMC Online Patch compilation failed."
}

Write-Output "Built: $output"
Write-Output "SHA-256: $((Get-FileHash -Algorithm SHA256 -LiteralPath $output).Hash)"
Write-Output "Helper: $helperOutput"
Write-Output "Helper SHA-256: $((Get-FileHash -Algorithm SHA256 -LiteralPath $helperOutput).Hash)"
