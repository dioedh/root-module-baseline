# 验收流程：打包 → 装机 → 真重启 → 按模块自身规定的顺序跑检测
#
# 用法:
#   .\tools\accept.ps1 -Root .\modules\<id>                 # 一条链跑完，出结论与退出码
#   .\tools\accept.ps1 -Root .\模块基线                      # 指定模块目录（按结构自动判线）
#   .\tools\accept.ps1 -Root .\modules\<id> -Device 192.168.1.60:5555
#   .\tools\accept.ps1 -Root .\modules\<id> -Json            # 机器可读输出
#
# 口径（执行者约束 §15）:
#   真重启只许出现在本入口。热重启（restart.ps1）只重启进程、安装收尾（deploy.ps1）只做一次热激活，
#   两者都不碰设备重启；开机自启、post-fs-data / boot-completed 有没有跑、开机打点是不是落在本次开机，
#   只有真重启一次才验得出来——这条链路就是本脚本存在的理由。
#   一轮只重启一次；重启后等回线、等开机链跑完走实时监听（§35），不挂固定秒数空等（§9）。
#
# 阶段顺序固定，不可调换：
#   ① 打包   统一入口 tools\build.ps1（R32），读 targets[].artifacts[] 的路径与 SHA256
#   ② 装机   zip 线走模块自己的 tools\deploy.ps1（官方安装器路径）；apk 线走 adb install -r -d
#   ③ 真重启 只此一处：重启前后比 /proc/uptime，uptime 没变小就是没真重启，直接判失败
#   ④ 检测   调模块自己的 tools\verify.ps1，按它返回的行序原样输出：不重排、不合并、不筛
#
# 判定：四段全走完且检测 0 FAIL 才算通过；任何一段断了立刻停，不往下跑。
#   退出码 0 = 通过；1 = 有失败结论；2 = 没得出结论（设备没连稳等环境问题，不冒充功能失败）。
#   静态检查只证明结构没错，编译只证明包完整，功能结论只由第 ④ 段给出。

