param([Parameter(Mandatory = $true)][string]$GameRoot)
$ErrorActionPreference = "Stop"
$running = Get-Process -Name "isaac-ng", "REPENTOGONLauncher" -ErrorAction SilentlyContinue
if ($running) { throw "Close Isaac and REPENTOGON Launcher before restoring REPENTOGON." }
& "$PSScriptRoot\patch_repentogon.ps1" restore -GameRoot $GameRoot
