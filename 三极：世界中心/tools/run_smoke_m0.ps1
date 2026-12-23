param(
  [ValidateSet("smoke_m0", "smoke_m1", "ui_m1", "guide", "rts_smoke", "rts_ui", "rts_commands", "rts_traffic", "rts_economy", "rts_ai", "rts_roster", "rts_fog", "rts_defense", "rts_siege", "rts_practice", "rts_nations", "rts_tech", "rts_victory", "rts_three", "rts_four", "rts_results", "rts_feedback", "rts_events", "rts_nearmiss", "rts_personality", "rts_challenge", "rts_unlock", "rts_trade", "rts_ages", "rts_audio", "rts_frontier", "rts_agriculture", "rts_ai_agriculture", "rts_logistics", "rts_freebuild", "rts_worker_tasks", "rts_forestry", "rts_highlands", "rts_highlands_ui", "rts_logging", "rts_conquest", "rts_visuals")]
  [string]$Suite = "smoke_m0",
  [switch]$Render
)

$ErrorActionPreference = "Stop"

$scriptPath = (Resolve-Path -LiteralPath $MyInvocation.MyCommand.Path).Path
$root = Split-Path -Parent (Split-Path -Parent $scriptPath)
$logDir = Join-Path $root ".godot_user"
New-Item -ItemType Directory -Path $logDir -Force | Out-Null

$candidates = @(
  (Join-Path $root ".tools\godot\Godot_v4.6.2-stable_win64_console.exe")
)

$godot = $null
foreach ($candidate in $candidates) {
  if (Test-Path -LiteralPath $candidate) {
    $godot = $candidate
    break
  }
}

if ($null -eq $godot) {
  $workspace = Split-Path -Parent $root
  $bundled = Get-ChildItem -LiteralPath $workspace -Filter "Godot_v4.6.2-stable_win64_console.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($null -ne $bundled) {
    $godot = $bundled.FullName
  }
}

if ($null -eq $godot) {
  $command = Get-Command godot -ErrorAction SilentlyContinue
  if ($null -ne $command) {
    $godot = $command.Source
  }
}

if ($null -eq $godot) {
  Write-Host "Godot executable not found. Install Godot 4.x or place it under .tools\godot."
  exit 1
}

$logPath = Join-Path $logDir "$Suite.log"
$arguments = @("--log-file", $logPath, "--path", $root, "--script", "res://tests/$Suite.gd")
if (-not $Render) { $arguments += "--headless" }
# Test saves and editor settings must not touch the player's real user data.
$previousAppData = $env:APPDATA
$testAppData = Join-Path $logDir "test_appdata"
New-Item -ItemType Directory -Path $testAppData -Force | Out-Null
try {
  $env:APPDATA = $testAppData
  & $godot @arguments
  $result = $LASTEXITCODE
} finally {
  $env:APPDATA = $previousAppData
}
if (Test-Path -LiteralPath $logPath) {
  if (Select-String -LiteralPath $logPath -Pattern "SCRIPT ERROR|Parse Error|Assertion failed" -Quiet) { $result = 1 }
}
exit $result
