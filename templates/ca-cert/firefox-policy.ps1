<#
.SYNOPSIS
让桌面版 Firefox 信任一张自签 CA：写 policies.json，不碰系统证书库、不弹任何窗口。

.DESCRIPTION
Firefox 不读系统证书库，它用自带 NSS 库。官方给的两条路：

  1. Certificates -> Install（本脚本默认）：把证书文件装进 Firefox 证书库，
     信任串是 CT,CT,。DER / PEM 都支持。Firefox 64 起可用。
     只写 policies.json + 拷一个证书文件，不动任何系统设置、不弹窗。
  2. Certificates -> ImportEnterpriseRoots：让 Firefox 读系统证书库。
     只对 Windows / macOS 有效（Linux 不支持，Mozilla bug 1600509），
     而且前提是这张 CA 已经进了系统库——那一步会弹 Windows 确认窗。

policies.json 在 Firefox 安装目录的 distribution\ 下：Program Files 里装的需要管理员，
用 %LOCALAPPDATA% 装的用户版不用。写之前会备份原文件。

.PARAMETER Cert
证书文件，PEM / DER 都行。

.PARAMETER FirefoxDir
Firefox 安装目录；默认从注册表探测，找不到再按常见路径试。

.PARAMETER CertDir
证书落地目录；默认 %LOCALAPPDATA%\Mozilla\Certificates（Firefox 自动会搜这里）。

.PARAMETER EnterpriseRoots
额外把 ImportEnterpriseRoots 置 true（让 Firefox 也读系统库）。

.PARAMETER Remove
撤销：从 policies.json 删掉这条，并删掉落地的证书文件。

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\firefox-policy.ps1 -Cert .\out\ca.crt

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\firefox-policy.ps1 -Cert .\out\ca.crt -Remove
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Cert,
    [string]$FirefoxDir,
    [string]$CertDir,
    [switch]$EnterpriseRoots,
    [switch]$Remove
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Cert)) { throw "找不到证书: $Cert" }
$full = (Resolve-Path -LiteralPath $Cert).Path

function Read-CertFile {
    param([string]$Path)
    $raw = [IO.File]::ReadAllBytes($Path)
    $asText = [Text.Encoding]::ASCII.GetString($raw)
    if ($asText -match '-----BEGIN CERTIFICATE-----(?<b64>[\s\S]+?)-----END CERTIFICATE-----') {
        $b64 = ($Matches['b64'] -replace '\s', '')
        try { $raw = [Convert]::FromBase64String($b64) }
        catch { throw "PEM 里的 base64 解不开: $Path" }
    }
    try { return New-Object System.Security.Cryptography.X509Certificates.X509Certificate2(,$raw) }
    catch { throw "读不出证书（既不是 PEM 也不是 DER）: $Path" }
}

# JSON 对象 <-> 有序哈希表：ConvertFrom-Json 给的是 PSCustomObject，
# 直接往上加属性很容易把别的策略键弄丢，所以先摊平成哈希表再改。
function ConvertTo-HashtableDeep {
    param($Obj)
    if ($null -eq $Obj) { return $null }
    if ($Obj -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $Obj.PSObject.Properties) { $h[$p.Name] = ConvertTo-HashtableDeep $p.Value }
        return $h
    }
    if ($Obj -is [System.Collections.IEnumerable] -and -not ($Obj -is [string])) {
        return @($Obj | ForEach-Object { ConvertTo-HashtableDeep $_ })
    }
    return $Obj
}

if (-not $FirefoxDir) {
    $candidates = New-Object System.Collections.Generic.List[string]
    $appPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\firefox.exe'
    if (Test-Path $appPath) {
        $exe = (Get-ItemProperty $appPath).'(default)'
        if ($exe) { $candidates.Add((Split-Path -Parent $exe)) }
    }
    foreach ($p in @(
            (Join-Path $env:ProgramFiles 'Mozilla Firefox'),
            (Join-Path ${env:ProgramFiles(x86)} 'Mozilla Firefox'),
            (Join-Path $env:LOCALAPPDATA 'Mozilla Firefox'))) {
        if ($p) { $candidates.Add($p) }
    }
    $FirefoxDir = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $_ 'firefox.exe')) } | Select-Object -First 1
    if (-not $FirefoxDir) { throw '探测不到 Firefox 安装目录，请用 -FirefoxDir 指定' }
}

$policyDir = Join-Path $FirefoxDir 'distribution'
$policyFile = Join-Path $policyDir 'policies.json'
if (-not $CertDir) { $CertDir = Join-Path $env:LOCALAPPDATA 'Mozilla\Certificates' }

