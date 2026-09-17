param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^v[0-9][a-zA-Z0-9._-]*$')]
    [string]$Version,
    [string]$Message = ''
)
$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$git = (Get-Command git -ErrorAction Stop).Source
function Invoke-ProjectGit {
    param([string[]]$Arguments)
    & $git -C $projectRoot @Arguments
    if ($LASTEXITCODE -ne 0) { throw ('Git failed: ' + ($Arguments -join ' ')) }
}
$repoRoot = Invoke-ProjectGit -Arguments @('rev-parse', '--show-toplevel')
if ([IO.Path]::GetFullPath($repoRoot).TrimEnd('\', '/') -ne $projectRoot.TrimEnd('\', '/')) {
    throw 'The game must have its own Git repository.'
}
Invoke-ProjectGit -Arguments @('check-ref-format', ('refs/tags/' + $Version))
$existing = Invoke-ProjectGit -Arguments @('tag', '--list', $Version)
if ($existing) { throw ('Version tag already exists: ' + $Version + '. Use a new version; old tags are never overwritten.') }
if ([string]::IsNullOrWhiteSpace($Message)) { $Message = 'Save game version ' + $Version }
Invoke-ProjectGit -Arguments @('add', '--all', '--', '.')
& $git -C $projectRoot diff --cached --quiet
$diffResult = $LASTEXITCODE
if ($diffResult -eq 1) {
    Invoke-ProjectGit -Arguments @('commit', '-m', $Message)
} elseif ($diffResult -ne 0) { throw 'Cannot inspect staged changes.' }
Invoke-ProjectGit -Arguments @('rev-parse', '--verify', 'HEAD')
Invoke-ProjectGit -Arguments @('tag', '-a', $Version, '-m', $Message)
Invoke-ProjectGit -Arguments @('log', '-1', '--format=%h %s')
Invoke-ProjectGit -Arguments @('status', '--short')
Write-Output ('Saved Git version: ' + $Version)
