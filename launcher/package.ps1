#requires -Version 5.1
<# 全量预检后制作完整发布包；不联网、不安装、不覆盖已有ZIP。 #>
[CmdletBinding()]
param([string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
function Assert-RelativeFile {
  param([string]$Value)
  if (-not $Value -or $Value.Length -gt 1024 -or $Value -match '[\x00-\x1f\x7f<>:"|?*%]' -or $Value -match '^[\\/]' -or [IO.Path]::IsPathRooted($Value)) { throw "清单路径非法：$Value" }
  $parts = $Value.Replace('/', '\').Split('\')
  foreach ($part in $parts) {
    if (-not $part -or $part -eq '.' -or $part -eq '..' -or $part -match '[. ]$' -or $part -match '~\d' -or $part -match '^(?i:con|prn|aux|nul|com[0-9¹²³]|lpt[0-9¹²³])(?:\.|$)') { throw "清单路径含越界或别名：$Value" }
  }
  return ($parts -join '/')
}
function Assert-PlainPath {
  param([string]$Path_, [switch]$Directory)
  $full = [IO.Path]::GetFullPath($Path_).TrimEnd('\')
  if ($full -notmatch '^[A-Za-z]:\\') { throw "仅支持本地盘符绝对路径：$full" }
  $cursor = [IO.Path]::GetPathRoot($full)
  $parts = $full.Substring($cursor.Length).Split('\')
  for ($i = 0; $i -lt $parts.Length; $i++) {
    if (-not $parts[$i]) { continue }
    $cursor = Join-Path $cursor $parts[$i]
    try { $attributes = [IO.File]::GetAttributes($cursor) }
    catch [IO.FileNotFoundException] { continue }
    catch [IO.DirectoryNotFoundException] { continue }
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "拒绝联接点/符号链接：$cursor" }
    if (($i -lt $parts.Length - 1 -or $Directory) -and ($attributes -band [IO.FileAttributes]::Directory) -eq 0) { throw "父级或目录目标不是普通目录：$cursor" }
  }
  return $full
}
function Join-BoundedFile {
  param([string]$Base, [string]$Relative)
  $rel = Assert-RelativeFile $Relative
  $root_ = [IO.Path]::GetFullPath($Base).TrimEnd('\')
  $full = [IO.Path]::GetFullPath((Join-Path $root_ $rel.Replace('/', '\')))
  if (-not $full.StartsWith($root_ + '\', [StringComparison]::OrdinalIgnoreCase)) { throw "路径超出指定根目录：$Relative" }
  $null = Assert-PlainPath $full
  return $full
}

$root = Split-Path -Parent $PSScriptRoot
$null = Assert-PlainPath $root -Directory
$out = if ($OutputDirectory) { [IO.Path]::GetFullPath($OutputDirectory) } else { Join-Path $root 'dist' }
$null = Assert-PlainPath $out -Directory
$skill = Join-Path $root 'quick-dev-setup'
$manifestPath = Join-BoundedFile $skill 'release-files.json'
$manifest = [IO.File]::ReadAllText($manifestPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
if ($manifest.schemaVersion -ne 1 -or -not $manifest.files -or @($manifest.files).Count -gt 10000) { throw '发布清单无效。' }
$records = New-Object Collections.Generic.List[object]
$seen = @{}
function Add-Record {
  param([string]$Rel)
  $rel_ = Assert-RelativeFile $Rel
  if ($seen.ContainsKey($rel_)) { throw "发布包重复路径：$rel_" }
  $path_ = Join-BoundedFile $root $rel_
  if (-not [IO.File]::Exists($path_)) { throw "发布文件缺失：$rel_" }
  $seen[$rel_] = $true
  $records.Add([pscustomobject]@{ path = $path_; relative = $rel_; sha256 = (Get-FileHash -LiteralPath $path_ -Algorithm SHA256).Hash })
}
$required = @{}
foreach ($entry in @($manifest.files)) {
  if ($entry -isnot [string]) { throw '清单条目必须为字符串。' }
  $rel = Assert-RelativeFile $entry
  $required[$rel] = $true
  Add-Record ('quick-dev-setup/' + $rel)
}
foreach ($name in @('VERSION', 'SKILL.md', 'release-files.json')) { if (-not $required.ContainsKey($name)) { throw "清单缺少：$name" } }
$version = [IO.File]::ReadAllText((Join-BoundedFile $skill 'VERSION'), [Text.Encoding]::UTF8).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?$') { throw 'VERSION无效。' }
foreach ($name in @('开发环境助手-Skill接入器.exe', 'qds-install.ps1', 'README.md', 'Program.cs', 'build-exe.ps1', 'package.ps1', '状态与备份清理说明.md')) { Add-Record ('launcher/' + $name) }
# No recursive enumeration: inspect every directory before entering it.
$queue = New-Object Collections.Generic.Queue[string]
$queue.Enqueue((Join-Path $root 'qds-wizard'))
while ($queue.Count -gt 0) {
  $dir = $queue.Dequeue(); $null = Assert-PlainPath $dir -Directory
  foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force | Sort-Object Name)) {
    $null = Assert-PlainPath $item.FullName
    if ($item.PSIsContainer) {
      if ($item.Name -in @('node_modules', '.git', 'dist', 'npm-cache')) { throw '向导源目录含构建缓存，先移出发布目录。' }
      $queue.Enqueue($item.FullName)
    } else { Add-Record ($item.FullName.Substring($root.Length + 1).Replace('\', '/')) }
  }
}
foreach ($name in @('START-HERE.md', '使用说明.md', '打包形态决策.md', '修复与回归报告.md', '发布验收清单.md', '发布状态.json', '验证发布包.mjs', '真实环境验收操作清单.md')) { Add-Record $name }
if (-not $seen.ContainsKey('qds-wizard/catalog.mjs') -or -not $seen.ContainsKey('qds-wizard/local-qds-environment-wizard-0.3.0-alpha.7.tgz')) { throw '向导模块/离线归档缺失。' }
$zipPath = Join-Path $out ('开发环境助手-QDS-' + $version + '-发布候选版.zip')
$hashPath = $zipPath + '.sha256'
foreach ($p in @($zipPath, $hashPath)) { $null = Assert-PlainPath $p; if (Test-Path -LiteralPath $p) { throw '产物已存在，不覆盖。请换输出目录。' } }
if (-not [IO.Directory]::Exists($out)) { $null = [IO.Directory]::CreateDirectory($out) }; $null = Assert-PlainPath $out -Directory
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
      if ($digest -ine $record.sha256) { throw '预检后源内容变化，候选包不可发布。' }
      $entry = $archive.CreateEntry($record.relative, [IO.Compression.CompressionLevel]::Optimal)
      $entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
      $dst = $entry.Open(); try { $dst.Write($bytes, 0, $bytes.Length) } finally { $dst.Dispose() }
    }
  } finally { if ($null -ne $archive) { $archive.Dispose() }; $stream.Dispose() }
  $null = Assert-PlainPath $tempZipPath
  $check = [IO.Compression.ZipFile]::OpenRead($tempZipPath)
  try {
    if ($check.Entries.Count -ne $records.Count) { throw '候选包条目数不一致。' }
    $map = @{}; foreach ($record in $records) { $map[$record.relative] = $record.sha256 }
    $zipSeen = @{}
    foreach ($entry in $check.Entries) {
      if (-not $map.ContainsKey($entry.FullName) -or $zipSeen.ContainsKey($entry.FullName)) { throw 'ZIP含未知或重复条目。' }
      $zipSeen[$entry.FullName] = $true
      $src = $entry.Open(); $sha = [Security.Cryptography.SHA256]::Create()
      try { $digest = ([BitConverter]::ToString($sha.ComputeHash($src))).Replace('-', '') } finally { $sha.Dispose(); $src.Dispose() }
      if ($digest -ine $map[$entry.FullName]) { throw 'ZIP内容校验失败。' }
    }
  } finally { $check.Dispose() }
  $hash = (Get-FileHash -LiteralPath $tempZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
  $null = Assert-PlainPath $tempHashPath
  $hashStream = [IO.File]::Open($tempHashPath, [IO.FileMode]::CreateNew)
  try { $bytes = [Text.Encoding]::UTF8.GetBytes($hash + '  ' + [IO.Path]::GetFileName($zipPath) + "`n"); $hashStream.Write($bytes, 0, $bytes.Length) } finally { $hashStream.Dispose() }
  $sidecarDigest = (Get-FileHash -LiteralPath $tempHashPath -Algorithm SHA256).Hash
  # Publish the sidecar first; the ZIP's final name appears only after all checks.
  foreach ($p in @($zipPath, $hashPath)) { $null = Assert-PlainPath $p; if (Test-Path -LiteralPath $p) { throw '预检后产物路径被占用，不覆盖。' } }
  foreach ($p in @($tempZipPath, $tempHashPath)) { $null = Assert-PlainPath $p }
  if ((Get-FileHash -LiteralPath $tempZipPath -Algorithm SHA256).Hash -ine $hash) { throw '候选包在验证后变化。' }
  if ((Get-FileHash -LiteralPath $tempHashPath -Algorithm SHA256).Hash -ine $sidecarDigest) { throw '候选校验文件在验证后变化。' }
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
    } catch { Write-Warning '校验文件恢复失败，保留现场；不要把孤立sha256视为完整发布。' }
  }
  throw "打包失败，临时候选文件保留供检查（非发布包）：$tempZipPath；$tempHashPath。原因：$failure"
}
[ordered]@{ zip = $zipPath; sha256 = $hash; files = $records.Count; verified = $true } | ConvertTo-Json

