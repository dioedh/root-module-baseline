# PC 线公共底座：数据目录、配置、日志、开机自启
# 只放这四样；业务逻辑一律去 Feature.ps1，系统状态快照去 State.ps1，交互去 Tray.ps1。

# ---------- 数据目录：默认 %APPDATA%\<id>\；exe 旁有 portable 标志则走便携 ----------
function Get-DataDir([string]$Root, [string]$Id) {
    if (Test-Path -LiteralPath (Join-Path $Root 'portable')) {
        return (Join-Path $Root 'data')
    }
    return (Join-Path $env:APPDATA $Id)
}

function Initialize-DataDir([string]$DataDir) {
    foreach ($d in @($DataDir, (Join-Path $DataDir 'logs'), (Join-Path $DataDir 'state'))) {
        if (-not (Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }
}

# ---------- 配置：带 schemaVersion，读到老配置按版本补字段，不丢用户的意图 ----------
function New-Config {
    return [pscustomobject]@{
        schemaVersion    = 1
        autoStartFeature = $false
    }
}

function Read-Config([string]$DataDir) {
    $p = Join-Path $DataDir 'config.json'
    if (-not (Test-Path -LiteralPath $p)) { return (New-Config) }
    try {
        $c = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        return (New-Config)
    }
    if ($null -eq $c.PSObject.Properties['schemaVersion']) {
        $c | Add-Member -NotePropertyName schemaVersion -NotePropertyValue 1 -Force
    }
    if ($null -eq $c.PSObject.Properties['autoStartFeature']) {
        $c | Add-Member -NotePropertyName autoStartFeature -NotePropertyValue $false -Force
    }
    return $c
}

function Save-Config([string]$DataDir, $Config) {
    $p = Join-Path $DataDir 'config.json'
    ($Config | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $p -Encoding UTF8
}

# ---------- 日志：按天切、单文件有上限、保留天数有上限、写之前脱敏 ----------
$script:LogKeepDays = 7
$script:LogMaxBytes = 2MB

function Protect-Secret([string]$Text) {
    if (-not $Text) { return $Text }
    $t = [regex]::Replace($Text, '(?i)(https?://[^\s]{0,4})[^\s]+', '$1***')
    $t = [regex]::Replace($t, '(?i)(token|key|secret|password)=[^\s&]+', '$1=***')
    return $t
}

function Remove-OldLogs([string]$LogDir) {
    $cut = (Get-Date).AddDays(-$script:LogKeepDays)
    Get-ChildItem -LiteralPath $LogDir -File -Filter '*.log*' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $cut } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

function Write-Log([string]$DataDir, [string]$Level, [string]$Msg) {
    $logDir = Join-Path $DataDir 'logs'
    if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $file = Join-Path $logDir ((Get-Date).ToString('yyyy-MM-dd') + '.log')
    if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -gt $script:LogMaxBytes) {
        Move-Item -LiteralPath $file -Destination ($file + '.1') -Force
    }
    $line = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' [' + $Level + '] ' + (Protect-Secret $Msg)
    Add-Content -LiteralPath $file -Value $line -Encoding UTF8
    Remove-OldLogs $logDir
}

# ---------- 开机自启：只写 HKCU\...\Run，勾上写、取消删到不存在 ----------
$script:RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Get-Autostart([string]$Id) {
    if (-not (Test-Path -LiteralPath $script:RunKey)) { return $false }
    $v = Get-ItemProperty -LiteralPath $script:RunKey -Name $Id -ErrorAction SilentlyContinue
    if ($null -eq $v) { return $false }
    return [bool]$v.$Id
}

function Set-Autostart([string]$Id, [string]$CommandLine, [bool]$On) {
    if ($On) {
        if (-not (Test-Path -LiteralPath $script:RunKey)) { New-Item -Path $script:RunKey -Force | Out-Null }
        Set-ItemProperty -LiteralPath $script:RunKey -Name $Id -Value ($CommandLine + ' -Autostart')
    } else {
        if (Test-Path -LiteralPath $script:RunKey) {
            Remove-ItemProperty -LiteralPath $script:RunKey -Name $Id -ErrorAction SilentlyContinue
        }
    }
    return (Get-Autostart $Id)
}
