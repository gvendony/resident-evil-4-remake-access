# Builds the tester package: the test bridge, the guard and the Python tools,
# for players who want to test and review the mod. Needs the normal mod of the
# same version installed first. Output: dist\RE4Access-Tester-<version>.zip
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..").Path
$version = (Get-Content "$root\VERSION" -TotalCount 1).Trim()
$guard = "$root\build\Release\re4access_guard.exe"
if (-not (Test-Path $guard)) { Write-Error "Build the guard first: scripts\check.ps1" }
$stage = "$root\dist\tester\RE4Access-Tester-$version"
if (Test-Path "$root\dist\tester") { Remove-Item "$root\dist\tester" -Recurse -Force }
$rf = "$stage\game\reframework\autorun\re4access"
New-Item -ItemType Directory -Force "$rf\qa", "$stage\tools\qa", "$stage\docs" | Out-Null
Copy-Item "$root\src\lua\re4access\qa\*.lua" "$rf\qa"
Copy-Item "$root\src\lua\re4access\local_features.lua" $rf
Copy-Item $guard "$stage\tools"
Get-ChildItem "$root\tools\qa" -Filter *.py | Copy-Item -Destination "$stage\tools\qa"
Copy-Item "$root\docs\qa\TESTER_GUIDE.md", "$root\docs\qa\TESTER_GUIDE.hu.md", "$root\docs\qa\README.hu.md" $stage
Copy-Item "$root\LICENSE" "$stage\LICENSE.txt"
# The Python client looks for the guard here.
$zip = "$root\dist\RE4Access-Tester-$version.zip"
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path $stage -DestinationPath $zip
Write-Output "Built $zip"
