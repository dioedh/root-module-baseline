# 上传前缺陷检测：串行三遍（R15 的机器化）
# 用法: .\tools\run-3x.ps1 [-Root <模块目录>] [-Runs 3] [-NoVerify]
# 规则：每遍都跑静态 check.ps1；动态 verify.ps1 只有在设备在线时跑。
# 判定：任一遍有 FAIL，或后一遍比第一遍多出问题，即整体失败。
param(
    [string]$Root = '',
    [int]$Runs = 3,
    [switch]$NoVerify
)
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Root)) {
    # 默认根要能自己找到套件：仓库根没有 tools\check.ps1，check/verify 在 模块基线 或 LSP骨架 里。
    $guess = Split-Path -Parent $PSScriptRoot
    if (-not (Test-Path -LiteralPath (Join-Path $guess 'tools\check.ps1'))) {
        foreach ($sub in @('模块基线', 'LSP骨架')) {
            if (Test-Path -LiteralPath (Join-Path $guess ($sub + '\tools\check.ps1'))) { $guess = Join-Path $guess $sub; break }
        }
    }
    $Root = $guess
}
$Root = (Resolve-Path -LiteralPath $Root).Path
$psExe = (Get-Process -Id $PID).Path

$check = Join-Path $Root 'tools\check.ps1'
$verify = Join-Path $Root 'tools\verify.ps1'
if (-not (Test-Path -LiteralPath $check)) { throw "缺少 $check" }

function Get-Counts([string]$text) {
    if ($text -match '检查结束:\s*(\d+)\s*项失败,\s*(\d+)\s*项警告') {
        return [pscustomobject]@{ Fail = [int]$Matches[1]; Warn = [int]$Matches[2] }
    }
    return $null
}

$report = New-Object System.Collections.Generic.List[object]
for ($i = 1; $i -le $Runs; $i++) {
    $out = (& $psExe -NoProfile -File $check -Root $Root 2>&1) -join "`n"
    $checkExit = $LASTEXITCODE
    $c = Get-Counts $out
    if ($null -eq $c) {
        # 解析不到汇总行 = 这套判据对本次检测无效，按失败处理。
        # 以前这里兜底成 -1，而判定是 "> 0"，-1 永远不触发，等于假绿。
        $report.Add([pscustomobject]@{ 第几遍 = $i; 静态失败 = 1; 静态警告 = 0; 动态失败 = 0 })
        Write-Output ("  第 {0} 遍：check.ps1 没有可解析的汇总行（exit={1}），判据失效 → 按失败处理" -f $i, $checkExit)
        continue
    }
    if ($checkExit -ne 0 -and $c.Fail -eq 0) {
        # 汇总说 0 失败、退出码却不是 0，两者矛盾，按失败处理
        $c.Fail = 1
        Write-Output ("  第 {0} 遍：汇总写 0 失败但 exit={1}，自相矛盾 → 按失败处理" -f $i, $checkExit)
    }
    $vFail = 0
    $vState = if ($NoVerify) { '跳过' } elseif (-not (Test-Path -LiteralPath $verify)) { '无 verify.ps1，跳过' } else { '' }
    if (-not $NoVerify -and (Test-Path -LiteralPath $verify)) {
        & $psExe -NoProfile -File $verify -Root $Root -Json 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { $vFail = 1 }
    }
    $report.Add([pscustomobject]@{ 第几遍 = $i; 静态失败 = $c.Fail; 静态警告 = $c.Warn; 动态失败 = $vFail })
    if (-not $vState) { $vState = if ($vFail -eq 0) { '通过' } else { '失败' } }
    Write-Output ("  第 {0} 遍：静态 {1} 失败 / {2} 警告，动态 {3}" -f $i, $c.Fail, $c.Warn, $vState)
}

$first = $report[0]
$worse = @($report | Where-Object { $_.静态失败 -gt $first.静态失败 -or $_.动态失败 -gt $first.动态失败 })
$bad = @($report | Where-Object { $_.静态失败 -gt 0 -or $_.动态失败 -gt 0 })
if ($bad.Count -gt 0) {
    Write-Output ("--- 三遍检测未通过：{0} 遍存在问题，先修再上传 ---" -f $bad.Count)
    exit 1
}
if ($worse.Count -gt 0) {
    Write-Output '--- 三遍结果不稳定：后一遍比第一遍多出问题，按失败处理 ---'
    exit 1
}
Write-Output ("--- 三遍检测通过：{0} 遍结果一致，无 FAIL ---" -f $Runs)
exit 0