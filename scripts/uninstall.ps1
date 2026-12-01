# Removes RE4 Access files from the game folder. Keeps REFramework unless -RemoveREFramework is given.
param(
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4 Chainsaw Demo",
    [switch]$RemoveREFramework
)
$ErrorActionPreference = "Stop"
if (Get-Process -Name re4demo, re4 -ErrorAction SilentlyContinue) {
    Write-Error "The game is running. Close it first."
}
$rf = "$GameDir\reframework"
foreach ($f in "plugins\re4access_speech.dll", "plugins\Tolk.dll", "plugins\nvdaControllerClient64.dll", "plugins\SAAPI64.dll", "autorun\re4access_main.lua", "autorun\re4access_probe.lua") {
    Remove-Item "$rf\$f" -ErrorAction SilentlyContinue
}
Remove-Item "$rf\autorun\re4access" -Recurse -ErrorAction SilentlyContinue
if ($RemoveREFramework) {
    Remove-Item "$GameDir\dinput8.dll" -ErrorAction SilentlyContinue
    Write-Output "REFramework dinput8.dll removed. The reframework folder and logs were kept."
}
Write-Output "RE4 Access removed."
