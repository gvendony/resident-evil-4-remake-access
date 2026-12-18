# Run by scripts\check.ps1: the guard's decision logic, its behaviour under
# simulated faults (dry run), and one real release of an unused key (F24).
param([string]$Root)
$guard = "$Root\build\Release\re4access_guard.exe"
if (-not (Test-Path $guard)) { Write-Output "guard not built, skipped"; exit 0 }
& $guard --selftest
if ($LASTEXITCODE -ne 0) { exit 1 }
& python "$PSScriptRoot\e2e.py" $guard
if ($LASTEXITCODE -ne 0) { exit 1 }
& $guard --probe
exit $LASTEXITCODE
