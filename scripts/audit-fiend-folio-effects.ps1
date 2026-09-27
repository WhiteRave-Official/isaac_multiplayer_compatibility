param(
    [Parameter(Mandatory = $true)]
    [string]$FiendFolioRoot,
    [string]$Output
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($Output)) {
    $Output = Join-Path $PSScriptRoot "..\docs\fiend_folio_effect_suspects.csv"
}
$scriptRoot = Join-Path $FiendFolioRoot "ffscripts"
if (-not (Test-Path -LiteralPath $scriptRoot -PathType Container)) {
    throw "Fiend Folio ffscripts directory not found: $scriptRoot"
}

$effectCallbackPattern =
    "MC_(POST_EFFECT_INIT|POST_EFFECT_UPDATE|POST_EFFECT_RENDER|" +
    "PRE_EFFECT_RENDER|PRE_EFFECT_UPDATE|PRE_EFFECT_COLLISION)"
$effectSpawnPattern =
    "Isaac\.Spawn\s*\(\s*(EntityType\.ENTITY_EFFECT|1000)\s*,"
$particlePattern = "SpawnParticles\s*\("
$rngPattern =
    "math\.random|RandomVector\s*\(|(?<![A-Za-z])Random\s*\(|" +
    "RNG\s*\(\s*\)|GetDropRNG\s*\(|GetCollectibleRNG\s*\(|" +
    "GetTrinketRNG\s*\(|GetCollectibleRNG\s*\("
$renderPattern = "MC_(POST_RENDER|POST_EFFECT_RENDER|PRE_EFFECT_RENDER)"
$nativePattern =
    "EffectVariant\.(WISP|TINY_FLY|TINY_BUG|WALL_BUG|BEETLE|WORM|" +
    "BUTTERFLY|DUST_CLOUD|SMOKE_CLOUD|DARK_BALL_SMOKE_PARTICLE)|" +
    "1000\s*,\s*65"

$rows = foreach ($file in Get-ChildItem -LiteralPath $scriptRoot -Recurse -File -Filter "*.lua") {
    $content = [IO.File]::ReadAllText($file.FullName)
    $effectCallbacks = [regex]::Matches($content, $effectCallbackPattern).Count
    $effectSpawns = [regex]::Matches(
        $content,
        $effectSpawnPattern,
        [Text.RegularExpressions.RegexOptions]::Singleline
    ).Count
    $particles = [regex]::Matches($content, $particlePattern).Count

    if ($effectCallbacks -eq 0 -and $effectSpawns -eq 0 -and $particles -eq 0) {
        continue
    }

    $rngCalls = [regex]::Matches($content, $rngPattern).Count
    $renderCallbacks = [regex]::Matches($content, $renderPattern).Count
    $nativeRefs = [regex]::Matches($content, $nativePattern).Count

    $risk = if ($renderCallbacks -gt 0 -and $effectSpawns -gt 0 -and $rngCalls -gt 0) {
        "high-render"
    } elseif ($nativeRefs -gt 0) {
        "high-native"
    } elseif ($effectCallbacks -gt 0 -and $rngCalls -gt 0) {
        "medium-callback"
    } elseif ($effectSpawns -gt 0 -and $rngCalls -gt 0) {
        "medium-spawn"
    } else {
        "inventory"
    }

    [pscustomobject]@{
        Risk = $risk
        File = $file.FullName.Substring($scriptRoot.Length + 1).Replace("\", "/")
        EffectCallbacks = $effectCallbacks
        EffectSpawns = $effectSpawns
        SpawnParticles = $particles
        RNGCalls = $rngCalls
        RenderCallbacks = $renderCallbacks
        NativePersistentRefs = $nativeRefs
    }
}

$riskOrder = @{
    "high-render" = 0
    "high-native" = 1
    "medium-callback" = 2
    "medium-spawn" = 3
    "inventory" = 4
}
$rows = $rows | Sort-Object @{Expression = { $riskOrder[$_.Risk] }}, File

$outputPath = [IO.Path]::GetFullPath($Output)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($outputPath)) | Out-Null
$rows | Export-Csv -LiteralPath $outputPath -NoTypeInformation -Encoding UTF8

Write-Output "Effect audit rows: $($rows.Count)"
$rows | Group-Object Risk | Sort-Object Name | ForEach-Object {
    Write-Output "$($_.Name): $($_.Count)"
}
Write-Output "Output: $outputPath"