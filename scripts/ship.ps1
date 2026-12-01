# The development workflow in one step: check (build, syntax, tests, data),
# install into the game (deploy.ps1: Lua hot reload while the game runs, the
# plugin too when it is closed), then commit everything changed.
# Stops at the first failure; nothing is installed or committed after a failed check.
# Example: scripts\ship.ps1 -Message "Box aim prefers boxes holding an item"
param(
    [Parameter(Mandatory = $true)][string]$Message,
    [switch]$NoDeploy,
    [switch]$NoCommit
)
# Native tools (git, luac) write warnings to stderr; exit codes decide.
$ErrorActionPreference = "Continue"
$root = (Resolve-Path "$PSScriptRoot\..").Path

& powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\check.ps1"
if ($LASTEXITCODE -ne 0) { Write-Output "Not shipped: the check failed."; exit 1 }

if (-not $NoDeploy) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\deploy.ps1"
    if ($LASTEXITCODE -ne 0) { Write-Output "Deploy failed."; exit 1 }
}

if (-not $NoCommit) {
    Push-Location $root
    try {
        git add -A src tests scripts docs data tools CMakeLists.txt README.md .githooks .gitattributes .gitignore 2>$null
        $staged = git diff --cached --name-only
        if (-not $staged) { Write-Output "Nothing to commit."; exit 0 }
        $msgFile = [System.IO.Path]::GetTempFileName()
        $body = "$Message`n`nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`nClaude-Session: https://claude.ai/code/session_01U7x5wXCH9PCSeT3rT2giZL`n"
        [System.IO.File]::WriteAllText($msgFile, $body, (New-Object System.Text.UTF8Encoding $false))
        git commit -q -F $msgFile
        $code = $LASTEXITCODE
        Remove-Item $msgFile
        if ($code -ne 0) { Write-Output "Commit failed."; exit 1 }
        git log --oneline -1
    } finally { Pop-Location }
}
exit 0
