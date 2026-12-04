$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$build = Join-Path $repo 'build\kv260_release_probe'
$xsa = Join-Path $build 'kv260_release_probe.xsa'
$init = Join-Path $build 'psu_init.tcl'
$stage = 'C:\vivwork\kv260_release_probe_src'
$stageBuild = Join-Path $stage 'build\kv260_release_probe'

if (-not (Test-Path $xsa)) { throw "Missing $xsa; run scripts\kv260\run_build.ps1 first" }
tar -xf $xsa -C $build psu_init.tcl
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'scripts\kv260'), $stageBuild | Out-Null
Copy-Item -Force (Join-Path $repo 'scripts\kv260\init_ps.tcl'), (Join-Path $repo 'scripts\kv260\read_release_probe.tcl') (Join-Path $stage 'scripts\kv260')
Copy-Item -Force (Join-Path $build 'kv260_release_probe.bit'), (Join-Path $build 'kv260_release_probe.ltx'), $xsa, $init $stageBuild
& 'D:\Xilinx\Vitis\2022.2\bin\xsct.bat' (Join-Path $stage 'scripts\kv260\init_ps.tcl') $stage
if ($LASTEXITCODE -ne 0) { throw "PS initialization failed with exit code $LASTEXITCODE" }
Push-Location $stage
try {
  & 'D:\Xilinx\Vivado\2022.2\bin\vivado.bat' -mode batch -source scripts/kv260/read_release_probe.tcl
} finally {
  Pop-Location
}
if ($LASTEXITCODE -ne 0) { throw "Programming/readout failed with exit code $LASTEXITCODE" }
Copy-Item -Force (Join-Path $stage 'results\kv260_board_release.csv') (Join-Path $repo 'results\kv260_board_release.csv')
