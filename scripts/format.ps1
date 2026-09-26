param(
    [switch]$Check
)

$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$devRoot = Split-Path -Parent $repo
$stylua = Join-Path $devRoot "tools\StyLua\stylua.exe"

if (-not (Test-Path -LiteralPath $stylua)) {
    throw "StyLua executable not found: $stylua"
}

$arguments = @("--config-path", (Join-Path $repo "stylua.toml"))
if ($Check) {
    $arguments += "--check"
}
$arguments += $repo

& $stylua @arguments
exit $LASTEXITCODE