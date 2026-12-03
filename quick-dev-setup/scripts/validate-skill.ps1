#requires -Version 5.1
[CmdletBinding()]
param([string]$Root)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# $PSScriptRoot is not reliable inside param defaults when launched via -File.
if (-not $Root) {
    $scriptDir = $PSScriptRoot
    if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
    $Root = Split-Path -Parent $scriptDir
}
$problems = New-Object 'System.Collections.Generic.List[string]'
try {
    $rootItem = Get-Item -LiteralPath $Root
    if (-not $rootItem.PSIsContainer) { throw 'Root must be a directory.' }
    $rootPath = $rootItem.FullName.TrimEnd('\','/')
    $prefix = $rootPath + [IO.Path]::DirectorySeparatorChar
    $manifest = Get-Content -LiteralPath (Join-Path $rootPath 'release-files.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1) { throw 'Unsupported manifest schema.' }
    $required = @('SKILL.md','README.md','LICENSE','VERSION','CHANGELOG.md','RELEASE_NOTES.md','SECURITY.md','CONTRIBUTING.md','release-files.json','references/java.md','references/database.md','references/c.md','references/python.md','references/report-template.md','references/host-compatibility.md','references/state-and-recovery.md','references/software-sources.md','platforms/README.md','platforms/windows.md','platforms/adapter-template.md','scripts/README.md','scripts/preflight.ps1','scripts/verify-environment.ps1','scripts/validate-skill.ps1','scripts/package.ps1','tests/self-test.ps1','tests/acceptance.md','tests/test-machine.md','docs/release.md','docs/support-matrix.md','docs/engineering-status.md','.gitignore','.github/ISSUE_TEMPLATE/bug_report.md','.github/pull_request_template.md','.github/workflows/check.yml')
    $required += @('scripts/run-vm-checks.ps1','scripts/validate-results.ps1','docs/win11-transfer-test.md','docs/agent-assisted-testing.md','docs/test-brief-template.md','tests/vm-result-template.md')
    $required += @('references/catalog.md','references/detection.md','references/replacement-policy.md','references/web-node.md','references/languages.md','references/devtools.md')
    $required += @('scripts/run-safe-suite.ps1','tests/test-cases.json','tests/llm-test-plan.md','tests/llm-test-report.md','references/sources-and-mirrors.md','config/sources.json','scripts/run-release-check.ps1','tests/regression-markers.json','tests/evidence-requirements.json')
    foreach ($requiredFile in $required) {
        if ($requiredFile -cnotin $manifest.files) { $problems.Add("Required entry missing or wrong case: $requiredFile") }
    }
    $seen = @{}
    foreach ($relative in $manifest.files) {
        if ($relative -notmatch '^[A-Za-z0-9_.\-/]+$' -or $relative -match '(^|/)\.\.(/|$)' -or [IO.Path]::IsPathRooted($relative)) { throw "Unsafe manifest entry: $relative" }
        if ($seen.ContainsKey($relative.ToLowerInvariant())) { throw "Duplicate manifest entry: $relative" }
        $seen[$relative.ToLowerInvariant()] = $true
        $path = [IO.Path]::GetFullPath((Join-Path $rootPath $relative))
        if (-not $path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Manifest path escapes root.' }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $problems.Add("Missing: $relative"); continue }
        $item = Get-Item -LiteralPath $path
        $cursor = $item
        while ($null -ne $cursor) {
            if (($cursor.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse path not allowed: $relative" }
            if ($cursor.FullName -eq $rootPath) { break }
            if ($cursor -is [IO.FileInfo]) { $cursor=$cursor.Directory } else { $cursor=$cursor.Parent }
        }
        if ($item.Length -eq 0) { $problems.Add("Empty: $relative") }
        if ($item.Extension -eq '.ps1') {
            $tokens=$null; $parseErrors=$null
            $null = [Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$parseErrors)
            foreach ($problem in $parseErrors) { $problems.Add("PowerShell syntax: $relative : $($problem.Message)") }
            $bytes = [IO.File]::ReadAllBytes($path)
            if (@($bytes | Where-Object { $_ -gt 127 }).Count -gt 0) { $problems.Add("Script must be ASCII for Windows PowerShell 5.1: $relative") }
        }
        if ($item.Extension -eq '.json') {
            try { $null = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $problems.Add("Invalid JSON: $relative") }
        }
        if ($item.Extension -eq '.md') {
            $text = Get-Content -LiteralPath $path -Raw -Encoding UTF8
            foreach ($match in [regex]::Matches($text,'\]\(([^)]+)\)')) {
                $target = $match.Groups[1].Value.Trim('<','>')
                if ($target -match '^(https?://|mailto:|#)') { continue }
                $target = ($target -split '#',2)[0]
                if (-not $target) { continue }
                $linked = [IO.Path]::GetFullPath((Join-Path $item.DirectoryName $target))
                if (-not $linked.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { $problems.Add("Link escapes package: $relative -> $target"); continue }
                $linkedRelative = $linked.Substring($prefix.Length).Replace('\','/').ToLowerInvariant()
                if (-not $seen.ContainsKey($linkedRelative) -and $linkedRelative -notin @($manifest.files | ForEach-Object { $_.ToLowerInvariant() })) { $problems.Add("Link missing from release manifest: $relative -> $target") }
                if (-not (Test-Path -LiteralPath $linked -PathType Leaf)) { $problems.Add("Broken local link: $relative -> $target") }
            }
        }
    }
    $skill = Get-Content -LiteralPath (Join-Path $rootPath 'SKILL.md') -Raw -Encoding UTF8
    if ($skill -notmatch '\A---\r?\nname: quick-dev-setup\r?\ndescription: [^\r\n]+\r?\n---') { $problems.Add('Invalid minimal SKILL frontmatter.') }
    if ($skill -match '\$\{CLAUDE_|allowed-tools:|!`') { $problems.Add('Host-specific executable frontmatter found.') }
    $version = (Get-Content -LiteralPath (Join-Path $rootPath 'VERSION') -Raw -Encoding UTF8).Trim()
    if ($version -notmatch '^\d+\.\d+\.\d+(-[a-z0-9.-]+)?$') { $problems.Add('Invalid release VERSION.') }
    $license = Get-Content -LiteralPath (Join-Path $rootPath 'LICENSE') -Raw -Encoding UTF8
    if ($license -notmatch 'MIT License' -or $license -notmatch 'Permission is hereby granted') { $problems.Add('Expected MIT license text.') }
} catch { $problems.Add($_.Exception.Message) }
# Local artifacts must not travel with a distributed copy: another machine's results
# could be mistaken for this machine's evidence.
$warnings = New-Object 'System.Collections.Generic.List[string]'
try {
    foreach ($artifact in @('test-results','dist')) {
        $artifactPath = Join-Path $rootPath $artifact
        if (Test-Path -LiteralPath $artifactPath) {
            $warnings.Add('Local artifact present: ' + $artifact + ' (exclude it before sharing; it is not evidence for another machine)')
        }
    }
} catch { $warnings.Add('Artifact scan failed.') }
[ordered]@{ kind='structure-check'; passed=($problems.Count -eq 0); issues=@($problems.ToArray()); warnings=@($warnings.ToArray()); installationValidated=$false } | ConvertTo-Json -Depth 5
if ($problems.Count -gt 0) { exit 1 }
exit 0
