param([switch]$ShortcutOnly)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot

try {
  $engineName = "Godot_v4.6.2-stable_win64.exe"
  $enginePath = Join-Path $projectRoot ".tools\godot\$engineName"
  if (-not (Test-Path -LiteralPath $enginePath)) {
    $workspaceRoot = Split-Path -Parent $projectRoot
    $engine = Get-ChildItem -LiteralPath $workspaceRoot -Filter $engineName -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $engine) {
      $enginePath = $engine.FullName
    } else {
      $engine = Get-Command godot -ErrorAction SilentlyContinue
      if ($null -eq $engine) { throw "Godot not found. Place Godot 4.6.2 in .tools\godot and try again." }
      $enginePath = $engine.Source
    }
  }

  $logDirectory = Join-Path $projectRoot ".godot_user"
  New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
  $powershellPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
  $shell = New-Object -ComObject WScript.Shell
  # Use codepoints so Windows PowerShell 5.1 can read this ASCII script without a BOM.
  $shortcutName = -join ([char[]]@(0x5F00, 0x59CB, 0x8BD5, 0x73A9))
  $shortcutPath = Join-Path $projectRoot "$shortcutName.lnk"
  $shortcut = $shell.CreateShortcut($shortcutPath)
  $shortcut.TargetPath = $powershellPath
  $shortcut.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $PSCommandPath
  $shortcut.WorkingDirectory = $projectRoot
  $shortcut.IconLocation = "$enginePath,0"
  $shortcut.Description = "Play Sanji: World Center"
  $shortcut.Save()
  Write-Output "Shortcut: $shortcutPath"
  if ($ShortcutOnly) { exit 0 }

  $importCache = Join-Path $projectRoot ".godot\imported"
  if (-not (Test-Path -LiteralPath $importCache)) {
    $importLog = Join-Path $logDirectory "play_import.log"
    $importArgs = '--headless --editor --import --quit --path "{0}" --log-file "{1}"' -f $projectRoot, $importLog
    $import = Start-Process -FilePath $enginePath -ArgumentList $importArgs -WindowStyle Hidden -Wait -PassThru
    if ($import.ExitCode -ne 0) { throw "Asset import failed. See $importLog" }
  }

  $playLog = Join-Path $logDirectory "play.log"
  $gameArgs = '--path "{0}" --log-file "{1}"' -f $projectRoot, $playLog
  $game = Start-Process -FilePath $enginePath -ArgumentList $gameArgs -WorkingDirectory $projectRoot -WindowStyle Normal -PassThru
  Start-Sleep -Milliseconds 1500
  $game.Refresh()
  if ($game.HasExited) { throw "Game exited during startup. See $playLog" }
  Write-Output "Game process: $($game.Id)"
  Write-Output "Log: $playLog"
} catch {
  Add-Type -AssemblyName System.Windows.Forms
  [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Unable to start game") | Out-Null
  Write-Error $_
  exit 1
}
