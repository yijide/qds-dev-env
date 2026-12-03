#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Path)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$issues = New-Object 'System.Collections.Generic.List[string]'
$secrets = New-Object 'System.Collections.Generic.List[string]'

function Get-Prop {
    param($Node,[string]$Name)
    if ($null -eq $Node) { return $null }
    $p = $Node.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Find-SecretLike {
    param($Node,[string]$Trail)
    if ($null -eq $Node) { return }
    if ($Node -is [string]) { return }
    if ($Node -is [System.Management.Automation.PSCustomObject]) {
        foreach ($p in $Node.PSObject.Properties) {
            if ($p.Name -match '(?i)^(password|passwd|secret|token|api[_-]?key|license[_-]?key|private[_-]?key)$') {
                $secrets.Add($Trail + '.' + $p.Name)
            }
            Find-SecretLike $p.Value ($Trail + '.' + $p.Name)
        }
        return
    }
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in @($Node.Keys)) {
            if ([string]$k -match '(?i)^(password|passwd|secret|token|api[_-]?key|license[_-]?key|private[_-]?key)$') {
                $secrets.Add($Trail + '.' + $k)
            }
            Find-SecretLike $Node[$k] ($Trail + '.' + $k)
        }
        return
    }
    if ($Node -is [System.Collections.IEnumerable]) {
        $i = 0
        foreach ($child in $Node) {
            Find-SecretLike $child ($Trail + '[' + $i + ']')
            $i++
        }
    }
}

$data = $null
try {
    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item.PSIsContainer) { throw 'Path must be a file.' }
    $data = Get-Content -LiteralPath $item.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
} catch {
    $issues.Add('result.json could not be read or parsed as JSON.')
}

$humanReviewed = $false
if ($null -ne $data) {
    Find-SecretLike $data 'result'
    foreach ($leak in $secrets) { $issues.Add('Secret-like field is not allowed: ' + $leak) }

    if ((Get-Prop $data 'schemaVersion') -ne 1) { $issues.Add('schemaVersion must be 1.') }

    $runId = [string](Get-Prop $data 'runId')
    if ($runId -notmatch '^[A-Za-z0-9._-]{8,80}$') { $issues.Add('runId is missing or has an unexpected format.') }

    $executor = Get-Prop $data 'executor'
    $executorType = [string](Get-Prop $executor 'type')
    if ($executorType -notin @('ai','human')) { $issues.Add('executor.type must be ai or human.') }
    if ($executorType -eq 'ai') {
        foreach ($field in @('tool','toolVersion','model')) {
            if (-not [string](Get-Prop $executor $field)) { $issues.Add('executor.' + $field + ' is required for AI executors.') }
        }
    }

    $environment = Get-Prop $data 'environment'
    if ($null -eq $environment) { $issues.Add('environment is required.') }

    $phases = Get-Prop $data 'phases'
    $phaseList = @()
    if ($null -ne $phases) { $phaseList = @($phases) }
    if ($phaseList.Count -eq 0) { $issues.Add('phases must contain at least one entry.') }
    $allowed = @('passed','failed','not-run','blocked','awaiting-review')
    foreach ($phase in $phaseList) {
        $name = [string](Get-Prop $phase 'name')
        $status = [string](Get-Prop $phase 'status')
        if (-not $name) { $issues.Add('A phase is missing its name.') }
        if ($status -notin $allowed) { $issues.Add('Phase ' + $name + ' has an unsupported status: ' + $status) }
    }

    $review = Get-Prop $data 'review'
    $humanReviewed = ((Get-Prop $review 'humanReviewed') -eq $true)
    $passed = @($phaseList | Where-Object { [string](Get-Prop $_ 'status') -eq 'passed' })
    if ($passed.Count -gt 0 -and -not $humanReviewed) {
        $issues.Add('AI-reported passes exist but review.humanReviewed is not true; self-assessment is not a release verdict.')
    }
    if ($humanReviewed -and -not [string](Get-Prop $review 'reviewer')) {
        $issues.Add('A human review must record the reviewer.')
    }
}

$ok = ($issues.Count -eq 0)
[ordered]@{
    kind='result-check'; passed=$ok; issues=@($issues.ToArray())
    humanReviewed=$humanReviewed; note='A passing structure does not prove installation; only a signed human review does.'
    installationValidated=$false
} | ConvertTo-Json -Depth 5
if (-not $ok) { exit 1 }
exit 0
