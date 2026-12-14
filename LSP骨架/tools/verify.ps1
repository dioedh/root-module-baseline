﻿# LSP 骨架 · 装机后运行时检测
# suite: 6
#
# 用法:
#   .\tools\verify.ps1                      # 读 AndroidManifest 的 package，自动选唯一在线设备
#   .\tools\verify.ps1 -Device 192.168.1.60:5555
#   .\tools\verify.ps1 -Login                # 额外验证 scope 内目标应用是否正在运行
#   .\tools\verify.ps1 -Json                 # 机器可读输出
#
# 分工（本目录自成一套，不与其他骨架共用任何脚本或格式）：
#   check.ps1  = 构建前静态检查（manifest / java_init.list / module.prop / scope.list 一致性）
#   verify.ps1 = 装机后动态检测（框架状态 / 是否入库 / 是否被加载 / 效果验收 / 目标进程）
#
# 效果验收走日志协议：模块用 log() 输出「名称|OK|说明」或「名称|FAIL|说明」，
# 本脚本从 modules_*.log 里捞出来逐条判定。这个格式只属于本线；
# 另一条骨架的 shell 验收脚本与这里的日志协议互不适用，不要混用。
#
# 判定依据（LSPosed 没有 shell 生命周期，只能靠框架自身状态和日志）：
#   1) lspctl --json status  -> 框架守护进程是否在跑、API 等级
#   2) pm list packages      -> 模块 APK 是否真的装上了
#   3) modules_config.db     -> 模块是否被框架登记（只读 grep，不写库）
#   4) modules_*.log         -> 模块是否在某个进程里真的执行过、自报的效果成没成
#   5) pidof <scope 内包名>  -> 目标应用是否正在运行（-Login 才做）
#
# 一条重要区分：
#   "没有日志" 通常不是模块坏了，而是作用域内的应用从上次开机后没启动过。
#   LSP 模块只在目标进程创建时才被注入，进程不在就没有任何日志，属正常。
#
# 本脚本只读设备，不写任何配置库，绝不重启设备。

param(
    [string]$Root = '',
    [string]$Pkg = '',
    [string]$Adb = '',
    [string]$Device = '',
    [switch]$Login,
    [switch]$Json,
    [switch]$Save
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($Root)) { $Root = Split-Path -Parent $PSScriptRoot }
$Root = (Resolve-Path -LiteralPath $Root).Path

$manifestPath = Join-Path $Root 'AndroidManifest.xml'
if (-not (Test-Path -LiteralPath $manifestPath)) { throw "找不到 $manifestPath，请在 LSP 骨架目录下运行" }

$mf = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8
if ($mf -notmatch '<manifest[^>]*\spackage\s*=\s*"([^"]+)"') { throw 'AndroidManifest.xml 里没有 package 属性' }
$mfPkg = $Matches[1]
if ([string]::IsNullOrWhiteSpace($Pkg)) { $Pkg = $mfPkg }
if ($Pkg -ne $mfPkg) { Write-Output "[注意] -Pkg $Pkg 与 manifest 的 $mfPkg 不一致，按 -Pkg 检测" }

# 入口类（用于日志里定位模块自己打的 tag）
$entryList = Join-Path $Root 'META-INF\xposed\java_init.list'
$entryClass = ''
if (Test-Path -LiteralPath $entryList) {
    $entryClass = ((Get-Content -LiteralPath $entryList -Encoding UTF8 | Where-Object { $_.Trim() }) | Select-Object -First 1)
    if ($entryClass) { $entryClass = $entryClass.Trim() }
}

# targetApiVersion
$xProp = Join-Path $Root 'META-INF\xposed\module.prop'
$targetApi = 0
$xap = @{}
if (Test-Path -LiteralPath $xProp) {
    foreach ($l in (Get-Content -LiteralPath $xProp -Encoding UTF8)) {
        if ($l -match '^\s*([A-Za-z0-9_.-]+)\s*=(.*)$') { $xap[$Matches[1]] = $Matches[2].Trim() }
    }
    if ($xap['targetApiVersion'] -match '^\d+$') { $targetApi = [int]$xap['targetApiVersion'] }
}

