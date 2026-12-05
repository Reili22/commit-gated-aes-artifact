$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $env:VIVADO_DIR) { throw 'Set VIVADO_DIR to the Vivado 2022.2 install directory' }
$stageRoot = if ($env:VIVADO_WORK) { $env:VIVADO_WORK } else { Join-Path $env:TEMP 'vivwork' }
$stage = Join-Path $stageRoot 'kv260_release_probe_src'
$stageBuild = Join-Path $stage 'build\kv260_release_probe'
$repoBuild = Join-Path $repo 'build\kv260_release_probe'

New-Item -ItemType Directory -Force -Path (Join-Path $stage 'rtl'), (Join-Path $stage 'scripts\kv260') | Out-Null
Copy-Item -Force (Join-Path $repo 'rtl\aes_sbox.v'), (Join-Path $repo 'rtl\aes_round.v'), (Join-Path $repo 'rtl\aes_mt_engine.v'), (Join-Path $repo 'rtl\kv260_release_probe.v') (Join-Path $stage 'rtl')
Copy-Item -Force (Join-Path $repo 'scripts\kv260\build_release_probe.tcl') (Join-Path $stage 'scripts\kv260')

Push-Location $stage
try {
  & (Join-Path $env:VIVADO_DIR 'bin\vivado.bat') -mode batch -source scripts/kv260/build_release_probe.tcl
  if ($LASTEXITCODE -ne 0) { throw "Vivado failed with exit code $LASTEXITCODE" }
} finally {
  Pop-Location
}
New-Item -ItemType Directory -Force -Path $repoBuild | Out-Null
Copy-Item -Recurse -Force (Join-Path $stageBuild '*') $repoBuild
Write-Host "KV260 artifacts copied to $repoBuild"
