# 一键装机：把打包好的 zip 推到手机并安装，然后回读校验
# 用法:
#   .\deploy.ps1                  自动取 dist 下最新的 zip
#   .\deploy.ps1 -Zip ..\dist\x.zip
#   .\deploy.ps1 -NoClean         装完不删手机上的临时包
#   .\deploy.ps1 -Start           装完就地跑 service.sh（不重启设备），并回读进程
#
# 只做安装与校验，绝不重启设备。
param(
    [string]$Zip = '',
    [switch]$NoClean,
    [switch]$Start,
    [string]$Adb = ''
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot

# ---- 1. 找 adb ----
if ([string]::IsNullOrWhiteSpace($Adb)) {
    $cands = @(
        'C:\Users\83845\platform-tools\adb.exe',
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe')
    )
    $Adb = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $Adb) {
        $cmd = Get-Command adb -ErrorAction SilentlyContinue
        if ($cmd) { $Adb = $cmd.Source }
    }
}
if (-not $Adb -or -not (Test-Path -LiteralPath $Adb)) { throw '找不到 adb.exe，用 -Adb 指定路径' }

# ---- 2. 找 zip ----
if ([string]::IsNullOrWhiteSpace($Zip)) {
    $dist = Join-Path $Root 'dist'
    if (-not (Test-Path -LiteralPath $dist)) { throw "没有 dist 目录，先打包：$dist" }
    $Zip = (Get-ChildItem -LiteralPath $dist -Filter *.zip |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
    if (-not $Zip) { throw 'dist 下没有 zip，先打包' }
}
if (-not (Test-Path -LiteralPath $Zip)) { throw "找不到包：$Zip" }
$Zip = (Resolve-Path -LiteralPath $Zip).Path

# ---- 3. 从 zip 内的 module.prop 取 id/version（以实际产物为准）----
Add-Type -AssemblyName System.IO.Compression.FileSystem
try {
    $za = [IO.Compression.ZipFile]::OpenRead($Zip)
} catch {
    throw "不是有效的 zip 文件：$Zip"
}
try {
    $entry = $za.Entries | Where-Object { $_.FullName -eq 'module.prop' } | Select-Object -First 1
    if (-not $entry) { throw "zip 里没有 module.prop，不是合法模块：$Zip" }
    $sr = New-Object IO.StreamReader($entry.Open())
    $propText = $sr.ReadToEnd()
    $sr.Dispose()
} finally {
    $za.Dispose()
}

$prop = @{}
foreach ($l in ($propText -split "`n")) {
    if ($l -match '^\s*([A-Za-z0-9_.-]+)\s*=(.*)$') { $prop[$Matches[1]] = $Matches[2].Trim() }
}
$id = $prop['id']
$ver = $prop['version']
$code = $prop['versionCode']
if (-not $id) { throw 'module.prop 里没有 id' }

Write-Output "[目标] $id  $ver (versionCode $code)"
Write-Output "[包]   $Zip"

# ---- 4. 设备检查 ----
$devList = @((& $Adb devices 2>&1) | Where-Object { $_ -match 'device\s*$' } | ForEach-Object { $_.Trim() })
# 只认首行：多设备同时连着时，不猜该装到哪台
if ($devList.Count -eq 0) { throw '没有已连接的设备（adb devices 为空）' }
if ($devList.Count -gt 1) {
    throw ("发现多台设备，请先只连一台：`n  " + ($devList -join "`n  "))
}
Write-Output "[设备] $($devList[0])"

# ---- 5. 推送 ----
$remote = "/data/local/tmp/$id-deploy.zip"
Write-Output "[推送] -> $remote"
& $Adb push $Zip $remote 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'adb push 失败' }

# ---- 6. 安装 ----
Write-Output '[安装] magisk --install-module'
$install = & $Adb shell "su -c 'magisk --install-module $remote'" 2>&1
$install | ForEach-Object { Write-Output "  $_" }
if ($install -match '! |Installation failed|Failed!') { throw '安装器报告失败，检查上面的输出' }

# ---- 7. 回读校验 ----
$modDir = "/data/adb/modules/$id"
$real = & $Adb shell "su -c 'cat $modDir/module.prop 2>/dev/null'" 2>&1
if (-not $real -or $real -match 'No such file') {
    throw "安装后找不到模块目录：$modDir"
}

$rp = @{}
foreach ($l in $real) {
    if ($l -match '^\s*([A-Za-z0-9_.-]+)\s*=(.*)$') { $rp[$Matches[1]] = $Matches[2].Trim() }
}
if ($rp['version'] -ne $ver) {
    throw "版本不一致：期望 $ver，实际 $($rp['version'])"
}
Write-Output "[校验] 落位正常：$modDir  version=$($rp['version']) versionCode=$($rp['versionCode'])"

# ---- 8. 热启动（可选）：不重启设备，让常驻进程立刻跑起来 ----
# 默认只装到磁盘、等下次开机生效。测试流程里不方便重启时用 -Start：
# 模块的 service.sh 一般自带旧实例清理，就地跑一次即可；随后按「命令行里
# 含模块目录」数进程，>0 说明确实起来了（不依赖具体进程名）。
if ($Start) {
    Write-Output '[启动] service.sh（热启动，不重启设备）'
    & $Adb shell "su -c 'cd $modDir && nohup sh service.sh >/dev/null 2>&1 &'" 2>&1 | Out-Null
    Write-Output '[等待] 45 秒'
    Start-Sleep -Seconds 45
    $cnt = (& $Adb shell "su -c 'ps -A -o ARGS 2>/dev/null | grep -c $modDir'" 2>&1 | Out-String).Trim()
    $cnt = ($cnt -replace '\D','')
    if (-not $cnt) { $cnt = '0' }
    Write-Output "[进程] 命令行含模块目录的进程数：$cnt"
    if ([int]$cnt -lt 1) { throw '热启动后没有进程在跑，看模块自己的日志' }
}
# ---- 9. 清理临时包 ----
if (-not $NoClean) {
    & $Adb shell "su -c 'rm -f $remote'" 2>&1 | Out-Null
    Write-Output '[清理] 已删除手机上的临时包'
}

Write-Output ''
Write-Output '安装完成。模块在下次开机生效；要立刻生效用 -Start（本脚本绝不重启设备）。'