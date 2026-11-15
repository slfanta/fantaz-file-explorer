[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'set-default-file-manager.ps1'
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($script, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors.Message -join '; ') }
# Syntax parsing alone accepts PowerShell accidentally embedded in a C# here
# string. Assert Upgrade is executable at the top level, then compile the exact
# Add-Type argument so both sides of this boundary receive real validation.
$upgrade = @($ast.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.IfStatementAst] -and
    $_.Clauses[0].Item1.Extent.Text -eq "`$Action -eq 'Upgrade'"
})
if ($upgrade.Count -ne 1) { throw 'Upgrade must be a top-level executable action.' }
$addType = $ast.FindAll({param($node)
    $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Add-Type'
}, $true)
if ($addType.Count -ne 1) { throw 'Expected one native association notification definition.' }
$definition = $addType[0].CommandElements[1].SafeGetValue()
Add-Type -TypeDefinition $definition
if (-not ('DoubleCommander.AssociationNotification' -as [type])) { throw 'Notification definition did not compile.' }
$output = & $script -Action Upgrade -ApplicationDir (Join-Path $env:TEMP 'Fantaz-nonregistered-test-application')
if ($output -notmatch 'registration retained') { throw 'Upgrade must explicitly report a skipped migration.' }
Write-Output 'Executable migration action, C# notification and nonregistered-app guard checks passed.'
