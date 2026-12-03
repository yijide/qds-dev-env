#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param([string]$OutputDirectory)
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


$root = Split-Path -Parent $PSScriptRoot
$null = Assert-PlainPath $root -Directory
$out = if ($OutputDirectory) { [IO.Path]::GetFullPath($OutputDirectory) } else { Join-Path $root 'dist' }
$null = Assert-PlainPath $out -Directory
$manifestPath = Join-BoundedFile $root 'release-files.json'
$manifest = [IO.File]::ReadAllText($manifestPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
if ($manifest.schemaVersion -ne 1 -or -not $manifest.files -or @($manifest.files).Count -gt 10000) { throw 'Invalid release manifest.' }
$records = New-Object Collections.Generic.List[object]
$seen = @{}
foreach ($relative in @($manifest.files)) {
  if ($relative -isnot [string]) { throw 'Manifest entries must be strings.' }
  $rel = Assert-RelativeFile $relative
  if ($seen.ContainsKey($rel)) { throw "Duplicate manifest entry: $rel" }
  $seen[$rel] = $true
  $path_ = Join-BoundedFile $root $rel
  if (-not [IO.File]::Exists($path_)) { throw "Missing source file: $rel" }
  $records.Add([pscustomobject]@{ path = $path_; relative = ('quick-dev-setup/' + $rel); sha256 = (Get-FileHash -LiteralPath $path_ -Algorithm SHA256).Hash })
}
foreach ($name in @('VERSION','SKILL.md','release-files.json','scripts/validate-skill.ps1')) { if (-not $seen.ContainsKey($name)) { throw "Required entry missing: $name" } }
$validator = Join-BoundedFile $root 'scripts/validate-skill.ps1'
$structureText = @(& $validator -Root $root) -join "`n"
try { $structure = $structureText | ConvertFrom-Json } catch { throw 'Structure validator returned invalid data.' }
if ($structure.passed -ne $true) { throw 'Structure validation failed; no archive created.' }
$version = [IO.File]::ReadAllText((Join-BoundedFile $root 'VERSION'), [Text.Encoding]::UTF8).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?$') { throw 'Invalid VERSION.' }
$zipPath = Join-Path $out ('quick-dev-setup-' + $version + '.zip')
$hashPath = $zipPath + '.sha256'
foreach ($p in @($zipPath, $hashPath)) { $null = Assert-PlainPath $p; if (Test-Path -LiteralPath $p) { throw 'Output exists; choose a new directory. No overwrite performed.' } }
if (-not $PSCmdlet.ShouldProcess($out,'Create verified candidate ZIP and SHA-256 sidecar; not a release approval')) { return }
if (-not [IO.Directory]::Exists($out)) { $null = [IO.Directory]::CreateDirectory($out) }
$null = Assert-PlainPath $out -Directory
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
# Stage and verify before publishing. The final ZIP name is the commit marker.
$id = [Guid]::NewGuid().ToString('N')
$tempZipPath = Join-Path $out ('.qds-package-' + $id + '.partial.zip')
$tempHashPath = Join-Path $out ('.qds-package-' + $id + '.partial.sha256')
$hashPublished = $false
$zipPublished = $false
try {
  $null = Assert-PlainPath $tempZipPath
  $stream = [IO.File]::Open($tempZipPath, [IO.FileMode]::CreateNew)
  $archive = $null
  try {
    $archive = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create, $false)
    foreach ($record in @($records | Sort-Object relative)) {
      $null = Assert-PlainPath $record.path
      $bytes = [IO.File]::ReadAllBytes($record.path)
      $sha = [Security.Cryptography.SHA256]::Create()
      try { $digest = ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '') } finally { $sha.Dispose() }
      if ($digest -ine $record.sha256) { throw 'Source changed after preflight; candidate cannot be published.' }
      $entry = $archive.CreateEntry($record.relative, [IO.Compression.CompressionLevel]::Optimal)
      $entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
      $dst = $entry.Open(); try { $dst.Write($bytes, 0, $bytes.Length) } finally { $dst.Dispose() }
    }
  } finally { if ($null -ne $archive) { $archive.Dispose() }; $stream.Dispose() }
  $null = Assert-PlainPath $tempZipPath
  $check = [IO.Compression.ZipFile]::OpenRead($tempZipPath)
  try {
    if ($check.Entries.Count -ne $records.Count) { throw 'Candidate entry count mismatch.' }
    $map = @{}; foreach ($record in $records) { $map[$record.relative] = $record.sha256 }
    $zipSeen = @{}
    foreach ($entry in $check.Entries) {
      if (-not $map.ContainsKey($entry.FullName) -or $zipSeen.ContainsKey($entry.FullName)) { throw 'ZIP has unknown or duplicate entries.' }
      $zipSeen[$entry.FullName] = $true
      $src = $entry.Open(); $sha = [Security.Cryptography.SHA256]::Create()
      try { $digest = ([BitConverter]::ToString($sha.ComputeHash($src))).Replace('-', '') } finally { $sha.Dispose(); $src.Dispose() }
      if ($digest -ine $map[$entry.FullName]) { throw 'ZIP content verification failed.' }
    }
  } finally { $check.Dispose() }
  $hash = (Get-FileHash -LiteralPath $tempZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
  $null = Assert-PlainPath $tempHashPath
  $hashStream = [IO.File]::Open($tempHashPath, [IO.FileMode]::CreateNew)
  try { $bytes = [Text.Encoding]::UTF8.GetBytes($hash + '  ' + [IO.Path]::GetFileName($zipPath) + "`n"); $hashStream.Write($bytes, 0, $bytes.Length) } finally { $hashStream.Dispose() }
  $sidecarDigest = (Get-FileHash -LiteralPath $tempHashPath -Algorithm SHA256).Hash
  # Publish the sidecar first; the ZIP's final name appears only after all checks.
  foreach ($p in @($zipPath, $hashPath)) { $null = Assert-PlainPath $p; if (Test-Path -LiteralPath $p) { throw 'Output path occupied after preflight; no overwrite.' } }
  foreach ($p in @($tempZipPath, $tempHashPath)) { $null = Assert-PlainPath $p }
  if ((Get-FileHash -LiteralPath $tempZipPath -Algorithm SHA256).Hash -ine $hash) { throw 'Candidate ZIP changed after verification.' }
  if ((Get-FileHash -LiteralPath $tempHashPath -Algorithm SHA256).Hash -ine $sidecarDigest) { throw 'Candidate checksum changed after verification.' }
  [IO.File]::Move($tempHashPath, $hashPath); $hashPublished = $true
  $null = Assert-PlainPath $zipPath
  [IO.File]::Move($tempZipPath, $zipPath); $zipPublished = $true
} catch {
  $failure = $_.Exception.Message
  # Never remove an unknown file. Restore only our unchanged sidecar, singly.
  if ($hashPublished -and -not $zipPublished) {
    try {
      $null = Assert-PlainPath $hashPath; $null = Assert-PlainPath $tempHashPath
      if ((Get-FileHash -LiteralPath $hashPath -Algorithm SHA256).Hash -ieq $sidecarDigest -and -not (Test-Path -LiteralPath $tempHashPath)) { [IO.File]::Move($hashPath, $tempHashPath) }
    } catch { Write-Warning 'Sidecar restore failed; preserve evidence. An orphan SHA256 is not a complete release.' }
  }
  throw "Packaging failed; temporary candidates retained for inspection (not a release): $tempZipPath ; $tempHashPath . Reason: $failure"
}
[ordered]@{ kind='candidate-package'; zip=$zipPath; checksum=$hashPath; files=$records.Count; verified=$true; published=$false; releaseApproved=$false } | ConvertTo-Json
