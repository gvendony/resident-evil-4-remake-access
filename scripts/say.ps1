# Development helper: a message from the assistant, spoken in the game by
# the mod (src/lua/re4access/dev_link.lua), so the player can stay in the
# game window. -Ask marks a message that needs an answer in the terminal.
# Example: say.ps1 -Text "Elindultam a ház felé." ; say.ps1 -Ask -Text "Melyik ajtón menjek?"
param(
    [Parameter(Mandatory = $true)][string]$Text,
    [switch]$Ask,
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4"
)
$file = "$GameDir\reframework\data\re4access_msg.txt"
$kind = if ($Ask) { "ask" } else { "say" }
$body = "$kind`n$Text`n# " + (Get-Date -Format o)
# UTF-8 without BOM: the mod passes the text straight to the screen reader.
[System.IO.File]::WriteAllText($file, $body, (New-Object System.Text.UTF8Encoding $false))