# scope
$scopeList = Join-Path $Root 'META-INF\xposed\scope.list'
$scopes = @()
if (Test-Path -LiteralPath $scopeList) {
    $scopes = @(Get-Content -LiteralPath $scopeList -Encoding UTF8 | Where-Object { $_.Trim() -and -not $_.TrimStart().StartsWith('#') } | ForEach-Object { $_.Trim() })
}

# ---- adb ----
if ([string]::IsNullOrWhiteSpace($Adb)) {
    $cands = @(
        'C:\Users\83845\platform-tools\adb.exe',
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe')
    )
    $Adb = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $Adb) { $c = Get-Command adb -ErrorAction SilentlyContinue; if ($c) { $Adb = $c.Source } }
}
if (-not $Adb -or -not (Test-Path -LiteralPath $Adb)) { throw '找不到 adb.exe，用 -Adb 指定路径' }

$devices = @(& $Adb devices 2>&1 |
    Where-Object { $_ -match '^\S+\s+device$' } |
    ForEach-Object { ($_ -split '\s+')[0] })
if ($devices.Count -eq 0) { throw '没有在线设备（无线调试先 adb connect）' }
if ([string]::IsNullOrWhiteSpace($Device)) {
    if ($devices.Count -gt 1) { throw ("有多台设备，用 -Device 指定：" + ($devices -join ', ')) }
    $Device = $devices[0]
}
if ($devices -notcontains $Device) { throw "设备 $Device 不在在线列表：$($devices -join ', ')" }

$hasBase64 = (((& $Adb -s $Device shell 'which base64' 2>&1) -join '')).Trim()
if (-not $hasBase64) { throw '设备上没有 base64，无法安全传命令' }

function Dev([string]$cmd) {
    $c = $cmd -replace "`r`n", "`n" -replace "`r", "`n"
    $b = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($c))
    # 超长命令不能塞进 adb shell 参数：有长度上限，超了会被截断，后半段静默丢失。
    # 这里退化成 push 脚本再执行，路径固定，执行完立刻删。
    if ($b.Length -gt 24576) {
        $tmp = Join-Path $env:TEMP ('devcmd-' + [guid]::NewGuid().ToString('N') + '.sh')
        [IO.File]::WriteAllText($tmp, $c, (New-Object Text.UTF8Encoding($false)))
        & $Adb -s $Device push $tmp '/data/local/tmp/devcmd.sh' 2>&1 | Out-Null
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        $o2 = & $Adb -s $Device shell "su -c 'sh /data/local/tmp/devcmd.sh'; rm -f /data/local/tmp/devcmd.sh" 2>&1
        return @($o2 | ForEach-Object { "$_" })
    }    $o = & $Adb -s $Device shell "echo $b | base64 -d | su -c sh" 2>&1
    return @($o | ForEach-Object { "$_" })
}

$rows = New-Object System.Collections.Generic.List[object]
function Add-Row([string]$level, [string]$stage, [string]$msg) {
    $rows.Add([pscustomobject]@{ Level = $level; Stage = $stage; Msg = $msg })
}

$lspctl = '/data/adb/modules/zygisk_lsposed/lspctl'

