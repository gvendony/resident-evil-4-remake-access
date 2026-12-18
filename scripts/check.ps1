# Checks the mod before it is installed or committed:
#  1. builds the native plugin and the Lua tools (CMake, Release),
#  2. compiles every Lua file (syntax),
#  3. runs the test suite (tests/run.lua) against the REFramework mocks,
#  4. checks the JSON data files (routes, navigation meshes) parse.
# Exit code 0 only when everything passes.
# -NoBuild skips step 1 (used by the git pre-commit hook; the plugin build
# needs the Visual Studio tools). -Filter runs only tests whose name contains it.
param(
    [switch]$NoBuild,
    [string]$Filter = ""
)
# Native tools (git, luac) write warnings to stderr; exit codes decide.
$ErrorActionPreference = "Continue"
$root = (Resolve-Path "$PSScriptRoot\..").Path
$cmake = "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
$failed = @()

function Step($name) { Write-Output "== $name" }

if (-not $NoBuild) {
    Step "build"
    if (-not (Test-Path "$root\build\CMakeCache.txt")) { & $cmake -S $root -B "$root\build" | Out-Null }
    $out = & $cmake --build "$root\build" --config Release 2>&1
    if ($LASTEXITCODE -ne 0) {
        $out | Select-String -Pattern "error" | Select-Object -First 20 | ForEach-Object { Write-Output $_.Line }
        $failed += "build"
    } else { Write-Output "ok" }
}

$lua = "$root\build\Release\lua.exe"
$luac = "$root\build\Release\luac.exe"
if (-not (Test-Path $lua) -or -not (Test-Path $luac)) {
    Write-Output "Lua tools missing: run scripts\check.ps1 without -NoBuild once."
    exit 1
}

Step "lua syntax"
$scripts = @(Get-Item "$root\src\lua\re4access_main.lua") + @(Get-ChildItem "$root\src\lua\re4access" -Recurse -Filter *.lua) + @(Get-ChildItem "$root\tests\*.lua")
$bad = 0
foreach ($f in $scripts) {
    & $luac -p $f.FullName 2>&1 | ForEach-Object { Write-Output $_ }
    if ($LASTEXITCODE -ne 0) { $bad++ }
}
if ($bad -gt 0) { $failed += "syntax ($bad files)" } else { Write-Output "ok, $($scripts.Count) files" }

Step "tests"
$args2 = @("$root\tests\run.lua", $root)
if ($Filter) { $args2 += $Filter }
& $lua @args2 | ForEach-Object { Write-Output $_ }
if ($LASTEXITCODE -ne 0) { $failed += "tests" }

# Checks of local development tools, when present.
foreach ($local in Get-ChildItem "$root\tools\*\*\check.ps1" -ErrorAction SilentlyContinue) {
    Step "local tool: $($local.Directory.Name)"
    & powershell -NoProfile -ExecutionPolicy Bypass -File $local.FullName -Root $root | ForEach-Object { Write-Output $_ }
    if ($LASTEXITCODE -ne 0) { $failed += $local.Directory.Name }
}

Step "data files"
$badjson = 0
foreach ($f in @(Get-ChildItem "$root\data\routes\*.json" -ErrorAction SilentlyContinue) + @(Get-ChildItem "$root\data\nav\*.json" -ErrorAction SilentlyContinue)) {
    try { Get-Content $f.FullName -Raw | ConvertFrom-Json | Out-Null }
    catch { Write-Output "bad JSON: $($f.Name)"; $badjson++ }
}
if ($badjson -gt 0) { $failed += "data ($badjson files)" } else { Write-Output "ok" }

if ($failed.Count -gt 0) {
    Write-Output "CHECK FAILED: $($failed -join ', ')"
    exit 1
}
Write-Output "CHECK PASSED"
exit 0
