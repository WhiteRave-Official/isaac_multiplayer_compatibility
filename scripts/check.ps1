$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot
$devRoot = Split-Path -Parent $repo
$lua = Join-Path $devRoot "tools\Lua\bin\lua.exe"

if (-not (Test-Path -LiteralPath $lua)) {
    throw "Lua executable not found: $lua"
}

$files = Get-ChildItem -LiteralPath $repo -Recurse -File -Filter "*.lua" |
    Where-Object { $_.FullName -notmatch "[\\/]\.git[\\/]" }

$failed = @()
foreach ($file in $files) {
    $escapedPath = $file.FullName.Replace("\", "\\")
    & $lua -e "assert(loadfile([[$escapedPath]]))"
    if ($LASTEXITCODE -ne 0) {
        $failed += $file.FullName
    }
}

if ($failed.Count -gt 0) {
    Write-Error ("Lua syntax check failed:" + [Environment]::NewLine + ($failed -join [Environment]::NewLine))
    exit 1
}

Write-Output "Lua syntax check passed: $($files.Count) files."