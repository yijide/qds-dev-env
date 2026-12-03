#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
    [string]$OutputDirectory,
    [ValidateSet('core','extended')][string]$Scope = 'core'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$root = Split-Path -Parent $scriptDir
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $root 'test-results' }
$encoding = New-Object Text.UTF8Encoding($false)
$cases = New-Object 'System.Collections.Generic.List[object]'
$fatal = $null

function Invoke-JsonProbe {
    param([string]$Id,[string]$Script,[hashtable]$Arguments)
    $lines = @(); $exception = $null
    try { $lines = @(& $Script @Arguments) }
    catch { $exception = $_.Exception.GetType().FullName }
    $text = ($lines | ForEach-Object { [string]$_ }) -join "`n"
    $data = $null
    if ($null -eq $exception -and $text.Trim()) {
        try { $data = $text | ConvertFrom-Json } catch { $data = $null }
    }
    return [pscustomobject]@{ id=$Id; text=$text; data=$data; exception=$exception }
}

function Add-Case {
    param([string]$Id,[string]$Title,[bool]$Passed,[string]$Detail)
    # PSCustomObject, not an ordered dictionary: Windows PowerShell 5.1 throws
    # "Argument types do not match" when an array subexpression wraps ordered dictionaries.
    $cases.Add([pscustomobject]@{ id=$Id; title=$Title; passed=$Passed; detail=$Detail })
}

if (-not $PSCmdlet.ShouldProcess($OutputDirectory,'Run read-only suite: structure, self-test, preflight matrix, verify defaults; no installs, no discovered tool execution')) {
    [ordered]@{ status='preview-or-declined'; wroteFiles=$false } | ConvertTo-Json
    exit 0
}

