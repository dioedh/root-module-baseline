<#
.SYNOPSIS
让 Chrome / Edge（Chromium 系）信任一张自签 CA，默认走浏览器策略，不碰系统证书库、不弹任何窗口。

.DESCRIPTION
Chromium 系浏览器读本地根的两条路：

  1. 策略 CACertificates（本脚本默认）——只写注册表，浏览器自己加载，全程无窗口。
     数据类型是「字符串列表」，每项是 base64 编码的证书（不是文件路径）。
  2. 系统证书库——Chrome 105+ 用 Chrome Root Store 管公开 CA，但本地/企业根仍从
     Windows 证书库读。往 Root 库写会触发一次 Windows 安全警告窗口，脚本绕不过去，
     所以这条路只在你明确要管全系统信任时才用（-Method SystemStore）。

读证书、回读校验一律走 .NET，不解析 certutil 的文本输出——那份输出是本地化的，
中文系统上是「主题:」「证书哈希(sha1):」，按英文字段名匹配必然抓空。

.PARAMETER Cert
证书文件路径，PEM / DER 都行。

.PARAMETER Method
Policy（默认，无窗口）或 SystemStore（写 Windows 受信任根，会弹一次系统确认）。

.PARAMETER Browser
Policy 模式下写哪个产品的策略：Chrome（默认）/ Edge / Chromium。

.PARAMETER Scope
User（默认，写 HKCU，不需要管理员）或 Machine（写 HKLM，要管理员）。

.PARAMETER Remove
撤销：从策略里删掉这张证书，或从系统库里删掉。

.PARAMETER PolicyRootOverride
仅用于验证脚本逻辑：把策略根键换成别的路径，不动真实浏览器策略。

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\chrome-win.ps1 -Cert .\out\ca.crt

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\chrome-win.ps1 -Cert .\out\ca.crt -Remove

.EXAMPLE
# 明确要给全系统信任（会弹一次 Windows 安全确认）
powershell -ExecutionPolicy Bypass -File .\chrome-win.ps1 -Cert .\out\ca.crt -Method SystemStore
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Cert,
    [ValidateSet('Policy', 'SystemStore')][string]$Method = 'Policy',
    [ValidateSet('Chrome', 'Edge', 'Chromium')][string]$Browser = 'Chrome',
    [ValidateSet('User', 'Machine')][string]$Scope = 'User',
    [switch]$Remove,
    [string]$PolicyRootOverride
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Cert)) { throw "找不到证书: $Cert" }
$full = (Resolve-Path -LiteralPath $Cert).Path

# PEM 还是 DER 自己判：PEM 抠出 base64 再解，DER 直接喂构造函数
function Read-CertFile {
    param([string]$Path)

    $raw = [IO.File]::ReadAllBytes($Path)
    $asText = [Text.Encoding]::ASCII.GetString($raw)

    if ($asText -match '-----BEGIN CERTIFICATE-----(?<b64>[\s\S]+?)-----END CERTIFICATE-----') {
        $b64 = ($Matches['b64'] -replace '\s', '')
        try { $raw = [Convert]::FromBase64String($b64) }
        catch { throw "PEM 里的 base64 解不开: $Path" }
    }

    try {
        return New-Object System.Security.Cryptography.X509Certificates.X509Certificate2(,$raw)
    } catch {
        throw "读不出证书（既不是 PEM 也不是 DER）: $Path"
    }
}

$certObj = Read-CertFile -Path $full
$thumb = $certObj.Thumbprint
# 策略里放的是 base64(DER)，不是文件路径
$b64Der = [Convert]::ToBase64String($certObj.RawData)

if ($Scope -eq 'Machine') {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) { throw 'Machine 作用域需要管理员权限；否则改用默认的 -Scope User' }
}

Write-Host "证书: $($certObj.Subject)"
Write-Host "指纹: $thumb"

