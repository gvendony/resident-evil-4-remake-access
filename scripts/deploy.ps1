# Copies the mod's own files into the game folder. Never touches game files.
# While the game runs, only Lua scripts are copied and the mod reloads them
# itself (it watches reframework/data/re4access_reload.txt). The native plugin
# can only be replaced while the game is closed.
param(
    # The full game; the demo is "...\RESIDENT EVIL 4  BIOHAZARD RE4 Chainsaw Demo".
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4",
    [string]$BuildDir = "$PSScriptRoot\..\build\Release"
)
$ErrorActionPreference = "Stop"
$root = Resolve-Path "$PSScriptRoot\.."

if (-not (Test-Path "$GameDir\dinput8.dll")) {
    Write-Error "REFramework (dinput8.dll) is not installed in $GameDir"
}

# Refuse to deploy scripts with syntax errors.
# The same compiler as scripts\check.ps1; without it nothing is deployed.
$luac = "$root\build\Release\luac.exe"
if (-not (Test-Path $luac)) { Write-Error "Lua syntax checker missing: $luac. Run scripts\check.ps1 once." }
$scripts = @(Get-Item "$root\src\lua\re4access_main.lua") + @(Get-ChildItem "$root\src\lua\re4access" -Recurse -Filter *.lua)
foreach ($f in $scripts) {
    & $luac -p $f.FullName
    if ($LASTEXITCODE -ne 0) { Write-Error "Lua syntax error in $($f.Name)" }
}

$running = [bool](Get-Process -Name re4demo, re4 -ErrorAction SilentlyContinue)
$rf = "$GameDir\reframework"
New-Item -ItemType Directory -Force "$rf\plugins", "$rf\autorun\re4access", "$rf\data", "$rf\data\re4access_routes", "$rf\data\re4access_sounds" | Out-Null

if ($running) {
    Write-Output "Game is running: copying Lua scripts only (plugin unchanged)."
} else {
    Copy-Item "$BuildDir\re4access_speech.dll" "$rf\plugins" -Force
    foreach ($f in "Tolk.dll", "nvdaControllerClient64.dll", "SAAPI64.dll") {
        Copy-Item "$root\third_party\tolk\$f" "$rf\plugins" -Force
    }
}
Copy-Item "$root\src\lua\re4access_main.lua" "$rf\autorun" -Force
Copy-Item "$root\src\lua\re4access\*.lua" "$rf\autorun\re4access" -Force
# Subfolders (local development parts; not in the public repository).
foreach ($d in Get-ChildItem "$root\src\lua\re4access" -Directory) {
    New-Item -ItemType Directory -Force "$rf\autorun\re4access\$($d.Name)" | Out-Null
    Copy-Item "$($d.FullName)\*.lua" "$rf\autorun\re4access\$($d.Name)" -Force
}
Remove-Item "$rf\autorun\re4access_probe.lua" -ErrorAction SilentlyContinue
# Recorded routes shipped with the mod.
Copy-Item "$root\data\routes\*.json" "$rf\data\re4access_routes" -Force -ErrorAction SilentlyContinue
# Sound files (CC0, see assets/sounds/LICENSE-sounds.txt) replace the generated cues of the same name.
Copy-Item "$root\assets\sounds\*.wav" "$rf\data\re4access_sounds" -Force -ErrorAction SilentlyContinue
# Navigation meshes exported from the game files (tools/aimap_export).
New-Item -ItemType Directory -Force "$rf\data\re4access_nav" | Out-Null
Copy-Item "$root\data\nav\*.json" "$rf\data\re4access_nav" -Force -ErrorAction SilentlyContinue

# Tell a running game to reload the scripts.
Set-Content -Path "$rf\data\re4access_reload.txt" -Value (Get-Date -Format o) -Encoding ascii
Write-Output "Deployed RE4 Access to $GameDir"
