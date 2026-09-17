$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $taskRoot '.tools\godot\Godot_v4.6.2-stable_win64_console.exe'
$project = Join-Path $taskRoot 'game'
if (-not (Test-Path -LiteralPath $engine)) { throw 'Godot 4.6.2 runtime is missing.' }
& $engine --headless --path $project --script res://tests/test_suite.gd
if ($LASTEXITCODE -ne 0) { throw "Verification failed ($LASTEXITCODE)." }
