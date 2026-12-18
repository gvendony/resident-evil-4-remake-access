# Local only: publishes the public repository.
# The public repository gets a clean export of HEAD, without this repository's
# history. Everything is published, the test system included; scripts\dev_only.txt
# only keeps the test hook out of the player release (package.ps1).
# With -Release, it also builds the packages and creates the GitHub release.
param(
    [string]$Repo = "gvendony/resident-evil-4-remake-access",
    [string]$Message = "",
    [switch]$Release
)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..").Path
$version = (Get-Content "$root\VERSION" -TotalCount 1).Trim()
if (-not $Message) { $Message = "RE4 Access $version" }
if (git -C $root status --porcelain) { Write-Error "Commit first: the export is taken from HEAD." }

# 1. Export HEAD and drop the local-only files.
$work = "$root\dist\publish"
$export = "$work\export"
if (Test-Path $export) { Remove-Item $export -Recurse -Force }
New-Item -ItemType Directory -Force $export | Out-Null
git -C $root archive --format=tar -o "$work\head.tar" HEAD
# Windows tar: a GNU tar earlier on PATH (Git) takes "C:" for a remote host.
& "$env:SystemRoot\System32\tar.exe" -xf "$work\head.tar" -C $export
if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$export\README.md")) { Write-Error "Export failed" }
Remove-Item "$work\head.tar"
# 2. No personal data in the export.
$personal = "l[e]vi|kall[a]i|gmai[l]\.com|C:\\User[s]"
$hits = Get-ChildItem $export -Recurse -File |
    Where-Object { $_.Extension -in ".lua", ".md", ".ps1", ".txt", ".cpp", ".iss", ".py", ".cs", ".json", ".cmake", ".yml", "" } |
    Select-String -Pattern $personal
if ($hits) { $hits | ForEach-Object { Write-Output "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }; Write-Error "The export contains personal data." }

# 3. Mirror into the public repository's working copy and push.
$pub = "$work\repo"
if (-not (Test-Path "$pub\.git")) {
    New-Item -ItemType Directory -Force $pub | Out-Null
    git -C $pub init -q -b main
    git -C $pub remote add origin "https://github.com/$Repo.git"
    git -C $pub fetch -q origin 2>$null
    if (git -C $pub ls-remote --heads origin main) { git -C $pub reset -q origin/main }
}
Get-ChildItem $pub -Force | Where-Object { $_.Name -ne ".git" } | Remove-Item -Recurse -Force
Copy-Item "$export\*" $pub -Recurse -Force
Copy-Item "$export\.git*" $pub -Recurse -Force -ErrorAction SilentlyContinue
git -C $pub add -A
if (git -C $pub status --porcelain) {
    $email = "258337338+gvendony@users.noreply.github.com"
    git -C $pub -c user.name=gvendony -c user.email=$email commit -q -m $Message
    git -C $pub push -q -u origin main
    Write-Output "Pushed to https://github.com/$Repo"
} else { Write-Output "Public repository already up to date." }

# 4. Release.
if ($Release) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\package.ps1"
    if ($LASTEXITCODE -ne 0) { Write-Error "Packaging failed" }
    $assets = "$root\dist\RE4Access-Setup-$version.exe", "$root\dist\RE4Access-$version.zip", "$root\dist\SHA256SUMS.txt"
    $notes = "$root\docs\release_notes.md"
    gh release create "v$version" @assets --repo $Repo --target main --title "RE4 Access $version" --notes-file $notes
    if ($LASTEXITCODE -ne 0) { Write-Error "Release failed" }
}
