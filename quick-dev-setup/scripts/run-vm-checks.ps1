#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
    [switch]$ConfirmGuest,
    [ValidateSet('before-install','after-install')][string]$Phase = 'before-install',
    [ValidateSet('unspecified','DeepSeek-Harness','Claude-Code','Codex','Trae','WorkBuddy','other')][string]$AiTool = 'unspecified',
    [ValidateLength(0,80)][string]$AiToolVersion = '',
    [int[]]$Ports = @(),
    [string[]]$Components = @()
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$root = Split-Path -Parent $scriptDir
if (-not $ConfirmGuest) {
    [ordered]@{ status='confirmation-required'; wroteFiles=$false; message='Run inside the target Windows 11 guest; review docs/win11-transfer-test.md, then pass -ConfirmGuest. No test executed.' } | ConvertTo-Json
    exit 2
}
if (-not $PSCmdlet.ShouldProcess((Join-Path $root 'test-results'),'Run safe checks and write a new private report directory; no installs, network, privilege or policy changes')) {
    [ordered]@{ status='preview-or-declined'; wroteFiles=$false; installationValidated=$false } | ConvertTo-Json
    exit 0
}
$runDirectory = $null
try {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Windows native session required.' }
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    if ($os.ProductType -ne 1 -or $os.Caption -notmatch 'Windows (10|11)\b' -or [int]$os.BuildNumber -lt 10240) {
        throw 'This test entry requires a Windows 10/11 client machine (real or virtual); target could not be confirmed.'
    }
    # No remote/share/reparse report destinations; test in a local guest copy.
    $fullRoot = [IO.Path]::GetFullPath($root)
    if ($fullRoot -notmatch '^[A-Za-z]:[\\/]') { throw 'Copy the source into a local guest fixed drive first.' }
    $driveRoot = [IO.Path]::GetPathRoot($fullRoot)
    if ([IO.DriveInfo]::new($driveRoot).DriveType -ne [IO.DriveType]::Fixed) { throw 'A local fixed drive is required.' }
    $cursor = $driveRoot
    foreach ($segment in @($fullRoot.Substring($driveRoot.Length) -split '[\\/]' | Where-Object { $_ })) {
        $cursor = Join-Path $cursor $segment
        $item = Get-Item -LiteralPath $cursor
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Reparse paths are not accepted.' }
    }
    $reports = Join-Path $fullRoot 'test-results'
    if (Test-Path -LiteralPath $reports) {
        $item = Get-Item -LiteralPath $reports
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe report directory.' }
    } else { $null = New-Item -ItemType Directory -Path $reports }
    $runId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,12)
    $runDirectory = Join-Path $reports $runId
    $null = New-Item -ItemType Directory -Path $runDirectory
    $encoding = New-Object Text.UTF8Encoding($false)
    $report = [ordered]@{
        schemaVersion=1; kind='win11-guest-safe-checks'; runId=$runId; phase=$Phase
        collectedAtUtc=[DateTime]::UtcNow.ToString('o')
        aiTool=$AiTool; aiToolVersion=$AiToolVersion
        powershellVersion=$PSVersionTable.PSVersion.ToString()
        os=[ordered]@{ caption=$os.Caption; build=$os.BuildNumber; architecture=$os.OSArchitecture }
        guestConfirmedByUser=$true; virtualizationDetected=$false
        sourceVersion=$null; sourceFiles=@(); checks=@(); automaticChecksPassed=$false
        nativeSkillLoading='not-tested'; installationValidation='not-tested'; readyToPublish=$false
        privacy='Private report: paths and tool metadata require manual redaction before sharing.'
    }
    function Invoke-RecordedCheck {
        param([string]$Name,[string]$Script,[hashtable]$Arguments)
        $lines=@(); $exceptionType=$null
        try { $lines = @(& $Script @Arguments) }
        catch {
            $exceptionType=$_.Exception.GetType().FullName
            $lines += 'Check raised an exception. Inspect locally; do not bypass permissions or execution policy.'
        }
        $text = ($lines | ForEach-Object { [string]$_ }) -join "`n"
        $fileName = $Name + '.txt'
        [IO.File]::WriteAllText((Join-Path $runDirectory $fileName),$text,$encoding)
        # Verdict comes from the child JSON; a function scope cannot reliably read $LASTEXITCODE.
        $data = $null
        if ($null -eq $exceptionType -and $text.Trim()) {
            try { $data = $text | ConvertFrom-Json } catch { $data = $null }
        }
        return [pscustomobject]@{ name=$Name; evidence=$fileName; exceptionType=$exceptionType; text=$text; data=$data }
    }
    $structure = Invoke-RecordedCheck 'structure' (Join-Path $scriptDir 'validate-skill.ps1') @{ Root=$fullRoot }
    $structurePassed = ($null -ne $structure.data -and $structure.data.passed -eq $true)
    $report.checks += [ordered]@{ name=$structure.name; passed=$structurePassed; evidence=$structure.evidence; exceptionType=$structure.exceptionType }
    if ($structurePassed) {
        $manifest = Get-Content -LiteralPath (Join-Path $root 'release-files.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $report.sourceVersion = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw -Encoding UTF8).Trim()
        foreach ($relative in $manifest.files) {
            $report.sourceFiles += [ordered]@{ path=$relative; sha256=(Get-FileHash -LiteralPath (Join-Path $root $relative) -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
        $selfTest = Invoke-RecordedCheck 'self-test' (Join-Path $root 'tests/self-test.ps1') @{}
        $selfTestPassed = ($null -ne $selfTest.data -and $selfTest.data.passed -eq $true)
        $report.checks += [ordered]@{ name=$selfTest.name; passed=$selfTestPassed; evidence=$selfTest.evidence; exceptionType=$selfTest.exceptionType }
        $preflightArgs = @{ Ports=$Ports; Components=$Components }
        $preflight = Invoke-RecordedCheck 'preflight' (Join-Path $scriptDir 'preflight.ps1') $preflightArgs
        $preflightPassed = ($null -ne $preflight.data -and $null -ne $preflight.data.platform -and $preflight.data.platform.supportedFamily -eq $true)
        $report.checks += [ordered]@{ name=$preflight.name; passed=$preflightPassed; evidence=$preflight.evidence; exceptionType=$preflight.exceptionType }
        $report.automaticChecksPassed = ($selfTestPassed -and $preflightPassed)
        # A passing preflight can still carry partial-inventory warnings; no installation verdict is inferred.
    }
    [IO.File]::WriteAllText((Join-Path $runDirectory 'report.json'),($report | ConvertTo-Json -Depth 10),$encoding)
    $template = Join-Path $root 'tests/vm-result-template.md'
    if ($structurePassed -and (Test-Path -LiteralPath $template -PathType Leaf)) {
        [IO.File]::WriteAllText((Join-Path $runDirectory 'manual-results.md'),[IO.File]::ReadAllText($template),$encoding)
    }
    $summary = @(
        '# Windows 11 VM safe-check summary',
        '',
        ('Run: ' + $runId),
        ('Phase: ' + $Phase),
        ('Automatic checks passed: ' + $report.automaticChecksPassed),
        'Read each check output and its warnings. Partial inventory is possible.',
        'Native Skill loading: NOT TESTED.',
        'Development software installation: NOT TESTED.',
        'Publish readiness: NOT APPROVED.',
        'Complete manual-results.md with actual evidence; never paste passwords.',
        'Review/redact report paths and metadata before sharing.'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $runDirectory 'SUMMARY.md'),$summary,$encoding)
    [ordered]@{ reportDirectory=$runDirectory; automaticChecksPassed=$report.automaticChecksPassed; installationValidated=$false; readyToPublish=$false } | ConvertTo-Json
    if (-not $report.automaticChecksPassed) { exit 1 }
    exit 0
} catch {
    [ordered]@{ status='error'; exceptionType=$_.Exception.GetType().FullName; reportDirectory=$runDirectory; message='Safe checks could not finish; report directory may be partial. No install attempted. Review -Verbose locally; do not bypass security policy.'; installationValidated=$false } | ConvertTo-Json
    Write-Verbose $_.Exception.Message
    exit 2
}
