#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('java','javac','python','gcc','clang','mysql','psql','node','git','dotnet','go','rustc','cargo','php')][string]$Tool,
    [string]$ToolPath,
    [switch]$ExecuteVersionChecks,
    [string]$ExpectedSHA256,
    [ValidateRange(1024,65536)][int]$MaxOutputCharacters = 16384,
    [ValidateRange(1,120)][int]$TimeoutSeconds = 20
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Fixed arguments only; wrappers (including npm.cmd and mvn.cmd) are not authorized here.
$versionArguments = @{
    'java' = '-version'; 'javac' = '-version'
    'python' = '--version'; 'gcc' = '--version'; 'clang' = '--version'
    'mysql' = '--version'; 'psql' = '--version'; 'node' = '--version'
    'git' = '--version'; 'dotnet' = '--version'; 'go' = 'version'
    'rustc' = '--version'; 'cargo' = '--version'; 'php' = '--version'
}
$result = [ordered]@{ schemaVersion=1; kind='version-check'; executed=$false; tool=$Tool; path=$null; versionOutput=@(); processExitCode=$null; status='not-run'; installationValidated=$false; warning='A version check is not a build, login or IDE validation.' }
if (-not $ExecuteVersionChecks) {
    $result.status = 'plan-only'
    $result.warning = 'Nothing executed. To run trusted code, specify -ExecuteVersionChecks, -Tool, absolute local -ToolPath and -ExpectedSHA256 from independently verified evidence.'
    $result | ConvertTo-Json -Depth 5
    exit 0
}
try {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Windows native execution required.' }
    if (-not $Tool -or -not $ToolPath) { throw 'Explicit Tool and ToolPath are required.' }
    if ($ToolPath -notmatch '^[A-Za-z]:[\\/]' -or $ToolPath -match '[\r\n]') { throw 'Use an absolute local drive path.' }
    $fullPath = [IO.Path]::GetFullPath($ToolPath)
    $driveRoot = [IO.Path]::GetPathRoot($fullPath)
    $drive = [IO.DriveInfo]::new($driveRoot)
    if ($drive.DriveType -ne [IO.DriveType]::Fixed) { throw 'Use a fixed local drive.' }
    # Reject reparse directories before descending into a potentially remote target.
    $cursor = $driveRoot
    foreach ($segment in @($fullPath.Substring($driveRoot.Length) -split '[\\/]' | Where-Object { $_ })) {
        $cursor = Join-Path $cursor $segment
        $part = Get-Item -LiteralPath $cursor -ErrorAction Stop
        if (($part.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Reparse-point paths are not accepted by this helper.' }
    }
    $resolved = Get-Item -LiteralPath $fullPath -ErrorAction Stop
    if ($resolved.PSIsContainer -or $resolved.Extension -ine '.exe') { throw 'Only a local EXE is allowed; no wrappers or scripts.' }
    if ($resolved.BaseName -ine $Tool) { throw 'Executable basename must match the selected tool.' }
    if ($ExpectedSHA256 -notmatch '^[A-Fa-f0-9]{64}$') { throw 'A verified expected SHA256 is required; a filename is not trust evidence.' }
    $actualHash = (Get-FileHash -LiteralPath $resolved.FullName -Algorithm SHA256).Hash
    if ($actualHash -ine $ExpectedSHA256) { throw 'Executable SHA256 does not match the independently verified expectation.' }
    $result.path = $resolved.FullName
    $result['sha256'] = $actualHash.ToLowerInvariant()
    $result['maxOutputCharacters'] = $MaxOutputCharacters
    # No shell; no user-controlled argument text; execute only after caller verifies trust.
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $resolved.FullName
    $info.Arguments = $versionArguments[$Tool]
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $info
    try {
        if (-not $process.Start()) { throw 'Process did not start.' }
        $result.executed = $true
        # Concurrent fixed-size reads avoid deadlock AND unbounded ReadToEndAsync allocation.
        $outBuffer = New-Object char[] 1024; $errBuffer = New-Object char[] 1024
        $outText = New-Object Text.StringBuilder; $errText = New-Object Text.StringBuilder
        $outTask = $process.StandardOutput.ReadAsync($outBuffer, 0, $outBuffer.Length)
        $errTask = $process.StandardError.ReadAsync($errBuffer, 0, $errBuffer.Length)
        $clock = [Diagnostics.Stopwatch]::StartNew(); $total = 0
        while ($null -ne $outTask -or $null -ne $errTask) {
            if ($clock.ElapsedMilliseconds -gt $TimeoutSeconds * 1000) { $result.status = 'timeout'; break }
            foreach ($which in @('out','err')) {
                $task = if ($which -eq 'out') { $outTask } else { $errTask }
                if ($null -eq $task -or -not $task.IsCompleted) { continue }
                $count = $task.GetAwaiter().GetResult()
                $total += $count
                if ($total -gt $MaxOutputCharacters) { $result.status = 'output-limit'; break }
                if ($which -eq 'out') {
                    if ($count -eq 0) { $outTask = $null }
                    else { $null = $outText.Append($outBuffer, 0, $count); $outTask = $process.StandardOutput.ReadAsync($outBuffer, 0, $outBuffer.Length) }
                } else {
                    if ($count -eq 0) { $errTask = $null }
                    else { $null = $errText.Append($errBuffer, 0, $count); $errTask = $process.StandardError.ReadAsync($errBuffer, 0, $errBuffer.Length) }
                }
            }
            if ($result.status -eq 'output-limit') { break }
            [Threading.Thread]::Sleep(5)
        }
        if ($result.status -in @('timeout','output-limit')) {
            if (-not $process.HasExited) { $process.Kill() }
            $null = $process.WaitForExit(2000)
            $result.warning = 'Version query stopped by timeout/output limit. Only this process is stopped; descendants are not guaranteed stopped.'
        } elseif (-not $process.WaitForExit([Math]::Max(1, $TimeoutSeconds * 1000 - [int]$clock.ElapsedMilliseconds))) {
            $process.Kill(); $result.status = 'timeout'
        } else {
            $result.processExitCode = $process.ExitCode
            $raw = $outText.ToString() + "`n" + $errText.ToString()
            $result.versionOutput = @($raw -split '[\r\n]+' | Where-Object { $_ } | Select-Object -First 12 | ForEach-Object { if ($_.Length -gt 400) { $_.Substring(0,400) } else { $_ } })
            if ($process.ExitCode -eq 0) { $result.status = 'version-command-passed' } else { $result.status = 'version-command-failed' }
        }
    } finally { $process.Dispose() }
} catch {
    $result.status = 'error'
    $result.warning = 'Validation or execution failed. Review local exception privately; do not bypass host permissions or script policy.'
    Write-Verbose $_.Exception.Message
}
$result | ConvertTo-Json -Depth 5
if ($result.status -ne 'version-command-passed') { exit 1 }
exit 0