param(
    [string]$Root = '',
    [string]$Device = '',
    [string]$Adb = '',
    [int]$StallSeconds = 180,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$psExe = (Get-Process -Id $PID).Path
$stages = New-Object System.Collections.Generic.List[object]

function Say([string]$text) { if (-not $Json) { Write-Output $text } }
function Stage([string]$name, [string]$state, [string]$msg) {
    $stages.Add([pscustomobject]@{ Stage = $name; State = $state; Msg = $msg })
    Say ("[{0,-4}] {1}  {2}" -f $name, $state, $msg)
}

# ---- 0. 模块目录与线别 ----
if ([string]::IsNullOrWhiteSpace($Root)) {
    # 不给 -Root 时只认「仓库根下恰好一个模块」这一种情形。多个就报出来让人指定：
    # 猜错等于拿别的模块打包装机，整条验收链白跑一遍，比多敲一个参数贵得多。
    $mods = @(Get-ChildItem -LiteralPath (Join-Path $repo 'modules') -Directory -ErrorAction SilentlyContinue)
    if ($mods.Count -ne 1) {
        throw ("模块目录不止一个（" + (@($mods | ForEach-Object { $_.Name }) -join ', ') + "），用 -Root 指定：.\tools\accept.ps1 -Root .\modules\<id>")
    }
    $Root = $mods[0].FullName
}
if (-not (Test-Path -LiteralPath $Root)) { throw "找不到模块目录：$Root" }
$Root = (Resolve-Path -LiteralPath $Root).Path

# 判线与 build.ps1 同口径：有 AndroidManifest.xml 就是 apk 线，否则认 module.prop 为 zip 线。
# 两条线的脚本、协议、验收机制互不复用；本脚本只做编排，不碰任何一条线的内部实现。
$line = ''
if (Test-Path -LiteralPath (Join-Path $Root 'AndroidManifest.xml')) { $line = 'apk' }
elseif (Test-Path -LiteralPath (Join-Path $Root 'module.prop')) { $line = 'zip' }
else { throw "既没有 AndroidManifest.xml 也没有 module.prop，认不出线别：$Root" }
# 模块 id 取 module.prop 里的 id，不拿目录名顶：目录叫「模块基线」，模块 id 是 modbaseline。
# 拿目录名拼 /data/adb/<id> 会永远读不到打点，判据就假报"没执行"，比不判还糟。
$modDirName = Split-Path -Leaf $Root
$modId = $modDirName
if ($line -eq 'zip') {
    $propPath = Join-Path $Root 'module.prop'
    if (-not (Test-Path -LiteralPath $propPath)) { throw "zip 线缺 module.prop：$propPath" }
    $propTxt = [IO.File]::ReadAllText($propPath)
    if ($propTxt -match '(?im)^\s*id\s*=\s*(\S+)') { $modId = $Matches[1].Trim() }
    else { throw "module.prop 里没有 id= ，认不出模块 id：$propPath" }
}
Stage '准备' 'OK' ("模块 $modId（目录 $modDirName）  线别 $line  目录 $Root")

# ---- 1. 打包：只走统一入口（R32）----
$build = Join-Path $repo 'tools\build.ps1'
if (-not (Test-Path -LiteralPath $build)) { throw "缺少统一编译入口：$build" }

$t1 = [Diagnostics.Stopwatch]::StartNew()
$bRaw = @(& $psExe -NoProfile -File $build -Root $Root -Json)
$bExit = $LASTEXITCODE
$t1.Stop()

$bDoc = $null
try { $bDoc = ($bRaw -join "`n") | ConvertFrom-Json } catch { $bDoc = $null }
if ($null -eq $bDoc) {
    throw ("build.ps1 没有给出可解析的 JSON（exit=$bExit）；后 5 行：" + (($bRaw | Select-Object -Last 5) -join ' | '))
}
# 目标按目录精确比对：-Root 只编一个目标，但 build.ps1 的 targets 是数组，不能取第一个了事
$tgt = @($bDoc.targets | Where-Object { $_.dir -eq $Root }) | Select-Object -First 1
if ($null -eq $tgt) {
    throw ("build.ps1 的 targets 里没有 $Root；实际目标：" + (@($bDoc.targets | ForEach-Object { $_.dir }) -join ', '))
}
if ($bExit -ne 0 -or $tgt.build.exit -ne 0) {
    $why = @($tgt.build.failLines) + @($tgt.build.errTail) | Where-Object { "$_" -match '\S' } | Select-Object -First 3
    Stage '打包' 'FAIL' ("build.ps1 exit=$bExit，目标 exit=$($tgt.build.exit)" + $(if ($why.Count -gt 0) { '：' + ($why -join ' | ') } else { '' }))
    throw '打包失败，流程停在第一段（先修代码，不绕开检查重打）'
}
$art = @($tgt.artifacts | Where-Object { $_.path -match ('\.' + $(if ($line -eq 'apk') { 'apk' } else { 'zip' }) + '$') }) | Select-Object -First 1
if ($null -eq $art) {
    throw ("build.ps1 报通过，但 dist 里没有本次新出的 .{0}：{1}" -f $(if ($line -eq 'apk') { 'apk' } else { 'zip' }), (@($tgt.artifacts | ForEach-Object { $_.path }) -join ', '))
}
Stage '打包' 'OK' ("{0}  {1} KB  sha256={2}  用时 {3}s" -f (Split-Path -Leaf $art.path), [math]::Round($art.sizeBytes / 1KB, 1), $art.sha256.Substring(0, 12), $t1.Elapsed.TotalSeconds)

# ---- 2. 装机 ----
# 先解析 adb 与设备：装机与重启、检测都要用它，只解析一次，后面所有调用都带 -s。
if ([string]::IsNullOrWhiteSpace($Adb)) {
    $cands = @(
        'C:\Users\83845\platform-tools\adb.exe',
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe')
    )
    $Adb = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $Adb) { $c = Get-Command adb -ErrorAction SilentlyContinue; if ($c) { $Adb = $c.Source } }
}
if (-not $Adb -or -not (Test-Path -LiteralPath $Adb)) { throw '找不到 adb.exe，用 -Adb 指定路径' }

