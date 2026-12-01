# Playing with the mod the way a blind player does: press keys in the game
# (drive.ps1 actions), then print only what the mod said meanwhile (the
# "say" lines of the mod's log). -Shot also saves a screenshot, for when the
# speech is not enough to go on.
# Example: play.ps1 -Actions "tap:F6 wait:500 tap:F3"
param(
    [string]$Actions = "",
    [int]$WaitMs = 800,
    [switch]$Shot,
    [switch]$All,        # print every new log line, not only speech
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4"
)
$log = "$GameDir\reframework\data\re4access_log.txt"
$old = @(Get-Content $log -Encoding UTF8)
$anchor = if ($old.Count -gt 0) { $old[$old.Count - 1] } else { "" }
$shotPath = "$env:TEMP\re4_play.png"
$acts = "$Actions wait:$WaitMs".Trim()
$r = & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\drive.ps1" -Actions $acts -Shot $shotPath
$lines = @(Get-Content $log -Encoding UTF8)
# The log keeps its last 4000 lines, so the count does not tell what is new:
# new lines are those after the last line seen before the actions.
# Not found (trimmed past it, or a reload rewrote the file): the last 40 lines.
$start = [Math]::Max(0, $lines.Count - 40)
for ($i = $lines.Count - 1; $i -ge 0; $i--) { if ($lines[$i] -eq $anchor) { $start = $i + 1; break } }
$new = @()
if ($start -lt $lines.Count) { $new = $lines[$start..($lines.Count - 1)] }
foreach ($l in $new) {
    if ($All) { Write-Output $l }
    elseif ($l -match '\[info\] say!?: (.*)$') { Write-Output ("SAY " + $Matches[1]) }
    elseif ($l -match '\[(warn|error)\] (.*)$') { Write-Output ("LOG " + $Matches[2]) }
}
if ($Shot) { Write-Output "shot: $shotPath" }
if ($r -notmatch "foreground=True") { Write-Output "WARNING: game not in the foreground ($r)" }