# ---- 1. 框架状态 ----
$hasCtl = (((Dev "test -x $lspctl && echo Y || echo N") -join '')).Trim() -eq 'Y'
$apiVersion = 0
$daemon = $false
$modsInstalled = 0
if (-not $hasCtl) {
    Add-Row 'FAIL' '框架' "设备上没有 $lspctl：LSPosed 未安装，或安装路径不是 zygisk_lsposed"
} else {
    $js = ((Dev "$lspctl --json status") -join "`n").Trim()
    # parsed 标记解析是否成功。解析失败时 catch 已经报过一条，后面的分支不能再报
    # 一次"报告异常"，否则同一个根因会出现两条 FAIL。
    $parsed = $false
    try {
        $st = $js | ConvertFrom-Json
        $parsed = $true
        if ($st.ok) {
            $daemon = [bool]$st.data.daemonRunning
            if ($st.data.apiVersion) { $apiVersion = [int]$st.data.apiVersion }
            if ($st.data.installedModules) { $modsInstalled = [int]$st.data.installedModules }
            # enabledModuleStates 在不同版本里是对象/数组，强转 int 会抛异常；本脚本也不消费它，不解析
        }
    } catch {
        Add-Row 'FAIL' '框架' "lspctl 输出无法解析：$js"
    }
    if ($parsed) {
        if (-not $st.ok) {
            Add-Row 'FAIL' '框架' "lspctl 报告异常：$js"
        } elseif (-not $daemon) {
            Add-Row 'FAIL' '框架' "LSPosed 守护进程未运行，所有模块都不会生效（重启或重装框架）"
        } elseif ($targetApi -gt 0 -and $apiVersion -lt $targetApi) {
            Add-Row 'FAIL' '框架' "框架 API $apiVersion 低于模块要求的 $targetApi，模块不会加载（升级 LSPosed）"
        } else {
            Add-Row 'PASS' '框架' ("运行中 · API $apiVersion（模块要求 $targetApi）· 已装 $modsInstalled 个模块")
        }
    }
}

# ---- 2. 模块是否安装 ----
$installed = (((Dev "pm list packages 2>/dev/null | grep -x 'package:$Pkg'") -join '')).Trim()
if ($installed -match "package:$([regex]::Escape($Pkg))") {
    Add-Row 'PASS' '安装' "已安装 $Pkg"
} else {
    Add-Row 'FAIL' '安装' "$Pkg 未安装到设备：LSPosed 只扫描已安装的 APK"
}

# ---- 3. 是否被框架登记 ----
if ($hasCtl -and $daemon) {
    $regScript = @'
for f in /data/adb/lspd/config/modules_config.db /data/adb/lspd/config/modules_config.db-wal; do
  [ -f "$f" ] && grep -ac -- "__PKG__" "$f"
done
echo "REGEND"
'@ -replace '__PKG__', $Pkg
    $reg = @(Dev $regScript)
    $hit = 0
    foreach ($line in $reg) { if ($line -match '^\d+$') { $hit += [int]$line } }
    if ($hit -gt 0) {
        # 装了又卸过的模块，配置库里会留记录，此时"已登记"只是残留，不代表当前可用
        if ($installed -match "package:$([regex]::Escape($Pkg))") {
            Add-Row 'PASS' '登记' "模块配置库中可见 $Pkg（已被框架扫描入库）"
        } else {
            Add-Row 'WARN' '登记' "配置库里有 $Pkg 的残留记录（装了又卸载留下的），重装后会复用这条，不用重新勾选"
        }
    } else {
        Add-Row 'WARN' '登记' "配置库里没找到 $Pkg：可能刚装完还没刷新，到管理器里下拉刷新一次"
    }
} else {
    Add-Row 'SKIP' '登记' '框架不可用，跳过'
}

