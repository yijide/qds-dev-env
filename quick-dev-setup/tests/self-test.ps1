#requires -Version 5.1
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$root = Split-Path -Parent $scriptDir
$issues = New-Object 'System.Collections.Generic.List[string]'

# Verdicts come from each child script's JSON output, not from $LASTEXITCODE,
# which a function scope does not reliably observe.
function Invoke-JsonCheck {
    param([string]$Stage,[string]$Script,[hashtable]$Arguments)
    $lines = @()
    try { $lines = @(& $Script @Arguments) }
    catch {
        $issues.Add($Stage + ' raised an exception: ' + $_.Exception.GetType().Name)
        return $null
    }
    $text = ($lines | ForEach-Object { [string]$_ }) -join "`n"
    if (-not $text.Trim()) { $issues.Add($Stage + ' produced no output.'); return $null }
    try { return ($text | ConvertFrom-Json) }
    catch { $issues.Add($Stage + ' did not return one JSON object.'); return $null }
}

$structure = Invoke-JsonCheck 'structure' (Join-Path $root 'scripts/validate-skill.ps1') @{ Root = $root }
if ($null -eq $structure) { $issues.Add('Structure check produced no verdict.') }
elseif ($structure.passed -ne $true) { $issues.Add('Structure check reported failure.') }

$default = Invoke-JsonCheck 'verify-default' (Join-Path $root 'scripts/verify-environment.ps1') @{}
if ($null -ne $default -and ($default.status -ne 'plan-only' -or $default.executed -ne $false)) {
    $issues.Add('Default version check must not execute anything.')
}

$relative = Invoke-JsonCheck 'verify-relative' (Join-Path $root 'scripts/verify-environment.ps1') @{ ExecuteVersionChecks = $true; Tool = 'java'; ToolPath = 'relative.exe' }
if ($null -ne $relative -and ($relative.status -ne 'error' -or $relative.executed -ne $false)) {
    $issues.Add('Relative executable path must be rejected before execution.')
}

$missing = Invoke-JsonCheck 'verify-missing' (Join-Path $root 'scripts/verify-environment.ps1') @{ ExecuteVersionChecks = $true }
if ($null -ne $missing -and ($missing.status -ne 'error' -or $missing.executed -ne $false)) {
    $issues.Add('Missing explicit arguments must be rejected before execution.')
}

$unconfirmed = Invoke-JsonCheck 'runner-unconfirmed' (Join-Path $root 'scripts/run-vm-checks.ps1') @{}
if ($null -ne $unconfirmed -and ($unconfirmed.status -ne 'confirmation-required' -or $unconfirmed.wroteFiles -ne $false)) {
    $issues.Add('VM runner must refuse without -ConfirmGuest.')
}

$preview = Invoke-JsonCheck 'runner-preview' (Join-Path $root 'scripts/run-vm-checks.ps1') @{ ConfirmGuest = $true; WhatIf = $true }
if ($null -ne $preview -and ($preview.status -ne 'preview-or-declined' -or $preview.wroteFiles -ne $false)) {
    $issues.Add('VM runner preview must not run checks or write reports.')
}

# Static AST checks never run preflight or any discovered machine tool.
# SafeGetValue evaluates only literal data, not script blocks or commands.
function Read-ScriptAst {
    param([string]$Relative)
    $tokens = $null; $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $Relative),[ref]$tokens,[ref]$parseErrors)
    if (@($parseErrors).Count -ne 0) { throw ('Parse error: ' + $Relative) }
    return $ast
}
function Read-LiteralMap {
    param($Ast,[string]$Variable)
    $assignments = @($Ast.FindAll({ param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
        $node.Left.VariablePath.UserPath -eq $Variable
    },$true))
    if ($assignments.Count -ne 1) { throw ('Expected one literal map: ' + $Variable) }
    $table = $assignments[0].Right.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] },$true)
    if ($null -eq $table) { throw ('Missing literal map: ' + $Variable) }
    return $table.SafeGetValue()
}
try {
    $preflightAst = Read-ScriptAst 'scripts/preflight.ps1'
    foreach ($parameterName in @('Components','Ports')) {
        $parameter = @($preflightAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq $parameterName })
        if ($parameter.Count -ne 1 -or $null -eq $parameter[0].DefaultValue -or $parameter[0].DefaultValue.Extent.Text -notmatch '^@\(\s*\)$') {
            $issues.Add('Preflight must default to an empty selection: ' + $parameterName)
        }
    }
    $scanGuards = @($preflightAst.FindAll({ param($node)
        $node -is [System.Management.Automation.Language.IfStatementAst] -and
        $node.Clauses[0].Item1.Extent.Text -eq '$commandNames.Count -gt 0'
    },$true))
    $pathReads = @($preflightAst.FindAll({ param($node)
        $node -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.VariablePath.UserPath -eq 'env:Path'
    },$true))
    if ($scanGuards.Count -ne 1 -or $pathReads.Count -ne 1) {
        $issues.Add('Preflight must have one selection-gated PATH scan.')
    } elseif ($pathReads[0].Extent.StartOffset -lt $scanGuards[0].Clauses[0].Item2.Extent.StartOffset -or $pathReads[0].Extent.EndOffset -gt $scanGuards[0].Clauses[0].Item2.Extent.EndOffset) {
        $issues.Add('PATH must not be read outside the nonempty selection guard.')
    }
} catch { $issues.Add('Preflight default static check failed: ' + $_.Exception.GetType().Name) }

