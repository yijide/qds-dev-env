#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
    [string]$WorkRoot,
    [string]$SourceProject,
    [ValidateSet('core','extended')][string]$Scope = 'core'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-RelativeFile {
  param([string]$Value)
  if (-not $Value -or $Value.Length -gt 1024 -or $Value -match '[\x00-\x1f\x7f<>:"|?*%]' -or $Value -match '^[\\/]' -or [IO.Path]::IsPathRooted($Value)) { throw "Invalid manifest path: $Value" }
  $parts = $Value.Replace('/', '\').Split('\')
  foreach ($part in $parts) {
    if (-not $part -or $part -eq '.' -or $part -eq '..' -or $part -match '[. ]$' -or $part -match '~\d' -or $part -match '^(?i:con|prn|aux|nul|com[0-9\u00b9\u00b2\u00b3]|lpt[0-9\u00b9\u00b2\u00b3])(?:\.|$)') { throw "Traversal or alias in manifest path: $Value" }
  }
  return ($parts -join '/')
}
function Assert-PlainPath {
  param([string]$Path_, [switch]$Directory)
  $full = [IO.Path]::GetFullPath($Path_).TrimEnd('\')
  if ($full -notmatch '^[A-Za-z]:\\') { throw "Only local absolute drive paths are supported: $full" }
  $cursor = [IO.Path]::GetPathRoot($full)
  $parts = $full.Substring($cursor.Length).Split('\')
  for ($i = 0; $i -lt $parts.Length; $i++) {
    if (-not $parts[$i]) { continue }
    $cursor = Join-Path $cursor $parts[$i]
    try { $attributes = [IO.File]::GetAttributes($cursor) }
    catch [IO.FileNotFoundException] { continue }
    catch [IO.DirectoryNotFoundException] { continue }
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse points are not allowed: $cursor" }
    if (($i -lt $parts.Length - 1 -or $Directory) -and ($attributes -band [IO.FileAttributes]::Directory) -eq 0) { throw "Parent or directory target is not a plain directory: $cursor" }
  }
  return $full
}
function Join-BoundedFile {
  param([string]$Base, [string]$Relative)
  $rel = Assert-RelativeFile $Relative
  $root_ = [IO.Path]::GetFullPath($Base).TrimEnd('\')
  $full = [IO.Path]::GetFullPath((Join-Path $root_ $rel.Replace('/', '\')))
  if (-not $full.StartsWith($root_ + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "Path escapes the specified root: $Relative" }
  $null = Assert-PlainPath $full
  return $full
}



$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }

if (-not $WorkRoot) {
    $desktop = [Environment]::GetFolderPath('Desktop')
    if (-not $desktop) { $desktop = Join-Path $env:USERPROFILE 'Desktop' }
    $WorkRoot = Join-Path $desktop 'qd-setup-autotest'
}
if (-not $SourceProject) {
    $candidate = Split-Path -Parent $scriptDir
    if (Test-Path -LiteralPath (Join-Path $candidate 'SKILL.md')) { $SourceProject = $candidate }
}
if (-not $SourceProject) { throw 'Source project not found. Pass -SourceProject <path to quick-dev-setup>.' }
$SourceProject = Assert-PlainPath $SourceProject -Directory
$SourceProject = (Resolve-Path -LiteralPath $SourceProject).Path
if (-not (Test-Path -LiteralPath (Join-Path $SourceProject 'SKILL.md'))) { throw 'SKILL.md missing in source project.' }

function New-Gate {
    param([string]$Id,[string]$Title,[string]$Status,[string]$Detail)
    return [pscustomobject]@{ id=$Id; title=$Title; status=$Status; detail=$Detail }
}

function Invoke-JsonProbe {
    param([string]$Script,[hashtable]$Arguments)
    $lines = @()
    $exception = $null
    try { $lines = @(& $Script @Arguments) }
    catch { $exception = $_.Exception.GetType().FullName }
    $text = ($lines | ForEach-Object { [string]$_ }) -join "`n"
    $data = $null
    if ($null -eq $exception) {
        if ($text.Trim()) {
            try { $data = $text | ConvertFrom-Json } catch { $data = $null }
        }
    }
    return [pscustomobject]@{ text=$text; data=$data; exception=$exception }
}

function Test-Structure {
    param([string]$Project,[string]$LogDir)
    $id = 'A'
    $title = 'Structure and manifest consistency'
    try {
        $probe = Invoke-JsonProbe -Script (Join-Path $Project 'scripts/validate-skill.ps1') -Arguments @{ Root=$Project }
        [IO.File]::WriteAllText((Join-Path $LogDir 'structure.txt'),$probe.text,(New-Object Text.UTF8Encoding($false)))
        $structureOk = $false
        if ($null -ne $probe.data) { if ($probe.data.passed -eq $true) { $structureOk = $true } }
        $manifestCount = 0
        $manifestPath = Join-Path $Project 'release-files.json'
        if (Test-Path -LiteralPath $manifestPath) {
            $doc = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $manifestCount = @($doc.files).Length
        }
        $files = @(Get-ChildItem -LiteralPath $Project -Recurse -File | Where-Object { $_.FullName -notmatch '\\test-results\\' -and $_.FullName -notmatch '\\dist\\' })
        $countOk = $false
        if ($manifestCount -gt 0) { if ($manifestCount -eq $files.Count) { $countOk = $true } }
        $status = 'FAIL'
        if ($structureOk -and $countOk) { $status = 'PASS' }
        $detail = 'structurePassed=' + $structureOk + '; manifest=' + $manifestCount + '; files=' + $files.Count
        return (New-Gate -Id $id -Title $title -Status $status -Detail $detail)
    }
    catch {
        return (New-Gate -Id $id -Title $title -Status 'FAIL' -Detail ('exception: ' + $_.Exception.GetType().Name))
    }
}

function Test-Regression {
    param([string]$Project)
    $id = 'R'
    $title = 'Regression guards (documented rules still present)'
    try {
        $markerPath = Join-Path $Project 'tests/regression-markers.json'
        $doc = Get-Content -LiteralPath $markerPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $markers = @($doc.markers)
        $missing = New-Object 'System.Collections.Generic.List[string]'
        foreach ($m in $markers) {
            $target = Join-Path $Project ([string]$m.file)
            if (-not (Test-Path -LiteralPath $target)) { $missing.Add([string]$m.id + '!file'); continue }
            $content = Get-Content -LiteralPath $target -Raw -Encoding UTF8
            if ($content.IndexOf([string]$m.mustContain, [StringComparison]::Ordinal) -lt 0) { $missing.Add([string]$m.id) }
        }
        $mirrorClosed = $false
        $cfgPath = Join-Path $Project 'config/sources.json'
        if (Test-Path -LiteralPath $cfgPath) {
            $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cfg.allowApprovedMirrors -eq $false) { if (@($cfg.mirrors).Length -gt 0) { $mirrorClosed = $true } }
        }
        $status = 'FAIL'
        if ($missing.Count -eq 0) { if ($mirrorClosed) { $status = 'PASS' } }
        $detail = 'markers=' + $markers.Length + '; missing=' + $missing.Count + '; mirrorDefaultClosed=' + $mirrorClosed
        if ($missing.Count -gt 0) { $detail = $detail + '; ids=' + (($missing.ToArray()) -join ',') }
        return (New-Gate -Id $id -Title $title -Status $status -Detail $detail)
    }
    catch {
        return (New-Gate -Id $id -Title $title -Status 'FAIL' -Detail ('exception: ' + $_.Exception.GetType().Name))
    }
}

function Test-VersionConsistency {
    param([string]$Project)
    $id = 'V'
    $title = 'Version consistency across shipped docs'
    try {
        $versionFile = Join-Path $Project 'VERSION'
        if (-not (Test-Path -LiteralPath $versionFile)) {
            return (New-Gate -Id $id -Title $title -Status 'FAIL' -Detail 'VERSION missing')
        }
        $version = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim()
        $targets = @(
            @{ File='CHANGELOG.md'; Needle=('[' + $version + ']') },
            @{ File='README.md'; Needle=$version },
            @{ File='SECURITY.md'; Needle=$version },
            @{ File='CONTRIBUTING.md'; Needle=$version },
            @{ File='docs/release.md'; Needle=$version },
            @{ File='docs/support-matrix.md'; Needle=$version },
            @{ File='docs/engineering-status.md'; Needle=$version },
            @{ File='tests/llm-test-plan.md'; Needle=$version }
        )
        $missing = New-Object 'System.Collections.Generic.List[string]'
        foreach ($t in $targets) {
            $path = Join-BoundedFile $Project $t.File
            if (-not (Test-Path -LiteralPath $path)) { $missing.Add($t.File + '(missing)'); continue }
            $content = Get-Content -LiteralPath $path -Raw -Encoding UTF8
            if ($content.IndexOf([string]$t.Needle, [StringComparison]::Ordinal) -lt 0) { $missing.Add($t.File) }
        }
        $status = 'FAIL'
        if ($missing.Count -eq 0) { $status = 'PASS' }
        $detail = 'version=' + $version + '; checked=' + $targets.Length + '; missing=' + $missing.Count
        if ($missing.Count -gt 0) { $detail = $detail + '; files=' + (($missing.ToArray()) -join ',') }
        return (New-Gate -Id $id -Title $title -Status $status -Detail $detail)
    }
    catch {
        return (New-Gate -Id $id -Title $title -Status 'FAIL' -Detail ('exception: ' + $_.Exception.GetType().Name))
    }
}

function Test-Suite {
    param([string]$Project,[string]$LogDir,[string]$Profile)
    $id = 'S'
    $title = 'Safe behaviour suite'
    try {
        $probe = Invoke-JsonProbe -Script (Join-Path $Project 'scripts/run-safe-suite.ps1') -Arguments @{ Scope=$Profile }
        [IO.File]::WriteAllText((Join-Path $LogDir 'safe-suite.txt'),$probe.text,(New-Object Text.UTF8Encoding($false)))
        $ok = $false
        $detail = 'no result'
        if ($null -ne $probe.data) {
            $detail = 'passed=' + $probe.data.passedCases + '; failed=' + $probe.data.failedCases
            if ($probe.data.passed -eq $true) { $ok = $true }
        }
        $status = 'FAIL'
        if ($ok) { $status = 'PASS' }
        return (New-Gate -Id $id -Title $title -Status $status -Detail $detail)
    }
    catch {
        return (New-Gate -Id $id -Title $title -Status 'FAIL' -Detail ('exception: ' + $_.Exception.GetType().Name))
    }
}

function Test-Package {
    param([string]$Project,[string]$ResultDir,[string]$LogDir)
    $id = 'E'
    $title = 'Packaging produces an archive'
    $logPath = Join-Path $LogDir 'package.txt'
    try {
        $distDir = Join-Path $ResultDir 'dist'
        $out = @()
        $exception = $null
        try { $out = @(& (Join-Path $Project 'scripts/package.ps1') -OutputDirectory $distDir -Confirm:$false 2>&1) }
        catch { $exception = $_.Exception.GetType().FullName }
        $text = ($out | ForEach-Object { [string]$_ }) -join "`n"
        [IO.File]::WriteAllText($logPath,$text,(New-Object Text.UTF8Encoding($false)))
        $zip = @()
        if (Test-Path -LiteralPath $distDir) { $zip = @(Get-ChildItem -LiteralPath $distDir -Filter '*.zip' -File) }
        $ok = $false
        if ($null -eq $exception) {
            try {
                $packData = $text | ConvertFrom-Json
                if ($packData.verified -eq $true -and $zip.Count -eq 1 -and $zip[0].FullName -eq $packData.zip) {
                    $checksumPath = Join-BoundedFile $distDir ($zip[0].Name + '.sha256')
                    $checksum = ([IO.File]::ReadAllText($checksumPath) -split '\s+')[0]
                    $ok = ((Get-FileHash -LiteralPath $zip[0].FullName -Algorithm SHA256).Hash -ieq $checksum)
                }
            } catch { $ok = $false }
        }
        $detail = 'no zip produced'
        if ($ok) { $detail = $zip[0].Name + '; bytes=' + $zip[0].Length }
        if ($null -ne $exception) { $detail = 'exception: ' + $exception }
        $status = 'FAIL'
        if ($ok) { $status = 'PASS' }
        return (New-Gate -Id $id -Title $title -Status $status -Detail $detail)
    }
    catch {
        return (New-Gate -Id $id -Title $title -Status 'FAIL' -Detail ('exception: ' + $_.Exception.GetType().Name))
    }
}

function Test-Evidence {
    param([string]$EvidenceDir,[string]$Project)
    $list = New-Object 'System.Collections.Generic.List[object]'
    $titles = @{
        'B' = 'Dialogue behaviour (direction, selection, detection)'
        'C' = 'Real installation on a designated test machine'
        'D' = 'Replace/cancel with data protection (test-owned only)'
        'F' = 'Second AI host (native or explicit load)'
        'G' = 'Security review (secrets, injection, deletion)'
    }
    $rules = @()
    try {
        $reqPath = Join-Path $Project 'tests/evidence-requirements.json'
        if (Test-Path -LiteralPath $reqPath) {
            $doc = Get-Content -LiteralPath $reqPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $rules = @($doc.gates)
        }
    }
    catch { $rules = @() }

    if ($rules.Length -eq 0) {
        return @((New-Gate -Id 'EVID' -Title 'Evidence requirements' -Status 'FAIL' -Detail 'tests/evidence-requirements.json missing or unreadable'))
    }

    foreach ($rule in $rules) {
        $id = [string]$rule.id
        $title = [string]$rule.file
        if ($titles.ContainsKey($id)) { $title = $titles[$id] }
        $path = Join-BoundedFile $EvidenceDir ([string]$rule.file)
        if (-not (Test-Path -LiteralPath $path)) {
            $list.Add((New-Gate -Id $id -Title $title -Status 'NOT_RUN' -Detail ('missing evidence: ' + $rule.file)))
            continue
        }
        $size = (Get-Item -LiteralPath $path).Length
        $content = Get-Content -LiteralPath $path -Raw -Encoding UTF8

        # Stale evidence must not count: it has to name the version under test.
        # Prefer an explicit "Version: x.y.z" line; only fall back to a bare match,
        # because tool versions in the body (e.g. 25.0.5) must not be read as the project version.
        $requiresVersion = $true
        if ($null -ne $rule.PSObject.Properties['requiresVersion']) { $requiresVersion = [bool]$rule.requiresVersion }
        if ($requiresVersion) {
            $expectedVersion = ''
            $versionPath = Join-Path $Project 'VERSION'
            if (Test-Path -LiteralPath $versionPath) { $expectedVersion = (Get-Content -LiteralPath $versionPath -Raw -Encoding UTF8).Trim() }
            if ($expectedVersion) {
                $declared = ''
                $declaredMatch = [regex]::Match($content,'(?m)^[^\r\n]*?\bVersion\s*[:\uFF1A]\s*(\d+\.\d+\.\d+)')
                if ($declaredMatch.Success) { $declared = $declaredMatch.Groups[1].Value }

                if ($declared) {
                    if ($declared -ne $expectedVersion) {
                        $detail = 'stale evidence: declared version ' + $declared + ', expected ' + $expectedVersion
                        $list.Add((New-Gate -Id $id -Title $title -Status 'NOT_RUN' -Detail $detail))
                        continue
                    }
                }
                elseif ($content.IndexOf($expectedVersion, [StringComparison]::Ordinal) -lt 0) {
                    $token = ''
                    $tokenMatch = [regex]::Match($content,'\b\d+\.\d+\.\d+\b')
                    if ($tokenMatch.Success) { $token = $tokenMatch.Value }
                    $detail = 'stale evidence: no Version line and ' + $expectedVersion + ' not found'
                    if ($token) { $detail = $detail + ' (first version-like token in body: ' + $token + ', not the project version)' }
                    $list.Add((New-Gate -Id $id -Title $title -Status 'NOT_RUN' -Detail $detail))
                    continue
                }
            }
        }

        $problems = New-Object 'System.Collections.Generic.List[string]'
        if ($size -lt [int]$rule.minBytes) { $problems.Add('too small: ' + $size + ' < ' + $rule.minBytes) }
        foreach ($marker in @($rule.mustContain)) {
            if ($content.IndexOf([string]$marker, [StringComparison]::Ordinal) -lt 0) { $problems.Add('missing marker: ' + $marker) }
        }
        if ($problems.Count -eq 0) {
            $detail = 'evidence=' + $rule.file + '; bytes=' + $size
            # F must name the host product; print it so a same-product run is visible in the table
            # instead of hiding behind a completeness check.
            if ($id -eq 'F') {
                $product = ''
                $productMatch = [regex]::Match($content,'(?im)^[^\r\n]*?\bHostProduct\s*[:]\s*(.+)$')
                if ($productMatch.Success) { $product = $productMatch.Groups[1].Value.Trim() }
                if ($product) { $detail = $detail + '; host=' + $product }
                else { $detail = $detail + '; host=<not declared>' }
                $detail = $detail + '; distinct-product-review=required'
            }
            $list.Add((New-Gate -Id $id -Title $title -Status 'PASS' -Detail $detail))
        }
        else {
            $list.Add((New-Gate -Id $id -Title $title -Status 'FAIL' -Detail (($problems.ToArray()) -join '; ')))
        }
    }
    return $list
}

# Preflight every source path before creating output. Never erase an older work copy.
$WorkRoot = Assert-PlainPath $WorkRoot -Directory
$sourceManifestPath = Join-BoundedFile $SourceProject 'release-files.json'
$sourceManifest = [IO.File]::ReadAllText($sourceManifestPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
if ($sourceManifest.schemaVersion -ne 1 -or -not $sourceManifest.files -or @($sourceManifest.files).Count -gt 10000) { throw 'Invalid source manifest.' }
$sourceRecords = New-Object Collections.Generic.List[object]
$sourceSeen = @{}
foreach ($entry in @($sourceManifest.files)) {
    if ($entry -isnot [string]) { throw 'Manifest entries must be strings.' }
    $relative = Assert-RelativeFile $entry
    if ($sourceSeen.ContainsKey($relative)) { throw 'Duplicate source manifest entry.' }
    $sourceSeen[$relative] = $true
    $file = Join-BoundedFile $SourceProject $relative
    if (-not [IO.File]::Exists($file)) { throw 'Source manifest file missing.' }
    $sourceRecords.Add([pscustomobject]@{ path=$file; relative=$relative; sha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash })
}
foreach ($entry in @('SKILL.md','VERSION','release-files.json','scripts/validate-skill.ps1')) { if (-not $sourceSeen.ContainsKey($entry)) { throw 'Required source entry missing.' } }
$sourceStructure = Invoke-JsonProbe -Script (Join-BoundedFile $SourceProject 'scripts/validate-skill.ps1') -Arguments @{ Root=$SourceProject }
if ($null -eq $sourceStructure.data -or $sourceStructure.data.passed -ne $true) { throw 'Source structure validation failed; no work copy created.' }
$stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N')
$evidenceDir = Join-Path $WorkRoot 'evidence'
$resultDir = Join-Path $WorkRoot ('results\' + $stamp)
$projectCopy = Join-Path $resultDir 'project\quick-dev-setup'
$logDir = Join-Path $resultDir 'logs'
foreach ($path in @($evidenceDir,$resultDir,$projectCopy,$logDir)) { $null = Assert-PlainPath $path -Directory }
if (Test-Path -LiteralPath $resultDir) { throw 'Private run directory already exists; no overwrite.' }
$utf8 = New-Object Text.UTF8Encoding($false)

if (-not $PSCmdlet.ShouldProcess($WorkRoot,'Create an isolated Desktop work copy, run read-only checks, write results; no installs, no discovered tool execution')) {
    [ordered]@{ status='preview-or-declined'; wroteFiles=$false } | ConvertTo-Json
    exit 0
}

$gates = New-Object 'System.Collections.Generic.List[object]'
$fatal = $null
$version = 'unknown'

try {
    $null = Assert-PlainPath $resultDir -Directory
    $null = [IO.Directory]::CreateDirectory($resultDir)
    $null = Assert-PlainPath $logDir -Directory
    $null = [IO.Directory]::CreateDirectory($logDir)
    $null = Assert-PlainPath $evidenceDir -Directory
    $null = [IO.Directory]::CreateDirectory($evidenceDir)

    foreach ($record in $sourceRecords) {
        $null = Assert-PlainPath $record.path
        $bytes = [IO.File]::ReadAllBytes($record.path)
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $digest = ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','') } finally { $sha.Dispose() }
        if ($digest -ine $record.sha256) { throw 'Source changed after preflight; private copy is incomplete.' }
        $destination = Join-BoundedFile $projectCopy $record.relative
        $parent = Split-Path -Parent $destination
        $null = [IO.Directory]::CreateDirectory($parent)
        $null = Assert-PlainPath $destination
        $output = [IO.File]::Open($destination,[IO.FileMode]::CreateNew)
        try { $output.Write($bytes,0,$bytes.Length) } finally { $output.Dispose() }
    }

    $versionFile = Join-Path $projectCopy 'VERSION'
    if (Test-Path -LiteralPath $versionFile) { $version = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim() }

    $gates.Add((Test-Structure -Project $projectCopy -LogDir $logDir))
    $gates.Add((Test-Regression -Project $projectCopy))
    $gates.Add((Test-VersionConsistency -Project $projectCopy))
    $gates.Add((Test-Suite -Project $projectCopy -LogDir $logDir -Profile $Scope))
    $gates.Add((Test-Package -Project $projectCopy -ResultDir $resultDir -LogDir $logDir))
    $extra = Test-Evidence -EvidenceDir $evidenceDir -Project $projectCopy
    foreach ($g in $extra) { $gates.Add($g) }

    $passed = 0; $failed = 0; $notRun = 0
    foreach ($g in $gates) {
        if ($g.status -eq 'PASS') { $passed = $passed + 1 }
        elseif ($g.status -eq 'FAIL') { $failed = $failed + 1 }
        else { $notRun = $notRun + 1 }
    }
    $total = $gates.Count
    $percent = 0
    if ($total -gt 0) { $percent = [math]::Round(100.0 * $passed / $total, 0) }
    $readiness = 'ready'
    if ($failed -gt 0) { $readiness = 'not-ready' }
    elseif ($notRun -gt 0) { $readiness = 'partial' }

    $report = [ordered]@{
        schemaVersion = 1
        kind = 'release-readiness'
        version = $version
        finishedAt = [DateTime]::Now.ToString('o')
        workRoot = $WorkRoot
        sourceProject = $SourceProject
        profile = $Scope
        os = [Environment]::OSVersion.VersionString
        powershell = $PSVersionTable.PSVersion.ToString()
        executionPolicy = (Get-ExecutionPolicy).ToString()
        gates = $gates.ToArray()
        passedGates = $passed
        failedGates = $failed
        notRunGates = $notRun
        totalGates = $total
        readinessPercent = $percent
        readiness = $readiness
        installationValidated = $false
        releaseApproved = $false
    }

    $md = New-Object 'System.Collections.Generic.List[string]'
    $md.Add('# quick-dev-setup release readiness check')
    $md.Add('')
    $md.Add('- Date: ' + [DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss zzz'))
    $md.Add('- Version: ' + $version)
    $md.Add('- Host: ' + $report.os + ' | PowerShell ' + $report.powershell + ' | ExecutionPolicy ' + $report.executionPolicy)
    $md.Add('- Work root: ' + $WorkRoot)
    $md.Add('- Profile: ' + $Scope)
    $md.Add('- Readiness: ' + $readiness + ' (' + $percent + '% - ' + $passed + ' passed / ' + $failed + ' failed / ' + $notRun + ' not run)')
    $md.Add('')
    $md.Add('| Gate | Title | Status | Detail |')
    $md.Add('| --- | --- | --- | --- |')
    foreach ($g in $gates) { $md.Add('| ' + $g.id + ' | ' + $g.title + ' | **' + $g.status + '** | ' + $g.detail + ' |') }
    $md.Add('')
    $md.Add('## How to read this')
    $md.Add('')
    $md.Add('- A / R / S / E are automated; all must be PASS before release.')
    $md.Add('- B / C / D / F / G need evidence files in the evidence folder; missing evidence stays NOT_RUN.')
    $md.Add('- C and D need a designated test machine: keep installs inside one test root, capture a baseline first, clean up and re-check afterwards. Never modify pre-existing toolchains.')
    $md.Add('- D may only replace a component that this test installed itself.')
    $md.Add('- This run installed nothing and executed no discovered development tool.')
    [IO.File]::WriteAllText((Join-Path $resultDir 'report.md'),($md -join "`r`n"),$utf8)
    [IO.File]::WriteAllText((Join-Path $resultDir 'report.json'),($report | ConvertTo-Json -Depth 8),$utf8)
    $tpl = Join-Path $projectCopy 'tests/llm-test-report.md'
    if (Test-Path -LiteralPath $tpl) { Copy-Item -LiteralPath $tpl -Destination (Join-Path $resultDir 'manual-report-template.md') -Force }
}
catch {
    $fatal = $_.Exception.GetType().FullName
    Write-Verbose $_.Exception.Message
}

$outcome = [ordered]@{
    workRoot = $WorkRoot
    resultDir = $resultDir
    version = $version
    readiness = 'error'
    passed = 0
    failed = 0
    notRun = 0
    fatalException = $fatal
}

if ($null -eq $fatal) {
    $passed = 0; $failed = 0; $notRun = 0
    foreach ($g in $gates) {
        if ($g.status -eq 'PASS') { $passed = $passed + 1 }
        elseif ($g.status -eq 'FAIL') { $failed = $failed + 1 }
        else { $notRun = $notRun + 1 }
    }
    $outcome.passed = $passed
    $outcome.failed = $failed
    $outcome.notRun = $notRun
    if ($failed -gt 0) { $outcome.readiness = 'not-ready' }
    elseif ($notRun -gt 0) { $outcome.readiness = 'partial' }
    else { $outcome.readiness = 'ready' }
}

$outcome | ConvertTo-Json -Depth 4

if ($null -ne $fatal) { exit 2 }
if ($outcome.failed -gt 0) { exit 1 }
exit 0
