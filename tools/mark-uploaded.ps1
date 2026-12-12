<#
.SYNOPSIS
    记一次"该模块已上传仓库"的版本基线，供 check.ps1 判断"升了几个版本还没上传"。

.DESCRIPTION
    规范 R25：模块每升 5 个版本必须提醒上传仓库。提醒不能靠人记，
    所以把"上次上传时的 versionCode"落到模块目录的 `.upload-baseline` 里，
    由 check.ps1 第 21 段⑧ 每次检查时对比。差值到 5 就报警。

    这个文件不属于仓库内容（模块目录本就在 .gitignore 里），不参与打包：
    它是开发侧记录，build.ps1 的排除规则会把点开头的文件排除在包外。

.PARAMETER Module
    模块目录，例如 modules\autoegress。

.PARAMETER VersionCode
    手动指定基线值；省略则取当前 module.prop 的 versionCode。

.EXAMPLE
    .\tools\mark-uploaded.ps1 -Module ..\modules\autoegress
#>
param(
    [Parameter(Mandatory = $true)][string]$Module,
    [int]$VersionCode = 0
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Module)) { throw "模块目录不存在：$Module" }
$mod = (Resolve-Path -LiteralPath $Module).Path
$prop = Join-Path $mod 'module.prop'
if (-not (Test-Path -LiteralPath $prop)) { throw "没有 module.prop：$mod" }

$code = $VersionCode
if ($code -le 0) {
    $m = Select-String -LiteralPath $prop -Pattern '^\s*versionCode\s*=\s*(\d+)' | Select-Object -First 1
    if (-not $m) { throw 'module.prop 里没有 versionCode' }
    $code = [int]$m.Matches[0].Groups[1].Value
}

$file = Join-Path $mod '.upload-baseline'
$old = if (Test-Path -LiteralPath $file) { (Get-Content -LiteralPath $file -Raw).Trim() } else { '（无）' }
[IO.File]::WriteAllText($file, "$code`n", (New-Object Text.UTF8Encoding($false)))

Write-Output "模块 $mod"
Write-Output "上传基线 versionCode：$old → $code"
Write-Output '下次 check 会按这个值算"升了几个版本还没上传"。'