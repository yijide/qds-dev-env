#requires -Version 5.1
<#
  quick-dev-setup 薄启动器（安装 / 卸载 / 体检）
  只有一个职责：把 quick-dev-setup 这棵目录复制到宿主认的 Skill 目录，或从中按精确清单撤销。

  它不做的事（与项目铁律一致）：
  - 不安装、卸载任何开发软件；不下载；不联网。
  - 不修改 PATH / 环境变量 / 注册表；不需要管理员权限。
  - 不写宿主的插件或预设；不猜 Harness / Trae / WorkBuddy 的目录。
  - 删除只按安装回执里记录的精确文件清单执行；文件被改过就整体拒绝，绝不按名字批量删。

  用法示例：
    .\qds-install.ps1 -Action List
    .\qds-install.ps1 -Action Install -HostName claude -Scope user -DryRun
    .\qds-install.ps1 -Action Install -HostName claude -Scope user -Yes
    .\qds-install.ps1 -Action Uninstall -HostName claude -Scope user
#>
[CmdletBinding()]
param(
  [ValidateSet('List', 'Install', 'Uninstall', 'Doctor')]
  [string]$Action = 'List',
  [ValidateSet('claude', 'codex', 'harness', 'trae', 'workbuddy')]
  [string]$HostName = 'claude',
  [ValidateSet('user', 'project')]
  [string]$Scope = 'user',
  [string]$ProjectPath,
  [string]$Source,
  [string]$Root,
  [switch]$DryRun,
  [switch]$Yes,
  [switch]$Repair
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------- 基础 ----------
$script:SkillFolderName = 'quick-dev-setup'

function Write-Line {
  param([string]$Text, [string]$Kind = 'info')
  $mark = switch ($Kind) { 'ok' { '[ OK ]' } 'warn' { '[WARN]' } 'err' { '[FAIL]' } 'plan' { '[PLAN]' } default { '[ -- ]' } }
  Write-Host ($mark + ' ' + $Text)
}

function Get-HomeRoot {
  if ($Root) { return [IO.Path]::GetFullPath($Root) }
  return [IO.Path]::GetFullPath($env:USERPROFILE)
}

function Get-ProjectRoot {
  if ($ProjectPath) { return [IO.Path]::GetFullPath($ProjectPath) }
  return [IO.Path]::GetFullPath((Get-Location).Path)
}

function Get-InstallerRoot {
  return (Join-Path (Get-HomeRoot) '.qds-installer')
}

function Get-TargetKey {
  param([string]$Target)
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($Target).TrimEnd('\').ToLowerInvariant())))).Replace('-', '').ToLowerInvariant() }
  finally { $sha.Dispose() }
}
function Get-ReceiptPath {
  param([string]$HostId, [string]$ScopeId, [string]$Target)
  if (-not $Target) { $Target = (Get-HostInfo $HostId $ScopeId).Target }
  return (Join-Path (Join-Path (Get-InstallerRoot) 'receipts') ($HostId + '-' + $ScopeId + '-' + (Get-TargetKey $Target) + '.json'))
}

# 宿主支持表。Supported=$false 的宿主没有可确认的目录，启动器只给出显式读取方式，绝不猜路径。
function Get-HostInfo {
  param([string]$HostId, [string]$ScopeId)
  $home_ = Get-HomeRoot
  $project = Get-ProjectRoot
  switch ($HostId) {
    'claude' {
      $base = if ($ScopeId -eq 'project') { $project } else { $home_ }
      return [pscustomobject]@{
        Id = 'claude'; Name = 'Claude Code'; Supported = $true; Scope = $ScopeId
        Target = Join-Path (Join-Path (Join-Path $base '.claude') 'skills') $script:SkillFolderName
        Trigger = '/quick-dev-setup'
        Evidence = 'Claude Code 官方 Skills 文档：项目级 .claude/skills，个人级 ~/.claude/skills'
      }
    }
    'codex' {
      $base = if ($ScopeId -eq 'project') { $project } else { $home_ }
      return [pscustomobject]@{
        Id = 'codex'; Name = 'OpenAI Codex'; Supported = $true; Scope = $ScopeId
        Target = Join-Path (Join-Path (Join-Path $base '.agents') 'skills') $script:SkillFolderName
        Trigger = '$quick-dev-setup'
        Evidence = '官方 Build skills 文档：项目级 .agents/skills，用户级 $HOME/.agents/skills'
      }
    }
    default {
      $names = @{ harness = 'DeepSeek Harness'; trae = 'Trae'; workbuddy = 'WorkBuddy' }
      return [pscustomobject]@{
        Id = $HostId; Name = $names[$HostId]; Supported = $false; Scope = $ScopeId
        Target = $null; Trigger = $null
        Evidence = '未取得官方目录或导入格式证据：不猜路径，改用「显式读取目录」接入'
      }
    }
  }
}

function Get-SourceRoot {
  if ($Source) {
    $p = [IO.Path]::GetFullPath($Source)
    if (-not (Test-Path -LiteralPath $p)) { throw "找不到 Skill 源目录：$p" }
    return $p
  }
  $candidates = @(
    (Join-Path $PSScriptRoot $script:SkillFolderName),
    (Join-Path (Split-Path -Parent $PSScriptRoot) $script:SkillFolderName)
  )
  foreach ($c in $candidates) {
    if (Test-Path -LiteralPath (Join-Path $c 'SKILL.md')) { return [IO.Path]::GetFullPath($c) }
  }
  throw '找不到 quick-dev-setup 源目录。请用 -Source 指定包含 SKILL.md 的目录。'
}


# ---------- 统一文件安全边界（安装、回执、备份和清理共用） ----------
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
function Assert-SafeTarget {
  param([string]$Target)
  $full = Assert-PlainPath $Target -Directory
  if ($full -ieq (Get-HomeRoot).TrimEnd('\') -or [IO.Path]::GetFileName($full) -cne $script:SkillFolderName) { throw "拒绝不精确的 Skill 目标：$full" }
  return $full
}
function Ensure-PlainDirectory {
  param([string]$Path_)
  $full = Assert-PlainPath $Path_ -Directory
  if (-not (Test-Path -LiteralPath $full)) { $null = [IO.Directory]::CreateDirectory($full) }
  $null = Assert-PlainPath $full -Directory
}
function Get-FileDigest {
  param([string]$Path_)
  $null = Assert-PlainPath $Path_
  if (-not [IO.File]::Exists($Path_)) { throw "不是普通文件：$Path_" }
  $stream = [IO.File]::OpenRead($Path_); $sha = [Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-', '').ToLowerInvariant() } finally { $sha.Dispose(); $stream.Dispose() }
}
function Get-BytesDigest {
  param([byte[]]$Bytes)
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() } finally { $sha.Dispose() }
}
function Get-SourceVersion {
  param([string]$Root_)
  $v = Join-BoundedFile $Root_ 'VERSION'
  if (-not [IO.File]::Exists($v)) { throw '源缺少 VERSION。' }
  $value = [IO.File]::ReadAllText($v, [Text.Encoding]::UTF8).Trim()
  if ($value -notmatch '^\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?$') { throw '源 VERSION 不是有效发布版本。' }
  return $value
}
function Get-TreeRecords {
  param([string]$Base)
  $null = Assert-PlainPath $Base -Directory
  $out = New-Object Collections.Generic.List[object]
  $queue = New-Object Collections.Generic.Queue[string]
  $queue.Enqueue($Base)
  while ($queue.Count -gt 0) {
    $dir = $queue.Dequeue(); $null = Assert-PlainPath $dir -Directory
    foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force | Sort-Object Name)) {
      $null = Assert-PlainPath $item.FullName
      if ($item.PSIsContainer) { $queue.Enqueue($item.FullName) }
      else {
        $rel = Assert-RelativeFile ($item.FullName.Substring($Base.TrimEnd('\').Length + 1).Replace('\', '/'))
        $out.Add([pscustomobject]@{ path = $rel; sha256 = (Get-FileDigest $item.FullName) })
        if ($out.Count -gt 10000) { throw '目录超过 10000 文件，停止自动处理。' }
      }
    }
  }
  return $out.ToArray()
}
function Get-TreeDirectories {
  param([string]$Base)
  $queue = New-Object Collections.Generic.Queue[string]; $queue.Enqueue($Base)
  while ($queue.Count -gt 0) {
    $dir = $queue.Dequeue(); $null = Assert-PlainPath $dir -Directory
    foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force | Sort-Object Name)) {
      $null = Assert-PlainPath $item.FullName
      if ($item.PSIsContainer) { $queue.Enqueue($item.FullName); Assert-RelativeFile ($item.FullName.Substring($Base.TrimEnd('\').Length + 1).Replace('\', '/')) }
    }
  }
}
function Get-CopyList {
  param([string]$Root_)
  $null = Assert-PlainPath $Root_ -Directory
  $manifest = Join-BoundedFile $Root_ 'release-files.json'
  if (-not [IO.File]::Exists($manifest)) { throw '源必须提供 release-files.json；不退回未经审核的递归复制。' }
  if ((Get-Item -LiteralPath $manifest).Length -gt 1048576) { throw '发布清单过大。' }
  $doc = [IO.File]::ReadAllText($manifest, [Text.Encoding]::UTF8) | ConvertFrom-Json
  if ($doc.schemaVersion -ne 1 -or -not $doc.files -or @($doc.files).Count -gt 10000) { throw '发布清单 schema/数量无效。' }
  $seen = @{}; $records = New-Object Collections.Generic.List[object]
  foreach ($entry in @($doc.files)) {
    if ($entry -isnot [string]) { throw '清单条目必须是字符串。' }
    $rel = Assert-RelativeFile $entry
    if ($seen.ContainsKey($rel)) { throw "重复或大小写别名：$rel" }; $seen[$rel] = $true
    $file = Join-BoundedFile $Root_ $rel
    $records.Add([pscustomobject]@{ path = $rel; sha256 = (Get-FileDigest $file) })
  }
  if (-not $seen.ContainsKey('VERSION') -or -not $seen.ContainsKey('SKILL.md')) { throw '发布清单必须含 VERSION 和 SKILL.md。' }
  return [pscustomobject]@{ Files = $records.ToArray(); Source = $Root_ }
}
function Read-ValidatedReceipt {
  param([string]$Path_, [string]$Target)
  $null = Assert-PlainPath $Path_
  if (-not [IO.File]::Exists($Path_)) { return $null }
  if ((Get-Item -LiteralPath $Path_).Length -gt 1048576) { throw '回执过大。' }
  $bytes = [IO.File]::ReadAllBytes($Path_)
  $receipt = [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xfeff) | ConvertFrom-Json
  $receipt | Add-Member -NotePropertyName '_snapshotDigest' -NotePropertyValue (Get-BytesDigest $bytes)
  if ($receipt.kind -ne 'qds-install-receipt' -or $receipt.schemaVersion -notin @(1, 2) -or $receipt.host -ne $HostName -or $receipt.scope -ne $Scope -or [string]$receipt.target -ine $Target -or -not $receipt.files -or @($receipt.files).Count -gt 10000) { throw '回执身份/schema/目标不匹配，停止。' }
  $seen = @{}
  foreach ($entry in @($receipt.files)) {
    if ($entry.path -isnot [string] -or $entry.sha256 -isnot [string] -or $entry.sha256 -notmatch '^[0-9a-fA-F]{64}$') { throw '回执文件结构或哈希非法。' }
    $rel = Assert-RelativeFile $entry.path
    if ($seen.ContainsKey($rel)) { throw '回执含重复路径。' }; $seen[$rel] = $true
    $null = Join-BoundedFile $Target $rel
  }
  if (-not $seen.ContainsKey('VERSION') -or -not $seen.ContainsKey('SKILL.md')) { throw '回执缺少 Skill 必需文件。' }
  return $receipt
}
function Find-Receipt {
  param([string]$Target)
  $new = Get-ReceiptPath $HostName $Scope $Target
  if (Test-Path -LiteralPath $new) { return [pscustomobject]@{ Path = $new; Data = (Read-ValidatedReceipt $new $Target) } }
  $legacy = Join-Path (Join-Path (Get-InstallerRoot) 'receipts') ($HostName + '-' + $Scope + '.json')
  $null = Assert-PlainPath $legacy
  if ([IO.File]::Exists($legacy)) {
    $old = [IO.File]::ReadAllText($legacy, [Text.Encoding]::UTF8) | ConvertFrom-Json
    if ([string]$old.target -ieq $Target) { return [pscustomobject]@{ Path = $legacy; Data = (Read-ValidatedReceipt $legacy $Target) } }
  }
  return [pscustomobject]@{ Path = $new; Data = $null }
}
function Assert-ReceiptContent {
  param($Receipt, [string]$Target, [switch]$AllowMissing)
  foreach ($entry in @($Receipt.files)) {
    $file = Join-BoundedFile $Target $entry.path
    if (-not [IO.File]::Exists($file)) { if ($AllowMissing) { continue }; throw "受管文件缺失，不能报完整安装：$($entry.path)；需明确 -Repair。" }
    if ((Get-FileDigest $file) -ine $entry.sha256) { throw "受管文件已修改，停止自动覆盖或删除：$($entry.path)" }
  }
}
function Copy-RecordsSafe {
  param([string]$From, [string]$To, [object[]]$Records)
  Ensure-PlainDirectory $To
  foreach ($entry in $Records) {
    $src = Join-BoundedFile $From $entry.path; $dst = Join-BoundedFile $To $entry.path
    $bytes = [IO.File]::ReadAllBytes($src)
    if ((Get-BytesDigest $bytes) -ine $entry.sha256) { throw "复制前文件变化：$($entry.path)" }
    Ensure-PlainDirectory (Split-Path -Parent $dst)
    $null = Assert-PlainPath $dst
    [IO.File]::WriteAllBytes($dst, $bytes)
    if ((Get-FileDigest $dst) -ine $entry.sha256) { throw '复制后校验失败。' }
  }
}
function Remove-TreeVerified {
  param([string]$Base, [object[]]$Expected)
  $actual = @(Get-TreeRecords $Base)
  if ($actual.Count -ne $Expected.Count) { throw '清理目录内容变化；保留现场。' }
  $map = @{}; foreach ($entry in $Expected) { $map[$entry.path] = $entry.sha256 }
  foreach ($entry in $actual) { if (-not $map.ContainsKey($entry.path) -or $map[$entry.path] -ine $entry.sha256) { throw '清理目录哈希变化；保留现场。' } }
  foreach ($entry in $actual) { $file = Join-BoundedFile $Base $entry.path; if ((Get-FileDigest $file) -ine $entry.sha256) { throw '删除前文件变化。' }; Remove-Item -LiteralPath $file -Force }
  # Never use recursive Remove-Item. Every remaining directory is checked before an empty-only delete.
  $dirs = New-Object Collections.Generic.List[string]; $queue = New-Object Collections.Generic.Queue[string]; $queue.Enqueue($Base)
  while ($queue.Count -gt 0) { $dir = $queue.Dequeue(); $null = Assert-PlainPath $dir -Directory; foreach ($item in @(Get-ChildItem -LiteralPath $dir -Force | Sort-Object Name)) { $null = Assert-PlainPath $item.FullName; if (-not $item.PSIsContainer) { throw '清理期间出现新文件。' }; $queue.Enqueue($item.FullName); $dirs.Add($item.FullName) } }
  foreach ($dir in @($dirs | Sort-Object { $_.Length } -Descending) + @($Base)) { $null = Assert-PlainPath $dir -Directory; if (@(Get-ChildItem -LiteralPath $dir -Force).Count) { throw '目录非空，拒绝删除。' }; [IO.Directory]::Delete($dir, $false) }
}
function Write-AtomicJson {
  param([string]$Path_, $Data)
  Ensure-PlainDirectory (Split-Path -Parent $Path_)
  $null = Assert-PlainPath $Path_
  if ((Test-Path -LiteralPath $Path_) -and -not [IO.File]::Exists($Path_)) { throw '回执/日志目标不是普通文件。' }
  $temp = $Path_ + '.tmp-' + [Guid]::NewGuid().ToString('N'); $null = Assert-PlainPath $temp
  try {
    [IO.File]::WriteAllText($temp, ($Data | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding($false)))
    $null = Assert-PlainPath $Path_
    if ([IO.File]::Exists($Path_)) { [IO.File]::Replace($temp, $Path_, [System.Management.Automation.Language.NullString]::Value) } else { [IO.File]::Move($temp, $Path_) }
  } finally { if ([IO.File]::Exists($temp)) { $null = Assert-PlainPath $temp; Remove-Item -LiteralPath $temp -Force } }
}
function Invoke-Change {
  $info = Get-HostInfo $HostName $Scope
  if (-not $info.Supported) { Write-Line ($info.Name + '：' + $info.Evidence + '；请显式读取 quick-dev-setup/SKILL.md。未复制/删除文件。') warn; return 1 }
  if ($Scope -eq 'project' -and -not $ProjectPath) { throw '项目级操作必须显式提供 -ProjectPath。' }
  $target = Assert-SafeTarget $info.Target
  $receiptPath = Get-ReceiptPath $HostName $Scope $target
  $found = Find-Receipt $target
  $copies = $null; $version = $null
  if ($Action -eq 'Install') { $source_ = Get-SourceRoot; $version = Get-SourceVersion $source_; $copies = Get-CopyList $source_ }
  if ($Action -eq 'Uninstall' -and -not $found.Data) { Write-Line '没有匹配当前精确目标的有效回执，未删除任何文件。' warn; return 1 }
  $existing = @(); $extras = @(); $existingDirs = @(); $extraDirs = @()
  if (Test-Path -LiteralPath $target) {
    $existing = @(Get-TreeRecords $target); $existingDirs = @(Get-TreeDirectories $target)
    if (-not $found.Data) { throw '已有目录没有有效归属回执，拒绝覆盖。保留目录并由用户另行处理。' }
    Assert-ReceiptContent $found.Data $target -AllowMissing:($Action -eq 'Uninstall' -or $Repair)
    $owned = @{}; foreach ($entry in @($found.Data.files)) { $owned[$entry.path] = $true }
    $extras = @($existing | Where-Object { -not $owned.ContainsKey($_.path) })
    $extraDirs = @($existingDirs | Where-Object { $d = $_; -not @($owned.Keys | Where-Object { $_.StartsWith($d + '/', [StringComparison]::OrdinalIgnoreCase) }).Count })
    if ($Action -eq 'Install') {
      $newOwned = @{}; foreach ($entry in $copies.Files) { $newOwned[$entry.path] = $true }
      foreach ($entry in $extras) { if ($newOwned.ContainsKey($entry.path)) { throw "新发布文件与用户文件冲突：$($entry.path)" } }
      $same = $found.Data.version -eq $version -and @($found.Data.files).Count -eq @($copies.Files).Count
      if ($same) { $oldHashes = @{}; foreach ($entry in $found.Data.files) { $oldHashes[$entry.path] = $entry.sha256 }; foreach ($entry in $copies.Files) { if (-not $oldHashes.ContainsKey($entry.path) -or $oldHashes[$entry.path] -ine $entry.sha256 -or -not [IO.File]::Exists((Join-BoundedFile $target $entry.path))) { $same = $false } } }
      if ($same) { Write-Line ('同版本文件与回执完整，未改动：' + $target) ok; return 0 }
    }
  }
  Write-Line ($Action + ' Skill -> ' + $target + '；开发软件不在本启动器操作范围。') plan
  if ($DryRun) { Write-Line '演练结束，未创建目录、日志或回执。' plan; return 0 }
  if (-not $Yes -and (Read-Host '确认上述 Skill 文件操作？(y/N)') -notmatch '^(y|yes|是)$') { Write-Line '已取消。'; return 1 }
  $installer = Get-InstallerRoot; $key = Get-TargetKey $target
  Ensure-PlainDirectory (Join-Path $installer 'locks')
  $lockPath = Join-Path (Join-Path $installer 'locks') ($key + '.lock'); $null = Assert-PlainPath $lockPath
  $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
  $parent = Split-Path -Parent $target; $id = [Guid]::NewGuid().ToString('N')
  $stage = Join-Path $parent ('.qds-stage-' + $id); $rollback = Join-Path $parent ('.qds-rollback-' + $id)
  $journalPath = Join-Path (Join-Path $installer 'transactions') ($key + '.json')
  $staged = @(); $committed = $false; $oldMoved = $false; $newMoved = $false; $journalOwned = $false
  try {
    $null = Assert-SafeTarget $target; $null = Assert-PlainPath $journalPath
    if (Test-Path -LiteralPath $journalPath) { throw "旧事务尚未清理：$journalPath。停止重试；先按日志和已验证备份恢复，不自动删除未知路径。" }
    # Re-read receipt and all files while holding the per-target lock.
    $locked = Find-Receipt $target
    if ([bool]$locked.Data -ne [bool]$found.Data -or ($found.Data -and ($locked.Path -ine $found.Path -or $locked.Data._snapshotDigest -ine $found.Data._snapshotDigest))) { throw '操作期间回执变化，重新预览。' }
    if (Test-Path -LiteralPath $target) {
      Assert-ReceiptContent $locked.Data $target -AllowMissing:($Action -eq 'Uninstall' -or $Repair)
      $current = @(Get-TreeRecords $target)
      if ((@(Get-TreeDirectories $target) | ConvertTo-Json -Compress) -cne ($existingDirs | ConvertTo-Json -Compress)) { throw '操作期间目录结构变化。' }
      if (($current | ConvertTo-Json -Compress) -cne ($existing | ConvertTo-Json -Compress)) { throw '操作期间目录变化，重新预览。' }
    } elseif ($existing.Count) { throw '操作期间目标消失。' }
    Ensure-PlainDirectory $parent
    Ensure-PlainDirectory $stage
    Copy-RecordsSafe $target $stage $extras
    foreach ($dir in $extraDirs) { Ensure-PlainDirectory (Join-BoundedFile $stage $dir) }
    if ($Action -eq 'Install') { Copy-RecordsSafe $source_ $stage $copies.Files }
    $staged = @(Get-TreeRecords $stage)
    $backupPath = $null
    if ($existing.Count -or $existingDirs.Count) {
      $backupPath = Join-Path (Join-Path (Join-Path $installer 'backups') ($HostName + '-' + $Scope + '-' + $id)) $script:SkillFolderName
      Copy-RecordsSafe $target $backupPath $existing
      foreach ($dir in $existingDirs) { Ensure-PlainDirectory (Join-BoundedFile $backupPath $dir) }
      Write-Line ('变更前完整备份：' + $backupPath) ok
    }
    $journal = [ordered]@{ kind = 'qds-skill-transaction'; schemaVersion = 1; phase = 'staged'; action = $Action; target = $target; stage = $stage; rollback = $rollback; backup = $backupPath; receipt = $receiptPath; oldFiles = $existing; newFiles = $staged }
    Write-AtomicJson $journalPath $journal; $journalOwned = $true
    $null = Assert-SafeTarget $target; $null = Assert-PlainPath $stage -Directory; $null = Assert-PlainPath $rollback -Directory
    $finalFound = Find-Receipt $target
    if ([bool]$finalFound.Data -ne [bool]$found.Data -or ($found.Data -and ($finalFound.Path -ine $found.Path -or $finalFound.Data._snapshotDigest -ine $found.Data._snapshotDigest))) { throw '提交前回执变化；停止。' }
    if (Test-Path -LiteralPath $target) {
      if ((@(Get-TreeRecords $target) | ConvertTo-Json -Compress) -cne ($existing | ConvertTo-Json -Compress) -or (@(Get-TreeDirectories $target) | ConvertTo-Json -Compress) -cne ($existingDirs | ConvertTo-Json -Compress)) { throw '提交前目标内容变化；停止。' }
    }
    if (Test-Path -LiteralPath $target) { [IO.Directory]::Move($target, $rollback); $oldMoved = $true }
    if ($Action -eq 'Install' -or ($staged.Count -gt 0 -or $extraDirs.Count -gt 0)) { [IO.Directory]::Move($stage, $target); $newMoved = $true }
    $journal.phase = 'target-swapped'; Write-AtomicJson $journalPath $journal
    if ($Action -eq 'Install') {
      $newReceipt = [ordered]@{ kind = 'qds-install-receipt'; schemaVersion = 2; host = $HostName; scope = $Scope; target = $target; version = $version; installedAt = (Get-Date).ToString('o'); source = $source_; files = @($copies.Files) }
      Write-AtomicJson $receiptPath $newReceipt
    } else {
      $finalReceipt = Read-ValidatedReceipt $found.Path $target
      if (-not $finalReceipt -or $finalReceipt._snapshotDigest -ine $found.Data._snapshotDigest) { throw '删除前回执变化；恢复目标，不删除回执。' }
      $null = Assert-PlainPath $found.Path
      Remove-Item -LiteralPath $found.Path -Force
    }
    $committed = $true
    $journal.phase = 'committed'; Write-AtomicJson $journalPath $journal
    if ($Action -eq 'Install' -and $found.Data -and $found.Path -ine $receiptPath) {
      $legacyNow = Read-ValidatedReceipt $found.Path $target
      if (-not $legacyNow -or $legacyNow._snapshotDigest -ine $found.Data._snapshotDigest) { throw '新回执已提交，旧回执变化；保留旧回执和事务等待核验。' }
      $null = Assert-PlainPath $found.Path; Remove-Item -LiteralPath $found.Path -Force
    }
    if ($oldMoved) { Remove-TreeVerified $rollback $existing }
    if (Test-Path -LiteralPath $stage) { Remove-TreeVerified $stage $staged }
    $null = Assert-PlainPath $journalPath; Remove-Item -LiteralPath $journalPath -Force
    Write-Line ($Action + ' 已完成并核对回执；清单外用户文件保留。') ok
    if ($backupPath) { Write-Line ('本次备份保留（未自动删除）：' + $backupPath) }
    Write-Line ('安装状态目录：' + $installer + '；可能还包含其他目标的回执、事务与历史备份，不要整目录删除。')
    Write-Line '锁文件可为空且会保留；进程退出已释放文件锁。备份清理须在所有接入器退出、无待处理事务、确认不再恢复后逐目标核验；见 launcher/状态与备份清理说明.md。'
    if ($Action -eq 'Install') { Write-Line ('在宿主新会话输入 ' + $info.Trigger + '；先确认方案，再独立批准实际软件变更。') }
    return 0
  } catch {
    $reason = $_.Exception.Message
    if ($committed) { Write-Line ('文件和回执已提交，但备份/事务清理未完成；不回滚成功提交。详情：' + $reason + '；日志：' + $journalPath) warn; return 3 }
    try {
      if ($newMoved -and (Test-Path -LiteralPath $target)) { Remove-TreeVerified $target $staged }
      if ($oldMoved) { $null = Assert-SafeTarget $target; $null = Assert-PlainPath $rollback -Directory; [IO.Directory]::Move($rollback, $target) }
      if (Test-Path -LiteralPath $stage) {
        $partial = @(Get-TreeRecords $stage); $permitted = @{}
        foreach ($entry in @($extras)) { $permitted[$entry.path] = $entry.sha256 }
        if ($copies) { foreach ($entry in @($copies.Files)) { $permitted[$entry.path] = $entry.sha256 } }
        foreach ($entry in $partial) { if (-not $permitted.ContainsKey($entry.path) -or $permitted[$entry.path] -ine $entry.sha256) { throw '暂存目录存在未知或变化文件，保留现场。' } }
        Remove-TreeVerified $stage $partial
      }
      if ($journalOwned -and [IO.File]::Exists($journalPath)) { $null = Assert-PlainPath $journalPath; Remove-Item -LiteralPath $journalPath -Force }
      Write-Line ('变更失败，已恢复旧目标/未安装状态，可修正原因后重试：' + $reason) err
    } catch { Write-Line ('恢复未完成，停止操作并保留事务和备份：' + $journalPath + '；' + $_.Exception.Message) err }
    return 2
  } finally { $lock.Dispose() }
}
function Show-List {
  foreach ($id in @('claude', 'codex', 'harness', 'trae', 'workbuddy')) {
    foreach ($scope_ in @('user', 'project')) { $info = Get-HostInfo $id $scope_; if ($info.Supported) { Write-Line ($info.Name + ' [' + $scope_ + '] -> ' + $info.Target) } elseif ($scope_ -eq 'user') { Write-Line ($info.Name + '：' + $info.Evidence) warn } }
  }
  Write-Line '这里只接入/移除 Skill；开发软件由 AI 在明确授权和宿主审批后另行操作。'
}
function Show-Doctor {
  $source_ = Get-SourceRoot; $version = Get-SourceVersion $source_; $files = Get-CopyList $source_
  Write-Line ('源完整：' + $version + '，' + @($files.Files).Count + ' 个发布文件。') ok
  $info = Get-HostInfo $HostName $Scope
  if (-not $info.Supported) { Write-Line $info.Evidence warn; return 1 }
  if ($Scope -eq 'project' -and -not $ProjectPath) { throw '项目级体检必须显式提供 -ProjectPath。' }
  $target = Assert-SafeTarget $info.Target
  Write-Line ('只读体检精确目标：' + $target)
  $journalPath = Join-Path (Join-Path (Get-InstallerRoot) 'transactions') ((Get-TargetKey $target) + '.json')
  $null = Assert-PlainPath $journalPath
  if (Test-Path -LiteralPath $journalPath) { Write-Line ('存在未清理事务；停止安装/卸载，保留日志与备份：' + $journalPath) err; return 3 }
  $found = Find-Receipt $target
  if ($found.Data) {
    if (-not [IO.Directory]::Exists($target)) { Write-Line '回执存在但目标缺失；需核验备份和显式修复，不宣称完整。' err; return 2 }
    Assert-ReceiptContent $found.Data $target
    Write-Line ('已接入文件与回执一致；用户文件不计作受管文件。版本：' + $found.Data.version) ok
  } elseif (Test-Path -LiteralPath $target) { Write-Line '目标存在但没有有效归属回执；不能覆盖或卸载。' warn; return 1 }
  else { Write-Line '尚未接入Skill；源可读取不等于宿主加载已通过。' }
  Write-Line '开发软件、真实宿主GUI和安装卸载闭环不在本次体检范围。'
  return 0
}
$resultCode = 2
try {
  $resultCode = switch ($Action) { 'List' { Show-List; 0 } 'Doctor' { Show-Doctor } default { Invoke-Change } }
} catch { Write-Line ('已阻止操作：' + $_.Exception.Message) err; $resultCode = 2 }
# Structured exit envelope; startup/parameter/policy failures never reach this completion handler.
if ($env:QDS_LAUNCHER_PROTOCOL -eq 'qds-result-v1') { exit (22800 + [int]$resultCode) }
exit ([int]$resultCode)
