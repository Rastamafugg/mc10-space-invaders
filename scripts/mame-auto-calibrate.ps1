param(
    [string]$Mame = $env:MC10_MAME_TIMING,
    [string]$RomPath = $env:MC10_MAME_ROMPATH,
    [int]$Seconds = 180
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$build = Join-Path $root "build"
$cassette = Join-Path $build "space-invaders.c10"
$script = Join-Path $root "scripts\mame-auto-calibrate.lua"
$snapshots = Join-Path $build "mame-snapshots"

if ([string]::IsNullOrWhiteSpace($Mame)) {
    $Mame = "mame"
}

if (-not (Test-Path -LiteralPath $cassette)) {
    & bash (Join-Path $root "scripts\build.sh") build
    if ($LASTEXITCODE -ne 0) {
        throw "Space Invaders cassette build failed"
    }
}

if (-not (Test-Path -LiteralPath $script)) {
    throw "Calibration script is missing: $script"
}

New-Item -ItemType Directory -Force -Path $snapshots | Out-Null
Write-Host "MC-10 automatic calibration requires a MAME binary built with:"
Write-Host "  patches/mame0289-mc10-fs-write-probe.patch"
Write-Host "MAME: $Mame"

$mameArguments = @(
    "mc10",
    "-ramsize", "20K",
    "-cass", $cassette,
    "-autoboot_delay", "2",
    "-autoboot_script", $script,
    "-snapshot_directory", $snapshots,
    "-noreadconfig",
    "-window",
    "-nomaximize",
    "-nothrottle",
    "-seconds_to_run", "$Seconds"
)

if (-not [string]::IsNullOrWhiteSpace($RomPath)) {
    $mameArguments = @("mc10", "-rompath", $RomPath) + $mameArguments[1..($mameArguments.Count - 1)]
}

Push-Location $root
try {
    & $Mame @mameArguments
    if ($LASTEXITCODE -ne 0) {
        throw "MAME automatic calibration failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

$result = Join-Path $build "mame-auto-calibration.json"
if (Test-Path -LiteralPath $result) {
    Write-Host "Calibration result: $result"
    Get-Content -LiteralPath $result
}
else {
    throw "MAME exited without writing $result"
}
