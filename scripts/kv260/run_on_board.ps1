$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$build = Join-Path $repo 'build\kv260_release_probe'
$xsa = Join-Path $build 'kv260_release_probe.xsa'
$init = Join-Path $build 'psu_init.tcl'
if (-not $env:VIVADO_DIR) { throw 'Set VIVADO_DIR to the Vivado 2022.2 install directory' }
$stageRoot = if ($env:VIVADO_WORK) { $env:VIVADO_WORK } else { Join-Path $env:TEMP 'vivwork' }
$stage = Join-Path $stageRoot 'kv260_release_probe_src'
if (-not $env:VITIS_DIR) { throw 'Set VITIS_DIR to the Vitis 2022.2 install directory' }
$stageBuild = Join-Path $stage 'build\kv260_release_probe'

if (-not (Test-Path $xsa)) { throw "Missing $xsa; run scripts\kv260\run_build.ps1 first" }
tar -xf $xsa -C $build psu_init.tcl
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'scripts\kv260'), $stageBuild | Out-Null
Copy-Item -Force (Join-Path $repo 'scripts\kv260\init_ps.tcl'), (Join-Path $repo 'scripts\kv260\read_release_probe.tcl') (Join-Path $stage 'scripts\kv260')
Copy-Item -Force (Join-Path $build 'kv260_release_probe.bit'), (Join-Path $build 'kv260_release_probe.ltx'), $xsa, $init $stageBuild
& (Join-Path $env:VITIS_DIR 'bin\xsct.bat') (Join-Path $stage 'scripts\kv260\init_ps.tcl') $stage
if ($LASTEXITCODE -ne 0) { throw "PS initialization failed with exit code $LASTEXITCODE" }
Push-Location $stage
try {
  & (Join-Path $env:VIVADO_DIR 'bin\vivado.bat') -mode batch -source scripts/kv260/read_release_probe.tcl
} finally {
  Pop-Location
}
if ($LASTEXITCODE -ne 0) { throw "Programming/readout failed with exit code $LASTEXITCODE" }
Copy-Item -Force (Join-Path $stage 'results\kv260_board_release.csv') (Join-Path $repo 'results\kv260_board_release.csv')