if ($Method -eq 'Policy') {
    $product = switch ($Browser) {
        'Chrome' { 'Software\Policies\Google\Chrome' }
        'Edge' { 'Software\Policies\Microsoft\Edge' }
        'Chromium' { 'Software\Policies\Chromium' }
    }
    $hive = if ($Scope -eq 'User') { 'HKCU:' } else { 'HKLM:' }
    $root = if ($PolicyRootOverride) { $PolicyRootOverride } else { "$hive\$product" }
    $key = "$root\CACertificates"

    Write-Host '方式: 策略 CACertificates（不弹窗，不改系统证书库）'
    Write-Host "位置: $key"

    if ($Remove) {
        if (-not (Test-Path $key)) {
            Write-Host '结果: 该策略键不存在，无需删除'
            return
        }
        $props = Get-ItemProperty -Path $key
        $hits = @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' -and $_.Value -eq $b64Der })
        if ($hits.Count -eq 0) { Write-Host '结果: 策略里没有这张证书，无需删除'; return }

        foreach ($h in $hits) { Remove-ItemProperty -Path $key -Name $h.Name }
        $left = @((Get-ItemProperty -Path $key).PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' })
        if ($left.Count -eq 0) { Remove-Item -Path $key -Recurse -Force }
        Write-Host "结果: 已删除 $($hits.Count) 项，回读确认不在策略中"
    } else {
        if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
        $props = Get-ItemProperty -Path $key
        $exists = @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' -and $_.Value -eq $b64Der }).Count -gt 0
        if ($exists) {
            Write-Host '结果: 策略里已有同一张证书，不重复写入'
        } else {
            # 列表型策略在注册表里是「数字值名 + 字符串值」，取最大序号 +1
            $maxIdx = 0
            foreach ($p in $props.PSObject.Properties) {
                if ($p.Name -match '^\d+$' -and [int]$p.Name -gt $maxIdx) { $maxIdx = [int]$p.Name }
            }
            New-ItemProperty -Path $key -Name ([string]($maxIdx + 1)) -Value $b64Der -PropertyType String -Force | Out-Null
            $check = @((Get-ItemProperty -Path $key).PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' -and $_.Value -eq $b64Der })
            if ($check.Count -eq 0) { throw '回读查不到，策略没写进去' }
            Write-Host "结果: 已写入第 $($maxIdx + 1) 项，回读确认在策略中"
        }
        Write-Host '验证: 浏览器里打开 chrome://policy（Edge 为 edge://policy），应看到 CACertificates = OK'
        Write-Host 'Chrome 需完全退出再启动（含后台进程）才稳定生效'
    }
    return
}

# ---- Method = SystemStore：给全系统信任，Windows 会弹一次安全确认，脚本无法绕过 ----
$storeLocation = if ($Scope -eq 'User') {
    [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser
} else {
    [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine
}

function Test-InStore {
    param($Thumb, $Location)
    $s = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', $Location)
    try {
        $s.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
        foreach ($c in $s.Certificates) { if ($c.Thumbprint -eq $Thumb) { return $true } }
        return $false
    } finally {
        $s.Close()
    }
}

$where = if ($Scope -eq 'User') { '当前用户' } else { '本机' }
Write-Host "方式: 系统证书库（$where\受信任的根证书颁发机构）"
Write-Host '注意: 这条会给全系统信任，Windows 会弹出一次安全确认窗口，等你确认才继续'

$certArgs = if ($Scope -eq 'User') { @('-user', 'Root') } else { @('Root') }

if ($Remove) {
    & certutil.exe -delstore @certArgs $thumb | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "删除失败，指纹可能不在该库里: $thumb" }
    if (Test-InStore -Thumb $thumb -Location $storeLocation) { throw "回读仍在库里，删除没生效: $thumb" }
    Write-Host '结果: 已删除，回读确认不在库中'
} else {
    # certutil 直接喂 PEM 会失败（实测返回 ERROR_CANCELLED），统一导出临时 DER 再导入
    $derTmp = Join-Path $env:TEMP ("chrome-ca-" + $thumb + ".cer")
    try {
        [IO.File]::WriteAllBytes($derTmp, $certObj.RawData)
        & certutil.exe -addstore @certArgs $derTmp | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "导入失败（返回 $LASTEXITCODE）: $full" }
    } finally {
        Remove-Item -LiteralPath $derTmp -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-InStore -Thumb $thumb -Location $storeLocation)) { throw "回读查不到，导入没生效: $thumb" }
    Write-Host '结果: 已导入，回读确认在库中'
}