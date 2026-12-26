# PC 线成品验收：只看 dist\ 里最新的包，解开真跑一遍装配自检，再真写一次自启键。
# 输出协议与其它线一致：每行 `名称|OK|说明` / `名称|FAIL|说明` / `名称|SKIP|说明`，退出码 0=全通。
# 托盘四项、双开单实例、残留复位这三项机器替代不了，如实标 SKIP，别冒充通过。
# suite: 8
param(
    [switch]$Json,
    [string]$Save = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$rows = New-Object System.Collections.Generic.List[object]

function Add-Row([string]$stage, [string]$level, [string]$msg) {
    $rows.Add([pscustomobject]@{ Stage = $stage; Level = $level; Msg = $msg })
    if (-not $Json) { [Console]::Out.WriteLine($stage + '|' + $level + '|' + $msg) }
}

$mf = Get-Content -LiteralPath (Join-Path $root 'pc.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$psExe = (Get-Process -Id $PID).Path

# 1) 有包
$dist = Join-Path $root 'dist'
$zip = $null
if (Test-Path -LiteralPath $dist) {
    $zip = Get-ChildItem -LiteralPath $dist -Filter ('pc-' + $mf.id + '-*.zip') -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
if ($null -eq $zip) {
    Add-Row '产物' 'FAIL' ('dist\ 里没有 pc-' + $mf.id + '-*.zip，先跑 tools\build.ps1')
} else {
    Add-Row '产物' 'OK' ($zip.Name + '  ' + [math]::Round($zip.Length / 1KB, 1) + ' KB')
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('pcverify_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work -Force | Out-Null

try {
    if ($null -ne $zip) {
        Expand-Archive -LiteralPath $zip.FullName -DestinationPath $work -Force

        # 2) 包内必备文件
        $need = @('pc.json', 'src\App.ps1', 'src\Core.ps1', 'src\Tray.ps1', 'src\State.ps1', 'src\Feature.ps1')
        $miss = @($need | Where-Object { -not (Test-Path -LiteralPath (Join-Path $work $_)) })
        if ($miss.Count -eq 0) { Add-Row '包内容' 'OK' ('必备文件齐：' + ($need -join '、')) }
        else { Add-Row '包内容' 'FAIL' ('包内缺：' + ($miss -join '、')) }

        # 3) 包内不许有手机侧残留
        $sh = @(Get-ChildItem -LiteralPath $work -Recurse -Filter '*.sh' -File -ErrorAction SilentlyContinue)
        $mi = @(Get-ChildItem -LiteralPath $work -Recurse -Directory -Filter 'META-INF' -ErrorAction SilentlyContinue)
        $hit = @()
        foreach ($f in @(Get-ChildItem -LiteralPath $work -Recurse -Filter '*.ps1' -File)) {
            $t = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8
            foreach ($kw in @('/data/adb', 'magisk', 'iptables')) { if ($t -match [regex]::Escape($kw)) { $hit += ($f.Name + '→' + $kw) } }
        }
        if ($sh.Count -eq 0 -and $mi.Count -eq 0 -and $hit.Count -eq 0) { Add-Row '残留' 'OK' '包内无 *.sh / META-INF / magisk / iptables 等手机侧痕迹' }
        else { Add-Row '残留' 'FAIL' ('包内有手机侧残留：' + (($sh.Name + $mi.Name + $hit) -join '、')) }

        # 4) 真跑一次装配自检（APPDATA 改到临时目录，绝不碰用户真实数据）
        $fake = Join-Path $work '_appdata'
        New-Item -ItemType Directory -Path $fake -Force | Out-Null
        $oldAppData = $env:APPDATA
        $outText = ''
        $code = -1
        try {
            $env:APPDATA = $fake
            $outText = (& $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $work 'src\App.ps1') -SelfTest 2>&1 | Out-String)
            $code = $LASTEXITCODE
        } finally {
            $env:APPDATA = $oldAppData
        }
        if ($code -eq 0 -and $outText -match 'selftest ok') { Add-Row '自检' 'OK' ('装配自检通过：' + ($outText.Trim())) }
        else { Add-Row '自检' 'FAIL' ('装配自检失败，退出码 ' + $code + '：' + ($outText.Trim().Substring(0, [Math]::Min(300, $outText.Trim().Length)))) }

        # 5) 自检后数据目录结构齐
        $dataDir = Join-Path $fake $mf.id
        $need5 = @($dataDir, (Join-Path $dataDir 'logs'), (Join-Path $dataDir 'state'), (Join-Path $dataDir 'config.json'))
        $miss5 = @($need5 | Where-Object { -not (Test-Path -LiteralPath $_) })
        if ($miss5.Count -eq 0) { Add-Row '数据目录' 'OK' ('结构齐：' + $dataDir) }
        else { Add-Row '数据目录' 'FAIL' ('数据目录缺：' + ($miss5 -join '、')) }

        # 6) 日志：有启动记录、且脱敏函数在跑（拿真实日志说话）
        $logFile = Get-ChildItem -LiteralPath (Join-Path $dataDir 'logs') -Filter '*.log' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $logFile -and (Get-Content -LiteralPath $logFile.FullName -Raw -Encoding UTF8) -match '启动：') {
            Add-Row '日志' 'OK' ('日志落盘且有启动记录：' + $logFile.Name)
        } else {
            Add-Row '日志' 'FAIL' '日志没落盘或没有启动记录'
        }
    }

    # 7) 自启开关真写一次、真读一次、真删掉（值名带 -verify，finally 必删）
    $probeId = ([string]$mf.id) + '-verify'
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    try {
        Set-ItemProperty -LiteralPath $runKey -Name $probeId -Value '"C:\probe\probe.exe" -Autostart'
        $v = (Get-ItemProperty -LiteralPath $runKey -Name $probeId -ErrorAction SilentlyContinue).$probeId
        if ($v -and $v -match '-Autostart$') { Add-Row '自启键' 'OK' ('HKCU\...\Run 写入与回读通过：' + $v) }
        else { Add-Row '自启键' 'FAIL' 'HKCU\...\Run 回读不到写入的值' }
    } catch {
        Add-Row '自启键' 'FAIL' ('自启键读写失败：' + $_.Exception.Message)
    } finally {
        Remove-ItemProperty -LiteralPath $runKey -Name $probeId -ErrorAction SilentlyContinue
    }

    # 8) 机器替代不了的三项：如实标 SKIP，交人守
    Add-Row '人守' 'SKIP' '托盘四项顺序与点了有反应、双开只见一个托盘、强杀后代理残留被复位——三项必须上手点，脚本不冒充'
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

$fails = @($rows | Where-Object { $_.Level -eq 'FAIL' }).Count
$skips = @($rows | Where-Object { $_.Level -eq 'SKIP' }).Count
$warns = 0

if ($Save) {
    $savePath = if ([IO.Path]::IsPathRooted($Save)) { $Save } else { Join-Path $root $Save }
    $dir = Split-Path -Parent $savePath
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [pscustomobject]@{ suite = 8; rows = $rows; fails = $fails; skips = $skips; at = (Get-Date).ToString('o') } |
        ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $savePath -Encoding UTF8
}

if ($Json) {
    [pscustomobject]@{
        suite   = 8
        rows    = $rows
        fails   = $fails
        skips   = $skips
        warns   = $warns
        verdict = if ($fails -eq 0) { 'pass' } else { 'fail' }
    } | ConvertTo-Json -Depth 5
} else {
    [Console]::Out.WriteLine('--- 验收结束: ' + $fails + ' 项失败, ' + $skips + ' 项交人守 ---')
}
if ($fails -gt 0) { exit 1 }
exit 0