$online = @(& $Adb devices | ForEach-Object { if ("$_" -match '^(\S+)\s+device\s*$') { $Matches[1] } })
if ([string]::IsNullOrWhiteSpace($Device)) {
    if ($online.Count -eq 0) { throw '没有在线设备：先 adb connect 或插上数据线' }
    if ($online.Count -gt 1) { throw ("有 $($online.Count) 台在线设备，用 -Device 指定：" + ($online -join ', ')) }
    $Device = $online[0]
} elseif ($online -notcontains $Device) {
    throw ("设备 $Device 不在线；当前在线：" + ($online -join ', '))
}
Stage '设备' 'OK' $Device

$t2 = [Diagnostics.Stopwatch]::StartNew()
if ($line -eq 'zip') {
    # 装机必须走官方安装器那条路径（customize.sh 的权限、modules_update 中转、update 标记都在里面）。
    # 模块自己那份优先；模块没带 tools\ 时用骨架那份，两份是同一套实现，不是两套并存。
    $deploy = Join-Path $Root 'tools\deploy.ps1'
    if (-not (Test-Path -LiteralPath $deploy)) { $deploy = Join-Path $repo '模块基线\tools\deploy.ps1' }
    if (-not (Test-Path -LiteralPath $deploy)) { throw '找不到 deploy.ps1（模块与骨架都没有），装机无法进行' }
    Say ("[装机] {0} -Zip {1} -Device {2}" -f $deploy, (Split-Path -Leaf $art.path), $Device)
    $dRaw = @(& $psExe -NoProfile -File $deploy -Zip $art.path -Device $Device -Adb $Adb)
    $dExit = $LASTEXITCODE
    foreach ($l in ($dRaw | Where-Object { "$_" -match '\S' } | Select-Object -Last 4)) { Say ("       " + $l) }
    if ($dExit -ne 0) {
        Stage '装机' 'FAIL' ("deploy.ps1 exit=$dExit")
        throw '装机失败，流程停在第二段（安装器路径失败不改走解压落位）'
    }
} else {
    Say ("[装机] adb -s {0} install -r -d {1}" -f $Device, (Split-Path -Leaf $art.path))
    $iRaw = @(& $Adb -s $Device install -r -d $art.path)
    $iTxt = ($iRaw -join ' ').Trim()
    foreach ($l in ($iRaw | Where-Object { "$_" -match '\S' } | Select-Object -Last 3)) { Say ("       " + $l) }
    # apk 线的成功判据只认 adb 的 Success；Failure 里也可能是"已存在更高版本"这类非缺陷，
    # 但那必须显式报出来，不许静默当成功
    if ($iTxt -notmatch 'Success') {
        Stage '装机' 'FAIL' $iTxt
        throw '装机失败（adb install 没返回 Success），流程停在第二段'
    }
}
$t2.Stop()
Stage '装机' 'OK' ("用时 {0}s" -f [math]::Round($t2.Elapsed.TotalSeconds, 1))