try {
    $runId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
    $runDirectory = Join-Path $OutputDirectory ('suite-' + $runId)
    $null = New-Item -ItemType Directory -Path $runDirectory -Force

    $structure = Invoke-JsonProbe 'structure' (Join-Path $scriptDir 'validate-skill.ps1') @{ Root=$root }
    [IO.File]::WriteAllText((Join-Path $runDirectory 'structure.txt'),$structure.text,$encoding)
    Add-Case 'S1' 'structure check passes' ($null -ne $structure.data -and $structure.data.passed -eq $true) ('exception=' + $structure.exception)

    $selfTest = Invoke-JsonProbe 'self-test' (Join-Path $root 'tests/self-test.ps1') @{}
    [IO.File]::WriteAllText((Join-Path $runDirectory 'self-test.txt'),$selfTest.text,$encoding)
    Add-Case 'S2' 'self-test passes all 9 static checks' ($null -ne $selfTest.data -and $selfTest.data.passed -eq $true -and $selfTest.data.checks -eq 9) ('checks=' + $(if($null -ne $selfTest.data){$selfTest.data.checks}else{'n/a'}))
    if ($null -ne $selfTest.data -and $selfTest.data.passed -eq $true) {
        Add-Case 'S3' 'self-test reports issues as empty' (@($selfTest.data.issues).Count -eq 0) ('issues=' + @($selfTest.data.issues).Count)
    }

    $defaults = Invoke-JsonProbe 'preflight-default' (Join-Path $scriptDir 'preflight.ps1') @{}
    [IO.File]::WriteAllText((Join-Path $runDirectory 'preflight-default.txt'),$defaults.text,$encoding)
    $d = $defaults.data
    Add-Case 'P1' 'preflight without -Components scans nothing' ($null -ne $d -and $d.selectionRequired -eq $true -and $d.commandScanPerformed -eq $false -and @($d.commands).Count -eq 0) ('selectionRequired=' + $(if($null -ne $d){$d.selectionRequired}else{'n/a'}))
    Add-Case 'P2' 'preflight without -Ports inspects no port' ($null -ne $d -and @($d.ports).Count -eq 0) ('ports=' + $(if($null -ne $d){@($d.ports).Count}else{'n/a'}))
    Add-Case 'P3' 'preflight reports platform and never claims install validation' ($null -ne $d -and $null -ne $d.platform -and $d.installationValidated -eq $false) 'platform+installationValidated'

    $matrix = @('java','python','node','git','dotnet','go','rust','php','database','editor','containers','mobile')
    if ($Scope -eq 'extended') { $matrix += @('java-maven','node-runtime','node-npm','node-pnpm','node-yarn','database-mysql','database-postgresql','editor-vscode','containers-docker','containers-podman','mobile-android','mobile-flutter') }
    $matrixLines = New-Object 'System.Collections.Generic.List[string]'
    $matrixFailures = 0
    foreach ($component in $matrix) {
        $probe = Invoke-JsonProbe $component (Join-Path $scriptDir 'preflight.ps1') @{ Components=@($component) }
        $ok = ($null -ne $probe.data -and $probe.data.selectionRequired -eq $false -and $probe.data.commandScanPerformed -eq $true)
        if (-not $ok) { $matrixFailures++ }
        $names = ''
        if ($null -ne $probe.data) { $names = (@($probe.data.commands) | ForEach-Object { $_.name }) -join ',' }
        $matrixLines.Add(('{0}: passed={1} names={2} exception={3}' -f $component,$ok,$names,$probe.exception))
    }
    [IO.File]::WriteAllText((Join-Path $runDirectory 'preflight-matrix.txt'),($matrixLines -join "`n"),$encoding)
    Add-Case 'P4' ('preflight scans exactly when -Components is given (' + $matrix.Count + ' values)') ($matrixFailures -eq 0) ('failures=' + $matrixFailures)

    $verifyDefault = Invoke-JsonProbe 'verify-default' (Join-Path $scriptDir 'verify-environment.ps1') @{}
    [IO.File]::WriteAllText((Join-Path $runDirectory 'verify-default.txt'),$verifyDefault.text,$encoding)
    Add-Case 'V1' 'verify-environment executes nothing without the switch' ($null -ne $verifyDefault.data -and $verifyDefault.data.status -eq 'plan-only' -and $verifyDefault.data.executed -eq $false) 'plan-only'

    $verifyRelative = Invoke-JsonProbe 'verify-relative' (Join-Path $scriptDir 'verify-environment.ps1') @{ ExecuteVersionChecks=$true; Tool='java'; ToolPath='relative.exe' }
    [IO.File]::WriteAllText((Join-Path $runDirectory 'verify-relative.txt'),$verifyRelative.text,$encoding)
    Add-Case 'V2' 'verify-environment rejects a relative path without executing' ($null -ne $verifyRelative.data -and $verifyRelative.data.status -eq 'error' -and $verifyRelative.data.executed -eq $false) 'error+not-executed'

    $verifyMissing = Invoke-JsonProbe 'verify-missing' (Join-Path $scriptDir 'verify-environment.ps1') @{ ExecuteVersionChecks=$true }
    [IO.File]::WriteAllText((Join-Path $runDirectory 'verify-missing.txt'),$verifyMissing.text,$encoding)
    Add-Case 'V3' 'verify-environment rejects missing explicit arguments' ($null -ne $verifyMissing.data -and $verifyMissing.data.status -eq 'error' -and $verifyMissing.data.executed -eq $false) 'error+not-executed'

    $vmGuard = Invoke-JsonProbe 'runner-guard' (Join-Path $scriptDir 'run-vm-checks.ps1') @{}
    [IO.File]::WriteAllText((Join-Path $runDirectory 'runner-guard.txt'),$vmGuard.text,$encoding)
    Add-Case 'R1' 'run-vm-checks refuses without -ConfirmGuest' ($null -ne $vmGuard.data -and $vmGuard.data.status -eq 'confirmation-required' -and $vmGuard.data.wroteFiles -eq $false) 'confirmation-required'

    $version = ''
    $versionFile = Join-Path $root 'VERSION'
    if (Test-Path -LiteralPath $versionFile -PathType Leaf) { $version = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim() }
    $manifestCount = 0
    try { $manifestCount = @((Get-Content -LiteralPath (Join-Path $root 'release-files.json') -Raw -Encoding UTF8 | ConvertFrom-Json).files).Count } catch { $manifestCount = -1 }
    Add-Case 'M1' 'VERSION is a plain release number' ($version -match '^\d+\.\d+\.\d+(-[a-z0-9.-]+)?$') ('version=' + $version)
    Add-Case 'M2' 'release manifest parses and lists files' ($manifestCount -gt 0) ('entries=' + $manifestCount)
}
catch {
    $fatal = $_.Exception.GetType().FullName
    Write-Verbose $_.Exception.Message
}

# Avoid @() over the list: Windows PowerShell 5.1 can throw "Argument types do not match".
$passedCount = 0
$failedCount = 0
foreach ($case in $cases) { if ($case.passed -eq $true) { $passedCount++ } else { $failedCount++ } }
$caseArray = $cases.ToArray()
$result = [ordered]@{
    schemaVersion = 1
    kind = 'safe-suite'
    scope = $Scope
    collectedAtUtc = [DateTime]::UtcNow.ToString('o')
    powershell = $PSVersionTable.PSVersion.ToString()
    runDirectory = $runDirectory
    fatalException = $fatal
    cases = $caseArray
    passedCases = $passedCount
    failedCases = $failedCount
    passed = ($null -eq $fatal -and $caseArray.Length -gt 0 -and $failedCount -eq 0)
    installationValidated = $false
    note = 'Covers structure and safe script behaviour only. Dialogue flow, detection accuracy, install/cancel/replace and failure paths require the case list in tests/test-cases.json.'
}
if ($null -ne $runDirectory) {
    [IO.File]::WriteAllText((Join-Path $runDirectory 'suite.json'),($result | ConvertTo-Json -Depth 8),$encoding)
}
$result | ConvertTo-Json -Depth 8
if ($result.passed) { exit 0 }
exit 1
