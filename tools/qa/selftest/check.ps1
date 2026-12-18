# Run by scripts\check.ps1: scenarios, explorer and history against fake data.
param([string]$Root)
foreach ($t in "test_scenarios.py", "test_explorer.py", "test_tracker.py", "test_reports.py", "test_exploratory.py", "test_play.py") {
    & python "$PSScriptRoot\$t"
    if ($LASTEXITCODE -ne 0) { exit 1 }
}
exit 0
