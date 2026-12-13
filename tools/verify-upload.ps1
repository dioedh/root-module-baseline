# 上传后回读校验（R18 的机器化）：状态码 / 大小 / SHA256 三项
# 用法: .\tools\verify-upload.ps1 -Url <下载链接> -File <本地 zip> [-Token <PAT>]
# 判据：HTTP 200、远端字节数等于本地、远端内容 SHA256 等于本地。
param(
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][string]$File,
    [string]$Token = ''
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $File)) { throw "本地文件不存在：$File" }
$local = Get-Item -LiteralPath $File
$localHash = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLower()

$curl = (Get-Command curl.exe -ErrorAction SilentlyContinue)
if (-not $curl) { $curl = (Get-Command curl -ErrorAction SilentlyContinue) }
if (-not $curl) { throw '找不到 curl' }
$curlExe = $curl.Source

$hdrArgs = @('-sI', '-L', $Url)
if ($Token) { $hdrArgs = @('-H', "Authorization: token $Token") + $hdrArgs }
$head = (& $curlExe @hdrArgs 2>&1) -join "`n"
$code = ''
$len = ''
foreach ($ln in ($head -split "`n")) {
    if ($ln -match '^HTTP/\S+\s+(\d{3})') { $code = $Matches[1] }
    if ($ln -match '^(?i)content-length:\s*(\d+)') { $len = $Matches[1] }
}

$tmp = Join-Path $env:TEMP ("verify-upload-" + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.bin')
try {
    $dlArgs = @('-sL', '-o', $tmp, $Url)
    if ($Token) { $dlArgs = @('-H', "Authorization: token $Token") + $dlArgs }
    & $curlExe @dlArgs 2>&1 | Out-Null
    if (-not (Test-Path -LiteralPath $tmp)) { throw '下载失败：没有拿到文件' }
    $remote = Get-Item -LiteralPath $tmp
    $remoteHash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLower()

    $fail = 0
    if ($code -eq '200') { Write-Output "  [ OK ] 状态码 200" } else { Write-Output "  [FAIL] 状态码 $code（应为 200）"; $fail++ }
    if ($len -and [long]$len -eq $local.Length) { Write-Output ("  [ OK ] 远端 Content-Length {0} 与本地一致" -f $len) }
    elseif ($len) { Write-Output ("  [FAIL] 远端 {0} 字节，本地 {1} 字节" -f $len, $local.Length); $fail++ }
    else { Write-Output '  [WARN] 响应头没有 Content-Length，改为比对实际下载大小' }
    if ($remote.Length -eq $local.Length) { Write-Output ("  [ OK ] 下载大小 {0} 字节一致" -f $remote.Length) }
    else { Write-Output ("  [FAIL] 下载 {0} 字节，本地 {1} 字节" -f $remote.Length, $local.Length); $fail++ }
    if ($remoteHash -eq $localHash) { Write-Output "  [ OK ] SHA256 一致: $localHash" }
    else { Write-Output ("  [FAIL] SHA256 不一致：远端 {0} / 本地 {1}" -f $remoteHash, $localHash); $fail++ }

    Write-Output ("--- 回读结束: {0} 项失败 ---" -f $fail)
    if ($fail -gt 0) { exit 1 } else { exit 0 }
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}