# Release check for Mouse & Touch Support: all 11 games, automatic.
#   powershell -ExecutionPolicy Bypass -File tests\release.ps1
# Runs the regression suite, then the per-game check, writes tests\release_report.md
param([string]$Engine, [string]$Love = "C:\Program Files\LOVE\lovec.exe")
$ErrorActionPreference = "Stop"
$modDir = Split-Path -Parent $PSScriptRoot

# 1. regression suite (also unpacks the engine)
& powershell -ExecutionPolicy Bypass -File "$PSScriptRoot\run.ps1" @(if ($Engine) { "-Engine"; $Engine }) | Tee-Object -Variable suite | Select-Object -Last 1
$suiteOk = ($suite | Select-Object -Last 1) -match "failed 0$"
$suite | Where-Object { $_ -match "^AUDIT|^audit:" }

# 2. indexes of the engine for the drift checks
if (-not $Engine) {
  $Engine = Get-ChildItem (Join-Path $env:APPDATA "pokemon-love2d\updates") -Filter "gen1recomp-*.love" |
    Sort-Object { [version]($_.BaseName -replace '^gen1recomp-', '') } | Select-Object -Last 1 -ExpandProperty FullName
}
if (-not $Engine) {
  $Engine = Get-ChildItem (Join-Path $env:TEMP "mouse-control-tests") -Directory -Filter "gen1recomp-*" -ErrorAction SilentlyContinue |
    Sort-Object { [version]($_.Name -replace '^gen1recomp-', '') } | Select-Object -Last 1 -ExpandProperty FullName
}
$engineDir = if ((Get-Item $Engine).PSIsContainer) { $Engine } else { Join-Path $env:TEMP "mouse-control-tests\$([IO.Path]::GetFileNameWithoutExtension($Engine))" }
$idx = Join-Path $env:TEMP "mouse-control-tests\index"
New-Item -ItemType Directory -Force $idx | Out-Null
$root = (Resolve-Path $engineDir).Path
Get-ChildItem "$root\src" -Recurse -Filter *.lua | ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') } | Set-Content "$idx\engine_files.txt"
Get-ChildItem "$root\src" -Recurse -Filter *.lua | Select-String -Pattern 'Stack\.push\("([a-z_0-9]+)"' |
  ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique | Set-Content "$idx\engine_ids.txt"
Get-ChildItem $modDir -Filter *.lua | ForEach-Object Name | Set-Content "$idx\modfiles.txt"

# 3. click-zone audit (static) and the hand-check priority list
Get-ChildItem $modDir -Filter *.lua | Where-Object { $_.Name -notin @("main.lua","guard.lua","options_schema.lua","typing.lua") } |
  ForEach-Object Name | Set-Content (Join-Path $PSScriptRoot "audit_files.txt")
& $Love (Join-Path $PSScriptRoot "audit") "$modDir" "$engineDir" "$idx" | Where-Object { $_ -match '^- |^Static|^##' }

# 4. per-game check
& $Love "$PSScriptRoot\release" "$engineDir" "$modDir" "$idx" | Where-Object { $_ -notmatch '^\[game3' }
$relOk = ($LASTEXITCODE -eq 0)
Write-Host ""
if ($suiteOk -and $relOk) { Write-Host "RELEASE CHECK: AUTOMATIC PART OK" -ForegroundColor Green; exit 0 }
Write-Host "RELEASE CHECK: PROBLEMS FOUND (suite ok: $suiteOk, per-game ok: $relOk)" -ForegroundColor Red; exit 1