# ---- 4. 执行证据（模块日志）----
$logDir = '/data/adb/lspd/log'
$lastTarget = ''
$lastTime = ''
$hitCount = 0
$probeItems = @()
if ($hasCtl -and $daemon) {
    $logScript = @'
D=/data/adb/lspd/log
if [ -d "$D" ]; then
  grep -ah -- "__PKG__" "$D"/modules_*.log 2>/dev/null | tail -n 200
fi
echo "LOGEND"
'@ -replace '__PKG__', $Pkg
    $lg = @(Dev $logScript)
    $logLines = @($lg | Where-Object { $_ -match '\S' -and $_ -notmatch '^LOGEND$' })
    $hitCount = $logLines.Count
    if ($hitCount -gt 0) {
        $lastLine = $logLines[-1]
        if ($lastLine -match '^\[\s*([0-9T:.\-]+)') { $lastTime = $Matches[1] }
        if ($lastLine -match '\]\s*\(([^)]+)\)\[') { $lastTarget = $Matches[1] }
        $brief = if ($lastLine.Length -gt 110) { $lastLine.Substring($lastLine.Length - 110) } else { $lastLine }
        Add-Row 'PASS' '执行' "日志中命中 $hitCount 条，最近：$lastTime"
        Add-Row 'PASS' '日志' $brief.Trim()
        # 日志里按「名称|OK|说明」输出的行即验收记录，其余行只作证据
        foreach ($line in $logLines) {
            if ($line -match '([^|]+?)\s*\|\s*(OK|FAIL)\s*\|\s*([^|]*)$') {
                $probeItems += [pscustomobject]@{ Name = $Matches[1]; Good = ($Matches[2] -eq 'OK'); Msg = $Matches[3].Trim() }
            }
        }
    } else {
        if ($installed -match "package:$([regex]::Escape($Pkg))") {
            Add-Row 'WARN' '执行' "日志里没有 $Pkg 的记录：作用域内的应用从上次开机后没启动过（打开一次再看），或在管理器里没勾选启用"
        } else {
            Add-Row 'SKIP' '执行' '模块未安装，跳过'
        }
    }
} else {
    Add-Row 'SKIP' '执行' '框架不可用，跳过'
}

# ---- 5. 功能验收（日志里的协议行）----
if (-not ($hasCtl -and $daemon)) {
    Add-Row 'SKIP' '功能' '框架不可用，跳过'
} elseif (-not ($installed -match "package:$([regex]::Escape($Pkg))")) {
    Add-Row 'SKIP' '功能' '模块未安装，跳过'
} elseif ($probeItems.Count -eq 0) {
    # 没日志 ≠ 模块坏了：作用域内的应用从上次开机后没启动过，也是一条日志都收不到。
    # 这种情况"执行"段已经给过 WARN，功能段不能再判 FAIL，否则装完没开应用就一律报错。
    if ($hitCount -eq 0) {
        Add-Row 'WARN' '功能' '日志为空（作用域内应用尚未启动），本次无法验收功能；打开一次目标应用后重跑'
    } else {
        Add-Row 'FAIL' '功能' '日志有该模块的记录，但没有按「名称|OK|说明」输出验收结果，功能未验收'
    }
} else {
    $bad = @($probeItems | Where-Object { -not $_.Good })
    $names = (@($probeItems | ForEach-Object { $_.Name }) | Select-Object -Unique) -join '、'
    if ($bad.Count -gt 0) {
        $detail = ($bad | Select-Object -First 3 | ForEach-Object { "$($_.Name)：$($_.Msg)" }) -join '；'
        Add-Row 'FAIL' '功能' ("{0} 条记录中 {1} 条失败：{2}" -f $probeItems.Count, $bad.Count, $detail)
    } else {
        Add-Row 'PASS' '功能' ("{0} 条记录全部通过：{1}" -f $probeItems.Count, $names)
    }
}

