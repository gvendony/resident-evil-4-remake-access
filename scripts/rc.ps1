# Development helper: sends commands to the mod's remote control
# (src/lua/re4access/remote.lua), brings the game to the front so they run,
# waits, then takes a screenshot through drive.ps1.
# Example: rc.ps1 -Commands "hold W 2000;pos" -WaitMs 2600 -Shot C:\tmp\a.png
param(
    [string]$Commands,
    [int]$WaitMs = 1500,
    [string]$Shot = "$env:TEMP\re4_rc.png",
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4"
)
$file = "$GameDir\reframework\data\re4access_cmd.txt"
# A unique trailing comment makes repeated identical command lists count as new.
$text = ($Commands -split ';' | ForEach-Object { $_.Trim() }) -join "`n"
$text += "`n# " + (Get-Date -Format o)
Set-Content -Path $file -Value $text -Encoding ascii
& powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\drive.ps1" -Actions "wait:$WaitMs" -Shot $Shot
