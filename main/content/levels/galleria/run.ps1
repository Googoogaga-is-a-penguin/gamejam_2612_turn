[CmdletBinding()]
param(
    [string]$GodotPath = $env:GODOT_BIN,
    [switch]$Editor,
    [switch]$ImportOnly,
    [string[]]$GameArguments = @()
)

$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
$launcher = Join-Path $root 'main/tools/run_turn.py'
$launchArgs = @($launcher)
if ($GodotPath) { $launchArgs += @('--godot', $GodotPath) }
if ($Editor) { $launchArgs += '--editor' }
if ($ImportOnly) { $launchArgs += '--import-only' }
$python = Get-Command py.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($python) {
    & $python.Source -3 -X utf8 @launchArgs @GameArguments
} else {
    & python -X utf8 @launchArgs @GameArguments
}
exit $LASTEXITCODE