$certObj = Read-CertFile -Path $full
$thumb = $certObj.Thumbprint
# 落地的文件名就用指纹，天然不重名；Firefox 认 %LOCALAPPDATA%\Mozilla\Certificates 下的裸文件名
$certName = "$thumb.cer"
$certPath = Join-Path $CertDir $certName

Write-Host "证书: $($certObj.Subject)"
Write-Host "指纹: $thumb"
Write-Host "策略: $policyFile"

# 读现有策略；文件不存在或不是合法 JSON 就报错，不猜着覆盖
$policy = [ordered]@{}
if (Test-Path -LiteralPath $policyFile) {
    $raw = Get-Content -LiteralPath $policyFile -Raw -Encoding UTF8
    if ($raw -and $raw.Trim()) {
        try { $policy = ConvertTo-HashtableDeep (ConvertFrom-Json $raw) }
        catch { throw "现有 policies.json 不是合法 JSON，先修好再跑: $policyFile" }
    }
    if (-not $policy.Contains('policies')) { $policy['policies'] = [ordered]@{} }
} else {
    $policy['policies'] = [ordered]@{}
}
$pol = $policy['policies']
if ($pol -isnot [System.Collections.IDictionary]) { $pol = [ordered]@{}; $policy['policies'] = $pol }

if (-not $pol.Contains('Certificates')) { $pol['Certificates'] = [ordered]@{} }
$certs = $pol['Certificates']
if ($certs -isnot [System.Collections.IDictionary]) { $certs = [ordered]@{}; $pol['Certificates'] = $certs }

if (-not $certs.Contains('Install')) { $certs['Install'] = @() }
$install = @($certs['Install'] | Where-Object { $_ })

if ($Remove) {
    $kept = @($install | Where-Object { $_ -ne $certName })
    if ($kept.Count -eq $install.Count) { Write-Host "结果: 策略里没有 $certName，无需删除" }
    else {
        $certs['Install'] = $kept
        if (-not $EnterpriseRoots -and $kept.Count -eq 0) { $certs.Remove('Install') }
        if ($certs.Count -eq 0) { $pol.Remove('Certificates') }

        if (-not (Test-Path -LiteralPath $policyDir)) { New-Item -ItemType Directory -Path $policyDir -Force | Out-Null }
        if (Test-Path -LiteralPath $policyFile) { Copy-Item -LiteralPath $policyFile -Destination "$policyFile.bak" -Force }
        ConvertTo-Json -InputObject $policy -Depth 10 | Set-Content -LiteralPath $policyFile -Encoding UTF8
        Write-Host "结果: 已从策略删除 $certName"
    }
    if (Test-Path -LiteralPath $certPath) { Remove-Item -LiteralPath $certPath -Force; Write-Host "已删除落地证书: $certPath" }
    return
}

# 安装：先把 DER 落到 Firefox 会搜的目录，策略里只写裸文件名，避开反斜杠转义问题
if (-not (Test-Path -LiteralPath $CertDir)) { New-Item -ItemType Directory -Path $CertDir -Force | Out-Null }
[IO.File]::WriteAllBytes($certPath, $certObj.RawData)

$already = @($install | Where-Object { $_ -eq $certName })
if ($already.Count -gt 0) {
    Write-Host "结果: 策略里已有 $certName，不重复写"
} else {
    $install = @($install) + $certName
    $certs['Install'] = $install
    if ($EnterpriseRoots) { $certs['ImportEnterpriseRoots'] = $true }

    if (-not (Test-Path -LiteralPath $policyDir)) { New-Item -ItemType Directory -Path $policyDir -Force | Out-Null }
    if (Test-Path -LiteralPath $policyFile) { Copy-Item -LiteralPath $policyFile -Destination "$policyFile.bak" -Force }
    ConvertTo-Json -InputObject $policy -Depth 10 | Set-Content -LiteralPath $policyFile -Encoding UTF8

    # 回读确认，不认命令返回码
    $verify = ConvertTo-HashtableDeep (ConvertFrom-Json (Get-Content -LiteralPath $policyFile -Raw -Encoding UTF8))
    $got = @($verify['policies']['Certificates']['Install'] | Where-Object { $_ -eq $certName })
    if ($got.Count -eq 0) { throw '回读查不到，策略没写进去' }
    Write-Host "结果: 已写入 Install（共 $(@($verify['policies']['Certificates']['Install']).Count) 项），回读确认"
}

if ($EnterpriseRoots) { Write-Host '附: ImportEnterpriseRoots 已置 true（只对已进系统库的 CA 有用，Windows/macOS 有效）' }
Write-Host '验证: Firefox 打开 about:policies，看 Certificates 是否 Status 正常'
Write-Host 'Firefox 需完全退出再启动才稳定生效'