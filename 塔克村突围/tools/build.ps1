$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $taskRoot '.tools\godot\Godot_v4.6.2-stable_win64_console.exe'
$project = Join-Path $taskRoot 'game'
$destination = Join-Path $taskRoot 'builds\TuckerVillage.exe'
if (-not (Test-Path -LiteralPath $engine)) { throw 'Godot 4.6.2 runtime is missing.' }
New-Item -ItemType Directory -Path (Join-Path $taskRoot 'builds') -Force | Out-Null
& $engine --headless --path $project --editor --quit
if ($LASTEXITCODE -ne 0) { throw 'Project import failed.' }
& $engine --headless --path $project --export-release 'Windows Desktop' $destination
if ($LASTEXITCODE -ne 0) { throw 'Windows export failed.' }
Get-FileHash -LiteralPath $destination,(Join-Path $taskRoot 'builds\TuckerVillage.pck') | Format-Table
