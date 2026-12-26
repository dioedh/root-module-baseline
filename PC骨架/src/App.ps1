# PC 骨架入口：单实例 → 数据目录/日志 → 残留复位 → 托盘 → 按开关拉起业务功能
# 参数：
#   -Autostart  开机自启拉起（Run 键里带的就是这个）
#   -Restart    自我重启，跳过单实例检查（否则程序重启自己会被自己挡住）
#   -SelfTest   装配自检：不起托盘、不动系统状态，只证明「读清单→建目录→读配置→写日志→判开关」这条链通
param(
    [switch]$Autostart,
    [switch]$Restart,
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $PSCommandPath
$root = Split-Path -Parent $here

. (Join-Path $here 'Core.ps1')
. (Join-Path $here 'State.ps1')
. (Join-Path $here 'Feature.ps1')
. (Join-Path $here 'Tray.ps1')

$script:Gate = $null
$script:Manifest = Get-Content -LiteralPath (Join-Path $root 'pc.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:Id = [string]$script:Manifest.id
$script:DataDir = Get-DataDir -Root $root -Id $script:Id

function Invoke-App {
    Initialize-DataDir -DataDir $script:DataDir
    Write-Log -DataDir $script:DataDir -Level 'info' -Msg ('启动：autostart=' + [bool]$Autostart + ' restart=' + [bool]$Restart + ' selftest=' + [bool]$SelfTest)

    # 上次被强杀 / 断电留下的接管痕迹，先复位再谈启动功能
    [void](Repair-Orphan -DataDir $script:DataDir -OwnServer ([string]$script:Manifest.ownProxyServer))

    $cfg = Read-Config -DataDir $script:DataDir
    Save-Config -DataDir $script:DataDir -Config $cfg

    $started = $false
    if ($Autostart -and [bool]$cfg.autoStartFeature) {
        $started = Start-Feature -DataDir $script:DataDir
        Write-Log -DataDir $script:DataDir -Level 'info' -Msg ('开机自启拉起，已自动启动功能 -> ' + $started)
    }

    if ($SelfTest) {
        $ok = (Test-Path -LiteralPath (Join-Path $script:DataDir 'config.json')) -and
              (Test-Path -LiteralPath (Join-Path $script:DataDir 'logs')) -and
              (Test-Path -LiteralPath (Join-Path $script:DataDir 'state')) -and
              ((Get-ProxySnapshot).PSObject.Properties.Count -gt 0)
        Write-Output ('selftest ' + $(if ($ok) { 'ok' } else { 'fail' }) + ' data=' + $script:DataDir + ' feature=' + $started)
        if (-not $ok) { $script:ExitCode = 1 }
        return
    }

    Start-Tray -Context @{
        Id      = $script:Id
        Title   = [string]$script:Manifest.name
        Feature = [string]$script:Manifest.feature
        DataDir = $script:DataDir
        AppPath = $PSCommandPath
        Gate    = $script:Gate
    }
}

# 入口最外层兜异常：消息循环起来之前抛的异常，运行时不会留任何痕迹，只能自己写一条再退
try {
    # 单实例：命名事件。已有实例 → 先唤起它，再以 0 退出；-Restart 跳过检查
    if (-not $Restart) {
        $created = $false
        $script:Gate = New-Object System.Threading.EventWaitHandle(
            $false,
            [System.Threading.EventResetMode]::AutoReset,
            ('Local\' + $script:Id + '-gate'),
            [ref]$created)
        if (-not $created) {
            [void]$script:Gate.Set()
            Write-Log -DataDir $script:DataDir -Level 'info' -Msg '已有实例在跑，已通知它并退出'
            exit 0
        }
    }
    $script:ExitCode = 0
    Invoke-App
    exit $script:ExitCode
} catch {
    $msg = $_ | Out-String
    try { Write-Log -DataDir $script:DataDir -Level 'error' -Msg ('未处理异常：' + $msg) } catch { }
    [Console]::Error.WriteLine($msg)
    exit 1
}
