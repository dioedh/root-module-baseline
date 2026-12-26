# PC 线静态检查：只拦「能看见的错」，不做功能验收（功能验收走 verify.ps1）。
# 一条判据一段，段落编号与 README 的判据表对得上。
# suite: 14
param(
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'src'
$tools = Join-Path $root 'tools'
$results = New-Object System.Collections.Generic.List[object]

function Add-Result([string]$level, [string]$msg) {
    $results.Add([pscustomobject]@{ level = $level; msg = $msg })
    if (-not $Json) {
        $tag = switch ($level) { 'OK' { '[ OK ]' } 'WARN' { '[WARN]' } default { '[FAIL]' } }
        [Console]::Out.WriteLine($tag + ' ' + $msg)
    }
}

function Read-Raw([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    return (Get-Content -LiteralPath $path -Raw -Encoding UTF8)
}

# 只判代码不判注释：整行注释先剔掉，不然「不许 ShowDialog」这种说明会把自己判成违规
function Get-Code([string]$path) {
    $lines = @((Read-Raw $path) -split "`n" | Where-Object { $_.TrimStart() -notlike '#*' })
    return ($lines -join "`n")
}

function Get-SrcFiles {
    return @(Get-ChildItem -LiteralPath $src -Filter '*.ps1' -File -ErrorAction SilentlyContinue)
}

$mfPath = Join-Path $root 'pc.json'
$mfText = Read-Raw $mfPath

# 1) 线清单：字段齐不齐
if ($mfText) {
    try { $mf = $mfText | ConvertFrom-Json } catch { $mf = $null }
    $need = @('id', 'name', 'version', 'entry', 'feature', 'ownProxyServer')
    $miss = @()
    if ($null -eq $mf) { $miss = $need } else {
        foreach ($k in $need) { if ($null -eq $mf.PSObject.Properties[$k]) { $miss += $k } }
    }
    if ($miss.Count -eq 0) { Add-Result 'OK' 'pc.json 字段齐：id / name / version / entry / feature / ownProxyServer' }
    else { Add-Result 'FAIL' ('pc.json 缺字段：' + ($miss -join '、')) }
} else {
    Add-Result 'FAIL' '缺 pc.json：PC 线没有线清单，判不出是这条线'
    $mf = $null
}

# 2) 入口文件在位且能解析
$entryRel = 'src\App.ps1'
if ($null -ne $mf -and $mf.entry) { $entryRel = [string]$mf.entry }
$entry = Join-Path $root $entryRel
if (Test-Path -LiteralPath $entry) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($entry, [ref]$null, [ref]$errs)
    if (-not $errs -or $errs.Count -eq 0) { Add-Result 'OK' ('入口在位且语法通过：' + $entryRel) }
    else { Add-Result 'FAIL' ('入口语法错：' + $errs[0].Message) }
} else {
    Add-Result 'FAIL' ('入口文件不存在：' + $entryRel)
}

# 3) src 全部脚本语法
$badSyntax = @()
foreach ($f in Get-SrcFiles) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
    if ($errs -and $errs.Count -gt 0) { $badSyntax += ($f.Name + ': ' + $errs[0].Message) }
}
if ($badSyntax.Count -eq 0) { Add-Result 'OK' ('src 下 ' + (Get-SrcFiles).Count + ' 个脚本语法全通过') }
else { Add-Result 'FAIL' ('脚本语法错：' + ($badSyntax -join '；')) }

# 4) 手机侧残留：PC 线里不许出现 Magisk / adb / 生命周期脚本那一套
$shell = @(Get-ChildItem -LiteralPath $root -Recurse -Filter '*.sh' -File -ErrorAction SilentlyContinue)
$metaInf = @(Get-ChildItem -LiteralPath $root -Recurse -Directory -Filter 'META-INF' -ErrorAction SilentlyContinue)
$taint = @()
foreach ($f in (Get-SrcFiles)) {
    $t = Get-Code $f.FullName
    foreach ($kw in @('/data/adb', 'magisk', 'iptables', 'busybox', 'adb ')) {
        if ($t -match [regex]::Escape($kw)) { $taint += ($f.Name + ' → ' + $kw) }
    }
}
if ($shell.Count -eq 0 -and $metaInf.Count -eq 0 -and $taint.Count -eq 0) {
    Add-Result 'OK' '没有手机侧残留：无 *.sh、无 META-INF、无 adb / magisk / iptables 引用'
} else {
    Add-Result 'FAIL' ('手机侧残留：' + (($shell.Name + $metaInf.Name + $taint) -join '、'))
}

# 5) 无主窗口 UI：只许托盘
$ui = @()
foreach ($f in (Get-SrcFiles)) {
    $t = Get-Code $f.FullName
    foreach ($kw in @('ShowDialog', 'System.Windows.Forms.Form', 'MainWindow')) {
        if ($t -match [regex]::Escape($kw)) { $ui += ($f.Name + ' → ' + $kw) }
    }
}
if ($ui.Count -eq 0) { Add-Result 'OK' '没有任何主窗口 UI：只走托盘' }
else { Add-Result 'FAIL' ('出现主窗口 UI 调用：' + ($ui -join '、')) }

