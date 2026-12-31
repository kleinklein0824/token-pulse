# Thin PowerShell wrapper around install-skill.mjs.
# Usage: powershell -ExecutionPolicy Bypass -File scripts/install-skill.ps1 --dir <skills-dir>
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$script = Join-Path $PSScriptRoot 'install-skill.mjs'
& node $script @Rest
exit $LASTEXITCODE