# ---- 6. scope 内目标进程（-Login 才做）----
if ($Login) {
    $live = @()
    if ($scopes.Count -gt 0) {
        # 必须用单引号 here-string：双引号会让 $(...) 在这里就被 PowerShell 求值，
        # 设备端拿到的是已经被吃空的字符串
        $pkgList = ($scopes | ForEach-Object { "'" + $_ + "'" }) -join ' '
        $pgScript = @'
for p in __PKGS__; do
  pid=$(pidof "$p" 2>/dev/null | awk '{print $1}')
  if [ -n "$pid" ]; then echo "LIVE $p $pid"; else echo "DEAD $p"; fi
done
echo "PGEND"
'@ -replace '__PKGS__', $pkgList
        $pg = @(Dev $pgScript)
        foreach ($line in $pg) {
            if ($line -match '^LIVE (\S+) (\d+)$') { $live += ("$($Matches[1])  pid $($Matches[2])") }
        }
        if ($live.Count -gt 0) {
            Add-Row 'PASS' '目标' ("正在运行：" + ($live -join ' / '))
        } else {
            Add-Row 'SKIP' '目标' ("作用域 " + ($scopes -join ', ') + " 都不在运行，无进程可注入（属正常）")
        }
    } else {
        Add-Row 'SKIP' '目标' 'scope.list 为空，没有可检查的目标'
    }
}

# ---- 7. 结论 ----
$fails = @($rows | Where-Object { $_.Level -eq 'FAIL' })
$warns = @($rows | Where-Object { $_.Level -eq 'WARN' })

$verdict = if ($fails.Count -eq 0 -and $warns.Count -eq 0) {
    $probeRow = $rows | Where-Object { $_.Stage -eq '功能' } | Select-Object -First 1
    if ($probeRow -and $probeRow.Level -eq 'PASS') {
        '框架正常、模块已加载，功能验收通过'
    } else {
        '框架正常、模块已加载（功能未验收）'
    }
} elseif ($fails.Count -gt 0) {
    '有问题：' + (($fails | ForEach-Object { "$($_.Stage) - $($_.Msg)" }) -join '；')
} else {
    '基本正常，有提示：' + (($warns | ForEach-Object { "$($_.Stage) - $($_.Msg)" }) -join '；')
}

if ($Json) {
    [pscustomobject]@{
        package  = $Pkg
        entry    = $entryClass
        device   = $Device
        targetApi = $targetApi
        apiVersion = $apiVersion
        rows     = $rows
        fails    = $fails.Count
        warns    = $warns.Count
        verdict  = $verdict
    } | ConvertTo-Json -Depth 4
} else {
    Write-Output ''
    Write-Output ("模块 {0}   入口 {1}" -f $Pkg, $entryClass)
    Write-Output ("设备 {0}   要求 API {1}" -f $Device, $targetApi)
    if ($scopes.Count -gt 0) { Write-Output ("作用域 " + ($scopes -join ', ')) }
    Write-Output ''
    $i = 0
    foreach ($r in $rows) {
        $i++
        $tag = switch ($r.Level) {
            'PASS' { '通过' } 'FAIL' { '失败' } 'WARN' { '提示' } default { '跳过' }
        }
        Write-Output ("[{0}] {1,-6} {2}   {3}" -f $i, $r.Stage, $tag, $r.Msg)
    }
    Write-Output ''
    Write-Output ('--- 结论：' + $verdict)
    Write-Output ("--- {0} 失败, {1} 提示" -f $fails.Count, $warns.Count)
}

# ---- 结果留档（-Save）：把本次判定原样写到 dist\verify-<包名>-<时间戳>.json ----
if ($Save) {
    $obj = [pscustomobject]@{
        package    = $Pkg
        entry      = $entryClass
        device     = $Device
        targetApi  = $targetApi
        apiVersion = $apiVersion
        rows       = $rows
        fails      = $fails.Count
        warns      = $warns.Count
        verdict    = $verdict
    }
    $distDir = Join-Path $Root 'dist'
    if (-not (Test-Path -LiteralPath $distDir)) { New-Item -ItemType Directory -Path $distDir -Force | Out-Null }
    $fp = Join-Path $distDir ('verify-{0}-{1}.json' -f $Pkg, (Get-Date -Format 'yyyyMMdd-HHmmss'))
    [IO.File]::WriteAllText($fp, ($obj | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    Write-Output ('[留档] ' + $fp)
}

if ($fails.Count -gt 0) { exit 1 } else { exit 0 }