# Builds the release: dist\RE4Access-<version>.zip (extract into the game
# folder) and dist\RE4Access-Setup-<version>.exe (Inno Setup installer).
# Both hold the same files, laid out as in the game folder:
#   dinput8.dll                      REFramework v1.5.9.1 (RE4 build), MIT
#   reframework\plugins\             speech plugin, Tolk, NVDA client, SAAPI
#   reframework\autorun\             the mod's Lua scripts
#   reframework\data\re4access_nav, re4access_routes   navigation data
#   RE4Access\                       user guide (md, html), licences
# Example: powershell -ExecutionPolicy Bypass -File scripts\package.ps1
param(
    [string]$Version = "",
    [switch]$SkipCheck,
    [switch]$NoInstaller
)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..").Path
if (-not $Version) { $Version = (Get-Content "$root\VERSION" -TotalCount 1).Trim() }
# The updater compares releases with the version the mod reports.
$luaVersion = [regex]::Match((Get-Content "$root\src\lua\re4access\version.lua" -Raw), 'return "([^"]+)"').Groups[1].Value
if ($luaVersion -ne $Version) { Write-Error "src\lua\re4access\version.lua says $luaVersion, VERSION says $Version" }

if (-not $SkipCheck) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\check.ps1"
    if ($LASTEXITCODE -ne 0) { Write-Error "Not packaged: the check failed." }
}

# REFramework: the build the mod is developed and tested with.
$refUrl = "https://github.com/praydog/REFramework/releases/download/v1.5.9.1/RE4.zip"
$refSha = "473C8E66589135CAED65DEEE4963DB4E2081E56C3348E4E090F5234EB9B822DA"
$refDir = "$root\third_party\downloads\v1.5.9.1\RE4"
if (-not (Test-Path "$refDir\dinput8.dll")) {
    New-Item -ItemType Directory -Force $refDir | Out-Null
    $zip = "$root\third_party\downloads\v1.5.9.1\RE4.zip"
    Invoke-WebRequest $refUrl -OutFile $zip
    Expand-Archive $zip -DestinationPath $refDir -Force
}
$sha = (Get-FileHash "$refDir\dinput8.dll" -Algorithm SHA256).Hash
if ($sha -ne $refSha) { Write-Error "REFramework dinput8.dll has an unexpected hash: $sha" }

$dll = "$root\build\Release\re4access_speech.dll"
if (-not (Test-Path $dll)) { Write-Error "Speech plugin not built: $dll" }

$dist = "$root\dist"
$stage = "$dist\stage"
# Old packages would end up in SHA256SUMS.txt.
Get-ChildItem $dist -File -ErrorAction SilentlyContinue | Remove-Item
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
$rf = "$stage\reframework"
$docs = "$stage\RE4Access"
New-Item -ItemType Directory -Force "$rf\plugins", "$rf\autorun\re4access", "$rf\data\re4access_nav", "$rf\data\re4access_routes", "$rf\data\re4access_sounds", "$docs\licenses" | Out-Null

Copy-Item "$refDir\dinput8.dll" $stage
Copy-Item $dll "$rf\plugins"
foreach ($f in "Tolk.dll", "nvdaControllerClient64.dll", "SAAPI64.dll") { Copy-Item "$root\third_party\tolk\$f" "$rf\plugins" }
Copy-Item "$root\src\lua\re4access_main.lua" "$rf\autorun"
# Files listed in scripts\dev_only.txt (the test hook) are left out of the player release.
$devOnly = @()
if (Test-Path "$PSScriptRoot\dev_only.txt") {
    $devOnly = @(Get-Content "$PSScriptRoot\dev_only.txt" | Where-Object { $_ -match "^src/lua/re4access/" } | ForEach-Object { Split-Path $_ -Leaf })
}
Copy-Item "$root\src\lua\re4access\*.lua" "$rf\autorun\re4access" -Exclude $devOnly
foreach ($f in $devOnly) { if (Test-Path "$rf\autorun\re4access\$f") { Write-Error "$f must not be released" } }
Copy-Item "$root\data\nav\*.json" "$rf\data\re4access_nav"
Copy-Item "$root\data\routes\*.json" "$rf\data\re4access_routes"
Copy-Item "$root\assets\sounds\*.wav" "$rf\data\re4access_sounds"

Copy-Item "$root\docs\USER_GUIDE.md", "$root\docs\USER_GUIDE.hu.md" $docs
& python "$root\tools\md2html.py" "$root\docs\USER_GUIDE.md" "$docs\USER_GUIDE.html" en
& python "$root\tools\md2html.py" "$root\docs\USER_GUIDE.hu.md" "$docs\USER_GUIDE.hu.html" hu
if ($LASTEXITCODE -ne 0) { Write-Error "User guide conversion failed" }
Copy-Item "$root\LICENSE" "$docs\LICENSE.txt"
Copy-Item "$root\third_party\reframework\LICENSE" "$docs\licenses\REFramework-LICENSE.txt"
Copy-Item "$root\assets\sounds\LICENSE-sounds.txt" "$docs\licenses\Sounds-LICENSE.txt"
Copy-Item "$root\third_party\tolk\LICENSE.txt" "$docs\licenses\Tolk-LICENSE.txt"
Copy-Item "$root\third_party\tolk\LICENSE-NVDA.txt" "$docs\licenses\NVDA-Controller-Client-LICENSE.txt"
Set-Content "$docs\VERSION.txt" "RE4 Access $Version`r`nREFramework v1.5.9.1 (RE4), dinput8.dll SHA-256 $refSha" -Encoding ascii

$zipOut = "$dist\RE4Access-$Version.zip"
if (Test-Path $zipOut) { Remove-Item $zipOut }
Compress-Archive -Path "$stage\*" -DestinationPath $zipOut
Write-Output "Zip: $zipOut"

if (-not $NoInstaller) {
    $iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $iscc) { Write-Error "Inno Setup 6 (ISCC.exe) not found; install it: winget install JRSoftware.InnoSetup" }
    & $iscc /Q "/DAppVersion=$Version" "/DStageDir=$stage" "/DOutDir=$dist" "$root\installer\re4access.iss"
    if ($LASTEXITCODE -ne 0) { Write-Error "Installer build failed" }
    Write-Output "Installer: $dist\RE4Access-Setup-$Version.exe"
}
Get-ChildItem $dist -File | Where-Object { $_.Name -ne "SHA256SUMS.txt" } | ForEach-Object { "{0}  {1}" -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash, $_.Name } |
    Set-Content "$dist\SHA256SUMS.txt" -Encoding ascii
