[CmdletBinding()]
param(
    [string]$MamePath,
    [string]$RomPath,
    [ValidateRange(1.01, 20.0)]
    [double]$LoadSpeed = 4.0,
    [switch]$SkipBuild,
    [switch]$Cassette,
    [string]$BinPath
)

$ErrorActionPreference = 'Stop'
$projectRoot = $PSScriptRoot

if (-not $MamePath) {
    $MamePath = $env:MC10_MAME
}
if (-not $MamePath) {
    $MamePath = 'E:\tools\mame0289-bin\mame.exe'
}
if (Test-Path -LiteralPath $MamePath -PathType Leaf) {
    $MamePath = (Resolve-Path -LiteralPath $MamePath).Path
} else {
    $mameCommand = Get-Command $MamePath -ErrorAction SilentlyContinue
    if (-not $mameCommand) {
        throw "MAME executable was not found: $MamePath. Set MC10_MAME or pass -MamePath."
    }
    $MamePath = $mameCommand.Source
}

$mameDirectory = Split-Path -Parent $MamePath
if (-not $RomPath) {
    $RomPath = $env:MC10_MAME_ROMPATH
}
if (-not $RomPath) {
    $romCandidates = @(
        'E:\projects\ladybug\web\docker\roms',
        (Join-Path $mameDirectory 'roms')
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Container }
    $RomPath = [string]::Join(';', $romCandidates)
}
if (-not $RomPath) {
    throw 'MAME ROM path was not found. Set MC10_MAME_ROMPATH or pass -RomPath.'
}

$luaScript = Join-Path $projectRoot 'scripts\mame-manual-play.lua'
if ($Cassette -and $BinPath) {
    throw '-BinPath applies to direct RAM loading.'
}
if (-not $Cassette -and -not $BinPath) {
    $BinPath = $env:MC10_MAME_GAME_BIN
}
$useExistingBinary = -not $Cassette -and $BinPath

if (-not $SkipBuild -and -not $useExistingBinary) {
    $linuxRoot = (& wsl.exe --exec wslpath -a -u $projectRoot).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $linuxRoot) {
        throw 'WSL could not resolve the project directory.'
    }
    & wsl.exe --cd $linuxRoot --exec bash "$linuxRoot/scripts/build.sh" build
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}
$arguments = @(
    'mc10',
    '-noreadconfig',
    '-skip_gameinfo',
    '-ramsize', '20K',
    '-rompath', $RomPath,
    '-autoboot_script', $luaScript,
    '-window'
)

if ($Cassette) {
    $cassettePath = Join-Path $projectRoot 'build\space-invaders.c10'
    if (-not (Test-Path -LiteralPath $cassettePath -PathType Leaf)) {
        throw "Game cassette was not found: $cassettePath. Run the build or omit -SkipBuild."
    }
    $mode = 'cassette'
    $speedText = $LoadSpeed.ToString('0.##', [Globalization.CultureInfo]::InvariantCulture)
    $arguments += @('-cass', $cassettePath, '-autoboot_delay', '2', '-speed', $speedText, '-throttle')
    Write-Host "Loading the MAME cassette at ${speedText}x until the game loop is ready, then 1x."
} else {
    if (-not $BinPath) {
        $BinPath = Join-Path $projectRoot 'build\space-invaders.bin'
    }
    if (-not (Test-Path -LiteralPath $BinPath -PathType Leaf)) {
        throw "Game binary was not found: $BinPath. Run the build or supply an existing binary with -BinPath."
    }
    $BinPath = (Resolve-Path -LiteralPath $BinPath).Path
    $mode = 'direct'
    $arguments += @('-autoboot_delay', '0', '-speed', '1', '-nothrottle')
    Write-Host "Loading $BinPath directly into MC-10 RAM."
}

Write-Host 'Press Enter to start play from the calibration demo. A/D move, Space fires or restarts.'
$previousMode = $env:MC10_MAME_MANUAL_MODE
$previousBin = $env:MC10_MAME_GAME_BIN
try {
    $env:MC10_MAME_MANUAL_MODE = $mode
    $env:MC10_MAME_GAME_BIN = $BinPath
    & $MamePath @arguments
} finally {
    $env:MC10_MAME_MANUAL_MODE = $previousMode
    $env:MC10_MAME_GAME_BIN = $previousBin
}
exit $LASTEXITCODE