# 设备侧命令一律走 base64（§19）：整段 sh 转 base64，设备侧只执行
# echo <b64> | base64 -d | su -c sh。引号、$、反引号、重定向在四层里必有一层会吃掉，
# 失败不报错、只表现为"打印了成功但脚本没跑"，是最难查的一类。这段与 deploy.ps1 同一实现。
function Dev([string]$cmd) {
    $c = $cmd -replace "`r`n", "`n" -replace "`r", "`n"
    $b = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($c))
    if ($b.Length -gt 24576) {
        $tmp = Join-Path $env:TEMP ('devcmd-' + [guid]::NewGuid().ToString('N') + '.sh')
        [IO.File]::WriteAllText($tmp, $c, (New-Object Text.UTF8Encoding($false)))
        & $Adb -s $Device push $tmp '/data/local/tmp/devcmd.sh' | Out-Null
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        $o2 = & $Adb -s $Device shell "su -c 'sh /data/local/tmp/devcmd.sh'; rm -f /data/local/tmp/devcmd.sh"
        return @($o2 | ForEach-Object { "$_" })
    }
    $o = & $Adb -s $Device shell "echo $b | base64 -d | su -c sh"
    return @($o | ForEach-Object { "$_" })
}

function Get-Uptime {
    $raw = (Dev 'cat /proc/uptime') -join ' '
    $first = @($raw -split '\s+' | Where-Object { $_ }) | Select-Object -First 1
    $v = 0.0
    if ([double]::TryParse([string]$first, [ref]$v)) { return $v }
    return -1
}

# ---- 3. 真重启（本脚本唯一一处，§15 边界一）----
$upBefore = Get-Uptime
if ($upBefore -lt 0) {
    Stage '重启' 'FAIL' '读不到 /proc/uptime，无法证明真重启'
    throw '重启前读不到开机时长，流程停在第三段（不能在没有证据的情况下说"重启过了"）'
}
Say ("[重启] adb -s {0} reboot   （重启前 uptime {1}s）" -f $Device, [math]::Round($upBefore, 0))
& $Adb -s $Device reboot | Out-Null

# 实时监听（§35）：盯设备状态变化，回到 device 且 sys.boot_completed=1 就走，不睡固定秒数。
# 停滞识别：状态长时间不变就当场报出来按根因处理，不干等到某个期限再回头查。
$t3 = [Diagnostics.Stopwatch]::StartNew()
$last = ''
$lastChange = [Diagnostics.Stopwatch]::StartNew()
$upAfter = -1
while ($true) {
    $st = ((& $Adb -s $Device get-state) -join ' ').Trim()
    if ($st -ne $last) {
        Say ("       状态 {0} -> {1}" -f $(if ($last) { $last } else { '空' }), $(if ($st) { $st } else { '空' }))
        $last = $st
        $lastChange.Restart()
    }
    if ($st -eq 'device') {
        $bc = ((Dev 'getprop sys.boot_completed') -join '').Trim()
        if ($bc -eq '1') {
            $u = Get-Uptime
            # 只认 uptime 变小：boot_completed 可能是重启前读到的旧值，拿它当"已重启"会假通过
            if ($u -ge 0 -and $u -lt $upBefore) { $upAfter = $u; break }
        }
    }
    if ($lastChange.Elapsed.TotalSeconds -ge $StallSeconds) {
        Stage '重启' 'FAIL' ("{0}s 内设备状态没有推进（最后状态 {1}）" -f $StallSeconds, $(if ($last) { $last } else { '空' }))
        throw '等待开机停滞：先查设备是否卡在开机动画、adb 是否掉线，再重跑验收（不在这里加长等待）'
    }
    Start-Sleep -Milliseconds 500
}
$t3.Stop()
Stage '重启' 'OK' ("真重启完成，uptime {0}s → {1}s，等待 {2}s" -f [math]::Round($upBefore, 0), [math]::Round($upAfter, 0), [math]::Round($t3.Elapsed.TotalSeconds, 1))

