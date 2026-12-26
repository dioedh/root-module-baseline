# 系统状态快照与还原：动之前先存，退出还原，启动时清上次强杀留下的痕迹。
# 本骨架示例管的是系统代理（HKCU\...\Internet Settings）。搬真模块时按同样形状加 hosts / 防火墙 / DNS。

$script:ProxyKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$script:ProxySnapshot = 'proxy'

function Get-ProxySnapshot {
    $p = Get-ItemProperty -LiteralPath $script:ProxyKey -ErrorAction SilentlyContinue
    $o = [ordered]@{ ProxyEnable = 0; ProxyServer = ''; ProxyOverride = ''; AutoConfigURL = '' }
    if ($null -ne $p) {
        foreach ($k in @('ProxyEnable', 'ProxyServer', 'ProxyOverride', 'AutoConfigURL')) {
            if ($null -ne $p.PSObject.Properties[$k]) { $o[$k] = $p.$k }
        }
    }
    return [pscustomobject]$o
}

function Save-Snapshot([string]$DataDir, [string]$Name, $Values) {
    $dir = Join-Path $DataDir 'state'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    ($Values | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath (Join-Path $dir ($Name + '.json')) -Encoding UTF8
}

function Read-Snapshot([string]$DataDir, [string]$Name) {
    $p = Join-Path (Join-Path $DataDir 'state') ($Name + '.json')
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Clear-Snapshot([string]$DataDir, [string]$Name) {
    Remove-Item -LiteralPath (Join-Path (Join-Path $DataDir 'state') ($Name + '.json')) -Force -ErrorAction SilentlyContinue
}

# 接管系统代理：第一次接管前存快照，之后一直沿用这份快照（不许每次重写把「原始值」冲掉）
function Set-SystemProxy([string]$DataDir, [string]$Server, [string]$Override) {
    if (-not (Test-Path -LiteralPath $script:ProxyKey)) { New-Item -Path $script:ProxyKey -Force | Out-Null }
    if ($null -eq (Read-Snapshot $DataDir $script:ProxySnapshot)) {
        Save-Snapshot -DataDir $DataDir -Name $script:ProxySnapshot -Values (Get-ProxySnapshot)
    }
    Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'ProxyEnable' -Value 1
    Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'ProxyServer' -Value $Server
    Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'ProxyOverride' -Value $Override
    Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'AutoConfigURL' -Value ''
}

# 还原：有快照就按快照写回并删快照；没快照一个字都不动（别替用户猜「原值」）
function Restore-Snapshot([string]$DataDir, [string]$Name) {
    $snap = Read-Snapshot $DataDir $Name
    if ($null -eq $snap) { return $false }
    foreach ($k in @('ProxyServer', 'ProxyOverride', 'AutoConfigURL')) {
        Set-ItemProperty -LiteralPath $script:ProxyKey -Name $k -Value ([string]$snap.$k) -ErrorAction SilentlyContinue
    }
    Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'ProxyEnable' -Value ([int]$snap.ProxyEnable) -ErrorAction SilentlyContinue
    Clear-Snapshot -DataDir $DataDir -Name $Name
    return $true
}

# 启动时的残留自检：快照还在 → 上次没还原（强杀/蓝屏），按快照还原；
# 没快照但代理开关指着本程序自己的端口 → 那也是残留，清掉，否则用户以为网坏了。
function Repair-Orphan([string]$DataDir, [string]$OwnServer) {
    if ($null -ne (Read-Snapshot $DataDir $script:ProxySnapshot)) {
        [void](Restore-Snapshot $DataDir $script:ProxySnapshot)
        Write-Log -DataDir $DataDir -Level 'warn' -Msg '发现上次未还原的接管快照，已按快照还原系统代理'
        return $true
    }
    $cur = Get-ProxySnapshot
    if ([int]$cur.ProxyEnable -eq 1 -and $OwnServer -and [string]$cur.ProxyServer -eq $OwnServer) {
        Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'ProxyEnable' -Value 0
        Set-ItemProperty -LiteralPath $script:ProxyKey -Name 'ProxyServer' -Value ''
        Write-Log -DataDir $DataDir -Level 'warn' -Msg ('发现残留代理指向本程序端口 ' + $OwnServer + '，已复位')
        return $true
    }
    return $false
}
