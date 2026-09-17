$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$engine = Join-Path $taskRoot '.tools\godot\Godot_v4.6.2-stable_win64_console.exe'
$project = Join-Path $taskRoot 'game'
$oldSaveDirectory = $env:TUCKER_SAVE_DIR
try {
    $env:TUCKER_SAVE_DIR = Join-Path $taskRoot ('verification\ui-flow-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    & $engine --path $project --script res://tests/ui_flow.gd -- --qa-ui
    if ($LASTEXITCODE -ne 0) { throw "UI verification failed ($LASTEXITCODE)." }
} finally {
    $env:TUCKER_SAVE_DIR = $oldSaveDirectory
}