# 6) 托盘四件套：四项顺序与文案
$tray = Read-Raw (Join-Path $src 'Tray.ps1')
$need = @('NotifyIcon', '开机自启', '启动后自动启动', '手动关闭')
$miss = @($need | Where-Object { $tray -notmatch [regex]::Escape($_) })
$orderOk = ($tray.IndexOf('开机自启') -lt $tray.IndexOf('启动后自动启动')) -and ($tray.IndexOf('启动后自动启动') -lt $tray.IndexOf('手动关闭'))
if ($miss.Count -eq 0 -and $orderOk) { Add-Result 'OK' '托盘四件套齐且顺序固定：状态行 → 开机自启 → 启动后自动启动 <功能> → 手动关闭' }
else { Add-Result 'FAIL' ('托盘菜单不全或顺序反了，缺：' + ($miss -join '、')) }

# 7) 单实例：命名事件 + 唤起 + 自我重启参数
$app = Read-Raw (Join-Path $src 'App.ps1')
$ok7 = ($app -match 'EventWaitHandle') -and ($app -match '\.Set\(\)') -and ($app -match '\[switch\]\$Restart')
if ($ok7) { Add-Result 'OK' '单实例用命名事件：第二实例先唤起再退，另有 -Restart 跳过检查' }
else { Add-Result 'FAIL' '单实例不全：要么没命名事件、要么没唤起已有实例、要么没有 -Restart' }

# 8) 开机自启只许 HKCU\...\Run
$core = Read-Raw (Join-Path $src 'Core.ps1')
$allText = ((Get-SrcFiles) | ForEach-Object { Read-Raw $_.FullName }) -join "`n"
$forbidden = @('HKLM', 'RunOnce', 'schtasks', 'Shell:Startup')
$hit = @($forbidden | Where-Object { $allText -match [regex]::Escape($_) })
if ($core -match [regex]::Escape('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run') -and $hit.Count -eq 0) {
    Add-Result 'OK' '开机自启只写 HKCU\...\Run，没有 HKLM / RunOnce / 计划任务 / 启动夹'
} else {
    Add-Result 'FAIL' ('自启落点不合格：' + $(if ($hit.Count -gt 0) { '出现 ' + ($hit -join '、') } else { '没找到 HKCU\...\Run' }))
}

# 9) 数据目录只有两条路
$ok9 = ($core -match 'env:APPDATA') -and ($core -match 'portable')
if ($ok9) { Add-Result 'OK' '数据目录只有 %APPDATA%\<id> 与便携两条路' }
else { Add-Result 'FAIL' '数据目录没按「%APPDATA% 或便携」二选一实现' }

# 10) 入口兜异常
$ok10 = ($app -match 'catch') -and ($app -match '未处理异常')
if ($ok10) { Add-Result 'OK' '入口最外层兜异常并落日志，循环起来前崩了也留得下痕迹' }
else { Add-Result 'FAIL' '入口没有最外层兜异常（崩了不会留日志）' }

# 11) 日志脱敏
$ok11 = ($core -match 'function Protect-Secret') -and ($core -match 'Protect-Secret \$Msg')
if ($ok11) { Add-Result 'OK' '写日志前过 Protect-Secret：链接 / token / password 打码' }
else { Add-Result 'FAIL' '日志没脱敏：Protect-Secret 缺失或没在 Write-Log 里调用' }

# 12) 系统状态三件套成对
$state = Read-Raw (Join-Path $src 'State.ps1')
$need12 = @('Set-SystemProxy', 'Restore-Snapshot', 'Repair-Orphan')
$miss12 = @($need12 | Where-Object { $state -notmatch [regex]::Escape($_) })
if ($miss12.Count -eq 0) { Add-Result 'OK' '系统状态：接管、还原、启动时清残留三件套齐全' }
else { Add-Result 'FAIL' ('系统状态不成对，缺：' + ($miss12 -join '、')) }

# 13) 不许用 Start-Sleep 干等（等就等事件）
$sleep = @(Get-SrcFiles | Where-Object { (Get-Code $_.FullName) -match 'Start-Sleep' })
if ($sleep.Count -eq 0) { Add-Result 'OK' 'src 里没有 Start-Sleep：等待全靠事件，不空等' }
else { Add-Result 'FAIL' ('src 里出现空等：' + (($sleep | ForEach-Object { $_.Name }) -join '、')) }

# 14) 出包只许 build.ps1，且历史包全留
$build = Read-Raw (Join-Path $root 'build.ps1')
$del = @(Get-ChildItem -LiteralPath $root -Recurse -Filter '*.ps1' -File | Where-Object { (Read-Raw $_.FullName) -match 'Remove-Item.*\*\.zip' })
if ($build -match 'Compress-Archive' -and $del.Count -eq 0) { Add-Result 'OK' '出包只在线根的 build.ps1（Compress-Archive），没有任何删旧包的代码' }
else { Add-Result 'FAIL' '出包不合规：要么线根没有 build.ps1 出包，要么存在删旧包' }

# ---------- 汇总 ----------
$fails = @($results | Where-Object { $_.level -eq 'FAIL' }).Count
$warns = @($results | Where-Object { $_.level -eq 'WARN' }).Count
if ($Json) {
    [pscustomobject]@{
        suite  = 14
        rows   = $results
        fails  = $fails
        warns  = $warns
        verdict = if ($fails -eq 0) { 'pass' } else { 'fail' }
    } | ConvertTo-Json -Depth 5
} else {
    [Console]::Out.WriteLine('--- 检查结束: ' + $fails + ' 项失败, ' + $warns + ' 项警告 ---')
}
if ($fails -gt 0) { exit 1 }
exit 0
