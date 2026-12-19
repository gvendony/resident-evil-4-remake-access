# Run by scripts\check.ps1: the autonomous session's parts against a fake game.
param([string]$Root)
foreach ($t in "test_agent.py") {
    & python "$PSScriptRoot\$t"
    if ($LASTEXITCODE -ne 0) { exit 1 }
}
exit 0