# 开机完成不等于链路连稳：刚起来的几十秒里 adb 还会掉线重连（USB 重新枚举、无线 adb 重鉴权）。
# 要求「连续 8 次、间隔 1 秒」全都通（≈8 秒稳态）才进检测。
# 只连三次不够：实测真重启后 27s 能连续三次 echo ok，紧接着整个设备就从 adb devices 里消失，
# verify 第一条命令就撞 device not found / 没有在线设备，把"没连稳"记成"功能失败"——假失败比不测更误导人。
$need = 8
$ready = 0
$readyWatch = [Diagnostics.Stopwatch]::StartNew()
while ($readyWatch.Elapsed.TotalSeconds -lt $StallSeconds) {
    if (((Dev 'echo ok') -join '').Trim() -eq 'ok') { $ready++ } else { $ready = 0 }
    if ($ready -ge $need) { break }
    Start-Sleep -Milliseconds 1000
}
if ($ready -ge $need) {
    Stage '回线' 'OK' ("设备侧命令连稳（连续 {0} 次、间隔 1s 全通过，等待 {1}s）" -f $ready, [math]::Round($readyWatch.Elapsed.TotalSeconds, 1))
} else {
    # 掉线就是掉线：这时硬调 verify 只会把"设备没连上"记成"功能失败"，假失败比不测更误导。
    # 直接停在这里、不给结论（退出码 2），让人重启 adb 服务端再重跑一遍。
    Stage '回线' 'FAIL' ("{0}s 内设备侧命令没连稳，检测不做（未得出结论，不是功能失败）" -f $StallSeconds)
    Say '[回线] 处理：adb kill-server 后 start-server，确认 adb devices 有设备，再重跑验收'
    $exitCode = 2
    if ($Json) {
        [pscustomobject]@{
            tool     = 'tools/accept.ps1'
            module   = $modId
            moduleDir = $modDirName
            line     = $line
            device   = $Device
            artifact = [pscustomobject]@{ path = $art.path; sizeBytes = $art.sizeBytes; sha256 = $art.sha256 }
            reboot   = [pscustomobject]@{ uptimeBefore = $upBefore; uptimeAfter = $upAfter }
            stages   = $stages
            verify   = $null
            exitCode = $exitCode
        } | ConvertTo-Json -Depth 6 -Compress
    } else {
        Say ''
        Say ("== 汇总：{0}（{1}）  包 {2}" -f $modId, $line, (Split-Path -Leaf $art.path))
        foreach ($s in $stages) { Say ("   {0,-8} {1,-4} {2}" -f $s.Stage, $s.State, $s.Msg) }
        Say ("   退出码 {0}（未得出结论）" -f $exitCode)
    }
    exit $exitCode
}