try {
    $preflightAst = Read-ScriptAst 'scripts/preflight.ps1'
    $map = Read-LiteralMap $preflightAst 'componentCommands'
    $expected = @{
        'java'=@('java.exe','javac.exe'); 'java-maven'=@('mvn.cmd')
        'python'=@('python.exe','py.exe'); 'c'=@('gcc.exe','clang.exe','cl.exe')
        'node'=@('node.exe','npm.cmd','npx.cmd','pnpm.cmd','yarn.cmd','corepack.cmd')
        'node-runtime'=@('node.exe'); 'node-npm'=@('npm.cmd','npx.cmd'); 'node-pnpm'=@('pnpm.cmd'); 'node-yarn'=@('yarn.cmd')
        'git'=@('git.exe'); 'dotnet'=@('dotnet.exe'); 'go'=@('go.exe'); 'rust'=@('rustc.exe','cargo.exe'); 'php'=@('php.exe')
        'database'=@('mysql.exe','psql.exe'); 'database-mysql'=@('mysql.exe'); 'database-postgresql'=@('psql.exe')
        'editor'=@('code.cmd','codium.cmd','devenv.exe','idea64.exe','pycharm64.exe'); 'editor-vscode'=@('code.cmd')
        'containers'=@('docker.exe','podman.exe'); 'containers-docker'=@('docker.exe'); 'containers-podman'=@('podman.exe')
        'mobile'=@('adb.exe','emulator.exe','sdkmanager.bat','avdmanager.bat','flutter.bat','dart.exe','dart.bat')
        'mobile-android'=@('adb.exe','emulator.exe','sdkmanager.bat','avdmanager.bat'); 'mobile-flutter'=@('flutter.bat','dart.exe','dart.bat')
    }
    if ((($map.Keys | Sort-Object) -join ',') -cne (($expected.Keys | Sort-Object) -join ',')) { $issues.Add('Component map keys changed unexpectedly.') }
    foreach ($key in $expected.Keys) {
        if ((@($map[$key]) -join ',') -cne (@($expected[$key]) -join ',')) { $issues.Add('Unexpected command mapping: ' + $key) }
    }
    $componentParameter = @($preflightAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Components' })[0]
    $validateSet = @($componentParameter.Attributes | Where-Object { $_.TypeName.Name -eq 'ValidateSet' })[0]
    $allowed = @($validateSet.PositionalArguments | ForEach-Object { $_.SafeGetValue() } | Sort-Object)
    if (($allowed -join ',') -cne (($expected.Keys | Sort-Object) -join ',')) { $issues.Add('Components ValidateSet must exactly match the literal map.') }
} catch { $issues.Add('Component mapping static check failed: ' + $_.Exception.GetType().Name) }

try {
    $verifyAst = Read-ScriptAst 'scripts/verify-environment.ps1'
    $arguments = Read-LiteralMap $verifyAst 'versionArguments'
    $expectedTools = @('java','javac','python','gcc','clang','mysql','psql','node','git','dotnet','go','rustc','cargo','php')
    if ((($arguments.Keys | Sort-Object) -join ',') -cne (($expectedTools | Sort-Object) -join ',')) { $issues.Add('Unexpected version tool map.') }
    foreach ($toolName in $expectedTools) {
        $expectedArgument = '--version'
        if ($toolName -in @('java','javac')) { $expectedArgument = '-version' }
        if ($toolName -eq 'go') { $expectedArgument = 'version' }
        if ($arguments[$toolName] -cne $expectedArgument) { $issues.Add('Unexpected version argument: ' + $toolName) }
    }
    $toolParameter = @($verifyAst.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Tool' })[0]
    $toolValidateSet = @($toolParameter.Attributes | Where-Object { $_.TypeName.Name -eq 'ValidateSet' })[0]
    $allowedTools = @($toolValidateSet.PositionalArguments | ForEach-Object { $_.SafeGetValue() } | Sort-Object)
    if (($allowedTools -join ',') -cne (($expectedTools | Sort-Object) -join ',')) { $issues.Add('Version Tool ValidateSet must exactly match the literal map.') }
} catch { $issues.Add('Version argument static check failed: ' + $_.Exception.GetType().Name) }

$passed = ($issues.Count -eq 0)
[ordered]@{
    kind='self-test'; checks=9; passed=$passed; issues=@($issues.ToArray())
    installationValidated=$false; platform=$PSVersionTable.PSVersion.ToString()
} | ConvertTo-Json -Depth 4
if (-not $passed) { exit 1 }
exit 0
