# Copies the mod's runtime files into the game's mods folder, so the game
# runs this checkout. Only this mod's own folder is touched.
#   powershell -ExecutionPolicy Bypass -File tests\install.ps1
$ErrorActionPreference = "Stop"
$modDir = Split-Path -Parent $PSScriptRoot
$target = Join-Path $env:APPDATA "pokemon-love2d\mods\mouse_touch_support"
New-Item -ItemType Directory -Force $target | Out-Null
Get-ChildItem $modDir -File | Where-Object { $_.Extension -eq ".lua" -or $_.Name -eq "manifest.json" } |
  ForEach-Object { Copy-Item $_.FullName (Join-Path $target $_.Name) -Force }
$v = (Get-Content (Join-Path $target "manifest.json") -Raw | ConvertFrom-Json).version
Write-Host "Installed Mouse & Touch Support $v into $target. Restart the game."
