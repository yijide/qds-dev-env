#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateRange(1,65535)][int[]]$Ports = @(),
    [ValidateSet('java','java-maven','python','c','node','node-runtime','node-npm','node-pnpm','node-yarn','git','dotnet','go','rust','php','database','database-mysql','database-postgresql','editor','editor-vscode','containers','containers-docker','containers-podman','mobile','mobile-android','mobile-flutter')]
    [string[]]$Components = @()
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Literal allowlist only. Categories include only the names listed here; no dependency expansion.
$componentCommands = @{
    'java' = @('java.exe','javac.exe')
    'java-maven' = @('mvn.cmd')
    'python' = @('python.exe','py.exe')
    'c' = @('gcc.exe','clang.exe','cl.exe')
    'node' = @('node.exe','npm.cmd','npx.cmd','pnpm.cmd','yarn.cmd','corepack.cmd')
    'node-runtime' = @('node.exe')
    'node-npm' = @('npm.cmd','npx.cmd')
    'node-pnpm' = @('pnpm.cmd')
    'node-yarn' = @('yarn.cmd')
    'git' = @('git.exe')
    'dotnet' = @('dotnet.exe')
    'go' = @('go.exe')
    'rust' = @('rustc.exe','cargo.exe')
    'php' = @('php.exe')
    'database' = @('mysql.exe','psql.exe')
    'database-mysql' = @('mysql.exe')
    'database-postgresql' = @('psql.exe')
    'editor' = @('code.cmd','codium.cmd','devenv.exe','idea64.exe','pycharm64.exe')
    'editor-vscode' = @('code.cmd')
    'containers' = @('docker.exe','podman.exe')
    'containers-docker' = @('docker.exe')
    'containers-podman' = @('podman.exe')
    'mobile' = @('adb.exe','emulator.exe','sdkmanager.bat','avdmanager.bat','flutter.bat','dart.exe','dart.bat')
    'mobile-android' = @('adb.exe','emulator.exe','sdkmanager.bat','avdmanager.bat')
    'mobile-flutter' = @('flutter.bat','dart.exe','dart.bat')
}
$selectedComponents = @($Components | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique)
$commandNames = @($selectedComponents | ForEach-Object { $componentCommands[$_] } | Select-Object -Unique)
# Read-only inventory. Never launch discovered programs or probe write access.
$result = [ordered]@{
    schemaVersion = 1
    kind = 'preflight'
    collectedAtUtc = [DateTime]::UtcNow.ToString('o')
    powershell = $PSVersionTable.PSVersion.ToString()
    platform = $null
    disks = @()
    selectedComponents = @($selectedComponents)
    selectionRequired = ($selectedComponents.Count -eq 0)
    commandScanPerformed = $false
    commands = @()
    ports = @()
    warnings = @()
    installationValidated = $false
}
if ($result.selectionRequired) {
    $result.warnings += 'Select a development direction and confirm components first. Pass -Components to inspect only that selection; no development commands are scanned by default.'
}
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    $result.warnings += 'Unsupported execution platform; Windows 10/11 native session required.'
    $result | ConvertTo-Json -Depth 8
    exit 2
}
# OS environment variables are mutable or may be absent in a host process.
# Native platform identity is reliable; WMI failure must remain explicitly unknown.
$result.platform = [ordered]@{
    nativePlatform = [Environment]::OSVersion.Platform.ToString()
    caption = $null; version = [Environment]::OSVersion.Version.ToString(); build = $null
    architecture = $null; supportedFamily = $null; targetMachineConfirmed = $false
    inspectionAvailable = $false; reportedBy = 'native-platform-only'
}
try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $supported = ($os.ProductType -eq 1 -and $os.Caption -match 'Windows (10|11)\b')
    $result.platform = [ordered]@{
        nativePlatform = [Environment]::OSVersion.Platform.ToString()
        inspectionAvailable = $true; reportedBy = 'Win32_OperatingSystem'
        caption = $os.Caption; version = $os.Version; build = $os.BuildNumber
        architecture = $os.OSArchitecture; supportedFamily = $supported
        targetMachineConfirmed = $false
    }
    if (-not $supported) { $result.warnings += 'OS family is outside the enabled scope.' }
} catch { $result.warnings += 'OS inspection unavailable; confirm target OS manually.' }
try {
    $result.disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
        [ordered]@{ drive = $_.DeviceID; freeBytes = $_.FreeSpace; sizeBytes = $_.Size; writable = 'not-probed' }
    })
} catch { $result.warnings += 'Fixed-disk inventory unavailable.' }
if ($commandNames.Count -gt 0) {
    $result.commandScanPerformed = $true
    # Inspect explicit fixed-drive PATH entries without executing or importing discovered code.
    $localPaths = @()
    foreach ($entry in @($env:Path -split ';')) {
        $entry = $entry.Trim().Trim('"')
        if ($entry -notmatch '^[A-Za-z]:[\\/]' -or $entry -match '[\r\n]') { continue }
        try {
            $full = [IO.Path]::GetFullPath($entry)
            $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))
            if ($drive.DriveType -ne [IO.DriveType]::Fixed) { continue }
            # Check each segment from the root before descending through it.
            $cursor = [IO.Path]::GetPathRoot($full)
            $safe = $true
            foreach ($segment in @($full.Substring($cursor.Length) -split '[\\/]' | Where-Object { $_ })) {
                $cursor = Join-Path $cursor $segment
                $item = Get-Item -LiteralPath $cursor -ErrorAction Stop
                if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $safe=$false; break }
            }
            if ($safe) { $localPaths += $full }
        } catch { continue }
    }
    foreach ($name in $commandNames) {
        $paths = @()
        foreach ($directory in @($localPaths | Select-Object -Unique)) {
            try {
                $candidate = Get-Item -LiteralPath (Join-Path $directory $name) -ErrorAction Stop
                if (-not $candidate.PSIsContainer -and -not ($candidate.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $paths += $candidate.FullName }
            } catch { continue }
        }
        $paths = @($paths | Select-Object -Unique)
        $discoveries = @($paths | ForEach-Object {
            [ordered]@{ path=$_; version=$null; versionStatus='not-checked'; executed=$false }
        })
        $result.commands += [ordered]@{ name=$name; paths=@($paths); discoveries=@($discoveries); executed=$false }
    }
    $result.warnings += 'Discovery is limited to selected literal names in fixed-drive PATH entries; aliases, reparse paths and non-PATH installations are skipped. Not found does not mean not installed.'
    $result.warnings += 'Every discovered path is reported, but versions remain not-checked. Confirm each exact path and trust before separately authorizing version execution; CMD/BAT wrappers need separate authorization outside verify-environment.ps1.'
}
if ($Ports.Count -gt 0) {
try {
    $tcp = @([System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners())
    $udp = @([System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveUdpListeners())
    foreach ($port in @($Ports | Sort-Object -Unique)) {
        $result.ports += [ordered]@{
            port = $port
            tcpListening = (@($tcp | Where-Object { $_.Port -eq $port }).Count -gt 0)
            udpListening = (@($udp | Where-Object { $_.Port -eq $port }).Count -gt 0)
        }
    }
} catch { $result.warnings += 'Port inspection unavailable; no conclusion about availability.' }
}
$result.warnings += 'Command paths may contain private user or organization names; redact before sharing.'
$result.warnings += 'No network, credential, write-access, signature, service, version or end-to-end verification performed.'
$result | ConvertTo-Json -Depth 8
if ($null -eq $result.platform -or -not $result.platform.supportedFamily) { exit 2 }
exit 0
