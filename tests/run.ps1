# Runs the Mouse & Touch Support regression tests against a gen1recomp build.
# By default it uses the newest gen1recomp-*.love the launcher downloaded.
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1 -Engine D:\path\gen1recomp-0.4.9.love
param(
  [string]$Engine,
  [string]$Love = "C:\Program Files\LOVE\lovec.exe"
)
$ErrorActionPreference = "Stop"
$modDir = Split-Path -Parent $PSScriptRoot

if (-not $Engine) {
  $updates = Join-Path $env:APPDATA "pokemon-love2d\updates"
  $Engine = Get-ChildItem $updates -Filter "gen1recomp-*.love" |
    Sort-Object { [version]($_.BaseName -replace '^gen1recomp-', '') } |
    Select-Object -Last 1 -ExpandProperty FullName
  if (-not $Engine) {
    # the launcher may have cleaned the .love away: use the engine already unpacked for earlier runs
    $unpacked = Get-ChildItem (Join-Path $env:TEMP "mouse-control-tests") -Directory -Filter "gen1recomp-*" -ErrorAction SilentlyContinue |
      Sort-Object { [version]($_.Name -replace '^gen1recomp-', '') } | Select-Object -Last 1 -ExpandProperty FullName
    if ($unpacked) { Write-Host "No .love in $updates; using the unpacked engine $unpacked"; $Engine = $unpacked }
  }
  if (-not $Engine) { throw "No gen1recomp-*.love found in $updates. Pass -Engine." }
}
if (-not (Test-Path $Love)) { throw "LOVE not found at $Love. Pass -Love." }

$engineDir = $Engine
if ((Get-Item $Engine).PSIsContainer -eq $false) {
  $name = [IO.Path]::GetFileNameWithoutExtension($Engine)
  $engineDir = Join-Path $env:TEMP "mouse-control-tests\$name"
  if (-not (Test-Path (Join-Path $engineDir "src"))) {
    New-Item -ItemType Directory -Force $engineDir | Out-Null
    $zip = Join-Path $env:TEMP "mouse-control-tests\$name.zip"
    Copy-Item $Engine $zip -Force
    Expand-Archive $zip -DestinationPath $engineDir -Force
    Remove-Item $zip
  }
}

Write-Host "Engine: $Engine"
& $Love "$PSScriptRoot" "$engineDir" "$modDir"
exit $LASTEXITCODE