# zip 线：等模块自己的开机链落定再进检测，否则 boot-completed 还没写打点，verify 会记成"本次未执行"。
# 落定的判法只看 run/ 目录自身变化：条数 + 最新打点时间戳连续几轮不再变，就是开机链跑完了。
# 不去猜"boot 该不该跑"——该不该跑、跑没跑成，都是第 ④ 段 verify.ps1 的判据，这里只负责不抢跑。
if ($line -eq 'zip') {
    $bootCheck = @'
r=/data/adb/__ID__/run
if [ -d "$r" ]; then
  c=$(ls -1 "$r" 2>/dev/null | wc -l | tr -d ' ')
  m=$(stat -c %Y "$r"/* 2>/dev/null | sort -n | tail -1)
  echo "$c ${m:-0}"
else
  echo "0 0"
fi
'@ -replace '__ID__', $modId
    $bootWatch = [Diagnostics.Stopwatch]::StartNew()
    $sig = ''
    $same = 0
    $settled = $false
    while ($bootWatch.Elapsed.TotalSeconds -lt $StallSeconds) {
        $cur = ((Dev $bootCheck) -join ' ').Trim()
        # 空输出＝命令没到设备，不是"没变化"；把空当稳定会把"设备掉了"判成"开机链落定"
        if ($cur -and $cur -ne '0 0' -and $cur -eq $sig) { $same++ } else { $same = 0; $sig = $cur }
        if ($same -ge 3) { $settled = $true; break }
        Start-Sleep -Milliseconds 500
    }
    if ($settled) {
        Stage '开机链' 'OK' ("run/ 打点落定（{0}，稳定 {1} 轮，等待 {2}s）" -f $sig, $same, [math]::Round($bootWatch.Elapsed.TotalSeconds, 1))
    } else {
        Stage '开机链' 'WARN' ("{0}s 内 run/ 打点一直没落定（最后 {1}）；不停流程，交第 ④ 段判" -f $StallSeconds, $(if ($sig) { $sig } else { '空' }))
    }
}

# ---- 4. 检测：调模块自己的 verify.ps1 ----
# 检测顺序由模块定（zip 线是 verify.sh 的输出行序，apk 线是 verify.ps1 的段序）；
# 本脚本只负责原样按序输出，不重排、不合并、不筛条——顺序一改，模块自己的判定链就断了。
$verify = Join-Path $Root 'tools\verify.ps1'
if (-not (Test-Path -LiteralPath $verify)) {
    Stage '检测' 'FAIL' '模块没有 tools\verify.ps1'
    throw '缺验收脚本（R05）：先补 verify.ps1，不许拿打包结果冒充功能结论'
}
$t4 = [Diagnostics.Stopwatch]::StartNew()
$vRaw = @(& $psExe -NoProfile -File $verify -Root $Root -Device $Device -Json)
$vExit = $LASTEXITCODE
$t4.Stop()

$vDoc = $null
try { $vDoc = ($vRaw -join "`n") | ConvertFrom-Json } catch { $vDoc = $null }
if ($null -eq $vDoc) {
    Stage '检测' 'FAIL' 'verify.ps1 没有给出可解析的 JSON'
    throw ("检测脚本输出不可解析（exit=$vExit）；后 5 行：" + (($vRaw | Select-Object -Last 5) -join ' | '))
}

$rows = @($vDoc.rows)
Say ''
Say ("== 检测：模块 {0} 自己规定的顺序，共 {1} 项" -f $modId, $rows.Count)
$i = 0
foreach ($r in $rows) {
    $i++
    $tag = switch ($r.Level) {
        'PASS' { '通过' } 'FAIL' { '失败' } 'WARN' { '提示' } default { '跳过' }
    }
    Say ("[{0}] {1,-8} {2}   {3}" -f $i, $r.Stage, $tag, $r.Msg)
}

$vFails = [int]$vDoc.fails
$vWarns = [int]$vDoc.warns
$vVerdict = [string]$vDoc.verdict
$ok = ($vFails -eq 0 -and $vExit -eq 0)
Say ''
if ($ok) {
    Stage '检测' 'OK' ("{0} 项 0 失败（{1} 提示），用时 {2}s" -f $rows.Count, $vWarns, [math]::Round($t4.Elapsed.TotalSeconds, 1))
} else {
    Stage '检测' 'FAIL' ("{0} 项 {1} 失败（{2} 提示），exit={3}" -f $rows.Count, $vFails, $vWarns, $vExit)
}
Say ('--- 结论：' + $vVerdict)

# ---- 5. 汇总 ----
$exitCode = if ($ok) { 0 } else { 1 }
if ($Json) {
    [pscustomobject]@{
        tool         = 'tools/accept.ps1'
        module       = $modId
        moduleDir    = $modDirName
        line         = $line
        device       = $Device
        artifact     = [pscustomobject]@{ path = $art.path; sizeBytes = $art.sizeBytes; sha256 = $art.sha256 }
        reboot       = [pscustomobject]@{ uptimeBefore = $upBefore; uptimeAfter = $upAfter }
        stages       = $stages
        verify       = [pscustomobject]@{ rows = $rows; fails = $vFails; warns = $vWarns; verdict = $vVerdict }
        exitCode     = $exitCode
    } | ConvertTo-Json -Depth 6 -Compress
} else {
    Say ''
    Say ("== 汇总：{0}（{1}）  包 {2}" -f $modId, $line, (Split-Path -Leaf $art.path))
    foreach ($s in $stages) { Say ("   {0,-8} {1,-4} {2}" -f $s.Stage, $s.State, $s.Msg) }
    Say ("   退出码 {0}" -f $exitCode)
}
exit $exitCode

