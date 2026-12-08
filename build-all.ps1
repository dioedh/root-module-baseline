# 批量打包 modules\ 下所有模块
# 用法: .\build-all.ps1 [-NoBump]
param([switch]$NoBump)

$ErrorActionPreference = 'Continue'
$root = $PSScriptRoot
$mods = Join-Path $root 'modules'

if (-not (Test-Path -LiteralPath $mods)) { throw "缺少 modules 目录: $mods" }

$dirs = Get-ChildItem -LiteralPath $mods -Directory | Sort-Object Name
if (-not $dirs) { Write-Output '[空] modules\ 下没有模块'; return }

$ok = 0; $bad = 0
foreach ($d in $dirs) {
    $b = Join-Path $d.FullName 'build.ps1'
    if (-not (Test-Path -LiteralPath $b)) {
        Write-Output "[跳过] $($d.Name): 没有 build.ps1"
        continue
    }
    Write-Output "===================== $($d.Name) ====================="
    Push-Location -LiteralPath $d.FullName
    try {
        if ($NoBump) { & $b -NoBump } else { & $b }
        if ($LASTEXITCODE -eq 0) { $ok++ } else { $bad++; Write-Output "[失败] $($d.Name) 检查未通过" }
    } catch {
        $bad++
        Write-Output "[失败] $($d.Name): $($_.Exception.Message)"
    } finally {
        Pop-Location
    }
}

Write-Output ''
Write-Output "==== 汇总: 成功 $ok 个, 失败 $bad 个 ===="
if ($bad -gt 0) { exit 1 } else { exit 0 }
