#requires -Version 5.1
<#
  把 Program.cs 编译成 开发环境助手-Skill接入器.exe（单个外壳，不含 payload）。
  依赖系统自带的 .NET Framework 编译器（Windows 10/11 自带），不需要装 SDK。
  产物不签名：尚未满足公开发行签名门禁；不建议绕过 SmartScreen、执行策略或安全保护。
#>
[CmdletBinding()]
param([string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$out = if ($OutputDirectory) { [IO.Path]::GetFullPath($OutputDirectory) } else { $PSScriptRoot }
$compilers = @(
  (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
  (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)
$csc = $compilers | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $csc) { throw '找不到 .NET Framework 4.x 的 csc.exe，无法编译外壳。' }

$cs = Join-Path $PSScriptRoot 'Program.cs'
if (-not (Test-Path -LiteralPath $cs)) { throw "找不到 $cs" }
if (-not (Test-Path -LiteralPath $out)) { $null = New-Item -ItemType Directory -Path $out -Force }
$exe = Join-Path $out '开发环境助手-Skill接入器.exe'

& $csc /nologo /target:exe /platform:anycpu /optimize+ "/out:$exe" $cs
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) { throw '编译失败。' }

$size = (Get-Item -LiteralPath $exe).Length
[ordered]@{ exe = $exe; bytes = $size; compiler = $csc; needs = 'qds-install.ps1（同目录）' } | ConvertTo-Json
